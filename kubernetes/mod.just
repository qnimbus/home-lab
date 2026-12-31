set default-list
set default-script
set quiet
set script-interpreter := ['bash', '-euo', 'pipefail']
set shell := ['bash', '-euo', 'pipefail', '-c']

# Hubble flows and Cilium policy audit mode, to write and test network policies
[group('cilium')]
mod cilium "apps/kube-system/cilium"

# pg_dump and pg_restore against an app's CNPG cluster
[group('database')]
mod database "apps/database"

# kopiur backups
[group('kopiur')]
mod kopiur "apps/system/kopiur"

[doc('Render a Flux Kustomization from this checkout with flate and server-side apply it as kustomize-controller; in a worktree, run it through `mise exec --` or it renders the main checkout')]
apply-ks ns ks:
    just k8s render-local-ks "{{ ns }}" "{{ ks }}" | kubectl apply --server-side --force-conflicts --field-manager=kustomize-controller -f -

[doc('Open a shell in a throwaway Alpine pod with a PVC mounted at /mnt; the pod is deleted on exit')]
browse-pvc ns claim:
    kubectl run -n {{ ns }} browse-pvc-{{ claim }} -it --rm --restart=Never \
        --image=mirror.gcr.io/alpine:latest \
        --overrides='{"spec":{"containers":[{"name":"browse-pvc-{{ claim }}","image":"mirror.gcr.io/alpine:latest","stdin":true,"tty":true,"command":["/bin/sh"],"workingDir":"/mnt","volumeMounts":[{"mountPath":"/mnt","name":"data"}]}],"volumes":[{"name":"data","persistentVolumeClaim":{"claimName":"{{ claim }}"}}]}}'

[doc('Derive a stable minute (0-59) from a name, to spread cron schedules over the hour')]
cron-minute name:
    echo $(( $(echo -n "{{ name }}" | cksum | cut -d' ' -f1) % 60 ))

[doc('Take a manual barman-cloud backup of the <app>-postgres CNPG cluster')]
db-backup ns app:
    kubectl apply -f - <<EOF
    apiVersion: postgresql.cnpg.io/v1
    kind: Backup
    metadata: { name: {{ app }}-postgres-manual-{{ datetime_utc('%Y%m%d%H%M%S') }}, namespace: {{ ns }} }
    spec: { cluster: { name: {{ app }}-postgres }, method: plugin, pluginConfiguration: { name: barman-cloud.cloudnative-pg.io } }
    EOF

[confirm('Delete every row in the ' + app + '-postgres database in ' + ns + ' and start it empty [y|N] ?')]
[doc('Wipe the <app>-postgres CNPG cluster and start it empty: suspends the <app> Flux Kustomization and its HelmReleases, scales their workloads to 0, recreates the cluster with initdb instead of a restore (its PVCs and app Secret are deleted and regenerated), takes a base backup, then resumes everything; NAS dumps and older S3 backups are kept until their retention')]
db-reset ns app:
    #!/usr/bin/env bash
    set -euo pipefail
    NS="{{ ns }}"
    APP="{{ app }}"
    CLUSTER="${APP}-postgres"
    work=$(mktemp -d)

    kubectl -n "$NS" get ks "$APP" >/dev/null
    kubectl -n "$NS" get cluster "$CLUSTER" -o json >"$work/cluster.json"
    mapfile -t hrs < <(kubectl -n "$NS" get hr -l "kustomize.toolkit.fluxcd.io/name=$APP" -o jsonpath='{range .items[*]}{.metadata.name}{"\n"}{end}')
    hr_selector="helm.toolkit.fluxcd.io/name in ($(IFS=,; echo "${hrs[*]}"))"

    # Stops Flux recreating the Cluster from Git, whose bootstrap restores the old data from S3.
    just log info "Suspending Flux" ks "$APP" hr "${hrs[*]}"
    flux suspend ks "$APP" -n "$NS"
    for hr in "${hrs[@]}"; do flux suspend hr "$hr" -n "$NS"; done
    resume_hint() {
        just log warn "Stopped part-way: workloads may be scaled down and Flux is suspended" \
            replicas "$work/replicas.txt" cronjobs "$work/cronjobs.txt" \
            resume "flux resume hr <name> -n $NS; flux resume ks $APP -n $NS"
    }
    trap resume_hint ERR

    # The app Secret gets a new password, so nothing may keep the old one open.
    kubectl -n "$NS" get deploy,sts -l "$hr_selector" \
        -o jsonpath='{range .items[*]}{.kind} {.metadata.name} {.spec.replicas}{"\n"}{end}' >"$work/replicas.txt"
    kubectl -n "$NS" get cronjob -l "$hr_selector" \
        -o jsonpath='{range .items[*]}{.metadata.name} {.spec.suspend}{"\n"}{end}' >"$work/cronjobs.txt"
    while read -r kind name _; do
        kubectl -n "$NS" scale "$kind" "$name" --replicas=0
    done <"$work/replicas.txt"
    while read -r name _; do
        kubectl -n "$NS" patch cronjob "$name" --type merge -p '{"spec":{"suspend":true}}'
    done <"$work/cronjobs.txt"
    if [ -n "$(kubectl -n "$NS" get pod -l "$hr_selector" -o name)" ]; then
        kubectl -n "$NS" wait pod -l "$hr_selector" --for=delete --timeout=5m
    fi

    # Same spec, but initdb instead of recovery: database and owner from whichever bootstrap it had.
    jq '{apiVersion, kind,
         metadata: (.metadata | {name, namespace, labels, annotations}),
         spec: (.spec
           | .bootstrap = {initdb: {
               database: (.bootstrap.recovery.database // .bootstrap.initdb.database),
               owner: (.bootstrap.recovery.owner // .bootstrap.initdb.owner)}}
           | del(.externalClusters))}' "$work/cluster.json" >"$work/cluster-initdb.json"

    just log info "Deleting the cluster and its volumes" cluster "$CLUSTER"
    kubectl -n "$NS" delete cluster "$CLUSTER" --wait=true --timeout=10m
    if [ -n "$(kubectl -n "$NS" get pvc -l "cnpg.io/cluster=$CLUSTER" -o name)" ]; then
        kubectl -n "$NS" wait pvc -l "cnpg.io/cluster=$CLUSTER" --for=delete --timeout=5m
    fi

    just log info "Creating an empty cluster" cluster "$CLUSTER"
    kubectl apply --server-side --field-manager=kustomize-controller -f "$work/cluster-initdb.json"
    kubectl -n "$NS" wait cluster "$CLUSTER" --for=condition=Ready --timeout=15m

    # Until a new base backup exists, a rebuild from S3 would restore the old database.
    backup="${CLUSTER}-reset-$(date -u +%Y%m%d%H%M%S)"
    kubectl apply -f - <<EOF
    apiVersion: postgresql.cnpg.io/v1
    kind: Backup
    metadata: { name: ${backup}, namespace: ${NS} }
    spec: { cluster: { name: ${CLUSTER} }, method: plugin, pluginConfiguration: { name: barman-cloud.cloudnative-pg.io } }
    EOF
    kubectl -n "$NS" wait backup "$backup" --for=jsonpath='{.status.phase}'=completed --timeout=15m

    just log info "Resuming" ks "$APP" hr "${hrs[*]}"
    while read -r name suspended; do
        kubectl -n "$NS" patch cronjob "$name" --type merge -p "{\"spec\":{\"suspend\":${suspended:-false}}}"
    done <"$work/cronjobs.txt"
    while read -r kind name replicas; do
        kubectl -n "$NS" scale "$kind" "$name" --replicas="$replicas"
    done <"$work/replicas.txt"
    for hr in "${hrs[@]}"; do flux resume hr "$hr" -n "$NS"; done
    flux resume ks "$APP" -n "$NS"
    trap - ERR
    rm -rf "$work"
    just log info "Done: $CLUSTER is empty, backed up as $backup"

[doc('Open a root shell on a node in an Alpine debug pod (sysadmin profile, host filesystem at /host); the pod is deleted on exit')]
debug-node node:
    trap 'kubectl delete pod -n default -l app.kubernetes.io/managed-by=kubectl-debug --field-selector spec.nodeName={{ node }} --ignore-not-found --wait=false' EXIT
    kubectl debug node/{{ node }} -n default -it --image=mirror.gcr.io/alpine:latest --profile=sysadmin

[doc('Render a Flux Kustomization from this checkout with flate and delete what it renders; in a worktree, run it through `mise exec --`')]
delete-ks ns ks:
    just k8s render-local-ks "{{ ns }}" "{{ ks }}" | kubectl delete -f -

[arg('jobs', long='jobs', value='true')]
[doc('Delete every Failed, Pending and Succeeded pod in every namespace (--jobs: also every Complete or Failed Job first)')]
prune-pods jobs='false':
    if [[ "{{ jobs }}" == "true" ]]; then
        kubectl get jobs -A -o jsonpath='{range .items[*]}{.metadata.namespace} {.metadata.name} {.status.conditions[?(@.status=="True")].type}{"\n"}{end}' \
            | awk '{ for (i = 3; i <= NF; i++) if ($i == "Complete" || $i == "Failed") { print $1, $2; next } }' \
            | while read -r ns name; do
                kubectl delete job -n "$ns" "$name" --ignore-not-found=true
            done
    fi
    for phase in Failed Pending Succeeded; do
        kubectl delete pods -A --field-selector status.phase="$phase" --ignore-not-found=true
    done

# Only the control-plane nodes (talosctl's endpoints) run kube-apiserver and keep audit logs. A pod
# created by a controller has no name yet in a metadata-level audit event; the workload object
# (Deployment, Job, ...) is audited by name when Flux applies it
[doc('List the Pod Security baseline violations in the kube-apiserver audit logs, the newest <files> per control-plane node (each covers 10-20 minutes), to find what fired PodSecurityBaselineViolation')]
pss-violations files="3":
    nodes="$(talosctl config info -o yaml | yq -r -e '.endpoints | join(" ")')"
    for node in $nodes; do
        logs="$(talosctl -n "$node" ls /var/log/audit/kube | awk '$NF ~ /^kube-apiserver-.*\.log$/ { print $NF }' | sort; echo kube-apiserver.log)"
        for log in $(tail -n "{{ files }}" <<<"$logs"); do
            talosctl -n "$node" read "/var/log/audit/kube/${log}" \
                | grep -F 'pod-security.kubernetes.io/audit-violations' \
                | jq -r '[.stageTimestamp[0:19], .verb, .objectRef.resource, ((.objectRef.namespace // "-") + "/" + (.objectRef.name // "(new)")), (.user.username | sub("^system:serviceaccount:"; "sa:")), .annotations["pod-security.kubernetes.io/audit-violations"]] | @tsv' \
                || true
        done
    done | sort -u -t$'\t' -k3,6 | sort | column -t -s$'\t'

[doc('Start an app that stop stopped: restores the replica counts and CronJob schedules it saved, unpauses the KEDA ScaledObjects it paused, then resumes the HelmReleases and the <app> Flux Kustomization (also ones suspended before the stop)')]
start ns app:
    #!/usr/bin/env bash
    set -euo pipefail
    NS="{{ ns }}"
    APP="{{ app }}"

    kubectl -n "$NS" get ks "$APP" >/dev/null
    objects=$(just k8s app-objects "$NS" "$APP")

    # Only what carries stop's annotation is touched: anything else is as Git or its owner left it.
    jq -r '.[] | select(.kind != "CronJob") | select(.metadata.annotations["stop.home.arpa/replicas"])
           | "\(.kind) \(.metadata.name) \(.metadata.annotations["stop.home.arpa/replicas"])"' <<<"$objects" |
        while read -r kind name replicas; do
            kubectl -n "$NS" scale "$kind" "$name" --replicas="$replicas"
            kubectl -n "$NS" annotate "$kind" "$name" stop.home.arpa/replicas-
        done
    jq -r '.[] | select(.kind == "CronJob") | select(.metadata.annotations["stop.home.arpa/suspend"])
           | "\(.metadata.name) \(.metadata.annotations["stop.home.arpa/suspend"])"' <<<"$objects" |
        while read -r name suspended; do
            kubectl -n "$NS" patch cronjob "$name" --type merge -p "{\"spec\":{\"suspend\":$suspended}}"
            kubectl -n "$NS" annotate cronjob "$name" stop.home.arpa/suspend-
        done

    kubectl -n "$NS" get scaledobject -o json |
        jq -r '.items[] | select(.metadata.annotations["stop.home.arpa/paused"]) | .metadata.name' |
        while read -r name; do
            if jq -e --arg t "$(kubectl -n "$NS" get scaledobject "$name" -o jsonpath='{.spec.scaleTargetRef.name}')" \
                'any(.[]; .metadata.name == $t)' <<<"$objects" >/dev/null; then
                kubectl -n "$NS" annotate scaledobject "$name" autoscaling.keda.sh/paused- stop.home.arpa/paused-
            fi
        done

    hrs=$(kubectl -n "$NS" get hr -l "kustomize.toolkit.fluxcd.io/name=$APP" -o jsonpath='{.items[*].metadata.name}')
    for hr in $hrs; do
        flux resume hr "$hr" -n "$NS"
    done
    flux resume ks "$APP" -n "$NS"

[doc('Stop an app until start: suspends the <app> Flux Kustomization and its HelmReleases, pauses its KEDA ScaledObjects, scales its Deployments and StatefulSets to 0 and suspends its CronJobs; operator-run databases (CNPG, Dragonfly) and Jobs already running carry on')]
stop ns app:
    #!/usr/bin/env bash
    set -euo pipefail
    NS="{{ ns }}"
    APP="{{ app }}"

    kubectl -n "$NS" get ks "$APP" >/dev/null

    # Suspended first, so Flux can't undo what follows.
    flux suspend ks "$APP" -n "$NS"
    hrs=$(kubectl -n "$NS" get hr -l "kustomize.toolkit.fluxcd.io/name=$APP" -o jsonpath='{.items[*].metadata.name}')
    for hr in $hrs; do
        flux suspend hr "$hr" -n "$NS"
    done

    objects=$(just k8s app-objects "$NS" "$APP")
    if [ "$(jq length <<<"$objects")" = 0 ]; then
        just log warn "No Deployment, StatefulSet or CronJob found; only Flux is suspended" ks "$APP"
        exit 0
    fi

    # KEDA before the scale, or it scales the workload back up. A ScaledObject someone else paused
    # gets no annotation of ours, so start leaves it paused.
    scaledobjects=$(kubectl -n "$NS" get scaledobject -o json | jq -r --argjson objects "$objects" \
        '.items[] | select(.spec.scaleTargetRef.name as $t | any($objects[]; .metadata.name == $t))
         | "\(.metadata.name) \(.metadata.annotations["autoscaling.keda.sh/paused"] // .metadata.annotations["autoscaling.keda.sh/paused-replicas"] // "")"')
    while read -r name paused; do
        [ -n "$name" ] || continue
        if [ -z "$paused" ]; then
            kubectl -n "$NS" annotate scaledobject "$name" autoscaling.keda.sh/paused=true stop.home.arpa/paused=true
        fi
        kubectl -n "$NS" wait scaledobject "$name" --for=condition=Paused --timeout=1m
    done <<<"$scaledobjects"

    # The annotation holds what start restores. A second stop keeps the first one's value.
    jq -r '.[] | select(.kind != "CronJob")
           | "\(.kind) \(.metadata.name) \(.spec.replicas) \(.metadata.annotations["stop.home.arpa/replicas"] // "")"' <<<"$objects" |
        while read -r kind name replicas saved; do
            [ -n "$saved" ] || kubectl -n "$NS" annotate "$kind" "$name" "stop.home.arpa/replicas=$replicas"
            kubectl -n "$NS" scale "$kind" "$name" --replicas=0
        done
    jq -r '.[] | select(.kind == "CronJob")
           | "\(.metadata.name) \(.spec.suspend // false) \(.metadata.annotations["stop.home.arpa/suspend"] // "")"' <<<"$objects" |
        while read -r name suspended saved; do
            [ -n "$saved" ] || kubectl -n "$NS" annotate cronjob "$name" "stop.home.arpa/suspend=$suspended"
            kubectl -n "$NS" patch cronjob "$name" --type merge -p '{"spec":{"suspend":true}}'
        done

    jq -r '.[] | select(.kind != "CronJob") | .spec.selector.matchLabels | to_entries | map("\(.key)=\(.value)") | join(",")' <<<"$objects" |
        while read -r selector; do
            if [ -n "$(kubectl -n "$NS" get pod -l "$selector" -o name)" ]; then
                kubectl -n "$NS" wait pod -l "$selector" --for=delete --timeout=5m
            fi
        done
    just log info "Stopped. Start it again with: just k8s start $NS $APP"

[arg('resource', pattern='hr|ks|gitrepo|ocirepo|es')]
[doc('Force every HelmRelease, Kustomization, GitRepository, OCIRepository or ExternalSecret in every namespace to reconcile now')]
sync resource:
    # One token for all three: Flux only forces when forceAt equals requestedAt
    token="$(date +%s)"
    kubectl get {{ resource }} --no-headers -A | while read -r ns name _; do
        kubectl -n "$ns" annotate --field-manager flux-client-side-apply --overwrite {{ resource }} "$name" \
            "force-sync=$token" \
            "reconcile.fluxcd.io/requestedAt=$token" \
            "reconcile.fluxcd.io/forceAt=$token"
    done

[doc('Force one Flux HelmRelease to reconcile and run a Helm upgrade now, even with nothing changed (flux reconcile hr --force); also gets a release stalled on MissingRollbackTarget moving again')]
sync-hr ns name:
    token="$(date +%s)"
    kubectl -n "{{ ns }}" annotate --field-manager flux-client-side-apply --overwrite hr "{{ name }}" reconcile.fluxcd.io/requestedAt="$token" reconcile.fluxcd.io/forceAt="$token"

[doc('Force one Flux Kustomization to reconcile now')]
sync-ks ns name:
    kubectl -n "{{ ns }}" annotate --field-manager flux-client-side-apply --overwrite ks "{{ name }}" reconcile.fluxcd.io/requestedAt="$(date +%s)"; \

[doc('Force one ExternalSecret to sync from 1Password now')]
sync-es ns name:
    kubectl -n "{{ ns }}" annotate --field-manager flux-client-side-apply --overwrite es "{{ name }}" force-sync="$(date +%s)"; \

[doc('Open a shell in the Rook Ceph toolbox pod, for the ceph and rbd commands')]
toolbox:
    #!/usr/bin/env bash
    set -euo pipefail
    pod=$(kubectl get pods -n rook-ceph -l app=rook-ceph-tools -o jsonpath='{.items[0].metadata.name}')
    if [ -n "$pod" ]; then
      just log info "Connecting to pod '$pod'"
      kubectl -n rook-ceph exec -it "$pod" -- bash
    else
      just log error "No rook-ceph-tools pod found"
    fi

[doc('Print the decoded values of a Secret; without a name, pick one from the namespace')]
view-secret ns secret="":
    if [ -n "{{ secret }}" ]; then
        kubectl view-secret -n "{{ ns }}" "{{ secret }}"
    else
        kubectl view-secret -n "{{ ns }}"
    fi

[private]
app-objects ns app:
    #!/usr/bin/env bash
    set -euo pipefail
    # What the Kustomization applied itself, plus what its HelmReleases rendered. Objects with an
    # owner belong to an operator, which would undo a change to them.
    selectors=("kustomize.toolkit.fluxcd.io/name={{ app }}")
    hrs=$(kubectl -n "{{ ns }}" get hr -l "${selectors[0]}" -o jsonpath='{.items[*].metadata.name}')
    for hr in $hrs; do
        selectors+=("helm.toolkit.fluxcd.io/name=$hr")
    done
    for selector in "${selectors[@]}"; do
        kubectl -n "{{ ns }}" get deploy,sts,cronjob -l "$selector" -o json
    done | jq -s '[.[].items[] | select(.metadata.ownerReferences | not)] | unique_by([.kind, .metadata.name])'

[private]
render-local-ks ns ks:
    flate build ks --namespace "{{ ns }}" --output yaml "{{ ks }}"

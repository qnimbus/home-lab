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

[arg('resource', pattern='hr|ks|gitrepo|ocirepo|es')]
[doc('Force every HelmRelease, Kustomization, GitRepository, OCIRepository or ExternalSecret in every namespace to reconcile now')]
sync resource:
    kubectl get {{ resource }} --no-headers -A | while read -r ns name _; do
        kubectl -n "$ns" annotate --field-manager flux-client-side-apply --overwrite {{ resource }} "$name" \
            "force-sync=$(date +%s)" \
            "reconcile.fluxcd.io/requestedAt=$(date +%s)" \
            "reconcile.fluxcd.io/forceAt=$(date +%s)"
    done

[doc('Force one Flux HelmRelease to reconcile now')]
sync-hr ns name:
    kubectl -n "{{ ns }}" annotate --field-manager flux-client-side-apply --overwrite hr "{{ name }}" reconcile.fluxcd.io/requestedAt="$(date +%s)" reconcile.fluxcd.io/forceAt="$(date +%s)"; \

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
render-local-ks ns ks:
    flate build ks --namespace "{{ ns }}" --output yaml "{{ ks }}"

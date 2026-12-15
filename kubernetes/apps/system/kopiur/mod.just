set default-list
set default-script
set quiet
set script-interpreter := ['bash', '-euo', 'pipefail']
set shell := ['bash', '-euo', 'pipefail', '-c']

[doc("Back up an app's volume now and wait until it finishes, as before a risky upgrade; the snapshot is pinned so retention keeps it: delete the Snapshot once it is no longer needed, which deletes the backup too")]
backup ns app:
    snapshot=$(kubectl create -n "{{ ns }}" -o jsonpath='{.metadata.name}' -f - <<EOF
    ---
    apiVersion: kopiur.home-operations.com/v1alpha1
    kind: Snapshot
    metadata:
      generateName: {{ app }}-manual-
    spec:
      description: Taken by just k8s kopiur backup
      pin: true
      policyRef:
        name: {{ app }}
      tags:
        reason: manual
    EOF
    )
    gum log -t rfc3339 -s -l info "Waiting for snapshot ${snapshot} in {{ ns }}"
    while :; do
        phase=$(kubectl get snapshots.kopiur.home-operations.com -n "{{ ns }}" "${snapshot}" -o jsonpath='{.status.phase}')
        case "${phase}" in
            Succeeded | Unchanged)
                gum log -t rfc3339 -s -l info "Snapshot ${snapshot} ${phase,,}; it is kept until you delete it, once the upgrade has held:"
                echo "kubectl delete snapshots.kopiur.home-operations.com -n {{ ns }} ${snapshot}"
                exit 0
                ;;
            Failed)
                gum log -t rfc3339 -s -l error "Snapshot ${snapshot} failed" \
                    message "$(kubectl get snapshots.kopiur.home-operations.com -n "{{ ns }}" "${snapshot}" \
                        -o jsonpath='{.status.conditions[?(@.type=="Ready")].message}')"
                exit 1
                ;;
        esac
        sleep 10
    done

[doc('List the kopiur snapshots in a namespace, oldest first')]
snapshots ns:
    kubectl get snapshots.kopiur.home-operations.com -n "{{ ns }}" --sort-by=.metadata.creationTimestamp

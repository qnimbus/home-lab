set default-list
set default-script
set quiet
set script-interpreter := ['bash', '-euo', 'pipefail']
set shell := ['bash', '-euo', 'pipefail', '-c']

[doc('List the kopiur snapshots in a namespace, oldest first')]
snapshots ns:
    kubectl get snapshots.kopiur.home-operations.com -n "{{ ns }}" --sort-by=.metadata.creationTimestamp

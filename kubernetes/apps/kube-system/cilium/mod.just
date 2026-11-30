set default-list
set default-script
set quiet
set script-interpreter := ['bash', '-euo', 'pipefail']
set shell := ['bash', '-euo', 'pipefail', '-c']

[doc("Switch policy audit mode on for an app's pods: would-be drops are allowed and logged as AUDIT")]
audit ns app:
    just k8s cilium set-audit "{{ ns }}" "{{ app }}" Enabled

[doc("Follow flows a policy drops or audits, cluster-wide or in one namespace")]
drops ns="":
    hubble observe -P -f --print-node-name --type policy-verdict --verdict DROPPED --verdict AUDIT \
        {{ if ns == '' { '' } else { '--namespace ' + ns } }}

[doc("Switch policy audit mode off again for an app's pods: the policy drops traffic again")]
enforce ns app:
    just k8s cilium set-audit "{{ ns }}" "{{ app }}" Disabled

[doc("Follow every flow to and from an app's pods, to find out what it talks to")]
flows ns app:
    hubble observe -P -f --print-node-name \
        --label "k8s:io.kubernetes.pod.namespace={{ ns }},k8s:app.kubernetes.io/name={{ app }}"

[private]
set-audit ns app mode:
    pods=$(kubectl get pod -n "{{ ns }}" -l "app.kubernetes.io/name={{ app }}" \
        -o jsonpath='{range .items[*]}{.metadata.name} {.spec.nodeName}{"\n"}{end}')
    if [ -z "${pods}" ]; then
        gum log -t rfc3339 -s -l error "No pods labelled app.kubernetes.io/name={{ app }} in {{ ns }}"
        exit 1
    fi
    while read -r pod node; do
        id=$(kubectl get ciliumendpoint -n "{{ ns }}" "${pod}" -o jsonpath='{.status.id}')
        agent=$(kubectl get pod -n kube-system -l k8s-app=cilium --field-selector "spec.nodeName=${node}" \
            -o jsonpath='{.items[0].metadata.name}')
        kubectl exec -n kube-system "${agent}" -c cilium-agent -- \
            cilium-dbg endpoint config "${id}" "PolicyAuditMode={{ mode }}" >/dev/null
        state=$(kubectl exec -n kube-system "${agent}" -c cilium-agent -- \
            cilium-dbg endpoint config "${id}" | awk '$1 == "PolicyAuditMode" {print $NF}')
        gum log -t rfc3339 -s -l info "PolicyAuditMode ${state}" pod "${pod}" endpoint "${id}" node "${node}"
    done <<< "${pods}"

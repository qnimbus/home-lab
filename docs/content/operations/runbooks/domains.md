---
description: Add, rename or remove a hostname or DNS record, in the cluster, on the NAS or in public DNS
---

# Domains

Give something a name, or change one. Which zone a name goes in is the
[DNS naming](../../reference/conventions/dns-naming.md) convention; each
network's subnet and how each kind of record is declared are in the
[`dns-records`](https://github.com/qnimbus/home-lab/blob/main/.agents/skills/dns-records/SKILL.md)
skill. Records are declared in Git, and external-dns or dexd writes them;
nobody edits them on the gateway or in Cloudflare by hand.

## Steps

1. **Pick the zone** from the table in
   [DNS naming](../../reference/conventions/dns-naming.md): a device goes
   under `<network>.home.vwn.io`, an internal route under `cluster.vwn.io`, a
   public route under `vwn.app`.
2. **Declare it** where the kind of name belongs:

    | Name for                               | Declared as                                                                                       |
    | -------------------------------------- | ------------------------------------------------------------------------------------------------- |
    | An app in the cluster                  | the hostname of its `httproute.yaml`                                                              |
    | A LoadBalancer address on VLAN 60      | `external-dns.kubernetes.io/hostname` on the Service                                              |
    | A Service's address on another network | a `DNSEndpoint` next to the app (see `mail/smtp-relay`)                                           |
    | A device                               | a `DNSEndpoint` in `kubernetes/apps/network/external-services/<host>/`, one for all its addresses |
    | An app behind Traefik on the NAS       | the Traefik `Host()` rule and `dexd.enabled: "true"` (see [Adding a NAS app](adding-a-nas-app.md)) |
    | A public name the cluster doesn't serve | DNSControl in `qnimbus/infrastructure`, outside this repository                                  |

3. **A device that already has a name** on its UniFi client entry (a "local
   DNS record"): clear it there first. The gateway refuses a second record of
   the same name, and that one failure holds up every other change
   external-dns-unifi has queued.
4. **A new LAN-only zone** goes on external-dns-cloudflare's `excludeDomains`
   before anything is named under it, or its private addresses reach public
   DNS.
5. **Merge, then check** that the name resolves:

    ```bash
    dig +short <name> @10.10.0.1    # the gateway, for LAN names
    dig +short <name> @1.1.1.1      # public names
    ```

## Renaming and removing

- **Renaming:** add the new name next to the old one, in the same
  `DNSEndpoint` or route, and remove the old one once nothing uses it.
- **Removing:** delete it from Git. external-dns deletes the records it
  owns, and dexd those of a container that is gone.

## Common mistakes

- **A name under the wrong zone**, such as a LoadBalancer on VLAN 60 under
  `k8s.home.vwn.io`. Check it against the
  [rules](../../reference/conventions/dns-naming.md#rules).
- **A `DNSEndpoint` for a name DNSControl owns.** The two then fight over the
  record.
- **A record added by hand on the gateway.** Nothing in Git knows it, and it
  can block external-dns.
- **Copying a name that predates the scheme.** The skill lists them.

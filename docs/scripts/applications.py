#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.12"
# dependencies = ["pyyaml>=6.0.2"]
# ///
"""Regenerate the app tables in docs/content/platforms/kubernetes/applications.md.

Which apps exist, whether they are deployed, their exposure and the
components they use are read from kubernetes/apps. Only the Purpose column
is hand-written: it is read back from the current page and kept. Only the
region between the `apps:start` and `apps:end` markers is rewritten.

Usage: applications.py [--check]
  --check  exit non-zero if the page is out of date or an app has no purpose
"""

import re
import sys
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parents[2]
APPS = ROOT / "kubernetes" / "apps"
DOCS = ROOT / "docs" / "content"
PAGE = DOCS / "platforms" / "kubernetes" / "applications.md"
REPO_TREE = "https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps"
START, END = "<!-- apps:start -->", "<!-- apps:end -->"
TODO = "TODO"

# Namespaces whose README has moved to the docs site, and the page that
# documents them, relative to the Applications page. Every moved namespace has
# a section in App Notes, which links on to its topic page (ai has AI) or the
# Infrastructure page that covers its subject (rook-ceph), when it has one.
NAMESPACE_PAGES = {
    "ai": "app-notes.md#ai",
    "cert-manager": "app-notes.md#cert-manager",
    "database": "app-notes.md#database",
    "external-secrets": "app-notes.md#external-secrets",
    "rook-ceph": "app-notes.md#rook-ceph",
    "security": "app-notes.md#security",
    "system": "app-notes.md#system",
    "vpn": "app-notes.md#vpn",
}

# Component path under kubernetes/components -> label in the Uses column, and
# the anchor of its section on the Components page. An unknown component fails
# the run, so a new one gets an entry here.
COMPONENTS = {
    "database/dragonfly": ("dragonfly", "dragonfly"),
    "database/dragonfly/authentication": ("dragonfly", "dragonfly"),
    "database/postgres": ("postgres", "postgres"),
    "database/postgres/single-instance": ("postgres", "postgres"),
    "gateway-oidc": ("gateway login", "gateway-oidc"),
    "gluetun": ("VPN", "gluetun"),
    "gpu": ("gpu", "gpu"),
    "keda/http-scaler": ("scale-to-zero (HTTP)", "http-scaler"),
    "keda/nfs-scaler": ("scale-to-zero (NFS)", "nfs-scaler-and-smb-scaler"),
    "keda/smb-scaler": ("scale-to-zero (SMB)", "nfs-scaler-and-smb-scaler"),
    "kopiur/backup": ("backup", "kopiur"),
    "nfs": ("nfs", "nfs"),
}

GATEWAYS = {"envoy-external": "external", "envoy-internal": "internal"}

# Apps whose folder declares a LoadBalancer Service that isn't an address of
# the app itself: cilium's is the Kubernetes API's.
NOT_OWN_ADDRESS = {"kube-system/cilium"}


class Loader(yaml.SafeLoader):
    """SafeLoader that tolerates the YAML 1.1 `=` value tag and custom tags."""


Loader.add_constructor("tag:yaml.org,2002:value", lambda loader, node: loader.construct_scalar(node))
Loader.add_multi_constructor("!", lambda loader, suffix, node: None)


def load_docs(path: Path) -> list:
    try:
        return [d for d in yaml.load_all(path.read_text(), Loader=Loader) if d]
    except yaml.YAMLError as e:
        sys.exit(f"error: cannot parse {path.relative_to(ROOT)}: {e}")


def is_redirect_only(spec: dict) -> bool:
    rules = spec.get("rules") or []
    return bool(rules) and all(
        not r.get("backendRefs")
        and any(f.get("type") == "RequestRedirect" for f in r.get("filters") or [])
        for r in rules
    )


def walk(node):
    """Yield every mapping in a YAML tree."""
    if isinstance(node, dict):
        yield node
        for v in node.values():
            yield from walk(v)
    elif isinstance(node, list):
        for v in node:
            yield from walk(v)


def exposure(app_dir: Path) -> str:
    """The app's widest route, plus `own address` if it has a LoadBalancer.

    The route part is `external` if any route is on envoy-external, else
    `internal` if on envoy-internal. A route is any mapping with `parentRefs`:
    an HTTPRoute's spec, or one embedded in another resource (the `Grafana`
    CR's `httpRoute`). Routes that only redirect (HTTP to HTTPS) don't count.
    A LoadBalancer is any mapping with `type: LoadBalancer` (a Service, or a
    service in a HelmRelease's values) or with an `lbipam.cilium.io/ips`
    annotation, which is all a Gateway shows of the Service made for it.
    """
    found = set()
    own_address = False
    for path in app_dir.rglob("*.yaml"):
        if path.name == "ks.yaml":
            continue
        text = path.read_text()
        if not any(s in text for s in ("parentRefs", "LoadBalancer", "lbipam.cilium.io/ips")):
            continue
        for doc in load_docs(path):
            for m in walk(doc):
                if m.get("type") == "LoadBalancer" or "lbipam.cilium.io/ips" in m:
                    own_address = True
                refs = m.get("parentRefs")
                if not isinstance(refs, list) or is_redirect_only(m):
                    continue
                for ref in refs:
                    if isinstance(ref, dict) and ref.get("name") in GATEWAYS:
                        found.add(GATEWAYS[ref["name"]])
    parts = [level for level in ("external", "internal") if level in found][:1]
    if own_address and app_dir.relative_to(APPS).as_posix() not in NOT_OWN_ADDRESS:
        parts.append("own address")
    return ", ".join(parts) or "—"


def uses(app_dir: Path) -> str:
    labels = set()
    for doc in load_docs(app_dir / "ks.yaml"):
        for comp in (doc.get("spec") or {}).get("components") or []:
            name = comp.split("components/", 1)[-1].rstrip("/")
            if name not in COMPONENTS:
                sys.exit(
                    f"error: {app_dir.relative_to(ROOT)} uses unknown component {name!r}; "
                    f"add it to COMPONENTS in {Path(__file__).relative_to(ROOT)}"
                )
            labels.add(COMPONENTS[name])
    return ", ".join(f"[{label}](components.md#{anchor})" for label, anchor in sorted(labels)) or "—"


def discover() -> tuple[dict, dict]:
    """Return ({ns: [app]}, {ns: [app]}) for deployed and not-deployed apps.

    An app is a directory under kubernetes/apps/<ns>/ with a ks.yaml. It is
    deployed when the namespace kustomization.yaml lists `./<app>/ks.yaml` or
    `./<app>` in its resources.
    """
    deployed, idle = {}, {}
    for ns_dir in sorted(p for p in APPS.iterdir() if p.is_dir()):
        ns = ns_dir.name
        (kust,) = load_docs(ns_dir / "kustomization.yaml")
        listed = set()
        for res in kust.get("resources") or []:
            m = re.fullmatch(r"\./([^/]+)(?:/ks\.yaml)?/?", res)
            if m and (ns_dir / m[1] / "ks.yaml").exists():
                listed.add(m[1])
        for app_dir in sorted(p for p in ns_dir.iterdir() if (p / "ks.yaml").exists()):
            (deployed if app_dir.name in listed else idle).setdefault(ns, []).append(app_dir.name)
    return deployed, idle


def ns_link(ns: str) -> str:
    """Link a namespace to its docs page once migrated, else to its README."""
    if ns in NAMESPACE_PAGES:
        return f"[`{ns}`]({NAMESPACE_PAGES[ns]})"
    return f"[`{ns}`]({REPO_TREE}/{ns})"


def existing_purposes(text: str) -> dict:
    """Read the Purpose column back from the current tables."""
    pattern = re.compile(r"^\| \[[^\]]+\]\(" + re.escape(REPO_TREE) + r"/([^/]+)/([^)/]+)\) \| ([^|]*) \|", re.M)
    return {(ns, app): purpose.strip() for ns, app, purpose in pattern.findall(text)}


def render(deployed: dict, idle: dict, purposes: dict) -> tuple[str, list]:
    missing = []
    out = []
    for ns in sorted(deployed):
        out += [
            f"## {ns_link(ns)}",
            "",
            "| App | Purpose | Exposure | Uses |",
            "| --- | --- | --- | --- |",
        ]
        for app in deployed[ns]:
            purpose = purposes.get((ns, app)) or TODO
            if purpose == TODO:
                missing.append(f"{ns}/{app}")
            out.append(
                f"| [{app}]({REPO_TREE}/{ns}/{app}) | {purpose} "
                f"| {exposure(APPS / ns / app)} | {uses(APPS / ns / app)} |"
            )
        out.append("")
    if idle:
        out += [
            "## Not deployed",
            "",
            "Apps with a `ks.yaml` that their namespace's `kustomization.yaml` doesn't list:",
            "",
            "| App | Purpose |",
            "| --- | --- |",
        ]
        for ns in sorted(idle):
            for app in idle[ns]:
                purpose = purposes.get((ns, app)) or TODO
                if purpose == TODO:
                    missing.append(f"{ns}/{app}")
                out.append(f"| [{app}]({REPO_TREE}/{ns}/{app}) | {purpose} |")
    return "\n".join(out).rstrip(), missing


def main() -> int:
    check = "--check" in sys.argv[1:]
    rel = PAGE.relative_to(ROOT)
    text = PAGE.read_text()
    if START not in text or END not in text:
        sys.exit(f"error: {rel} has no {START} / {END} markers")
    head, rest = text.split(START, 1)
    body, tail = rest.split(END, 1)

    deployed, idle = discover()
    generated, missing = render(deployed, idle, existing_purposes(body))
    new = f"{head}{START}\n\n{generated}\n\n{END}{tail}"

    rc = 0
    if new != text:
        if check:
            print(f"{rel} is out of date; run `just docs apps`", file=sys.stderr)
            return 1
        PAGE.write_text(new)
        print(f"updated {rel}")
    if missing:
        print(f"apps without a purpose in {rel}: {', '.join(missing)}", file=sys.stderr)
        rc = 1
    return rc


if __name__ == "__main__":
    sys.exit(main())

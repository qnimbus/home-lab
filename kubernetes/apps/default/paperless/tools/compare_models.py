#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.12"
# dependencies = ["httpx>=0.27", "pillow>=11", "pypdfium2>=4.30", "pyyaml>=6"]
# ///
"""Compare models on metadata.py's own `suggest` prompt, against what paperless holds now.

Reads paperless, never writes to it. Answers (document data) go to
OUT/model-compare/<label>.jsonl, readable only by you; only scores are printed.

    compare_models.py run --label qwen4 --model Qwen4-35B-A3B [--llm URL]
    compare_models.py score qwen36 qwen4
    compare_models.py review qwen36 qwen4   # blind: fill in the verdict column
    compare_models.py tally

What paperless holds is no neutral reference: most of it came from one model's
suggestions. `review` writes the documents two models disagree on to review.csv,
in random order as A and B, for a person to judge; `tally` counts the verdicts.
"""

from __future__ import annotations

import argparse
import csv
import json
import os
import random
import statistics
import sys
import time
from collections import Counter, defaultdict
from pathlib import Path

import httpx
import metadata as md


def sample(pl: md.Paperless, tax: dict, inv: dict, n: int, seed: int) -> list[int]:
    """n documents spread evenly over the document types, the same ones for every model."""
    types = {t["name"].casefold() for t in tax["document_types"]}
    names = {i: name for i, name in md.by_id(inv["document_types"]).items() if name.casefold() in types}
    review = tax["review_tag"] and md.by_name(inv["tags"]).get(tax["review_tag"].casefold())
    groups = defaultdict(list)
    for d in pl.all("documents/", fields="id,document_type,correspondent,tags", ordering="id"):
        if d["document_type"] in names and d["correspondent"] and review not in d["tags"]:
            groups[d["document_type"]].append(d["id"])
    rng = random.Random(seed)
    for ids in groups.values():
        rng.shuffle(ids)
    picked: list[int] = []
    while len(picked) < n and any(groups.values()):
        for key in sorted(groups):
            if groups[key] and len(picked) < n:
                picked.append(groups[key].pop())
    return picked


def cmd_run(pl: md.Paperless, args: argparse.Namespace) -> None:
    tax, inv = md.load_taxonomy(args), md.load_inventory(pl)
    known = md.known_correspondents(tax, inv)
    schema = md.suggestion_schema(tax, known)
    ids = sample(pl, tax, inv, args.n, args.seed)
    path = md.private_dir(args.out / "model-compare") / f"{args.label}.jsonl"
    path.unlink(missing_ok=True)
    path.touch(mode=0o600)
    http = httpx.Client(base_url=args.llm.rstrip("/") + "/", timeout=600)
    for i, doc_id in enumerate(ids, 1):
        doc = pl.get(f"documents/{doc_id}/")
        prefix, rest = md.suggestion_prompt(tax, known, doc, args.chars)
        body = {
            "model": args.model, "temperature": args.temperature, "max_tokens": args.max_tokens,
            "messages": [{"role": "system", "content": md.SYSTEM_PROMPT},
                         {"role": "user", "content": prefix + "\n\n" + rest}],
            "response_format": {"type": "json_schema",
                                "json_schema": {"name": "result", "strict": True, "schema": schema}},
            **args.extra,
        }  # fmt: skip
        rec: dict = {"id": doc_id, "truth": md.current_names(doc, inv), "fields": doc.get("custom_fields", [])}
        start = time.monotonic()
        try:
            r = http.post("chat/completions", json=body)
            r.raise_for_status()
            data = r.json()
            rec |= {"finish": data["choices"][0]["finish_reason"], "timings": data.get("timings", {})}
            rec["answer"] = json.loads(data["choices"][0]["message"]["content"])
        except (httpx.HTTPError, ValueError, KeyError) as exc:
            rec["error"] = type(exc).__name__  # never the message: it can quote the document
        rec["wall_s"] = time.monotonic() - start
        md.append_jsonl(path, rec)
        if i % 10 == 0:
            md.log(f"{args.label}: {i}/{len(ids)}")


def judge(rec: dict, lookup: dict[str, str], tag_names: set[str], fields: dict[int, dict]) -> dict:
    """What is right and wrong in one answer. Names are compared, never printed."""
    if "answer" not in rec:
        return {"valid": False}
    a, truth = rec["answer"], rec["truth"]

    def canonical(name: str | None) -> str:
        return lookup.get(md.normalize_name(name or ""), name or "").casefold()

    sender = a.get("correspondent")
    if sender in (None, md.NEW_SENDER, md.UNKNOWN_SENDER):
        sender = md.sender(a)
    want = {t.casefold() for t in truth["tags"]} & tag_names
    got = {t.casefold() for t in a.get("tags", [])} & tag_names
    right = total = invented = 0
    values = {fields[f["field"]]["name"]: f["value"] for f in rec["fields"] if f["field"] in fields}
    for name, value in (a.get("custom_fields") or {}).items():
        have = values.get(name)
        if have in (None, ""):
            invented += value is not None
            continue
        total += 1
        kind = next((f["data_type"] for f in fields.values() if f["name"] == name), "")
        if kind == "monetary":
            digits = "".join(c for c in str(have) if c.isdigit() or c in ".-")
            right += value is not None and abs(float(digits or 0) - float(value)) < 0.005
        else:
            right += str(value).strip().casefold() == str(have).strip().casefold()
    return {
        "valid": True, "type": a["document_type"].casefold(), "want_type": truth["document_type"].casefold(),
        "type_ok": a["document_type"].casefold() == truth["document_type"].casefold(),
        "sender_ok": canonical(sender) == canonical(truth["correspondent"]),
        "tp": len(want & got), "fp": len(got - want), "fn": len(want - got), "tags_exact": want == got,
        "field_right": right, "field_total": total, "field_extra": invented,
    }  # fmt: skip


def macro_f1(js: list[dict]) -> float:
    scores = []
    for t in {j["want_type"] for j in js}:
        tp = sum(j["type"] == t == j["want_type"] for j in js)
        wrong = sum((j["type"] == t) != (j["want_type"] == t) for j in js)
        scores.append(2 * tp / (2 * tp + wrong))
    return statistics.mean(scores) if scores else 0.0


def cmd_score(pl: md.Paperless, args: argparse.Namespace) -> None:
    tax, inv = md.load_taxonomy(args), md.load_inventory(pl)
    lookup = md.correspondent_lookup(tax, inv)
    tags = {t["name"].casefold() for t in tax["tags"]}
    fields = {f["id"]: f for f in inv["custom_fields"]}
    touched = {r.get("id") or r.get("document") for r in md.read_jsonl(args.out / "apply-journal.jsonl")}
    runs = {}
    for label in args.labels:
        recs = {r["id"]: r for r in md.read_jsonl(args.out / "model-compare" / f"{label}.jsonl")}
        runs[label] = {i: (r, judge(r, lookup, tags, fields)) for i, r in recs.items()}
    common = set.intersection(*(set(r) for r in runs.values()))
    for group, ids in (("all", common), ("never touched by metadata.py", common - touched)):
        if not ids:
            print(f"\n{group}: no documents")
            continue
        print(f"\n{group}: {len(ids)} documents")
        for label, run in runs.items():
            js = [run[i][1] for i in ids]
            ok = [j for j in js if j["valid"]]
            tp, fp, fn = (sum(j[k] for j in ok) for k in ("tp", "fp", "fn"))
            timed = [run[i][0] for i in ids if run[i][0].get("timings")]
            print(
                f"  {label:14s} valid {len(ok)}/{len(js)}  type {sum(j['type_ok'] for j in ok) / len(js):.3f} "
                f"macro-F1 {macro_f1(ok):.3f}  sender {sum(j['sender_ok'] for j in ok) / len(js):.3f}  "
                f"tags P {tp / max(tp + fp, 1):.3f} R {tp / max(tp + fn, 1):.3f} F1 {2 * tp / max(2 * tp + fp + fn, 1):.3f} "
                f"exact {sum(j['tags_exact'] for j in ok) / len(js):.3f}  "
                f"fields {sum(j['field_right'] for j in ok)}/{sum(j['field_total'] for j in ok)} "
                f"extra {sum(j['field_extra'] for j in ok)}  "
                f"finish {dict(Counter(r['finish'] for r in timed))}  "
                f"s/doc {statistics.median(r['wall_s'] for r in timed):.1f} "
                f"tokens/doc {statistics.mean(r['timings']['predicted_n'] for r in timed):.0f}"
            )
        if len(runs) == 2:
            (la, a), (lb, b) = runs.items()
            for key in ("type_ok", "sender_ok", "tags_exact"):
                only_a = sum(bool(a[i][1].get(key)) and not b[i][1].get(key) for i in ids)
                only_b = sum(bool(b[i][1].get(key)) and not a[i][1].get(key) for i in ids)
                print(f"  {key}: only {la} right {only_a}, only {lb} right {only_b}")


def cmd_review(pl: md.Paperless, args: argparse.Namespace) -> None:
    folder = args.out / "model-compare"
    if (folder / "review.csv").exists():
        sys.exit(f"{folder / 'review.csv'} exists: tally it or delete it first")
    runs = [{r["id"]: r for r in md.read_jsonl(folder / f"{label}.jsonl") if "answer" in r} for label in args.labels]
    rng, key, rows = random.Random(), [], []
    fields = ("document_type", "correspondent", "tags")
    for i in sorted(set(runs[0]) & set(runs[1])):
        answers = [run[i]["answer"] for run in runs]
        for f in fields:
            a, b = ("; ".join(sorted(x[f])) if f == "tags" else x.get(f, "") for x in answers)
            if a == b:
                continue
            flip = rng.random() < 0.5
            key.append(list(args.labels)[:: -1 if flip else 1])
            a, b = (b, a) if flip else (a, b)
            rows.append([len(rows), "", f, a, b, f"{pl.url}/documents/{i}/details"])
    with open(folder / "review.csv", "w", encoding="utf-8-sig", newline="", opener=private_opener) as fh:
        out = csv.writer(fh, delimiter=md.CSV_DELIMITER)
        out.writerow(["row", "verdict (A, B, both, neither)", "field", "A", "B", "url"])
        out.writerows(rows)
    with open(folder / "review-key.json", "w", encoding="utf-8", opener=private_opener) as fh:
        json.dump(key, fh)
    print(f"{len(rows)} disagreements in {folder / 'review.csv'}")


def private_opener(path: str, flags: int) -> int:
    return os.open(path, flags, 0o600)


def cmd_tally(pl: md.Paperless, args: argparse.Namespace) -> None:
    folder = args.out / "model-compare"
    key = json.loads((folder / "review-key.json").read_text())
    counts: dict[str, Counter] = defaultdict(Counter)
    with (folder / "review.csv").open(encoding="utf-8-sig", newline="") as fh:
        for row in list(csv.reader(fh, delimiter=md.CSV_DELIMITER))[1:]:
            verdict = row[1].strip().casefold()
            counts[row[2]][{"a": key[int(row[0])][0], "b": key[int(row[0])][1]}.get(verdict, verdict or "not judged")] += 1
    for field, c in counts.items():
        print(f"{field}: {dict(c)}")


def main() -> None:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--paperless", default=os.getenv("PAPERLESS_URL", md.DEFAULT_PAPERLESS))
    p.add_argument("--out", type=Path, default=Path(os.getenv("METADATA_OUT", md.DEFAULT_OUT)))
    sub = p.add_subparsers(dest="command", required=True)
    rp = sub.add_parser("run", help="ask one model about the sample")
    rp.add_argument("--label", required=True)
    rp.add_argument("--model", default=md.DEFAULT_MODEL)
    rp.add_argument("--llm", default=os.getenv("LLM_URL", md.DEFAULT_LLM))
    rp.add_argument("--n", type=int, default=80)
    rp.add_argument("--seed", type=int, default=1)
    rp.add_argument("--chars", type=int, default=6000)
    rp.add_argument("--temperature", type=float, default=0.0)
    rp.add_argument("--max-tokens", type=int, default=1000)
    rp.add_argument(
        "--extra", type=json.loads, default={},
        help="""more request fields as JSON, such as '{"chat_template_kwargs": {"enable_thinking": true}}'""",
    )  # fmt: skip
    sp = sub.add_parser("score", help="print the scores of earlier runs, over the documents they share")
    sp.add_argument("labels", nargs="+")
    vp = sub.add_parser("review", help="write the disagreements of two runs to review.csv, blind")
    vp.add_argument("labels", nargs=2)
    sub.add_parser("tally", help="count the verdicts in review.csv per model")
    args = p.parse_args()
    token = os.getenv("PAPERLESS_TOKEN") or sys.exit("set PAPERLESS_TOKEN (see README.md)")
    pl = md.Paperless(args.paperless, token)
    {"run": cmd_run, "score": cmd_score, "review": cmd_review, "tally": cmd_tally}[args.command](pl, args)


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""Benchmark llama.cpp server configurations in a throwaway container on the NAS.

Runs on the NAS itself, standard library only, as a user that may `sudo docker`.
One JSON line per measurement goes to --out; nothing is written elsewhere.
See README.md for how to run it and how to read the results.
"""

import argparse
import datetime
import hashlib
import json
import os
import random
import re
import shlex
import signal
import statistics
import subprocess
import sys
import threading
import time
import urllib.error
import urllib.request
from pathlib import Path

NAME = "llama-bench"
PORT = 18080
URL = f"http://127.0.0.1:{PORT}"
MODELS = "/mnt/tank/AI/models"
GPU = next(iter(sorted(Path("/sys/class/drm").glob("card*/device/mem_info_gtt_total"))), None)
GPU = GPU.parent if GPU else None
GIB = 2**30

TOPICS = [
    "de geschiedenis van de Nederlandse waterschappen", "hoe een warmtepomp werkt",
    "het verschil tussen een loonstrook en een jaaropgave", "de bouw van de Afsluitdijk",
    "hoe zuurdesembrood rijst", "het ontstaan van de Elfstedentocht",
    "de werking van een windmolen", "waarom bladeren in de herfst verkleuren",
    "hoe een hypotheekrente tot stand komt", "de rol van bijen in de fruitteelt",
    "het leven van Antoni van Leeuwenhoek", "hoe een elektrische fiets energie terugwint",
]
PLACES = ["Zwolle", "Middelburg", "Assen", "Roermond", "Enkhuizen", "Doetinchem", "Harlingen", "Tiel"]
ANGLES = ["voor een scholier van twaalf", "als krantenartikel", "als brief aan een vriend", "voor een vakblad"]

DOC_SCHEMA = {
    "type": "object",
    "additionalProperties": False,
    "required": ["document_type", "sender", "date", "title", "amount", "tags", "summary"],
    "properties": {
        "document_type": {"type": "string", "enum": [
            "Factuur", "Loonstrook", "Jaaropgave", "Polis", "Bankafschrift", "Contract", "Brief"]},
        "sender": {"type": "string"},
        "date": {"type": "string", "pattern": "^[0-9]{4}-[0-9]{2}-[0-9]{2}$"},
        "title": {"type": "string"},
        "amount": {"type": "string"},
        "tags": {"type": "array", "maxItems": 4, "items": {"type": "string", "enum": [
            "Werk", "Wonen", "Verzekering", "Financiën", "Zorg", "Auto"]}},
        "summary": {"type": "string"},
    },
}


def sh(cmd: str, check: bool = False, timeout: int = 60) -> str:
    r = subprocess.run(cmd, shell=True, check=False, capture_output=True, text=True, timeout=timeout)
    if check and r.returncode:
        raise RuntimeError(f"{cmd}: {r.stderr.strip()}")
    return r.stdout + r.stderr


def log(msg: str) -> None:
    print(f"{datetime.datetime.now():%H:%M:%S} {msg}", flush=True)


def read_int(path: Path) -> int:
    try:
        return int(path.read_text())
    except (OSError, ValueError):
        return 0


# --- host state ---------------------------------------------------------------


def arc() -> dict[str, int]:
    out = {}
    for line in Path("/proc/spl/kstat/zfs/arcstats").read_text().splitlines():
        f = line.split()
        if len(f) == 3 and f[0] in ("size", "c_min"):
            out[f[0]] = int(f[2])
    return out


def host() -> dict:
    mem = {k: int(v.split()[0]) * 1024 for k, v in
           (line.split(":") for line in Path("/proc/meminfo").read_text().splitlines())}
    a = arc()
    psi = re.search(r"some avg10=([\d.]+)", Path("/proc/pressure/memory").read_text())
    return {
        "available": mem["MemAvailable"],
        # ARC above its floor is given back under pressure, but not instantly
        "reclaimable": mem["MemAvailable"] + max(0, a["size"] - a["c_min"]),
        "arc": a["size"],
        "gpu": read_int(GPU / "mem_info_vram_used") + read_int(GPU / "mem_info_gtt_used"),
        "psi": float(psi[1]) if psi else 0.0,
    }


def disks() -> tuple[int, int]:
    """Reads and bytes read on the spinning disks since boot."""
    reads = sectors = 0
    for line in Path("/proc/diskstats").read_text().splitlines():
        f = line.split()
        if re.fullmatch(r"sd[a-z]+", f[2]):
            reads, sectors = reads + int(f[3]), sectors + int(f[5])
    return reads, sectors * 512


def proc(pid: int) -> dict:
    try:
        f = Path(f"/proc/{pid}/stat").read_text().rsplit(")", 1)[1].split()
        status = Path(f"/proc/{pid}/status").read_text()
        rss = {k: int(v) * 1024 for k, v in re.findall(r"(RssAnon|RssFile):\s+(\d+)", status)}
        return {"majflt": int(f[9]), "cpu_s": (int(f[11]) + int(f[12])) / os.sysconf("SC_CLK_TCK"), **rss}
    except (OSError, IndexError):
        return {"majflt": 0, "cpu_s": 0.0}


def clock(name: str) -> int:
    try:
        m = re.search(r"(\d+)Mhz \*", (GPU / name).read_text())
        return int(m[1]) if m else 0
    except OSError:
        return 0


class Monitor(threading.Thread):
    """Samples the host every half second and kills the container below the floors."""

    def __init__(self, floor: float, available: float) -> None:
        super().__init__(daemon=True)
        self.floor, self.min_available = floor * GIB, available * GIB
        self.samples: list[dict] = []
        self.tripped = ""
        self.done = threading.Event()
        self.hwmon = next(iter((GPU / "hwmon").glob("hwmon*")), None)

    def run(self) -> None:
        low = 0
        while not self.done.wait(0.5):
            s = host()
            s |= {"t": time.time(), "busy": read_int(GPU / "gpu_busy_percent"), "sclk": clock("pp_dpm_sclk"),
                  "mclk": clock("pp_dpm_mclk")}
            if self.hwmon:
                s |= {"temp": read_int(self.hwmon / "temp1_input") / 1000,
                      "watt": (read_int(self.hwmon / "power1_average") or read_int(self.hwmon / "power1_input")) / 1e6}
            self.samples.append(s)
            low = low + 1 if s["available"] < self.min_available else 0
            if s["reclaimable"] < self.floor or low >= 4:
                self.tripped = (f"available {s['available'] / GIB:.1f} GiB, "
                                f"reclaimable {s['reclaimable'] / GIB:.1f} GiB")
                subprocess.run(["sudo", "docker", "kill", NAME], check=False, capture_output=True)
                log(f"WATCHDOG killed the container: {self.tripped}")
                return

    def window(self, start: float, end: float) -> dict:
        w = [s for s in self.samples if start <= s["t"] <= end]
        if not w:
            return {}
        out = {k: round(statistics.mean(s[k] for s in w), 1) for k in ("busy", "sclk", "mclk", "watt") if k in w[0]}
        out["temp_max"] = max(s.get("temp", 0) for s in w)
        out["psi_max"] = max(s["psi"] for s in w)
        out["gpu_gib"] = round(max(s["gpu"] for s in w) / GIB, 2)
        out["available_min_gib"] = round(min(s["available"] for s in w) / GIB, 2)
        out["reclaimable_min_gib"] = round(min(s["reclaimable"] for s in w) / GIB, 2)
        return out


# --- requests -----------------------------------------------------------------


def post(path: str, body: dict, timeout: int = 60) -> dict:
    req = urllib.request.Request(URL + path, json.dumps(body).encode(), {"Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return json.load(r)


def chat(messages: list[dict], timeout: int, **params) -> dict:
    """Stream a chat request; ttft is the first reasoning or content token."""
    body = {"messages": messages, "stream": True, "cache_prompt": False, "temperature": 0.0, **params}
    req = urllib.request.Request(URL + "/v1/chat/completions", json.dumps(body).encode(),
                                 {"Content-Type": "application/json"})
    start, first, text, timings, finish = time.time(), None, [], {}, None
    with urllib.request.urlopen(req, timeout=timeout) as r:
        for raw in r:
            if time.time() - start > timeout:
                raise TimeoutError(f"request took longer than {timeout}s")
            if not raw.startswith(b"data: ") or raw.strip() == b"data: [DONE]":
                continue
            chunk = json.loads(raw[6:])
            if "error" in chunk:
                raise RuntimeError(str(chunk["error"])[:300])
            timings = chunk.get("timings") or timings
            for c in chunk.get("choices", []):
                finish = c.get("finish_reason") or finish
                d = c["delta"].get("content") or c["delta"].get("reasoning_content")
                if d:
                    first = first or time.time()
                    text.append(d)
    return {"wall_s": time.time() - start, "ttft_s": (first or time.time()) - start, "text": "".join(text),
            "timings": timings, "finish": finish}


def made_up_document(rng: random.Random) -> str:
    """An invented invoice, so that no personal data is involved."""
    firm = rng.choice(["Installatiebedrijf De Vries", "Garage Van Dam", "Tandartspraktijk Singel", "Schildersbedrijf Bos"])
    rows = "\n".join(
        f"{i}. {rng.choice(['Onderhoud', 'Materiaal', 'Voorrijkosten', 'Arbeid', 'Controle'])} "
        f"{rng.choice(['ketel', 'remmen', 'kozijn', 'leiding', 'dak'])}   {rng.randint(1, 9)} x "
        f"€ {rng.randint(12, 240)},{rng.randint(10, 99)}" for i in range(1, rng.randint(8, 14)))
    return (f"{firm}\n{rng.choice(PLACES)}, {rng.randint(1, 28)} maart 20{rng.randint(15, 26)}\n"
            f"Factuurnummer {rng.randint(10000, 99999)}\nAan: de heer J. Voorbeeld, Dorpsstraat {rng.randint(1, 99)}\n\n"
            f"{rows}\n\nTotaal inclusief btw: € {rng.randint(150, 2900)},{rng.randint(10, 99)}\n"
            f"Wij verzoeken u dit bedrag binnen {rng.choice([14, 30])} dagen over te maken.\n")


def workloads(spec: list[str], seed: int, reps: int, corpus: list[int] | None):
    """Yield (workload, rep, messages, params). The same seed gives the same requests in every configuration."""
    for w in spec:
        kind, _, arg = w.partition(":")
        for rep in range(reps):
            rng = random.Random(f"{seed}/{w}/{rep}")
            n = int(arg or 0)
            if kind in ("gen", "warm"):  # warm repeats one prompt: cached PLE rows, fresh KV cache
                if kind == "warm":
                    rng = random.Random(f"{seed}/gen:{arg}/0")
                q = (f"Schrijf een uitgebreid verhaal van 600 woorden over {rng.choice(TOPICS)}, "
                     f"{rng.choice(ANGLES)}, dat zich afspeelt in {rng.choice(PLACES)} in {rng.randint(1890, 2020)}.")
                yield w, rep, [{"role": "user", "content": q}], {"max_tokens": n or 256}
            elif kind == "json":
                q = "Haal de metadata uit dit document en antwoord als JSON.\n\n" + made_up_document(rng)
                yield w, rep, [{"role": "user", "content": q}], {
                    "max_tokens": 400, "response_format": {
                        "type": "json_schema", "json_schema": {"name": "r", "strict": True, "schema": DOC_SCHEMA}}}
            elif kind == "pp":  # a different slice of the corpus per repetition
                start = rng.randrange(0, max(1, len(corpus) - n))
                text = post("/detokenize", {"tokens": corpus[start:start + n]})["content"]
                q = text + "\n\nVat het bovenstaande samen in vijf zinnen."
                yield w, rep, [{"role": "user", "content": q}], {"max_tokens": 64}
            else:
                raise SystemExit(f"unknown workload {w}")


# --- one configuration --------------------------------------------------------


def remove() -> None:
    subprocess.run(["sudo", "docker", "rm", "-f", NAME], check=False, capture_output=True)


def kernel_errors() -> int:
    return len(re.findall(r"(?i)oom-kill|out of memory|amdgpu.*(error|timeout|reset|fail)", sh("sudo dmesg")))


LOG_LINES = re.compile(
    r"(?i)buffer size|graph splits|graph nodes|offloaded|KV .*size|lazy|prefetch|model size|fused|disabl|fall.?back|"
    r"draft acceptance|statistics|n_ctx_seq|failed|error|not supported|Vulkan0 +:|uma:")


def run(exp: dict, opts: argparse.Namespace, out) -> None:
    name, args = exp["name"], shlex.split(exp["args"])
    image = exp.get("image", opts.image)
    base = {"experiment": name, "args": exp["args"], "image": image, "env": exp.get("env", {}),
            "at": datetime.datetime.now().astimezone().isoformat(timespec="seconds"), "seed": exp.get("seed", opts.seed)}

    def emit(**rec) -> None:
        out.write(json.dumps(base | rec, ensure_ascii=False) + "\n")
        out.flush()

    before = host()
    if before["reclaimable"] < (exp.get("needs_gib", 38) + opts.floor) * GIB:
        emit(kind="skipped", error=f"only {before['reclaimable'] / GIB:.1f} GiB reclaimable")
        log(f"{name}: SKIPPED, only {before['reclaimable'] / GIB:.1f} GiB reclaimable")
        return
    remove()
    errors = kernel_errors()
    mon = Monitor(opts.floor, opts.min_available)
    mon.start()
    cmd = ["sudo", "docker", "run", "-d", "--name", NAME, "--device", "/dev/dri", "--group-add", "44",
           "--group-add", "107", "--user", "568:568", "-e", "XDG_CACHE_HOME=/tmp/.cache",
           *[x for k, v in exp.get("env", {}).items() for x in ("-e", f"{k}={v}")],
           "-p", f"127.0.0.1:{PORT}:8080", "-v", f"{MODELS}:/models:ro", "--entrypoint", "/app/llama-server", image,
           "--host", "0.0.0.0", "--log-colors", "off", "-lv", str(exp.get("verbosity", 4)), *args]
    try:
        start, d0 = time.time(), disks()
        r = subprocess.run(cmd, check=False, capture_output=True, text=True, timeout=600)
        if r.returncode:
            raise RuntimeError(r.stderr.strip()[-400:])
        while True:
            state = sh(f"sudo docker inspect -f '{{{{.State.Status}}}} {{{{.State.Pid}}}}' {NAME}").split()
            if state[:1] != ["running"]:
                raise RuntimeError("server exited: " + sh(f"sudo docker logs --tail 15 {NAME}")[-1500:])
            try:
                with urllib.request.urlopen(URL + "/health", timeout=3):
                    break
            except (urllib.error.URLError, OSError):
                pass
            if time.time() - start > opts.load_timeout:
                raise TimeoutError(f"not healthy after {opts.load_timeout}s")
            time.sleep(0.5)
        loaded, d1, pid = time.time(), disks(), int(state[1])
        props = json.load(urllib.request.urlopen(URL + "/props", timeout=10))
        p = proc(pid)
        emit(kind="load", load_s=round(loaded - start, 1), hdd_gib=round((d1[1] - d0[1]) / GIB, 2),
             build=props.get("build_info"), gpu_before_gib=round(before["gpu"] / GIB, 2),
             rss_anon_gib=round(p.get("RssAnon", 0) / GIB, 2), rss_file_gib=round(p.get("RssFile", 0) / GIB, 2),
             **mon.window(start, time.time() + 1))
        log(f"{name}: loaded in {loaded - start:.0f}s")

        chat([{"role": "user", "content": "Zeg hallo."}], 120, max_tokens=16)  # compiles the shaders
        spec = exp.get("workloads", opts.workloads).split(",")
        corpus = None
        if any(w.startswith("pp") for w in spec):
            corpus = post("/tokenize", {"content": Path(opts.corpus).read_text()})["tokens"]
        summary: dict[str, list] = {}
        for w, rep, messages, params in workloads(spec, base["seed"], exp.get("reps", opts.reps), corpus):
            params |= exp.get("params", {})
            p0, d0, t0 = proc(pid), disks(), time.time()
            r = chat(messages, opts.timeout, **params)
            p1, d1 = proc(pid), disks()
            t, text = r["timings"], r["text"]
            rec = {"prompt_n": t.get("prompt_n"), "pp": round(t.get("prompt_per_second", 0), 2),
                   "predicted_n": t.get("predicted_n"), "tg": round(t.get("predicted_per_second", 0), 2),
                   "cached_n": t.get("cache_n"), "draft_n": t.get("draft_n"), "draft_accepted": t.get("draft_n_accepted"),
                   "ttft_s": round(r["ttft_s"], 3), "wall_s": round(r["wall_s"], 2), "finish": r["finish"],
                   "majflt": p1["majflt"] - p0["majflt"], "hdd_reads": d1[0] - d0[0],
                   "cores": round((p1["cpu_s"] - p0["cpu_s"]) / r["wall_s"], 2),
                   "sha": hashlib.sha256(text.encode()).hexdigest()[:12]}
            if w.startswith("json"):
                try:
                    rec["valid_json"] = set(json.loads(text)) == set(DOC_SCHEMA["required"])
                except ValueError:
                    rec["valid_json"] = False
            if opts.keep_text:
                rec["text"] = text
            emit(kind="request", workload=w, rep=rep, **rec, **mon.window(t0, time.time()))
            summary.setdefault(w, []).append(rec)
        for w, recs in summary.items():
            m = {k: statistics.median(x[k] for x in recs) for k in ("pp", "tg", "ttft_s", "wall_s", "majflt", "hdd_reads")}
            drafted = sum(x["draft_n"] or 0 for x in recs)
            acc = f" accept {sum(x['draft_accepted'] or 0 for x in recs) / drafted:.0%}" if drafted else ""
            log(f"{name:28s} {w:9s} pp {m['pp']:7.1f} tg {m['tg']:6.2f} "
                f"[{min(x['tg'] for x in recs):.2f}-{max(x['tg'] for x in recs):.2f}] ttft {m['ttft_s']:6.2f} "
                f"majflt {m['majflt']:.0f} hdd {m['hdd_reads']:.0f}{acc}")
    except Exception as e:  # noqa: BLE001 - a failed experiment is a result
        emit(kind="failed", error=(mon.tripped or f"{type(e).__name__}: {e}"))
        log(f"{name}: FAILED {mon.tripped or e}")
    finally:
        lines = [x[:260] for x in sh(f"sudo docker logs {NAME}", timeout=120).splitlines()
                 if LOG_LINES.search(x) and "unused tensor" not in x]
        mon.done.set()
        remove()
        for _ in range(40):  # the driver frees GPU memory a moment after the process is gone
            if host()["gpu"] <= before["gpu"] + GIB // 4:
                break
            time.sleep(0.5)
        new = kernel_errors() - errors
        emit(kind="end", log=lines[:120], kernel_errors=new, gpu_after_gib=round(host()["gpu"] / GIB, 2))
        log(f"{name}: done, GPU memory back at {host()['gpu'] / GIB:.1f} GiB, new kernel errors {new}")
        if new:
            raise SystemExit("new amdgpu or OOM messages in dmesg: stopping the whole run")
        if mon.tripped:
            raise SystemExit("the memory watchdog fired: stopping the whole run")


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("experiments", help="JSON file: {common, image, experiments: [{name, args, ...}]}")
    ap.add_argument("--out", default="results.jsonl")
    ap.add_argument("--only", help="regex on experiment names")
    ap.add_argument("--image", help="overrides the file's image")
    ap.add_argument("--workloads", default="gen:256,json,pp:512,pp:2048,pp:6000")
    ap.add_argument("--corpus", default="corpus.txt", help="text the pp workloads cut their prompts from")
    ap.add_argument("--reps", type=int, default=3)
    ap.add_argument("--seed", type=int, default=1)
    ap.add_argument("--timeout", type=int, default=300, help="seconds per request")
    ap.add_argument("--load-timeout", type=int, default=420)
    ap.add_argument("--floor", type=float, default=8, help="kill below this many GiB available plus reclaimable ARC")
    ap.add_argument("--min-available", type=float, default=1.2, help="kill after 2s below this many GiB available")
    ap.add_argument("--keep-text", action="store_true", help="store the generated text as well")
    opts = ap.parse_args()
    if GPU is None:
        raise SystemExit("no amdgpu device here: run this on the NAS")
    plan = json.loads(Path(opts.experiments).read_text())
    opts.image = opts.image or plan["image"]
    if host()["gpu"] > opts.floor * GIB:
        raise SystemExit("a large model is loaded already: unload it first (see README.md)")
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(1))
    try:
        with open(opts.out, "a") as out:
            for exp in plan["experiments"]:
                if opts.only and not re.search(opts.only, exp["name"]):
                    continue
                exp["args"] = f"{plan.get('common', '')} {exp['args']}".strip()
                run(exp, opts, out)
    finally:
        remove()


if __name__ == "__main__":
    main()

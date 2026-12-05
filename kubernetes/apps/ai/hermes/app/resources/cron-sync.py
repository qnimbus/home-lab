"""Create or update a profile's cron jobs from a YAML list, matched by name.

Run by setup.sh as `python cron-sync.py <profile> <file>`, through Hermes' own
CLI so its validation applies. A job in the file overwrites the job of the same
name (Git wins); jobs not in the file are left alone, so removing one from the
file doesn't remove it from Hermes.

Keys per job: name, schedule, prompt (required); deliver (default local),
skills, model (on the LiteLLM provider), continuity (default false),
catch_up (default: Hermes' cron.catch_up_missed, which is on). Output is
delivered raw, without Hermes' cron header and footer.
"""

import json
import os
import subprocess
import sys
from pathlib import Path

from ruamel.yaml import YAML

profile, spec = sys.argv[1], Path(sys.argv[2])
root = Path(os.environ.get("HERMES_HOME", "/opt/data"))
home = root if profile == "default" else root / "profiles" / profile
hermes = ["hermes"] if profile == "default" else ["hermes", "-p", profile]

jobs_file = home / "cron" / "jobs.json"
existing = {}
if jobs_file.exists():
    for job in json.loads(jobs_file.read_text()).get("jobs", []):
        existing.setdefault(job.get("name"), job["id"])

for job in YAML(typ="safe").load(spec):
    name = job["name"]
    skills = [arg for skill in job.get("skills", []) for arg in ("--skill", skill)]
    model = job.get("model", "")
    common = ["--deliver", job.get("deliver", "local"), "--no-wrap-response"]
    if "catch_up" in job:
        common += ["--catch-up", "on" if job["catch_up"] else "off"]
    if name in existing:
        args = ["cron", "edit", existing[name], "--schedule", job["schedule"], "--prompt", job["prompt"]]
        args += common + (skills or ["--clear-skills"])
        args += ["--model", model, "--provider", "custom:litellm" if model else ""]
        args += ["--continuity" if job.get("continuity") else "--no-continuity"]
        action = "updated"
    else:
        args = ["cron", "create", "--name", name] + common + skills
        if model:
            args += ["--model", model, "--provider", "custom:litellm"]
        if job.get("continuity"):
            args += ["--continuity"]
        args += [job["schedule"], job["prompt"]]
        action = "created"
    result = subprocess.run(hermes + args, capture_output=True, text=True)
    if result.returncode != 0:
        print(f"{profile}: failed to sync cron job {name}:\n{result.stdout}{result.stderr}")
        sys.exit(1)
    print(f"{profile}: {action} cron job {name}")

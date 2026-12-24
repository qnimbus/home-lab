---
description: How the llama.cpp presets on the NAS got their settings, what was measured, and how to measure again
---

# llama.cpp Tuning

How the presets in
[`docker/nas/10-llama/config/models.ini`](https://github.com/qnimbus/home-lab/blob/main/docker/nas/10-llama/config/models.ini)
got their settings: what limits each model on the NAS's Radeon 890M, what was
measured, and how to measure again. The stack itself is on
[Docker → `10-llama`](index.md#10-llama).

## Results

Measured with
[`docker/tools/llama-bench`](https://github.com/qnimbus/home-lab/tree/main/docker/tools/llama-bench)
on llama.cpp b13360, 32K context, temperature 0, medians of two or three runs.
Prompt and generation speeds are in tokens per second.

| Preset            | Prompt 2K | Prompt 6K | Prompt 30K | Prose | JSON | After 30K | Load   |
| ----------------- | --------: | --------: | ---------: | ----: | ---: | --------: | -----: |
| `Qwen3.6-35B-A3B` |       675 |       698 |        592 |  22.6 | 21.7 |      19.2 | 55 s   |
| `Qwen4-35B-A3B`   |       437 |       444 |        407 |  20.0 | 23.5 |      21.6 | 98 s   |
| `Qwen3.8-27B`     |       136 |         – |          – |   4.5 |    – |         – | –      |

`Qwen3.6-35B-A3B` stays the model paperless and paperless-gpt use, and
`models.ini` has no Qwen4 preset. Qwen4 is about as fast, but reads prompts a
third slower, needs 11 GiB more RAM, and loading it once
[crashed the NAS](#loading-can-crash-the-nas). Which of the two gives better
answers is [undecided](#quality). Qwen4's model files stay on the NAS, and
[its tested preset](#qwen4-the-preset) is below.

## The memory budget

The GPU has no memory of its own, and the numbers it reports are too high:

- **About 32 GiB is usable, not the 42 GiB Vulkan reports.** `amdgpu.gttsize`
  allows 40 GiB of GTT, but the kernel's TTM layer stops at
  `/sys/module/ttm/parameters/pages_limit`, half the RAM (30.2 GiB), plus the
  2 GiB reserved as VRAM. The OOM kills this NAS has had, with
  `amdgpu_ttm_tt_populate` in the kernel log, fit that limit. It comes from
  reading the kernel's settings; nothing here was loaded past it to check.
- **`--models-memory-margin 12288` covers the difference.** Before loading a
  model, the router unloads idle ones until 12 GiB of the reported 42 stays
  free. `--models-max 1` already keeps models from loading together; the margin
  still guards the limit if that is raised, and leaves room for `GLM-OCR` next to
  a 35B model but not for two large ones. It doesn't count
  host RAM or a projector, and never unloads a model that is answering.
- **The embedding server takes its share too**: 1.7 GiB of the same 32, which
  its model keeps while loaded.
- **ZFS's cache (the ARC) gets what is left**, above
  [the memory ZFS keeps free](#the-memory-zfs-keeps-free): up to about 37 GiB
  with no large model loaded, and about 16 GiB next to `Qwen3.6-35B-A3B`,
  `GLM-OCR` and the embedding model.
- **`cache-ram = 1024`** caps the prompt cache in host RAM. llama.cpp's default
  is 8 GiB per loaded model, on a machine without swap.

### Loading can crash the NAS

When the kernel refuses the GPU driver memory while a model loads, llama.cpp
aborts and the `amdgpu` driver can panic while it cleans up, which reboots the
NAS. The signature is `amdgpu_gem_va_ioctl … Couldn't update BO_VA (-12)`,
then `list_del corruption` in `amdgpu_vm_pt_free`; after the reboot the record
is in `/var/lib/systemd/pstore`.

The panic is very likely a driver bug: when `amdgpu_vm_update_range` fails
halfway (kernel 6.12.120, and Linux's main branch too), it leaves page tables
on a list that no longer exists. Too little free memory is the likely reason
for the refusal, not a proven one, so the measures below make it less likely
and don't fix the bug.

- **Never set `load-mode = mmap` here.** It is what led to that panic. The
  file then passes through the page cache and the ARC while the GPU claims its
  own copy: 17 GiB and 32 GiB with 24 GiB still to load.
- **`load-mode = none` lowers the risk, it doesn't remove it.** It has loaded
  the 35B models over 30 times without that error. It is set in `[*]` for
  every chat preset. llama.cpp's default, `auto`, maps the file unless the GPU
  can't load that way. Today the Vulkan backend says an integrated GPU like
  the 890M can't (b13597), so `auto` gives `none` too, but a llama.cpp update
  could change that without a word in Git.
- **Keep the ZFS reserve below.** Without it, free memory drops to about 1 GiB
  during a load.

### The memory ZFS keeps free

The ARC shrinks when other programs need memory, but only once memory is
short, and a load can claim it faster than that. So a startup script in TrueNAS
(**System → Advanced Settings → Init/Shutdown Scripts**, type Command, when
Post Init) makes ZFS start at 14 GiB free instead of its default of 2:

```bash
echo 15032385536 > /sys/module/zfs/parameters/zfs_arc_sys_free
```

Lowest free memory while `Qwen3.6-35B-A3B` loads, with `GLM-OCR` loaded:

| Setting                              | ARC before   | Lowest free |
| ------------------------------------ | -----------: | ----------: |
| ZFS's defaults                       | 18–24 GiB    | 1.3 GiB     |
| 8 GiB reserve                        | 43 GiB       | 3.1 GiB     |
| **14 GiB reserve**                   | 37 GiB       | 13.9 GiB    |
| 20 GiB maximum (`zfs_arc_max`)       | 20 GiB       | 12.7 GiB    |

- **It is a threshold, not a guarantee**: ZFS starts shrinking the ARC there,
  which is why 8 GiB isn't enough. Models may use the reserve.
- **It beats a fixed maximum**, which leaves memory unused when no model is
  loaded. Load times don't differ, and the nightly backups take as long as
  without it.
- **A change works at once** (ZFS 2.3.9), but writing `0` to go back to the
  default is ignored on a running system. Write `2272963072`, or disable the
  script and reboot.
- **Check it** with `grep arc_sys_free /proc/spl/kstat/zfs/arcstats`.

### What each model takes

| Loaded                                | GPU      | Host RAM |
| ------------------------------------- | -------: | -------: |
| `harrier-oss-v1-0.6b` (embedding)     | 1.7 GiB  | < 1 GiB  |
| `GLM-OCR`                             | 2.7 GiB  | < 1 GiB  |
| `Qwen3.6-35B-A3B`                     | 23 GiB   | < 1 GiB  |
| `Qwen4-35B-A3B`                       | 26 GiB   | 11 GiB   |
| `Qwen4-35B-A3B` and `GLM-OCR`         | 29 GiB   | 12 GiB   |

Qwen4, `GLM-OCR` and the embedding model add up to about 30.5 of the 32 GiB, a
combination that hasn't been loaded together. The system itself uses about
6 GiB of RAM.

## Qwen4: the n-gram table

Qwen4 adds a 10.7 GiB table of n-gram embeddings (`per_layer_token_embd`) to a
35B mixture of experts. Every token reads 16 rows of 72 bytes from it, at
hashed, so scattered, positions.

**Lazy loading (`lazy-mode = on`) reads those rows from the model file**, which
is on hard disks. Text the model hasn't seen costs about 14 page faults per
token, and the GPU waits for the disks half the time. The same prompt again
runs at full speed, because the rows are cached by then:

| Table                             | Prompt 2K | Prose | JSON | GPU busy |
| --------------------------------- | --------: | ----: | ---: | -------: |
| Read from disk, new text          |       106 |   8.9 | 11.9 | 49%      |
| Read from disk, repeated prompt   |         – |  19.7 |    – | 98%      |
| Mapped, `lazy-mode = off`         |        38 |   4.0 |    – | 21%      |
| In RAM                            |       405 |  20.0 | 19.4 | 98%      |

Keeping it in RAM takes three settings that belong together:

- **`lazy-mode = off`** loads the whole table.
- **`override-tensor = per_layer_token_embd=CPU`** puts it in ordinary memory.
  Without it, llama.cpp prefers a pinned `Vulkan_Host` buffer, which counts
  against the TTM limit above: model and table together are 35 GiB. Don't
  remove it.
- **`load-mode = none`** reads the file into memory instead of mapping it.
  With `mmap` the kernel drops the table's pages again while the rest of the
  model loads, and llama.cpp no longer prefetches rows, so each one is a
  separate disk read: slower than lazy loading.

The rest of Qwen4 has no fallback to the CPU: sparse attention, the
hyper-connections and top-k all run as fused Vulkan operations.

## Qwen4: the preset

The settings measured above, for adding Qwen4 back to `models.ini`. Load it a
few times while watching free memory and the kernel log before anyone relies on
it: see [Loading can crash the NAS](#loading-can-crash-the-nas).

```ini
[Qwen4-35B-A3B]
model = /models/Qwen4-35B-A3B-UD-Q4_K_XL-00001-of-00002.gguf
mmproj = /models/mmproj-Qwen4-35B-A3B-F16.gguf
ubatch-size = 2048
load-mode = none
lazy-mode = off
override-tensor = per_layer_token_embd=CPU
spec-type = draft-mtp
spec-draft-n-max = 1
reasoning = off
temp = 0.7
top-p = 0.8
```

Thinking needs no preset of its own: turn it on per request, as LiteLLM's
`nas/Qwen3.6-35B-A3B-Thinking` does for Qwen3.6.

## Qwen4: speculative decoding

The model file has its own draft head (MTP, block 40), used with
`spec-type = draft-mtp`. A draft costs GPU time whether it is accepted or not:
here about 40% of a normal step per drafted token, so only one token of draft
pays off:

| Draft tokens                        | Prose        | JSON         | Summary of 2K |
| ----------------------------------- | -----------: | -----------: | ------------: |
| None                                | 20.0         | 19.4         | 19.6          |
| **1**                               | 20.0 (41%)   | 23.4 (72%)   | 22.9 (61%)    |
| 1, `spec-draft-p-min` 0.5           | 20.4 (53%)   | 22.1 (77%)   | 22.5 (72%)    |
| 2, `spec-draft-p-min` 0.5           | 18.9 (41%)   | 25.2 (72%)   | 21.1 (56%)    |
| 3, `spec-draft-p-min` 0.6           | 18.2 (42%)   | 23.6 (68%)   | 20.2 (49%)    |
| 3                                   | 15.1 (21%)   | 23.3 (55%)   | 19.2 (34%)    |

In brackets the share of drafted tokens that was accepted. Metadata suggestions
for paperless, which repeat names from the prompt, reached 90% and 26.5 tokens
per second. At the
presets' own sampling settings it gains about as much: 23.6 on JSON, and 23.0
against 19.9 when thinking.

## Settings that did and didn't matter

| Setting                     | Effect                                                                                  |
| --------------------------- | --------------------------------------------------------------------------------------- |
| `ubatch-size = 2048`        | Prompts 14–17% faster on Qwen4 and 18% on Qwen3.6, for about 0.4 GiB. 1024 gives 9–12%  |
| `ctx-size` 8K → 32K         | 0.6 GiB more, no speed lost. 64K also runs: 1.4 GiB, and a 60K prompt takes 168 s       |
| `flash-attn = off`          | No gain, and 8% slower generation after 6K tokens. Left on                              |
| `cache-type-k/v = q8_0`     | Saves 0.1 GiB at 8K. Left at f16                                                        |
| `threads` 4 instead of 12   | None: generation uses less than half a core                                             |
| llama.cpp b13409            | 1–3% on generation and prompts, nothing with MTP. Left to Renovate                      |

## Quality

60 documents from paperless, spread over the document types, with the prompt
and schema `metadata.py suggest` uses and without showing the current metadata.
The scores are agreement with what paperless holds:

| Model             | Type | Sender | Tags (F1) | Valid JSON | Seconds per document |
| ----------------- | ---: | -----: | --------: | ---------: | -------------------: |
| `Qwen3.6-35B-A3B` |  90% |    88% |      0.93 |      60/60 |                  8.8 |
| `Qwen4-35B-A3B`   |  85% |    78% |      0.81 |      60/60 |                  7.5 |

**This doesn't show which model is better.** Most of that metadata came from
Qwen3.6's own suggestions, so the scores measure how often a model repeats
Qwen3.6, its accepted mistakes included. Only 3 of the 60 documents were never
touched by `metadata.py`. The gap is also small: counting the documents where
only one model matched, type (4 against 1) and sender (9 against 3) could be
chance. Only tags (12 against 3) are less likely to be, and there the taste of
the model that chose them weighs most.

What does hold is that both return valid JSON every time. `compare_models.py
review` in the
[paperless tools](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/default/paperless/tools)
lists the disagreements as A and B, for a person to judge. Judge them by the
document's content: the links open paperless, where the current metadata often
gives Qwen3.6's answer away.

**Thinking brings Qwen4 closer to the same reference.** On 20 of these documents it raised Qwen4's
sender agreement from 65% to 75% (Qwen3.6: 85%) and its tags from 0.76 to 0.88
(Qwen3.6: 0.93), left the type at 85%, and took 41 seconds per document instead
of 8.5.

**OCR stays with `GLM-OCR`.** On invented Dutch payslips and a letter, clean and
degraded to a poor scan, all three models transcribed nearly every character
(at most 0.4% wrong). GLM-OCR took 3–6 seconds per page, the Qwen models 11–14.

## Testing Qwen4 again

What to change first, and how to compare it with Qwen3.6:

- **Add [the Qwen4 preset](#qwen4-the-preset)** to `models.ini`, and keep
  `--models-max 1`. The server unloads one model before it loads the next, so
  Qwen3.6, Qwen4 and `GLM-OCR` are never loaded together. The embedding model is
  on its own server and stays.
- **Check that the ZFS reserve is active**: see
  [the memory ZFS keeps free](#the-memory-zfs-keeps-free). Do the first load
  when a reboot of the NAS would be acceptable, and watch the kernel log for
  `BO_VA`.
- **Every app on the way has to wait for a load**, which took 55 to 175 seconds
  for a 35B model, depending on how busy the disks are. paperless waits 300
  seconds (`PAPERLESS_AI_LLM_REQUEST_TIMEOUT`; its default of 120 is too short),
  LiteLLM 600, and paperless-gpt sets no limit.
- **Keep paperless and paperless-gpt quiet during a run.** Both ask for
  `nas/Qwen3.6-35B-A3B`, which unloads Qwen4. With one model at a time,
  paperless-gpt's own OCR and suggestions also unload each other.
- **Speed**: run
  [`llama-bench`](https://github.com/qnimbus/home-lab/tree/main/docker/tools/llama-bench),
  with the chat models unloaded.
- **Quality**: run `compare_models.py` for each model, then judge the
  disagreements with `review` and `tally` (see [Quality](#quality)).

## Unloading an idle model

`sleep-idle-seconds = 1800` frees a model's memory after 30 minutes without a
request, so ZFS can use it. The next request loads the model again, as long as a
first load. paperless uses the models in short bursts, hours or days apart:
30 minutes covers the pauses within one, and waiting longer would only hold the
memory. The embedding server has no limit, as paperless uses it every night.

**It needs `--models-max 1`.** The router (b13409) counts a sleeping model as
using no memory, and doesn't check for room when a request wakes it. With
`--models-max 2`, Qwen3.6 can sleep, a second large model load, and a request for
Qwen3.6 then load both, on a GPU that can use 32 GiB. With 1, loading another
model ends the sleeping one.

## Not tried

- **The table on NVMe.** Lazy loading from flash instead of hard disks should
  give back the 11 GiB of RAM at little cost. The pool's special vdev has room;
  it needs a dataset with `special_small_blocks` set, or a copy elsewhere.
- **The DFlash2 draft model** Unsloth publishes for Qwen4: a separate download,
  and it needs a build after b13360.
- **Smaller quantizations.** They would save GPU memory, but their effect on
  quality can't be judged until there is a neutral test.

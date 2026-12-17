# llama.cpp tuning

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
  free. So `GLM-OCR` fits next to either 35B model, and two large models never
  load together, which `--models-max 2` alone would allow. It doesn't count
  host RAM or a projector, and never unloads a model that is answering.
- **GPU memory pushes out the ARC.** With Qwen4 and GLM-OCR loaded, ZFS's cache
  shrinks to its 2 GiB minimum and about 15 GiB stays available.
- **`cache-ram = 1024`** caps the prompt cache in host RAM. llama.cpp's default
  is 8 GiB per loaded model, on a machine without swap.

### Loading can crash the NAS

When the kernel can't find free memory for the GPU's page tables, llama.cpp
aborts and the `amdgpu` driver can panic while it cleans up, which reboots the
NAS. The signature is `amdgpu_gem_va_ioctl … Couldn't update BO_VA (-12)`,
then `list_del corruption` in `amdgpu_vm_pt_free`; after the reboot the record
is in `/var/lib/systemd/pstore`.

- **Never set `load-mode = mmap` here.** It is what led to that panic. The
  file then passes through the page cache and the ARC while the GPU claims its
  own copy: 17 GiB and 32 GiB with 24 GiB still to load.
- **`load-mode = none` lowers the risk, it doesn't remove it.** It has loaded
  the 35B models over 20 times without that error, but free memory still drops
  to about 0.5 GiB while the ARC makes room. The ARC has no maximum set; capping
  it would leave that room free beforehand.

### What each model takes

| Loaded                                | GPU      | Host RAM |
| ------------------------------------- | -------: | -------: |
| `Qwen3.6-35B-A3B`                     | 23 GiB   | < 1 GiB  |
| `Qwen4-35B-A3B`                       | 26 GiB   | 11 GiB   |
| `Qwen4-35B-A3B` and `GLM-OCR`         | 29 GiB   | 12 GiB   |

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

A thinking preset is the same with `reasoning = on`, `temp = 1.0` and
`top-p = 0.95`, and without `mmproj`, like `Qwen3.6-35B-A3B-Thinking`.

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

## Not tried

- **The table on NVMe.** Lazy loading from flash instead of hard disks should
  give back the 11 GiB of RAM at little cost. The pool's special vdev has room;
  it needs a dataset with `special_small_blocks` set, or a copy elsewhere.
- **The DFlash2 draft model** Unsloth publishes for Qwen4: a separate download,
  and it needs a build after b13360.
- **Smaller quantizations.** They would save GPU memory, but their effect on
  quality can't be judged until there is a neutral test.

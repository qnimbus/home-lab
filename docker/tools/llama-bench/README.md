# llama-bench

`bench.py` measures llama.cpp server configurations on the NAS, each in a throwaway container with the same devices, user and model mount as `llama-server`. `experiments.json` holds the production presets and the comparisons worth repeating. Results and conclusions are on the docs site: [llama.cpp tuning](https://docs.clustrs.dev/platforms/docker/llama-tuning/).

## Run it

Not during the nightly backup (00:05–01:20 local), and only with the chat models unloaded: the GPU uses system RAM, and the script refuses to start while a large model is loaded.

```bash
nas=truenas_admin@nas.lan.home.vwn.io
curl -X POST https://llama.vwn.app/models/unload -H 'Content-Type: application/json' -d '{"model":"<loaded model>"}'
find docs/content -name '*.md' | sort | xargs cat > /tmp/corpus.txt   # text for the pp workloads
ssh $nas mkdir -p /tmp/llama-bench
scp docker/tools/llama-bench/{bench.py,experiments.json} /tmp/corpus.txt $nas:/tmp/llama-bench/
ssh $nas 'cd /tmp/llama-bench && python3 -u bench.py experiments.json --only qwen4'
scp $nas:/tmp/llama-bench/results.jsonl ~/llama-bench/   # raw results stay out of Git
```

Nothing else may load a model meanwhile: stop `llama-server` (`just docker llama-stop`) if a client might.

- **After a llama.cpp upgrade:** run once with `--image` set to the old tag and once to the new one, before merging Renovate's PR.
- **After a TrueNAS upgrade, a new model file or other memory:** run everything, and compare with the table on the docs page. Mesa comes with the image, the kernel driver with TrueNAS.

## Workloads

| Workload | What it sends                                                                            |
| -------- | ---------------------------------------------------------------------------------------- |
| `gen:N`  | A Dutch writing prompt, N tokens of answer; another prompt per repetition                |
| `warm:N` | `gen`'s first prompt every time: the n-gram rows it needs are cached, the KV cache isn't |
| `json`   | Metadata extraction from an invented invoice, with a JSON schema                         |
| `pp:N`   | N tokens cut from the corpus, then 64 tokens of answer                                   |

Every request sets `cache_prompt: false` and temperature 0. The same `--seed` gives every configuration the same prompts. Change it to measure a lazily loaded table: the rows an earlier run read are still in the page cache.

## Safety

- It skips a configuration when less than `needs_gib` (default 38) plus the floor is free, counting what ZFS's ARC can give back.
- It samples memory twice a second and kills the container under 8 GiB available plus reclaimable (`--floor`), or after two seconds under 1.2 GiB available (`--min-available`).
- It stops the whole run on a new amdgpu or OOM message in the kernel log.
- It removes its container, named `llama-bench`, however it ends. After a lost SSH connection, check with `sudo docker ps`.

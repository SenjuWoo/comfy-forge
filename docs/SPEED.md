# Speed: where the time goes and what changes it

Measured 2026-12-01 on an RTX 4080 SUPER (16 GB), SwarmUI 0.9.8.4 with its bundled
ComfyUI 0.45.0, which SwarmUI already starts with `--fast fp16_accumulation cublas_ops`.
Your numbers will differ; the proportions are what matter.

| Step | Time | What bounds it |
|---|---|---|
| Backend cold start (`image-stack.ps1 start`, or the first job when none is running) | ~49 s | SwarmUI and ComfyUI loading |
| Image, Anima 1024×1024, 28 steps, warm backend | ~13-16 s (first one after a model switch ~28 s) | GPU compute: ~290 W of a 352 W limit while sampling |
| Song, ACE-Step 1.5 `aio`, 120 s, warm backend | 10-45 s | the LM planning pass, 70-85 % of the take |
| The same song with `--no-audio-codes` | 3.5-9 s | diffusion and decode only |

## What helps, biggest first

1. **Keep the backend running.** A batch of jobs that each start and stop the backend
   pays ~49 s plus model loading per job. `image-stack.ps1 start` once, run every job,
   `image-stack.ps1 stop` at the end. `generate`, `model3d.py` and `music.py` already
   leave a backend they started running.
2. **Music: the LM planning pass is most of a take.** It writes the song's structure
   (audio codes) token by token; the GPU runs it at ~140 W and ~88 % use, so it is
   bound by launches and memory, not by tensor math. `--no-audio-codes` skips it and
   is 3-5× faster, at the cost of that planned structure: try both by ear. Its length
   varies with the seed, which is why two takes of the same length can take 10 s or 45 s.
3. **Images: more GPU compute is the only lever.** Sampling is compute-bound, close to
   the power limit. Fewer steps (`-Steps`) or a smaller size cut time directly.

## GPU-Forge

[GPU-Forge](https://github.com/SenjuWoo/GPU-Forge) (`gpuforge`) tunes and unlocks
NVIDIA cards. `capabilities` and `doctor` show its view of the card under `gpu`
(clock offsets, power limit) when it is installed; comfy-forge never changes the card
itself, because clock presets need elevation and the unlock needs reboots, which are
the operator's.

- **Clock presets** (`gpuforge preset list`): a measured overclock raises sampling
  speed by roughly the clock gain. On the reference card the logon preset already adds
  +135 MHz core / +1000 memory; the `ai-image` preset adds another 45 MHz core, about
  1.5 %. Not worth an elevation prompt per job.
- **Tensor unlock** (`gpuforge unlock check`): raises the FP16/BF16 tensor rate of an
  RTX 40 card. Image sampling is the work that would gain; the music LM pass would
  barely move. It needs Secure Boot off and two reboots, and it is not measured with
  comfy-forge yet: run `gpuforge bench` before and after, then time the same seed.

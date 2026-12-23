# Speed: where the time goes and what changes it

Measured on an RTX 4080 SUPER (16 GB) with ComfyUI 0.45. Your numbers will differ, and newer models and
ComfyUI versions move them; the proportions are what matter.

| Step | Time | What bounds it |
|---|---|---|
| Backend cold start (`start`, or the first job when none is running) | ~49 s | SwarmUI and ComfyUI loading |
| Image, Anima 1024×1024, 28 steps, warm backend | ~13-16 s (first one after a model switch ~28 s) | GPU compute |
| Song, ACE-Step 1.5 `aio`, 120 s, warm backend | 10-45 s | the LM planning pass, 70-85 % of the take |
| The same song with `--no-audio-codes` | 3.5-9 s | diffusion and decode only |

## What helps, biggest first

1. **Keep the backend running.** Every generating command leaves a backend it started running, so a batch
   pays the start once. `image-stack.ps1 stop` at the end frees the memory.
2. **Pick a distilled model for drafts.** Turbo and Klein models need a fraction of the steps
   (`presets`, `workflow templates "turbo"`). Fewer steps (`-Steps`) or a smaller size cut time directly.
3. **Music: the LM planning pass is most of an ACE-Step take.** `--no-audio-codes` skips it and is 3-5×
   faster, at the cost of the planned structure: try both by ear. Its length varies with the seed, which
   is why two takes of the same length can differ fourfold.

## GPU-Forge

[GPU-Forge](https://github.com/SenjuWoo/GPU-Forge) (`gpuforge`) tunes and unlocks NVIDIA cards.
`capabilities` and `doctor` show its view of the card under `gpu` when it is installed. comfy-forge never
changes the card itself: presets need elevation and the unlock needs reboots, which are the operator's.
A clock preset raises sampling speed by about the clock gain. The tensor unlock has not been measured with
comfy-forge; run `gpuforge bench` before and after, then time the same seed.

# Any ComfyUI workflow: `workflow`

One command runs whatever the installed ComfyUI can run: a template from its library (image, video, audio, 3D, text), a workflow `.json` saved from the editor, an API graph, or the graph stored inside a PNG that ComfyUI made. Nothing in it is written for one model. The templates come from the installed ComfyUI and the inputs from its node catalog, so a model or node that arrives with an update is usable at once, without a change to comfy-forge.

```powershell
comfy-forge workflow templates "image to video"                      # search by task or model name
comfy-forge workflow show video_wan2_2_14B_i2v                       # what it needs, and every input you can set
comfy-forge workflow run video_wan2_2_14B_i2v --prompt "she turns and smiles" --input portrait.png --out out\clip
```

Without the PATH command: `python TOOLS/workflow.py <verb>` or `TOOLS\workflow.ps1 <verb>`.

## Rules for agents

1. Search, show, run. `templates "<words>"` lists matches (`--ready`: only those whose nodes and models are installed; `--media video`; `--json`). `show` lists problems first: missing models, missing nodes, an input nobody connected.
2. Weights are downloads: `fetch NAME` lists the missing files and their size, and `fetch NAME --yes` downloads them. Ask the operator before `--yes`.
3. Templates that run on a paid API are hidden from `templates` and refused by `run`. `--paid` allows them, with the operator's own `COMFY_ORG_API_KEY` in the environment; that spends credits, so ask first.
4. The image, 3D, music and face-video lanes add checks and defaults of their own (model choice, game-ready meshes, silence check). Use them when they do the job, and this lane for everything they do not.
5. The result is a file nobody has looked at. Open it.

## Verbs

| Verb | What it does |
|---|---|
| `templates [words]` | search the template library; no words lists the newest |
| `show NAME\|FILE` | what a workflow makes, what it is missing, and the keys `--set` takes; `--full` includes the inputs inside subgraphs |
| `fetch NAME\|FILE [--yes]` | missing models with sizes; `--yes` downloads each one from the address the workflow names, checked against the size and SHA-256 Hugging Face publishes. A file without a published hash is named, not fetched |
| `run NAME\|FILE` | run it, save every file it makes, one JSON line last |
| `build NAME\|FILE --out graph.json` | the converted API graph, not run |
| `nodes [words]` | search the installed nodes; `nodes KSampler` shows one node's inputs |
| `models [folder]` | the model files the backend sees |

## Setting inputs

| Option | Meaning |
|---|---|
| `--prompt "..."` | the text that describes the result, when the workflow has one such box |
| `--input FILE ...` | pictures, videos, sounds or 3D files; each goes to the next loader of its kind |
| `--set KEY=VALUE ...` | any input. KEY is a name `show` prints (`duration`, `57.text`), a node title or class with an input (`KSampler.steps`), or an input name alone, which sets it on every node that has it. One `--set` takes several pairs |
| `--set text=@file.txt` | the value from a text file, for long prompts and quotes (`@@text` is a text that starts with @) |
| `--enable NODE`, `--bypass NODE` | switch on a node the workflow has switched off, or pass one by |
| `--seed N\|random\|keep`, `--count N` | seeds count up from the first; `keep` is the default for an API graph or a sidecar |

A key that matches nothing is refused with the closest names. A value is read as the type the node declares. A local picture, video, sound or model file is uploaded.

## Results

`run` ends with one JSON line: `ok`, `workflow`, `files`, `texts` (what a text node wrote), `seeds`, `prompt_ids`, `warnings`. Beside each file is a `.json` sidecar that holds the whole graph as it ran, so `workflow run <file>.json` repeats it and `--set` changes one thing. Exit codes: 0 done, 1 failed, 2 bad arguments, 3 no backend.

The backend is found on its own (`--url`, `COMFYUI_URL`, port 8188, 7820-7832) and started headless when none answers; `--no-start` refuses instead. `templates` does not need one.

## Limits

- A workflow that uses a node pack you have not installed cannot run. `show` names the nodes; installing a pack runs its code, so that is the operator's decision.
- Editor-only behaviour (a front-end widget that rewrites another node, a note, a group switch) does not exist in ComfyUI's API. The conversion was compared with the editor's own export on 448 of the shipped templates; the few differences come from nodes that are not installed or from such front-end behaviour.
- Some shipped templates have an input left open for you to connect in the editor. `show` reports it as a problem.

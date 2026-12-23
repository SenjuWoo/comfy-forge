# Generator presets

`presets.json` contains 42 operator-provided entries with titles, descriptions
and `param_map` settings. It is preset data, not a ComfyUI node-graph workflow.
Do not submit it to a workflow API or assume it installs models/custom nodes.

`generate` reads this file itself; importing it into SwarmUI's Presets tab is only for using them in the
window. The settings are starting points that rendered well, not a limit: `-Steps`, `-Cfg` and `-Set`
override any of them, and `-Preset none` leaves the choice to SwarmUI.

Three Anima presets use RES4LYF names (`beta57`, `res_2s`, `bong_tangent`). They
work in SwarmUI once the RES4LYF node pack is installed (`image-stack.ps1 install`
does that) and SwarmUI has been restarted.

## The Anima stack

`anima-manifest.json` pins the model files for a maximum-quality Anima setup
and `TOOLS/Ensure-AnimaSwarmUI.ps1` installs them into a detected SwarmUI or
ComfyUI install; `TOOLS/image-stack.ps1 install` runs it for you.

See `ANIMA-HANDOFF.md` in this folder for how it works, the exact commands and
the facts the operator needs.

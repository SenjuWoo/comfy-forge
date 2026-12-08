# Face-video templates: upstream notice

The three workflow JSON files in this folder are copies of the example
workflows from [systms-ai/ComfyUI-SYSTMS-Pose](https://github.com/systms-ai/ComfyUI-SYSTMS-Pose)
at commit `ccf6f4b5e4881a647bf7fd7e37ca87b110a3adb9` (MIT licence; see that
repository's `LICENSE`). They are used unmodified except for one change,
listed here so the difference is auditable:

- every `sapiens2_1b_pose.safetensors` reference (loader widget values and
  the notes that name it) reads `sapiens2_0.4b_pose.safetensors`, the
  checkpoint comfy-forge pins and installs. The 0.4B checkpoint was verified
  against a real Anima portrait on 2026-12-07 (see `docs/FACE-VIDEO.md`);
  the 1B file is not downloaded.

File mapping:

| file here | upstream file |
|---|---|
| `systms_pose_fx.json` | `examples/workflows/03_pose_only_face_fx_templates.json` |
| `systms_keypose_morph.json` | `examples/workflows/01_pose_only_keypose_morph.json` |
| `systms_wan22_vace.json` | `examples/workflows/04_wan22_fun_vace_face_pose.json` |

The pose-rig nodes themselves (`SystmsPose*`) and the `Sapiens2Loader` node
come from the two pinned node packs in `config/dependencies.lock.json`;
they are not vendored here.

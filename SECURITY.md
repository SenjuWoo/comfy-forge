# Security

## Supported versions

The latest release is supported. Fixes land on `main` and ship in the next release.

## Reporting a vulnerability

Report it privately through GitHub: **Security > Report a vulnerability** on
<https://github.com/SenjuWoo/comfy-forge/security/advisories/new>. Do not open a public
issue for an unfixed vulnerability. Expect a first answer within a week.

Useful in a report: the version (`image-stack.ps1 --version`), the command, and what
happened.

## What comfy-forge does on a machine

- **It talks to a local backend.** SwarmUI and ComfyUI are reached on `127.0.0.1`.
  A backend the tool starts is started headless from the install it found; `stop`
  ends only a process the tool started.
- **It downloads model weights only when asked** (`install`, the weight installers
  with `-Set`, `Install-Tagger.ps1`). The Anima, 3D and music files are pinned to a
  repository commit with a byte count and SHA-256, staged beside their destination,
  verified, and only then moved into place. The tagger files are checked by size
  and file header.
- **It clones two node packs** at the commits in `config/dependencies.lock.json` and
  installs the Python requirements those packs declare into the backend's own
  Python. A pack folder that is not a clean checkout of the pinned repository is
  reported, never reset.
- **It writes only what it owns.** Output goes to a new name; a source image folder
  is read-only; an existing model, merge or config entry is not overwritten without
  a backup (`mcp -Write` keeps one; a replaced checkpoint is kept as `*.replaced-*`).

## Out of scope

- SwarmUI, ComfyUI, the node packs and the model weights themselves: report those to
  their owners. A node pack is third-party code that runs inside the backend.
- A local user who can already run code as you. comfy-forge is a local tool with no
  service of its own.

## Verifying a download

A release carries `comfy-forge-<version>.zip`, `SHA256SUMS`, `MANIFEST.json` (every
file with its hash), `RECEIPT.json` (commit and build tools) and a build provenance
attestation:

```text
gh attestation verify comfy-forge-<version>.zip -R SenjuWoo/comfy-forge
```

The archive is `git archive` of the release tag; `python TOOLS/build_release.py
v<version>` in a checkout rebuilds it with the same SHA-256.

# Installs the weights the face-video workflows in presets/facevideo/ load:
# the Sapiens2 pose checkpoint (set 'pose') and, for portrait-to-video, the
# Wan 2.2 Fun VACE FP8 experts, text encoder, VAE and LightX2V LoRAs (set
# 'video'). A run downloads the chosen -Set (default: pose, 1.6 GB); -WhatIf
# prints the exact list and downloads nothing, so run it first.
#
#   powershell -ExecutionPolicy Bypass -File TOOLS/Install-FaceVideoModels.ps1 -WhatIf
#   powershell -ExecutionPolicy Bypass -File TOOLS/Install-FaceVideoModels.ps1 -Set pose    # sapiens2_0.4b_pose.safetensors
#   powershell -ExecutionPolicy Bypass -File TOOLS/Install-FaceVideoModels.ps1 -Set video   # pose + Wan 2.2 VACE FP8 (~44 GB total)
#
# The node packs (ComfyUI-Sapiens2, ComfyUI-SYSTMS-Pose) are not downloaded
# here: they are pinned in config/dependencies.lock.json and installed by
# `image-stack.ps1 install`.
#
# License per file (as listed on the model cards): the Sapiens2 checkpoint is
# under the Sapiens2 License (facebookresearch/sapiens2), not Apache/MIT;
# Wan 2.2 weights are Apache-2.0. comfy-forge pins their bytes; read the
# upstream licences before redistributing them.
#
# Integrity: every file is pinned to a Hugging Face commit (resolve/<commit>,
# not the moving resolve/main) with the byte count and SHA-256 Hugging Face
# publishes for it (the LFS object id). A download is staged beside the
# destination, checked against both, and only then moved into place; a file
# that does not verify is never published. The shared transaction
# (model-install-lib.ps1) resumes a partial download, drops a partial the
# server cannot resume (curl exit 33) and starts from zero once, and keeps
# any file it replaces as <name>.replaced-<time>.
#
# A file already present at the published size is kept as it is ("have", not
# re-hashed: hashing 44 GB on every run is the cost this avoids). -Force runs
# a present file through the transaction: it is hashed, left alone when it
# verifies, and replaced by a verified download when it does not.
#
# A CDN connection can get stuck far below the line speed. One that stays
# under -MinSpeedMB (default 5) for -SlowSeconds (default 30) is dropped and
# resumed on a new connection, up to -Reconnects (default 5) times; the last
# try has no floor, so a slow line still finishes. -MinSpeedMB 0 turns this off.
#
# COMFY_FORGE_WEIGHTS_OVERRIDE may name a JSON list of {rel, path, bytes,
# sha256} rows that replace the built-in rows with the same rel (a mirror
# that serves other files, and the tests). The hash check still applies.
#
[CmdletBinding()]
param(
    [ValidateSet('pose', 'video', 'all')]
    [string]$Set = 'pose',
    # Explicit ComfyUI root (the folder that holds models/). Default order: the
    # SwarmUI named in comfy-forge's install record, then SWARMUI_ROOT (each as
    # <swarm>\dlbackend\comfy\ComfyUI), then COMFYUI_ROOT, then the usual
    # standalone locations (see comfy-root-lib.ps1).
    [string]$ComfyRoot,
    # Explicit SwarmUI root (from which dlbackend/comfy/ComfyUI is derived).
    [string]$SwarmRoot,
    [switch]$WhatIf,
    [switch]$Force,
    # Reconnect when a connection stays below this many MB/s for -SlowSeconds (0 = never).
    [double]$MinSpeedMB = 5,
    # How many times to reconnect before the final attempt, which has no floor.
    [int]$Reconnects = 5,
    # How long a connection may stay under -MinSpeedMB before it is dropped.
    [int]$SlowSeconds = 30,
    # Download host; a mirror with the same <org>/<repo>/resolve/<commit>/<file>
    # layout works. Tests point it at a local stub.
    [string]$BaseUrl = 'https://huggingface.co'
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

# Rows: the sets that use the file, where it goes under models\, its path on
# the host (pinned commit), and the byte count and SHA-256 Hugging Face
# publishes. Commits: facebook/sapiens2-pose-0.4b 73572e1, Comfy-Org/
# Wan_2.2_ComfyUI_Repackaged 5df3a4a, Comfy-Org/Wan_2.1_ComfyUI_repackaged
# d625832 (read from the Hugging Face API, 2026-12-07). The Wan destination
# names are the ones upstream workflow 04's loaders ask for; the host paths
# are the repackaged repo's own names for the same bytes.
$files = @(
    # set 'pose' - Sapiens2 0.4B pose checkpoint (308 keypoints, 274 facial)
    @{ Sets = @('pose'); Rel = 'sapiens2\sapiens2_0.4b_pose.safetensors'; Path = 'facebook/sapiens2-pose-0.4b/resolve/73572e121602e8a6eb40eb841732e88f386d250b/sapiens2_0.4b_pose.safetensors'; Bytes = 1702754120; Sha256 = 'f1b7b0e5423d667634a355dd86a14c5b03d243f2ac77943301c7db9f93329106' }
    # set 'video' - Wan 2.2 Fun VACE A14B FP8 experts (high/low noise), 4-step LightX2V LoRAs, umt5 encoder, VAE
    @{ Sets = @('video'); Rel = 'diffusion_models\Wan2.2-VACE-Fun-A14B-high-noise-fp8_scaled.safetensors'; Path = 'Comfy-Org/Wan_2.2_ComfyUI_Repackaged/resolve/5df3a4a3ed0628002308022198249dbbbd045d09/split_files/diffusion_models/wan2.2_fun_vace_high_noise_14B_fp8_scaled.safetensors'; Bytes = 17346056104; Sha256 = '23130f30207f6c8697a5bead113ddc9904cfbb5e8fa51a550df3cee4d21fb54c' }
    @{ Sets = @('video'); Rel = 'diffusion_models\Wan2.2-VACE-Fun-A14B-low-noise-fp8_scaled.safetensors'; Path = 'Comfy-Org/Wan_2.2_ComfyUI_Repackaged/resolve/5df3a4a3ed0628002308022198249dbbbd045d09/split_files/diffusion_models/wan2.2_fun_vace_low_noise_14B_fp8_scaled.safetensors'; Bytes = 17346056104; Sha256 = 'ca55a5cc543e28576edbd2079f8c1de05f71cd9e85bf96fab635f55663dbcb69' }
    @{ Sets = @('video'); Rel = 'text_encoders\umt5_xxl_fp8_e4m3fn_scaled.safetensors'; Path = 'Comfy-Org/Wan_2.1_ComfyUI_repackaged/resolve/d6258323e18f14c60d37899da97ca555f3118259/split_files/text_encoders/umt5_xxl_fp8_e4m3fn_scaled.safetensors'; Bytes = 6735906897; Sha256 = 'c3355d30191f1f066b26d93fba017ae9809dce6c627dda5f6a66eaa651204f68' }
    @{ Sets = @('video'); Rel = 'vae\wan_2.1_vae.safetensors'; Path = 'Comfy-Org/Wan_2.1_ComfyUI_repackaged/resolve/d6258323e18f14c60d37899da97ca555f3118259/split_files/vae/wan_2.1_vae.safetensors'; Bytes = 253815318; Sha256 = '2fc39d31359a4b0a64f55876d8ff7fa8d780956ae2cb13463b0223e15148976b' }
    @{ Sets = @('video'); Rel = 'loras\wan2.2_t2v_lightx2v_4steps_lora_v1.1_high_noise.safetensors'; Path = 'Comfy-Org/Wan_2.2_ComfyUI_Repackaged/resolve/5df3a4a3ed0628002308022198249dbbbd045d09/split_files/loras/wan2.2_t2v_lightx2v_4steps_lora_v1.1_high_noise.safetensors'; Bytes = 1226977424; Sha256 = '698321cb86bd30c4af06c9b84e656a1048c8cb54e06d50694536fb5de37fde41' }
    @{ Sets = @('video'); Rel = 'loras\wan2.2_t2v_lightx2v_4steps_lora_v1.1_low_noise.safetensors'; Path = 'Comfy-Org/Wan_2.2_ComfyUI_Repackaged/resolve/5df3a4a3ed0628002308022198249dbbbd045d09/split_files/loras/wan2.2_t2v_lightx2v_4steps_lora_v1.1_low_noise.safetensors'; Bytes = 1226977424; Sha256 = 'ec95216e614b3c132c11bfb387b11feedf62163150ccc9068bca8a189771e75a' }
)
# sets are cumulative: pose = the pose checkpoint, video = pose + the Wan stack, all = video
$sets = @{
    pose  = @('pose')
    video = @('pose', 'video')
    all   = @('pose', 'video')
}
$wanted = $sets[$Set]
$selected = @($files | Where-Object { $row = $_; @($row.Sets | Where-Object { $wanted -contains $_ }).Count -gt 0 })

. (Join-Path $PSScriptRoot 'comfy-root-lib.ps1')
. (Join-Path $PSScriptRoot 'model-install-lib.ps1')

try { $override = Get-WeightOverride } catch {
    Write-Host ('error  ' + $_.Exception.Message) -ForegroundColor Red
    exit 1
}

$root = Resolve-ComfyModelsRoot $ComfyRoot $SwarmRoot
if (-not $root) {
    Write-Host 'Could not locate a ComfyUI root with a models/ directory.' -ForegroundColor Red
    Write-Host 'Pass -ComfyRoot <path> (standalone install) or -SwarmRoot <path> (SwarmUI install).'
    exit 1
}

$hostUrl = $BaseUrl.TrimEnd('/')
$total = 0L
foreach ($item in $selected) { $total += [long](Resolve-WeightRow $item $override).Bytes }
Write-Host "ComfyUI root: $root"
Write-Host ("set {0}: {1} file(s), {2:n2} GB if none are present" -f $Set, $selected.Count, ($total / 1GB))
Write-Host ''
$attention = 0
foreach ($item in $selected) {
    $row = Resolve-WeightRow $item $override
    $rel = $row.Rel
    $dest = [IO.Path]::Combine($root, 'models', $rel)
    if ((Test-Path -LiteralPath $dest) -and -not $Force) {
        $have = (Get-Item -LiteralPath $dest).Length
        if ($have -eq $row.Bytes) { Write-Host ("have {0} ({1:n0} bytes)" -f $rel, $have); continue }
        # Never overwrite a file this script cannot prove is its own.
        Write-Host ("warn  {0} exists with {1:n0} bytes, expected {2:n0}; left alone (use -Force to replace, the old file is kept as .replaced-*)" -f $rel, $have, $row.Bytes) -ForegroundColor Yellow
        $attention++
        continue
    }
    if ($WhatIf) {
        Write-Host ("would get {0} ({1:n2} GB){2}" -f $rel, ($row.Bytes / 1GB), $(if (Test-Path -LiteralPath $dest) { ' (checked by SHA-256 and replaced if it differs, -Force)' } else { '' }))
        continue
    }
    Write-Host ("get   {0} ({1:n2} GB)" -f $rel, ($row.Bytes / 1GB))
    $r = Install-ModelFile -Destination $dest -Url ($hostUrl + '/' + $row.Path) `
        -ExpectedBytes $row.Bytes -ExpectedSha256 $row.Sha256 `
        -MinSpeedMB $MinSpeedMB -SlowSeconds $SlowSeconds -Reconnects $Reconnects -ShowProgress `
        -AdoptPartial ($dest + '.part') -Log { param($m) Write-Host ('      ' + $m) }
    switch ($r.State) {
        'installed' { Write-Host ("  ok  {0} ({1:n0} bytes, SHA-256 verified)" -f $rel, $row.Bytes) }
        'unchanged' { Write-Host ("have {0} (already verified by SHA-256)" -f $rel) }
        default {
            Write-Host ("error  {0}: {1} - re-run to resume" -f $rel, $r.Message) -ForegroundColor Red
            exit 1
        }
    }
}
Write-Host ''
if ($WhatIf) {
    Write-Host "above is -WhatIf only; nothing was downloaded."
    Write-Host "see docs/FACE-VIDEO.md for which set you actually want."
    exit 0
}
if ($attention -gt 0) { Write-Host "$attention file(s) need attention (see warnings)."; exit 1 }
Write-Host 'done. Check with: python TOOLS/facevideo.py check --variant all'
exit 0

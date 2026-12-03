# Installs the weights for the 3D workflows shipped in presets/3d/.
# A run downloads the chosen -Set (default: all = idol + pixal3d); -WhatIf prints
# the exact list and downloads nothing, so run it first.
#
#   powershell -ExecutionPolicy Bypass -File TOOLS/Install-3DModels.ps1 -WhatIf
#   powershell -ExecutionPolicy Bypass -File TOOLS/Install-3DModels.ps1 -Set idol
#   powershell -ExecutionPolicy Bypass -File TOOLS/Install-3DModels.ps1 -Set trellis2   # stock TRELLIS.2 path
#   powershell -ExecutionPolicy Bypass -File TOOLS/Install-3DModels.ps1 -Set all         # idol + pixal3d
#
# License per file (as listed on the model cards): Idol = Apache-2.0,
# Pixal3D / TRELLIS.2 / TripoSplat = MIT. BiRefNet (background removal) is a small
# convenience download shared by both stacks.
#
# Integrity: every file is pinned to a Hugging Face commit (resolve/<commit>, not
# the moving resolve/main) with the byte count and SHA-256 Hugging Face publishes
# for it (the LFS object id). A download is staged beside the destination,
# checked against both, and only then moved into place; a file that does not
# verify is never published. The shared transaction (model-install-lib.ps1)
# resumes a partial download, drops a partial the server cannot resume (curl exit
# 33) and starts from zero once, and keeps any file it replaces as
# <name>.replaced-<time>.
#
# A file already present at the published size is kept as it is ("have", not
# re-hashed: hashing 20 GB on every run is the cost this avoids). -Force runs a
# present file through the transaction: it is hashed, left alone when it
# verifies, and replaced by a verified download when it does not.
#
# COMFY_FORGE_WEIGHTS_OVERRIDE may name a JSON list of {rel, path, bytes, sha256}
# rows that replace the built-in rows with the same rel (a mirror that serves
# other files, and the tests). The hash check still applies to what is served.
#
[CmdletBinding()]
param(
    [ValidateSet('idol', 'pixal3d', 'trellis2', 'all')]
    [string]$Set = 'all',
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

# Rows: the sets that use the file, where it goes under models\, its path on the
# host (pinned commit), and the byte count and SHA-256 Hugging Face publishes.
# Commits: Idol e907d8d, Pixal3D 18e1ded, MoGe 1484985, BiRefNet 884af70,
# TRELLIS.2 430a9d0 (read from the Hugging Face API, 2026-12-03).
$files = @(
    # set 'idol' - fine-tuned TripoSplat, works with the TripoSplat nodes
    @{ Sets = @('idol'); Rel = 'diffusion_models\idol_fp16.safetensors'; Path = 'Comfy-Org/Idol/resolve/e907d8dca6c465735eaf4ce9b3a3c2c6401d5705/diffusion_models/idol_fp16.safetensors'; Bytes = 741106994; Sha256 = '9abf6a99fc6bdad701901b12de8fe1b256f02cae4948f7489d25d86b11b52a93' }
    @{ Sets = @('idol'); Rel = 'clip_vision\dino_v3_vit_h_bf16.safetensors'; Path = 'Comfy-Org/Idol/resolve/e907d8dca6c465735eaf4ce9b3a3c2c6401d5705/clip_vision/dino_v3_vit_h_bf16.safetensors'; Bytes = 1681247696; Sha256 = 'a29ef35101a16966972a0d50732a6f3a608ff7cfffb2afa9bbe9007cb842cc53' }
    @{ Sets = @('idol'); Rel = 'vae\idol_decoder_fp16.safetensors'; Path = 'Comfy-Org/Idol/resolve/e907d8dca6c465735eaf4ce9b3a3c2c6401d5705/vae/idol_decoder_fp16.safetensors'; Bytes = 576148442; Sha256 = '6a146a1e6b2653f74422f7ea835eb8715c547c7de8fc4545051f15c247ae54a9' }
    @{ Sets = @('idol'); Rel = 'vae\flux2-vae.safetensors'; Path = 'Comfy-Org/Idol/resolve/e907d8dca6c465735eaf4ce9b3a3c2c6401d5705/vae/flux2-vae.safetensors'; Bytes = 336211292; Sha256 = '868fe7b343cc8f3a19dbcfcafbc3d5f888802be3f89bd81b65b3621a066ce8f3' }
    # set 'pixal3d' - single-image path (int8) and multi-view path (int8)
    @{ Sets = @('pixal3d'); Rel = 'diffusion_models\pixal3d_int8_convrot.safetensors'; Path = 'Comfy-Org/Pixal3D/resolve/18e1dedea2294d98e81a74897e6e760fb268ac07/diffusion_models/pixal3d_int8_convrot.safetensors'; Bytes = 5584555824; Sha256 = '4621eac3b715484f79303c7152af641fe0b2b14f4d0e3d394fd6922d00f955ec' }
    @{ Sets = @('pixal3d'); Rel = 'diffusion_models\pixal3d_multiview_int8_convrot.safetensors'; Path = 'Comfy-Org/Pixal3D/resolve/18e1dedea2294d98e81a74897e6e760fb268ac07/diffusion_models/pixal3d_multiview_int8_convrot.safetensors'; Bytes = 5584555824; Sha256 = '6b1eb3328930d921d3b57508d9c46cceec1c174dcedeebc14f176ab67d49f477' }
    @{ Sets = @('pixal3d'); Rel = 'clip_vision\dino_v3_L_naf_fp32.safetensors'; Path = 'Comfy-Org/Pixal3D/resolve/18e1dedea2294d98e81a74897e6e760fb268ac07/clip_vision/dino_v3_L_naf_fp32.safetensors'; Bytes = 1215214176; Sha256 = '4ad2ec4e0879a5b5b04cd97325cc37da954a7b6edca5170b86510f17f2b2290f' }
    @{ Sets = @('pixal3d'); Rel = 'vae\trellis_2_shape_vae_bf16.safetensors'; Path = 'Comfy-Org/Pixal3D/resolve/18e1dedea2294d98e81a74897e6e760fb268ac07/vae/trellis_2_shape_vae_bf16.safetensors'; Bytes = 1095844024; Sha256 = 'de0cb4949a76c59ee5c091a995a69bcc8c51d5aeda939f0c641a50d2a72341f4' }
    @{ Sets = @('pixal3d'); Rel = 'vae\trellis_2_texture_vae_bf16.safetensors'; Path = 'Comfy-Org/Pixal3D/resolve/18e1dedea2294d98e81a74897e6e760fb268ac07/vae/trellis_2_texture_vae_bf16.safetensors'; Bytes = 948461364; Sha256 = '714e5ebf094a610e12a8e3b5175c18a62f37f6ea4218acb6073644456b73ab0e' }
    # used by the image-to-model workflow (MoGe depth/FOV)
    @{ Sets = @('pixal3d'); Rel = 'geometry_estimation\moge_2_vitl_normal_fp16.safetensors'; Path = 'Comfy-Org/MoGe/resolve/1484985258ba7ef45c314144fcf0e90924ffbf44/geometry_estimation/moge_2_vitl_normal_fp16.safetensors'; Bytes = 661859924; Sha256 = 'cb1a692d03235671e959e81360d7b4d9f44aefadb1f852d6ca6aa17799d5e31f' }
    # shared by both stacks
    @{ Sets = @('idol', 'pixal3d'); Rel = 'background_removal\birefnet.safetensors'; Path = 'Comfy-Org/BiRefNet/resolve/884af709e9b795d89dafbf97f29c8d6a2386f5c6/background_removal/birefnet.safetensors'; Bytes = 444473596; Sha256 = '9ab37426bf4de0567af6b5d21b16151357149139362e6e8992021b8ce356a154' }
    # set 'trellis2' - stock TRELLIS.2 path used by the image-to-model switch
    @{ Sets = @('trellis2'); Rel = 'diffusion_models\trellis_2_int8_convrot.safetensors'; Path = 'Comfy-Org/TRELLIS.2/resolve/430a9d09b2416687018c8fe8edced2ad4858a439/diffusion_models/trellis_2_int8_convrot.safetensors'; Bytes = 5253048192; Sha256 = 'd01952ad137213f6a868f86b6b877026276f84af5eec23069217475a0bad3a31' }
)
# sets are cumulative: idol = idol files, pixal3d = pixal3d files, all = idol+pixal3d
$sets = @{
    idol     = @('idol')
    pixal3d  = @('pixal3d')
    trellis2 = @('pixal3d', 'trellis2')   # trellis2 reuse: same VAE/CLIP/MoGe stack
    all      = @('idol', 'pixal3d')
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
    Write-Host "see docs/3D-MODELS.md for which set you actually want."
    exit 0
}
if ($attention -gt 0) { Write-Host "$attention file(s) need attention (see warnings)."; exit 1 }
Write-Host 'done. Open the matching presets/3d/*.json workflow in ComfyUI and check the notes.'
exit 0

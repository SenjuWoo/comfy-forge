# Installs the song-model weights (ACE Music V1 Flash, ACE-Step 1.5) that the music
# workflows in presets/music/ load.
# Nothing is downloaded without a real run; -WhatIf prints the exact list first.
#
#   powershell -ExecutionPolicy Bypass -File TOOLS/Install-MusicModels.ps1 -WhatIf
#   powershell -ExecutionPolicy Bypass -File TOOLS/Install-MusicModels.ps1 -Set flash        # one 6.9 GB file (default, newest)
#   powershell -ExecutionPolicy Bypass -File TOOLS/Install-MusicModels.ps1 -Set aio          # one 9.3 GB file (ACE-Step 1.5 turbo)
#   powershell -ExecutionPolicy Bypass -File TOOLS/Install-MusicModels.ps1 -Set turbo        # split files, 0.6B + 1.7B encoders
#   powershell -ExecutionPolicy Bypass -File TOOLS/Install-MusicModels.ps1 -Set xl-sft       # best quality, needs the 4B encoder
#
# Source: Hugging Face Comfy-Org/ACE-Step-1.5 (apache-2.0 per the model card; the
# repo was called ace_step_1.5_ComfyUI_files, and the old name still redirects).
# The default -BaseUrl is pinned to one commit (resolve/<commit>, not the moving
# resolve/main). Every file carries the byte count and SHA-256 Hugging Face
# publishes for it (the LFS object id). A download is staged beside the
# destination, checked against both, and only then moved into place; a file that
# does not verify is never published. The shared transaction (model-install-lib.ps1)
# resumes a partial download, drops a partial the server cannot resume (curl exit
# 33) and starts from zero once, and keeps any file it replaces as
# <name>.replaced-<time>.
#
# A file already present at the published size is kept as it is ("have", not
# re-hashed: hashing 50 GB on every run is the cost this avoids). -Force runs a
# present file through the transaction: it is hashed, left alone when it
# verifies, and replaced by a verified download when it does not.
#
# A CDN connection can get stuck far below the line speed. One that stays under
# -MinSpeedMB (default 5) for -SlowSeconds (default 30) is dropped and the download
# resumes on a new connection, up to -Reconnects (default 5) times; the last try has
# no floor, so a slow line still finishes. -MinSpeedMB 0 turns this off.
#
# COMFY_FORGE_WEIGHTS_OVERRIDE may name a JSON list of {rel, path, bytes, sha256}
# rows that replace the built-in rows with the same rel (a mirror that serves
# other files, and the tests). The hash check still applies to what is served.
#
# Sets (cumulative files are shared, never downloaded twice):
#   flash     checkpoints/ace_music_v1_flash_int8_convrot.safetensors (Comfy-Org/ACE-Music-V1-Flash,
#             its own commit-pinned source; a -BaseUrl mirror serves it too)
#   aio       checkpoints/ace_step_1.5_turbo_aio.safetensors
#   turbo     turbo diffusion model + qwen 0.6B + qwen 1.7B + VAE
#   turbo-4b  turbo diffusion model + qwen 0.6B + qwen 4B + VAE
#   xl-turbo  XL turbo + qwen 0.6B + qwen 4B + VAE
#   xl-sft    XL SFT   + qwen 0.6B + qwen 4B + VAE
#   xl-base   XL base  + qwen 0.6B + qwen 4B + VAE
#   all       everything above
[CmdletBinding()]
param(
    [ValidateSet('flash', 'aio', 'turbo', 'turbo-4b', 'xl-turbo', 'xl-sft', 'xl-base', 'all')]
    [string]$Set = 'flash',
    # Explicit ComfyUI root (the folder that holds models/).
    [string]$ComfyRoot,
    # Explicit SwarmUI root; its dlbackend\comfy\ComfyUI is used.
    [string]$SwarmRoot,
    [switch]$WhatIf,
    [switch]$Force,
    # Reconnect when a connection stays below this many MB/s for -SlowSeconds (0 = never).
    [double]$MinSpeedMB = 5,
    # How many times to reconnect before the final attempt, which has no floor.
    [int]$Reconnects = 5,
    # How long a connection may stay under -MinSpeedMB before it is dropped.
    [int]$SlowSeconds = 30,
    # Download source; a mirror with the same layout works. Tests point it at a local stub.
    # Pinned: Comfy-Org/ACE-Step-1.5 at commit 371bb16 (read from the Hugging Face API, 2026-12-03).
    [string]$BaseUrl = 'https://huggingface.co/Comfy-Org/ACE-Step-1.5/resolve/371bb1680f8c88d8c1083f6ffb6330d3d55bff76'
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$HF = $BaseUrl.TrimEnd('/')
# name = destination under models/ ; value = repo path, published size in bytes and SHA-256
$catalog = [ordered]@{
    'flash.ckpt'    = @{ Rel = 'checkpoints\ace_music_v1_flash_int8_convrot.safetensors';  Repo = 'checkpoints/ace_music_v1_flash_int8_convrot.safetensors';               Bytes = 6916029163; Sha256 = '488199ccb20e60b094a89b4f0a1e3a1d490a474e82eafe81ccb7c8baaa7fa71f'; Base = 'https://huggingface.co/Comfy-Org/ACE-Music-V1-Flash/resolve/2af5ac7828712fb1cffb6aece3b57726e5cb9e3d' }
    'aio.ckpt'      = @{ Rel = 'checkpoints\ace_step_1.5_turbo_aio.safetensors';           Repo = 'checkpoints/ace_step_1.5_turbo_aio.safetensors';                       Bytes = 10025478736; Sha256 = '67b0f43aa5c51c840bd0228e6a935d8ff416ec87e5df2fc0637da17a561252bc' }
    'unet.turbo'    = @{ Rel = 'diffusion_models\acestep_v1.5_turbo.safetensors';          Repo = 'split_files/diffusion_models/acestep_v1.5_turbo.safetensors';          Bytes = 4787825604; Sha256 = '3f6e0797fad420a39bd33979eb6e840e30989e34a3794e843d23b60ec6e422d7' }
    'unet.xlturbo'  = @{ Rel = 'diffusion_models\acestep_v1.5_xl_turbo_bf16.safetensors';  Repo = 'split_files/diffusion_models/acestep_v1.5_xl_turbo_bf16.safetensors';  Bytes = 9974719892; Sha256 = '86a1afb0a1f711f0e3304ff65d874df3ae6783db683dcf982513fb9b6d14ae71' }
    'unet.xlsft'    = @{ Rel = 'diffusion_models\acestep_v1.5_xl_sft_bf16.safetensors';    Repo = 'split_files/diffusion_models/acestep_v1.5_xl_sft_bf16.safetensors';    Bytes = 9974719930; Sha256 = '3c05ae268353b3540fb1fd7db4fd77ffbda9802ec641b624e15648e030ecf3ce' }
    'unet.xlbase'   = @{ Rel = 'diffusion_models\acestep_v1.5_xl_base_bf16.safetensors';   Repo = 'split_files/diffusion_models/acestep_v1.5_xl_base_bf16.safetensors';   Bytes = 9974719930; Sha256 = '56bf816fc9a69a5f45635e867b2ad742e1e648eb51fadb7d124cb8332d2e0940' }
    'clip.06'       = @{ Rel = 'text_encoders\qwen_0.6b_ace15.safetensors';                Repo = 'split_files/text_encoders/qwen_0.6b_ace15.safetensors';                Bytes = 1191588248; Sha256 = 'fd4590c82153b8ddb67e15a2e7aaa8afa8b83a858c8a9b82a4831063156aa7a7' }
    'clip.17'       = @{ Rel = 'text_encoders\qwen_1.7b_ace15.safetensors';                Repo = 'split_files/text_encoders/qwen_1.7b_ace15.safetensors';                Bytes = 3708523360; Sha256 = 'ed63e9247d1f55f3ace04fa11e95b085fc82d459c82c5626f0b2e37b91ebd710' }
    'clip.4b'       = @{ Rel = 'text_encoders\qwen_4b_ace15.safetensors';                  Repo = 'split_files/text_encoders/qwen_4b_ace15.safetensors';                  Bytes = 8379154232; Sha256 = 'ffe5ffb855086c2ab55e467e9859fb01894781020a0376484dd19de166b79873' }
    'vae'           = @{ Rel = 'vae\ace_1.5_vae.safetensors';                              Repo = 'split_files/vae/ace_1.5_vae.safetensors';                              Bytes = 337431732; Sha256 = '6de92e3a862acd287e08b024ac90f0783a8635451b728721a33ff03565bcb2bb' }
}
$sets = @{
    'flash'    = @('flash.ckpt')
    'aio'      = @('aio.ckpt')
    'turbo'    = @('unet.turbo', 'clip.06', 'clip.17', 'vae')
    'turbo-4b' = @('unet.turbo', 'clip.06', 'clip.4b', 'vae')
    'xl-turbo' = @('unet.xlturbo', 'clip.06', 'clip.4b', 'vae')
    'xl-sft'   = @('unet.xlsft', 'clip.06', 'clip.4b', 'vae')
    'xl-base'  = @('unet.xlbase', 'clip.06', 'clip.4b', 'vae')
    'all'      = @($catalog.Keys)
}
$wanted = @($sets[$Set] | Select-Object -Unique)

. (Join-Path $PSScriptRoot 'comfy-root-lib.ps1')
. (Join-Path $PSScriptRoot 'model-install-lib.ps1')

try { $override = Get-WeightOverride } catch {
    Write-Host ('error  ' + $_.Exception.Message) -ForegroundColor Red
    exit 1
}

$total = 0L
foreach ($k in $wanted) { $total += (Resolve-WeightRow $catalog[$k] $override).Bytes }

$root = Resolve-ComfyModelsRoot $ComfyRoot $SwarmRoot
if (-not $root) {
    Write-Host 'error  Could not locate a ComfyUI root with a models/ directory.' -ForegroundColor Red
    Write-Host '       Pass -ComfyRoot <path> (standalone) or -SwarmRoot <path> (SwarmUI install).'
    exit 1
}
Write-Host "ComfyUI root: $root"
Write-Host ("set {0}: {1} file(s), {2:n2} GB if none are present" -f $Set, $wanted.Count, ($total / 1GB))
Write-Host ''

$missing = 0
foreach ($k in $wanted) {
    $item = Resolve-WeightRow $catalog[$k] $override
    $dest = [IO.Path]::Combine($root, 'models', $item.Rel)
    if ((Test-Path -LiteralPath $dest) -and -not $Force) {
        $have = (Get-Item -LiteralPath $dest).Length
        if ($have -eq $item.Bytes) { Write-Host ("have  {0}" -f $item.Rel); continue }
        # Never overwrite a file this script cannot prove is its own.
        Write-Host ("warn  {0} exists with {1:n0} bytes, expected {2:n0}; left alone (use -Force to replace, the old file is kept as .replaced-*)" -f $item.Rel, $have, $item.Bytes) -ForegroundColor Yellow
        $missing++
        continue
    }
    if ($WhatIf) { Write-Host ("would get {0} ({1:n2} GB)" -f $item.Rel, ($item.Bytes / 1GB)); continue }

    Write-Host ("get   {0} ({1:n2} GB)" -f $item.Rel, ($item.Bytes / 1GB))
    # A CDN connection can settle at a small fraction of the line speed and stay
    # there for the whole file (seen: 1.9 MB/s on a link a fresh connection ran at
    # 64 MB/s). The transaction drops a connection that stays under -MinSpeedMB for
    # -SlowSeconds and resumes on a new one; its own retries resume from the staged
    # partial, where curl's --retry would restart the file at byte 0 (measured with
    # a stub server).
    # A row with its own Base comes from another repo; an explicit -BaseUrl (a mirror, the
    # tests' stub) serves every row.
    $rowBase = if ($catalog[$k].Base -and -not $PSBoundParameters.ContainsKey('BaseUrl')) { $catalog[$k].Base } else { $HF }
    $r = Install-ModelFile -Destination $dest -Url ($rowBase + '/' + $item.Path) `
        -ExpectedBytes $item.Bytes -ExpectedSha256 $item.Sha256 `
        -MinSpeedMB $MinSpeedMB -SlowSeconds $SlowSeconds -Reconnects $Reconnects -ShowProgress `
        -AdoptPartial ($dest + '.part') -Log { param($m) Write-Host ('      ' + $m) }
    switch ($r.State) {
        'installed' { Write-Host ("  ok  {0:n0} bytes, SHA-256 verified" -f $item.Bytes) }
        'unchanged' { Write-Host ("have  {0} (already verified by SHA-256)" -f $item.Rel) }
        default {
            Write-Host ("error  {0}: {1} - re-run to resume" -f $item.Rel, $r.Message) -ForegroundColor Red
            exit 1
        }
    }
}

Write-Host ''
if ($WhatIf) { Write-Host 'above is -WhatIf only; nothing was downloaded.'; exit 0 }
if ($missing -gt 0) { Write-Host "$missing file(s) need attention (see warnings)."; exit 1 }
Write-Host 'done. Check with: python TOOLS/music.py check --variant <variant>'
exit 0

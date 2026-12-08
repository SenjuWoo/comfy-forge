# Installs the WD14 v3 image taggers used by TOOLS/anima_dataset.py.
# Weights are Apache-2.0 and land outside the repository, so nothing here is committed.
#
#   powershell -ExecutionPolicy Bypass -File TOOLS/Install-Tagger.ps1 -WhatIf     # what would be fetched
#   powershell -ExecutionPolicy Bypass -File TOOLS/Install-Tagger.ps1             # default: eva02 (best quality)
#   powershell -ExecutionPolicy Bypass -File TOOLS/Install-Tagger.ps1 -Name swinv2
#
# Integrity: every file is pinned to a Hugging Face commit (resolve/<commit>, not
# the moving resolve/main) with its byte count and SHA-256 (the LFS object id for
# model.onnx; selected_tags.csv hashed from the bytes at that commit). The download
# goes through the same transaction as the other installers (model-install-lib.ps1):
# staged beside the destination, resumed after a dropped connection, checked against
# both, and only then moved into place; a file it replaces is kept as
# <name>.replaced-<time>.
#
# The taggers folder belongs to comfy-forge. A file already present at the published
# size is kept ("have", not re-hashed); one with another size is fetched again.
# -Force runs a present file through the transaction: it is hashed, left alone when
# it verifies, replaced by a verified download when it does not.
#
# Exit codes: 0 done (or -WhatIf), 1 a download failed. A failure is one line naming
# the file and the reason, then the command to resume.
[CmdletBinding()]
param(
    [ValidateSet('eva02', 'swinv2', 'both')]
    [string]$Name = 'eva02',
    [switch]$Force,
    [switch]$WhatIf,
    # Reconnect when a connection stays below this many MB/s for -SlowSeconds (0 = never).
    [double]$MinSpeedMB = 5,
    [int]$Reconnects = 5,
    [int]$SlowSeconds = 30,
    # Download host; a mirror with the same <org>/<repo>/resolve/<commit>/<file>
    # layout works. Tests point it at a local stub.
    [string]$BaseUrl = 'https://huggingface.co'
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

# Commits read from the Hugging Face API (2026-12-08): wd-eva02-large-tagger-v3
# b25b82a (2024-07-28), wd-swinv2-tagger-v3 627aef9 (2024-03-16). Both repos ship the
# same selected_tags.csv (git blob a2a653a).
$csvBytes = 308468
$csvSha = '298633d94d0031d2081c0893f29c82eab7f0df00b08483ba8f29d1e979441217'
$taggers = [ordered]@{
    eva02  = @{ Repo = 'SmilingWolf/wd-eva02-large-tagger-v3'; Commit = 'b25b82a03f7282e41aa2f257a52c7583b710bd1c'
                Files = @(
                    @{ File = 'model.onnx'; Bytes = 1260435999; Sha256 = '9e768793060c7939b277ccb382783e8670e8a042d29d77aa736be0c8cc898bfc' }
                    @{ File = 'selected_tags.csv'; Bytes = $csvBytes; Sha256 = $csvSha }) }
    swinv2 = @{ Repo = 'SmilingWolf/wd-swinv2-tagger-v3'; Commit = '627aef95638667ddcaa3ac8ae625e88ea5b02f51'
                Files = @(
                    @{ File = 'model.onnx'; Bytes = 467460978; Sha256 = 'e6774bff34d43bd49f75a47db4ef217dce701c9847b546523eb85ff6dbba1db1' }
                    @{ File = 'selected_tags.csv'; Bytes = $csvBytes; Sha256 = $csvSha }) }
}

. (Join-Path $PSScriptRoot 'comfy-root-lib.ps1')
. (Join-Path $PSScriptRoot 'model-install-lib.ps1')

# The state folder every script shares; anima_dataset.py looks in the same place.
$root = if ($env:COMFY_KIT_TAGGER_DIR) { $env:COMFY_KIT_TAGGER_DIR } else { Join-Path (Get-ComfyForgeStateRoot) 'taggers' }
$targets = if ($Name -eq 'both') { @('eva02', 'swinv2') } else { @($Name) }
$hostUrl = $BaseUrl.TrimEnd('/')
$resume = 'powershell -ExecutionPolicy Bypass -File TOOLS/Install-Tagger.ps1 -Name ' + $Name

foreach ($key in $targets) {
    $t = $taggers[$key]
    $dir = Join-Path $root $t.Repo
    foreach ($f in $t.Files) {
        $rel = $t.Repo + '/' + $f.File
        $dest = Join-Path $dir $f.File
        if ((Test-Path -LiteralPath $dest -PathType Leaf) -and -not $Force) {
            $have = (Get-Item -LiteralPath $dest).Length
            if ($have -eq $f.Bytes) { Write-Host ("have {0} ({1:n0} bytes)" -f $rel, $have); continue }
            Write-Host ("bad  {0} is {1:n0} bytes, expected {2:n0}; fetching it again" -f $rel, $have, $f.Bytes)
        }
        if ($WhatIf) {
            Write-Host ("would get {0} ({1:n2} MB)" -f $rel, ($f.Bytes / 1MB))
            continue
        }
        $verb = if (Test-Path -LiteralPath $dest -PathType Leaf) { 'check' } else { 'get  ' }
        Write-Host ("{0} {1} ({2:n2} MB)" -f $verb, $rel, ($f.Bytes / 1MB))
        $url = '{0}/{1}/resolve/{2}/{3}' -f $hostUrl, $t.Repo, $t.Commit, $f.File
        $r = Install-ModelFile -Destination $dest -Url $url -ExpectedBytes $f.Bytes -ExpectedSha256 $f.Sha256 `
            -MinSpeedMB $MinSpeedMB -SlowSeconds $SlowSeconds -Reconnects $Reconnects -ShowProgress `
            -AdoptPartial ($dest + '.part') -Log { param($m) Write-Host ('      ' + $m) }
        switch ($r.State) {
            'installed' { Write-Host ("ok   {0} ({1:n0} bytes, SHA-256 verified)" -f $rel, $f.Bytes) }
            'unchanged' { Write-Host ("have {0} (already verified by SHA-256)" -f $rel) }
            default {
                Write-Host ("error  {0}: {1}" -f $rel, $r.Message) -ForegroundColor Red
                Write-Host ("resume: " + $resume)
                exit 1
            }
        }
    }
}

Write-Host ''
if ($WhatIf) {
    Write-Host 'above is -WhatIf only; nothing was downloaded.'
    exit 0
}
Write-Host "taggers in $root"
Write-Host "run: python TOOLS/anima_dataset.py --images <folder> --trigger <word> --concept `"<idea>`""
exit 0

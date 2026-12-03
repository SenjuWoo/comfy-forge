# Installs the WD14 v3 image taggers used by TOOLS/anima_dataset.py.
# Weights are Apache-2.0 and land outside the repository, so nothing here is committed.
#
#   powershell -ExecutionPolicy Bypass -File TOOLS/Install-Tagger.ps1            # default: eva02 (best quality)
#   powershell -ExecutionPolicy Bypass -File TOOLS/Install-Tagger.ps1 -Name swinv2
#
[CmdletBinding()]
param(
    [ValidateSet('eva02', 'swinv2', 'both')]
    [string]$Name = 'eva02',
    [switch]$Force
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$repos = @{
    eva02  = @{ repo = 'SmilingWolf/wd-eva02-large-tagger-v3'; size = 1260435999 }
    swinv2 = @{ repo = 'SmilingWolf/wd-swinv2-tagger-v3';      size = 467460978 }
}

$root = if ($env:COMFY_KIT_TAGGER_DIR) { $env:COMFY_KIT_TAGGER_DIR }
        else { . (Join-Path $PSScriptRoot 'comfy-root-lib.ps1'); Join-Path (Get-ComfyForgeStateRoot) 'taggers' }  # the state folder every script shares

$targets = if ($Name -eq 'both') { @('eva02', 'swinv2') } else { @($Name) }

function Test-TaggerFile([string]$File, [string]$Path, [long]$Expected) {
    # One check for a file already on disk and for a fresh download: '' when it is
    # usable, otherwise why not. model.onnx must have the published size and start like
    # an ONNX model (protobuf field 1, ir_version: byte 0x08); selected_tags.csv must be
    # at least 1000 bytes and start with the WD14 header. A truncated download, an HTML
    # error page saved under the name, or an empty file all fail here.
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return 'missing' }
    $size = (Get-Item -LiteralPath $Path).Length
    $head = New-Object byte[] 32
    $stream = [IO.File]::OpenRead($Path)
    try { $read = $stream.Read($head, 0, $head.Length) } finally { $stream.Dispose() }
    if ($File -eq 'model.onnx') {
        if ($size -ne $Expected) { return "$size bytes, expected $Expected - truncated or not the published file" }
        if ($read -lt 1 -or $head[0] -ne 0x08) { return 'does not start like an ONNX model' }
        return ''
    }
    if ($size -lt 1000) { return "$size bytes - too small for the tag list" }
    $skip = 0
    if ($read -ge 3 -and $head[0] -eq 0xEF -and $head[1] -eq 0xBB -and $head[2] -eq 0xBF) { $skip = 3 }  # UTF-8 BOM
    $text = [Text.Encoding]::ASCII.GetString($head, $skip, $read - $skip)
    if (-not $text.StartsWith('tag_id,name,category')) { return 'does not start with the tag_id,name,category header' }
    return ''
}

foreach ($key in $targets) {
    $repo = $repos[$key].repo
    $expected = $repos[$key].size
    $dir = Join-Path $root $repo
    New-Item -ItemType Directory -Path $dir -Force | Out-Null

    foreach ($file in @('model.onnx', 'selected_tags.csv')) {
        $dest = Join-Path $dir $file
        if ((Test-Path -LiteralPath $dest) -and -not $Force) {
            $why = Test-TaggerFile $file $dest $expected
            if (-not $why) {
                Write-Host "ok   $repo/$file already present ($((Get-Item -LiteralPath $dest).Length) bytes)"
                continue
            }
            Write-Host "bad  $repo/$file on disk $why; downloading it again"
        }
        $url = "https://huggingface.co/$repo/resolve/main/$file"
        Write-Host "get  $repo/$file"
        $tmp = "$dest.part"
        Invoke-WebRequest -Uri $url -OutFile $tmp -UseBasicParsing
        $size = (Get-Item -LiteralPath $tmp).Length
        $why = Test-TaggerFile $file $tmp $expected
        if ($why) {
            Remove-Item -LiteralPath $tmp -Force
            throw "$repo/$file download is wrong: $why"
        }
        Move-Item -LiteralPath $tmp -Destination $dest -Force
        Write-Host "ok   $repo/$file ($size bytes)"
    }
}

Write-Host ""
Write-Host "taggers in $root"
Write-Host "run: python TOOLS/anima_dataset.py --images <folder> --trigger <word> --concept `"<idea>`""

# Turn a comfy-forge 3D GLB into a game-ready mesh.
# Asset Forge owns the Blender decimate and the texture cap. This script only
# finds that repo and copies the primary GLB back. A .spz splat is not a mesh.
# The budgets are Asset Forge's own table, read from the installed copy: this script
# keeps no list. The default, game, is Roblox's 20,000-triangle mesh limit. With Asset
# Forge 0.30.0 or newer a -Tris or -Texture over the budget is your own number and is used
# as given, and -Budget full keeps everything; an older one refuses or cuts it.
#
#   powershell -ExecutionPolicy Bypass -File TOOLS\game-ready.ps1 -Input model.glb
#   powershell -ExecutionPolicy Bypass -File TOOLS\game-ready.ps1 -Input model.glb -Budget character -Tris 60000
#   powershell -ExecutionPolicy Bypass -File TOOLS\game-ready.ps1 -Check -Budget hero     # is this budget usable? no model needed
#
# Exit 0 done, 1 failed (or no Asset Forge), 2 a budget, -Tris or -Texture Asset Forge refuses.

[CmdletBinding()]
param(
  [Alias('Input')]
  [string]$InputPath,
  [string]$Budget = 'game',
  [int]$Tris = 0,
  [int]$Texture = 0,
  [string]$Out,
  [switch]$DryRun,
  [switch]$Check
)

$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'comfy-root-lib.ps1')   # Resolve-AssetForgeRoot, shared with image-stack.ps1

function Fail([string]$Message, [string]$Example = 'TOOLS\game-ready.ps1 -Input out\3d\model.glb -Budget game') {
  # One line that names the problem and a call that works, not a PowerShell error record.
  Write-Host "error  $Message"
  Write-Host "       example: $Example"
  exit 1
}

if (-not $Check) {
  if (-not $InputPath) { Fail '-Input names the .glb to work on' }
  if (-not (Test-Path -LiteralPath $InputPath)) { Fail "input not found: $InputPath" }
  $item = Get-Item -LiteralPath $InputPath
  if ($item.Extension -notmatch '^\.glb$') {
    Fail "mesh-gameready takes a .glb. A .spz stays a preview; pass the Idol .glb. Got $($item.Extension)"
  }
  $full = $item.FullName
  if (-not $Out) {
    $Out = Join-Path $item.DirectoryName ($item.BaseName + '-gameready.glb')
  }
}

$forge = Resolve-AssetForgeRoot (Split-Path -Parent $PSScriptRoot)
if (-not $forge) { Fail 'Asset Forge with mesh-gameready was not found beside this folder. Install it there, or set ASSETFORGE_ROOT to its folder (the one that holds src\assetforge).' }
$py = Join-Path $forge '.venv\Scripts\python.exe'
if (-not (Test-Path -LiteralPath $py)) { $py = 'python' }
$env:PYTHONPATH = (Join-Path $forge 'src') + [IO.Path]::PathSeparator + $env:PYTHONPATH

# Asset Forge answers for the budget: its table, its refusals, its texture limit.
$probe = @'
import sys
from assetforge.gameready import resolve_budget
name, tris, texture = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
try:
    target, size, cap = resolve_budget(name, tris, texture)
except ValueError as e:
    print(e)
    sys.exit(2)
size_text = 'textures up to %d' % size if size else 'textures keep their size'
if cap:
    print('cap %d triangles; Blender is asked for %d; %s. A result over the cap fails.' % (cap, target, size_text))
elif target:
    print('cap none: your %d triangles replace budget %s; %s.' % (target, name, size_text))
else:
    print('cap none: every triangle is kept; %s.' % size_text)
if texture and size < texture:
    print('WARN -Texture %d is over what budget %s allows in this Asset Forge; it uses %d (0.30.0 or newer takes your number)' % (texture, name, size))
'@
$capLines = @(($probe | & $py - $Budget $Tris $Texture) | ForEach-Object { "$_" })
if ($LASTEXITCODE -eq 2) {
  Write-Host "error  $($capLines -join ' ')"
  Write-Host '       example: TOOLS\game-ready.ps1 -Input out\3d\model.glb -Budget game'
  exit 2
}
if ($LASTEXITCODE -ne 0) { Fail "Asset Forge at $forge could not be asked for its budgets" }
$capLines | ForEach-Object { Write-Host $_ }
if ($Check) { exit 0 }

$project = Join-Path (Split-Path -Parent $PSScriptRoot) 'out\gameready'
New-Item -ItemType Directory -Force -Path $project | Out-Null

$forgeArgs = @(
  '-m', 'assetforge', 'run', 'mesh-gameready',
  '--input', "mesh=$full",
  '--set', "budget=$Budget",
  '--set', "tris=$Tris",
  '--set', "texture=$Texture",
  '--json'
)
if ($DryRun) { $forgeArgs += '--dry-run' }

Push-Location -LiteralPath $project
try {
  if (-not (Test-Path -LiteralPath (Join-Path $project 'assetforge.json'))) {
    & $py -m assetforge init $project --name gameready
    if ($LASTEXITCODE -ne 0) { Fail "assetforge init failed in $project (exit $LASTEXITCODE)" }
  }
  $raw = & $py @forgeArgs
  $code = $LASTEXITCODE
} finally {
  Pop-Location
}

if ($raw -is [System.Array]) { $text = $raw -join "`n" } else { $text = [string]$raw }
if ($code -ne 0) {
  if ($text) { Write-Host $text }
  exit $code
}
$report = $text | ConvertFrom-Json
if ($DryRun) {
  Write-Host $text
  exit 0
}
$rel = [string]$report.asset.primary.mesh
if (-not $rel) { Fail 'Asset Forge finished without a primary mesh; its job record is under out\gameready\.assetforge\jobs' }
$produced = Join-Path $project ($rel -replace '/', '\')
if (-not (Test-Path -LiteralPath $produced)) { Fail "Asset Forge reported $produced, but that file is not there" }
Copy-Item -LiteralPath $produced -Destination $Out -Force
$Out = (Get-Item -LiteralPath $Out).FullName
Write-Host "wrote $Out"
foreach ($step in $report.job.steps) {
  Write-Host ("{0} {1} {2}" -f $step.status, $step.name, $step.detail)
}

# The checks above measure the file. Whether it looks right from every side takes eyes, so
# say how to look, and how to answer the look check when this Asset Forge left one open.
Write-Host ('look   assetforge look "{0}" --views q34,front,side,back,q34back,top,bottom' -f $Out)
Write-Host ('look   eyeproof model "{0}"' -f $Out)
$asset = [string]$report.asset.id
if ($asset) {
  $open = @()
  Push-Location -LiteralPath $project
  $ErrorActionPreference = 'Continue'   # 5.1 turns a native stderr line into an exception otherwise
  try {
    $answer = (& $py -m assetforge review $asset --json 2>$null) -join "`n"
    if ($LASTEXITCODE -eq 0) { $open = @(($answer | ConvertFrom-Json).open | Where-Object { $_ }) }
  } catch { $open = @() } finally {
    $ErrorActionPreference = 'Stop'
    Pop-Location
  }
  if ($open.Count) {
    Write-Host ('record assetforge review {0} --verdict pass --by NAME --note "what you saw"' -f $asset)
    Write-Host "       run it in $project; use --verdict fail when a side is wrong"
  }
}
exit 0

# Turn a comfy-forge 3D GLB into a game-ready mesh.
# Asset Forge owns the Blender decimate and the texture cap. This script only
# finds that repo and copies the primary GLB back. A .spz splat is not a mesh.
# Default budget game fails above 20000 triangles. A 700000 sculpt does not ship.
#
#   powershell -ExecutionPolicy Bypass -File TOOLS\game-ready.ps1 -Input model.glb
#   powershell -ExecutionPolicy Bypass -File TOOLS\game-ready.ps1 -Input model.glb -Budget hero
#   powershell -ExecutionPolicy Bypass -File TOOLS\game-ready.ps1 -Input model.glb -Budget accessory

[CmdletBinding()]
param(
  [Parameter(Mandatory = $true)]
  [Alias('Input')]
  [string]$InputPath,
  [ValidateSet('game', 'hero', 'accessory')]
  [string]$Budget = 'game',
  [int]$Tris = 0,
  [int]$Texture = 0,
  [string]$Out,
  [switch]$DryRun
)

$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'comfy-root-lib.ps1')   # Resolve-AssetForgeRoot, shared with image-stack.ps1

function Fail([string]$Message, [string]$Example = 'TOOLS\game-ready.ps1 -Input out\3d\model.glb -Budget game') {
  # One line that names the problem and a call that works, not a PowerShell error record.
  Write-Host "error  $Message"
  Write-Host "       example: $Example"
  exit 1
}

if (-not (Test-Path -LiteralPath $InputPath)) { Fail "input not found: $InputPath" }
$item = Get-Item -LiteralPath $InputPath
if ($item.Extension -notmatch '^\.glb$') {
  Fail "mesh-gameready takes a .glb. A .spz stays a preview; pass the Idol .glb. Got $($item.Extension)"
}
$full = $item.FullName
if (-not $Out) {
  $Out = Join-Path $item.DirectoryName ($item.BaseName + '-gameready.glb')
}

$forge = Resolve-AssetForgeRoot (Split-Path -Parent $PSScriptRoot)
if (-not $forge) { Fail 'Asset Forge with mesh-gameready was not found beside this folder. Install it there, or set ASSETFORGE_ROOT to its folder (the one that holds src\assetforge).' }
$repo = Split-Path -Parent $PSScriptRoot
$project = Join-Path $repo 'out\gameready'
New-Item -ItemType Directory -Force -Path $project | Out-Null

$py = Join-Path $forge '.venv\Scripts\python.exe'
if (-not (Test-Path -LiteralPath $py)) { $py = 'python' }
$env:PYTHONPATH = (Join-Path $forge 'src') + [IO.Path]::PathSeparator + $env:PYTHONPATH

$capLine = & $py -c "from assetforge.gameready import resolve_budget; t, tex, cap = resolve_budget('$Budget', $Tris, $Texture); print('cap %d triangles; Blender is asked for %d; texture %d. A result over the cap fails.' % (cap, t, tex))"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
Write-Host $capLine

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
Write-Host "wrote $Out"
foreach ($step in $report.job.steps) {
  Write-Host ("{0} {1} {2}" -f $step.status, $step.name, $step.detail)
}

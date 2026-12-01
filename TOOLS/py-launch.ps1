# One launcher body for the Python tools (music.ps1, model3d.ps1, dataset.ps1).
# Dot-sourced; those three keep no param block on purpose, because a PowerShell
# script with parameters binds --out, --mode, --seed and --format to them and
# swallows the Python tool's own flags.
#
#   . (Join-Path $PSScriptRoot 'py-launch.ps1')
#   Invoke-ForgePython (Join-Path $PSScriptRoot 'music.py') $args

function Invoke-ForgePython([string]$Script, [object[]]$Forward) {
  $python = $null
  foreach ($name in @($env:COMFY_FORGE_PYTHON, 'python', 'python3', 'py')) {
    if (-not $name) { continue }
    $found = Get-Command $name -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($found) { $python = $found.Source; break }
  }
  if (-not $python) {
    Write-Host 'error  Python 3.10 or newer was not found. Install it, or set COMFY_FORGE_PYTHON to python.exe.' -ForegroundColor Red
    exit 3
  }
  $forward = @($Forward)
  if ($forward.Count -eq 0) { $forward = @('--help') }
  & $python $Script @forward
  exit $LASTEXITCODE
}

<#
.SYNOPSIS
  Tagged image folder in, verified training archive out.

.DESCRIPTION
  A launcher for TOOLS\anima_dataset.py that finds Python and passes every
  argument on untouched. It declares no parameters on purpose: a PowerShell
  script with a param block binds `--out` to -Out and `--mode` to -Model, which
  would silently swallow the dataset tool's own flags.

  Commands:
    inspect  --images <folder>            read-only report and the next command
    build    --images <folder> [...]      write the dataset (default command)
    validate <folder-or-zip>              check a finished dataset or archive

  Exit codes: 0 clean; 1 refused or failed (bad output folder or --zip target,
  resume settings, an archive that does not verify, an unexpected error); 2 a bad
  argument, an image left out for a problem, or validate FAIL. With --json every
  outcome ends stdout with one JSON document ("ok", and "error" when not ok).
  Arguments arrive as typed, empty ones (--trigger '') and embedded quotes included.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File TOOLS\dataset.ps1 inspect --images "D:\shots"
  powershell -ExecutionPolicy Bypass -File TOOLS\dataset.ps1 build --images "D:\shots" --mode convert --trigger mychar --zip mychar.zip
  powershell -ExecutionPolicy Bypass -File TOOLS\dataset.ps1 validate mychar.zip
#>
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'py-launch.ps1')
Invoke-ForgePython (Join-Path $PSScriptRoot 'anima_dataset.py') $args

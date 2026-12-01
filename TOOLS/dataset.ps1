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

  Exit codes: 0 clean, 1 archive does not match, 2 something was left out or failed.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File TOOLS\dataset.ps1 inspect --images "D:\shots"
  powershell -ExecutionPolicy Bypass -File TOOLS\dataset.ps1 build --images "D:\shots" --mode convert --trigger mychar --zip mychar.zip
  powershell -ExecutionPolicy Bypass -File TOOLS\dataset.ps1 validate mychar.zip
#>
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'py-launch.ps1')
Invoke-ForgePython (Join-Path $PSScriptRoot 'anima_dataset.py') $args

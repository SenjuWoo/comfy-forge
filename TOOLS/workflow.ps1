<#
.SYNOPSIS
  Run any ComfyUI workflow: launcher for TOOLS\workflow.py.

.DESCRIPTION
  Finds Python and passes every argument on untouched. It declares no parameters on
  purpose: a PowerShell param block would bind --out and --seed and swallow them.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File TOOLS\workflow.ps1 templates "image to video" --ready
  powershell -ExecutionPolicy Bypass -File TOOLS\workflow.ps1 run image_z_image_turbo --prompt "a red fox in snow" --out out
#>
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'py-launch.ps1')
Invoke-ForgePython (Join-Path $PSScriptRoot 'workflow.py') $args

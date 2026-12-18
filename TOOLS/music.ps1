<#
.SYNOPSIS
  Song generation (ACE Music V1 Flash, ACE-Step 1.5): launcher for TOOLS\music.py.

.DESCRIPTION
  Finds Python and passes every argument on untouched. It declares no parameters
  on purpose: a PowerShell script with a param block would bind --out, --format
  and --seed to its own parameters and swallow them (the same reason dataset.ps1
  exists).

  Commands:
    variants                          list the model variants and their files
    check    [--variant V|all]        is the backend ready (it finds SwarmUI's or ComfyUI's port)
    build    --tags "..." [--out f]   write the ComfyUI API graph, no backend
    generate --tags "..." [...]       render takes; each file gets a .json sidecar
    generate --from take.json [...]   render a take again, or vary it (--reseed, --duration ...)

  Exit codes: 0 done, 1 failed, 2 bad arguments, 3 no backend reachable.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File TOOLS\music.ps1 check --variant all
  powershell -ExecutionPolicy Bypass -File TOOLS\music.ps1 generate --tags "lo-fi hip hop, mellow rhodes, vinyl crackle" --instrumental --duration 90 --bpm 82 --key "A minor" --count 3
  powershell -ExecutionPolicy Bypass -File TOOLS\music.ps1 generate --variant xl-sft --tags "synthwave, female vocals" --lyrics-file song.txt --duration 180
#>
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'py-launch.ps1')
Invoke-ForgePython (Join-Path $PSScriptRoot 'music.py') $args

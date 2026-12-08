<#
.SYNOPSIS
  Face pose video and portrait-to-video: launcher for TOOLS\facevideo.py.

.DESCRIPTION
  Finds Python and passes every argument on untouched. It declares no parameters
  on purpose: a PowerShell script with a param block would bind --out, --name
  and --seed to its own parameters and swallow them (the same reason music.ps1
  exists).

  Commands:
    variants                             list the model variants and their files
    check    [--variant pose|video|all]  is the backend ready
    build    --mode pose|morph|video ... write the ComfyUI API graph, no backend
    pose     --image portrait.png        FaceFX template pose video (dots + overlay)
    morph    --image target.png --expression a.png [...]   keypose morph pose video
    video    --image portrait.png        Wan 2.2 VACE portrait-to-video

  Exit codes: 0 done, 1 failed, 2 bad arguments, 3 no backend reachable.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File TOOLS\facevideo.ps1 check --variant all
  powershell -ExecutionPolicy Bypass -File TOOLS\facevideo.ps1 pose --image portrait.png --template eyebrow_wave_wink --out out\facevideo
  powershell -ExecutionPolicy Bypass -File TOOLS\facevideo.ps1 video --image portrait.png --prompt "Close-up studio portrait, locked camera" --hint "playful rhythmic eyebrow wave with synced winks"
#>
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'py-launch.ps1')
Invoke-ForgePython (Join-Path $PSScriptRoot 'facevideo.py') $args

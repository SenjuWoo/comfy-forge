# Discovery shared by every comfy-forge script, so no two copies can drift apart:
# the ComfyUI folder that holds `models/` (Install-3DModels.ps1, Install-MusicModels.ps1),
# the usual standalone ComfyUI folders (also image-stack.ps1), the install record
# (COMFY_FORGE_STATE_DIR honoured everywhere), and the Asset Forge checkout that owns
# mesh-gameready (image-stack.ps1, game-ready.ps1).
#
# Order: -ComfyRoot, -SwarmRoot, the SwarmUI named in comfy-forge's install
# record, SWARMUI_ROOT, COMFYUI_ROOT, then the usual standalone folders.
# Never throws: a candidate on a drive that does not exist is simply not a match
# (Join-Path raised "Cannot find drive" for D:\ComfyUI on a machine with no D:).

function Test-ComfyModelsRoot([string]$Root) {
    if ([string]::IsNullOrWhiteSpace($Root)) { return $false }
    try { return (Test-Path -LiteralPath ([IO.Path]::Combine($Root, 'models')) -PathType Container) }
    catch { return $false }
}

function Get-InstallRecordPaths {
    # COMFY_FORGE_STATE_DIR moves the whole state folder for every script (the tests
    # and portable installs use it); otherwise the current place, then the old one.
    if ($env:COMFY_FORGE_STATE_DIR) { return @([IO.Path]::Combine($env:COMFY_FORGE_STATE_DIR, 'anima-swarmui.json')) }
    if (-not $env:LOCALAPPDATA) { return @() }
    return @([IO.Path]::Combine($env:LOCALAPPDATA, 'comfy-kit', 'anima-swarmui.json'),
               [IO.Path]::Combine($env:LOCALAPPDATA, 'Ultimate-AI-Starter-Bundle', 'anima-swarmui.json'))
}

function Get-ComfyCandidateRoots {
    # The usual standalone ComfyUI folders (portable, venv or plain checkout), in the
    # order they are tried. Callers test each one with a probe that cannot throw.
    return @([IO.Path]::Combine($HOME, 'ComfyUI'),
               [IO.Path]::Combine($HOME, 'Documents', 'ComfyUI'),
               [IO.Path]::Combine($HOME, 'ComfyUI_windows_portable', 'ComfyUI'),
               'C:\ComfyUI', 'C:\ComfyUI_windows_portable\ComfyUI', 'D:\ComfyUI')
}

function Resolve-AssetForgeRoot([string]$ComfyForgeRoot) {
    # The Asset Forge checkout that owns mesh-gameready: ASSETFORGE_ROOT, else an
    # `Asset-Forge` folder beside comfy-forge. $null when there is none.
    $beside = $null
    if ($ComfyForgeRoot) { $beside = [IO.Path]::Combine((Split-Path -Parent $ComfyForgeRoot), 'Asset-Forge') }
    foreach ($c in @($env:ASSETFORGE_ROOT, $beside)) {
        if (-not $c) { continue }
        try {
            if (Test-Path -LiteralPath ([IO.Path]::Combine($c, 'src', 'assetforge', 'data', 'recipes', 'mesh-gameready.json'))) {
                return (Resolve-Path -LiteralPath $c).Path
            }
        }
        catch { }
    }
    return $null
}

function Get-RecordedSwarmRoot {
    foreach ($state in @(Get-InstallRecordPaths)) {
        if (-not (Test-Path -LiteralPath $state)) { continue }
        try {
            foreach ($f in @((Get-Content -LiteralPath $state -Raw | ConvertFrom-Json).frontends)) {
                if ($f.kind -eq 'SwarmUI' -and $f.root -and (Test-Path -LiteralPath $f.root)) { return $f.root }
            }
        } catch { }
    }
    return $null
}

function Resolve-ComfyModelsRoot([string]$ComfyRoot, [string]$SwarmRoot) {
    if ($ComfyRoot) {
        # An explicit root is used or refused; it never falls through to a guess.
        if (Test-ComfyModelsRoot $ComfyRoot) { return (Resolve-Path -LiteralPath $ComfyRoot).Path }
        return $null
    }
    $swarms = @($SwarmRoot)
    if (-not $SwarmRoot) { $swarms = @((Get-RecordedSwarmRoot), $env:SWARMUI_ROOT) }
    foreach ($swarm in $swarms) {
        if (-not $swarm) { continue }
        $cand = [IO.Path]::Combine($swarm, 'dlbackend', 'comfy', 'ComfyUI')
        if (Test-ComfyModelsRoot $cand) { return $cand }
        if ($SwarmRoot) { return $null }
    }
    $candidates = @($env:COMFYUI_ROOT) + @(Get-ComfyCandidateRoots)
    foreach ($c in $candidates) {
        if (Test-ComfyModelsRoot $c) { return $c }
    }
    return $null
}

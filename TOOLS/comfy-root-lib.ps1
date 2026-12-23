# Discovery shared by every comfy-forge script, so no two copies can drift apart:
# the ComfyUI folder that holds `models/` (Install-3DModels.ps1, Install-MusicModels.ps1),
# the usual standalone ComfyUI folders (also image-stack.ps1), the state folder
# (Get-ComfyForgeStateRoot; COMFY_FORGE_STATE_DIR honoured everywhere), the install
# record and its UTF-8 reader (Read-ComfyForgeInstallRecord), and the Asset Forge
# checkout that owns mesh-gameready (image-stack.ps1, game-ready.ps1).
#
# Order: -ComfyRoot, -SwarmRoot, the SwarmUI named in comfy-forge's install
# record, SWARMUI_ROOT, COMFYUI_ROOT, then the usual standalone folders.
# Never throws: a candidate on a drive that does not exist is simply not a match
# (Join-Path raised "Cannot find drive" for D:\ComfyUI on a machine with no D:).

. (Join-Path $PSScriptRoot 'ps-env.ps1')

function Test-ComfyModelsRoot([string]$Root) {
    if ([string]::IsNullOrWhiteSpace($Root)) { return $false }
    try { return (Test-Path -LiteralPath ([IO.Path]::Combine($Root, 'models')) -PathType Container) }
    catch { return $false }
}

function Test-ComfyForgePackagedProcess {
    # True when this process runs with an MSIX package identity (a packaged host
    # app and the shells it starts). Such a process sees a NEW top-level folder it
    # creates under %LOCALAPPDATA% redirected into the package's private store,
    # invisible to a normal terminal. Any failure of the probe counts as "not
    # packaged". $script:ComfyForgeTestPackaged ($true/$false) overrides it for tests.
    if ($null -ne $script:ComfyForgeTestPackaged) { return [bool]$script:ComfyForgeTestPackaged }
    try {
        if (-not ('ComfyForge.PackageProbe' -as [type])) {
            Add-Type -ErrorAction Stop -Namespace ComfyForge -Name PackageProbe -MemberDefinition @'
[DllImport("kernel32.dll", CharSet = CharSet.Unicode)]
public static extern int GetCurrentPackageFullName(ref uint length, System.Text.StringBuilder name);
'@
        }
        $len = [uint32]0
        $rc = [ComfyForge.PackageProbe]::GetCurrentPackageFullName([ref]$len, $null)
        # 15700 = APPMODEL_ERROR_NO_PACKAGE. Anything else (122, buffer too small,
        # with a length) means a package identity exists.
        return ($rc -ne 15700)
    } catch { return $false }
}

function Get-ComfyForgeStateRoot {
    <#
      The comfy-forge state folder (install record, backend record, logs, tagger
      weights). One place, one order, used by every script:
        1. COMFY_FORGE_STATE_DIR when set;
        2. %LOCALAPPDATA%\comfy-kit when it exists;
        3. %USERPROFILE%\.comfy-kit when it exists;
        4. %USERPROFILE%\.comfy-kit when this process is packaged (MSIX), where a
           new %LOCALAPPDATA% folder would be redirected into the package;
        5. %LOCALAPPDATA%\comfy-kit.
      Creates nothing. -Packaged answers step 4 as "packaged" (tests).
    #>
    param([switch]$Packaged)
    if ($env:COMFY_FORGE_STATE_DIR) { return $env:COMFY_FORGE_STATE_DIR }
    $local = $null; $profileDir = $null
    if ($env:LOCALAPPDATA) { $local = [IO.Path]::Combine($env:LOCALAPPDATA, 'comfy-kit') }
    if ($env:USERPROFILE) { $profileDir = [IO.Path]::Combine($env:USERPROFILE, '.comfy-kit') }
    try { if ($local -and (Test-Path -LiteralPath $local -PathType Container)) { return $local } } catch { }
    try { if ($profileDir -and (Test-Path -LiteralPath $profileDir -PathType Container)) { return $profileDir } } catch { }
    if ($profileDir -and ($Packaged -or (Test-ComfyForgePackagedProcess))) { return $profileDir }
    if ($local) { return $local }
    if ($profileDir) { return $profileDir }
    # No LOCALAPPDATA and no USERPROFILE: the temp folder is the last writable place.
    return [IO.Path]::Combine([IO.Path]::GetTempPath(), 'comfy-kit')
}

function Read-ComfyForgeInstallRecord([string]$Path) {
    # The install record is written as UTF-8 without a BOM. Get-Content reads such
    # a file as the ANSI code page in PowerShell 5.1 and mangles a non-ASCII root,
    # so it is read as UTF-8 explicitly. $null when missing or unreadable.
    try {
        if (-not $Path -or -not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $null }
        return ([IO.File]::ReadAllText($Path, [Text.Encoding]::UTF8) | ConvertFrom-Json)
    } catch { return $null }
}

function Get-InstallRecordPaths {
    # COMFY_FORGE_STATE_DIR moves the whole state folder for every script (the tests
    # and portable installs use it); otherwise the state folder, then the old place.
    if ($env:COMFY_FORGE_STATE_DIR) { return @([IO.Path]::Combine($env:COMFY_FORGE_STATE_DIR, 'anima-swarmui.json')) }
    $paths = @([IO.Path]::Combine((Get-ComfyForgeStateRoot), 'anima-swarmui.json'))
    if ($env:LOCALAPPDATA) { $paths += [IO.Path]::Combine($env:LOCALAPPDATA, 'Ultimate-AI-Starter-Bundle', 'anima-swarmui.json') }
    return $paths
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
        $record = Read-ComfyForgeInstallRecord $state
        if ($null -eq $record) { continue }
        try {
            foreach ($f in @($record.frontends)) {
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

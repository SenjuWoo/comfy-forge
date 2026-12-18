<#
.SYNOPSIS
  Install the Anima max-generation stack into a detected SwarmUI and/or ComfyUI.
.DESCRIPTION
  Locates a SwarmUI install (a folder holding SwarmUI.sln plus Data\Backends.fds)
  and/or a ComfyUI install (a folder holding main.py plus comfy\samplers.py), then
  downloads the pinned Anima model files from anima-manifest.json into each
  frontend's model tree.

  A file already present with a matching SHA-256 is never re-downloaded, so a
  re-run costs nothing. "Present" means a file in the role's model folder, or a
  subfolder up to three levels below it, whose name is the manifest filename or
  one of its aliases (for example qwen_3_600m.safetensors for
  qwen_3_06b_base.safetensors) and whose size matches. A copy under another name
  is not recognised.

  Also copies the SwarmUI presets next to the install for import, and writes an
  installed-state record into the comfy-forge state folder: %LOCALAPPDATA%\comfy-kit,
  or %USERPROFILE%\.comfy-kit under a packaged (MSIX) host or where that folder
  already exists (-StateDir or COMFY_FORGE_STATE_DIR moves it; an older record
  under %LOCALAPPDATA%\Ultimate-AI-Starter-Bundle keeps being used where it exists).

  A quiet no-op when neither frontend is found, so it is safe to run from
  Ensure-Tools on machines that do not use a image front end.
.PARAMETER CheckOnly
  Report what would be downloaded; download nothing and write no state.
.PARAMETER IncludeOptional
  Also install the files the manifest marks optional.
.PARAMETER Offline
  Never download. Present files are still verified and the state is recorded;
  a missing file is reported as not downloaded, which is not a failure.
.PARAMETER Force
  Skip the "already present" search (the manifest name, its aliases and
  subfolders, trusted by the recorded hash) and run every file through the
  install transaction at its manifest name. With or without -Force, a file at the
  manifest name whose hash differs is kept as <name>.replaced-<time> and replaced
  by the verified download: these are the manifest's own files, and a mismatch is
  a damaged or outdated copy.
.PARAMETER SwarmUIRoot
  Use this SwarmUI install. It must hold SwarmUI.sln, Data\Backends.fds and
  Models; a folder without them is an error, never a silent fallback.
.PARAMETER ComfyUIRoot
  Use this standalone ComfyUI install. It must hold main.py, comfy\samplers.py
  and models; a folder without them is an error.
.PARAMETER SearchRoot
  Extra folders to look in (the folder itself and its subfolders named SwarmUI or
  ComfyUI, two levels deep). Never a drive-wide scan.
.PARAMETER Refresh
  Ignore the frontends recorded by the last run and search again.
.PARAMETER NoKnownRoots
  Skip the usual install folders (home, Desktop, Downloads, C:\ and D:\ AI
  folders) and search only -SearchRoot plus a SWARMUI_ROOT / COMFYUI_ROOT that
  passes the marker test.
.PARAMETER StateDir
  Where the run record lives (default: the comfy-forge state folder above).
#>
[CmdletBinding()]
param(
  [switch]$CheckOnly,
  [switch]$IncludeOptional,
  [switch]$Offline,
  [switch]$Force,
  [string]$SwarmUIRoot,
  [string]$ComfyUIRoot,
  [string[]]$SearchRoot,
  [switch]$Refresh,
  [switch]$NoKnownRoots,
  # Where the run record lives. Tests and portable installs use a temp dir so
  # they never overwrite the real %LOCALAPPDATA% record.
  [string]$StateDir
)

$ErrorActionPreference = 'Stop'

# --- helpers ---------------------------------------------------------------
# Prefer the pack's shared helpers when present; define minimal fallbacks so
# this script also works when copied out on its own.
$common = Join-Path $PSScriptRoot 'UABS-Common.ps1'
if (Test-Path -LiteralPath $common) {
  . $common
} else {
  function Write-UabsStep([string]$m)  { Write-Host ("==> " + $m) -ForegroundColor Cyan }
  function Write-UabsOk([string]$m)    { Write-Host ("  OK  " + $m) -ForegroundColor Green }
  function Write-UabsInfo([string]$m)  { Write-Host ("  ..  " + $m) -ForegroundColor DarkGray }
  function Write-UabsWarn([string]$m)  { Write-Host ("  !!  " + $m) -ForegroundColor Yellow }
  function Write-UabsBad([string]$m)   { Write-Host ("  XX  " + $m) -ForegroundColor Red }
  function Get-UabsStateRoot {
    if ($StateDir) { return $StateDir }
    # The override image-stack.ps1 and the weight installers honour too: `install`
    # runs this script without -StateDir, so it has to read the variable itself.
    if ($env:COMFY_FORGE_STATE_DIR) { return $env:COMFY_FORGE_STATE_DIR }
    # comfy-forge owns its own state; the folder comes from the one resolver in
    # comfy-root-lib.ps1. An existing record from the old bundle path keeps being
    # read there, so upgrades do not lose the model/download state.
    $own = Get-ComfyForgeStateRoot
    if ($env:LOCALAPPDATA) {
      $legacy = [IO.Path]::Combine($env:LOCALAPPDATA, 'Ultimate-AI-Starter-Bundle')
      if (-not (Test-Path -LiteralPath ([IO.Path]::Combine($own, 'anima-swarmui.json'))) -and
          (Test-Path -LiteralPath ([IO.Path]::Combine($legacy, 'anima-swarmui.json')))) { return $legacy }
    }
    return $own
  }
  function Test-UabsPathWithin {
    param([string]$Path, [string]$Root)
    if (-not $Path -or -not $Root) { return $false }
    try {
      $fullPath = [IO.Path]::GetFullPath($Path).TrimEnd('\')
      $fullRoot = [IO.Path]::GetFullPath($Root).TrimEnd('\')
      return $fullPath.Equals($fullRoot, [StringComparison]::OrdinalIgnoreCase) -or
        $fullPath.StartsWith($fullRoot + '\', [StringComparison]::OrdinalIgnoreCase)
    } catch { return $false }
  }
}

# Model installation transaction: shared with TESTS/Test-ModelInstall.ps1 so the
# tests exercise this code rather than a copy of it. The state folder resolver
# (Get-ComfyForgeStateRoot) is shared with every other comfy-forge script.
. (Join-Path $PSScriptRoot 'model-install-lib.ps1')
. (Join-Path $PSScriptRoot 'comfy-root-lib.ps1')

function Test-UabsSwarmUIRoot([string]$Path) {
  if ([string]::IsNullOrWhiteSpace($Path)) { return $false }
  return (Test-Path -LiteralPath (Join-Path $Path 'SwarmUI.sln') -PathType Leaf) -and
         (Test-Path -LiteralPath (Join-Path $Path 'Data\Backends.fds') -PathType Leaf) -and
         (Test-Path -LiteralPath (Join-Path $Path 'Models') -PathType Container)
}

function Test-UabsComfyUIRoot([string]$Path) {
  if ([string]::IsNullOrWhiteSpace($Path)) { return $false }
  return (Test-Path -LiteralPath (Join-Path $Path 'main.py') -PathType Leaf) -and
         (Test-Path -LiteralPath (Join-Path $Path 'comfy\samplers.py') -PathType Leaf) -and
         (Test-Path -LiteralPath (Join-Path $Path 'models') -PathType Container)
}

function Get-UabsSearchRoots {
  # Bounded list. The installer must never walk a whole drive; the last good
  # root is also cached in state, so discovery normally costs one Test-Path.
  $candidates = @($SearchRoot)
  if (-not $NoKnownRoots) { $candidates += @(
    (Join-Path $env:USERPROFILE 'SwarmUI'),
    (Join-Path $env:USERPROFILE 'ComfyUI'),
    (Join-Path $env:USERPROFILE 'Desktop\SwarmUI'),
    (Join-Path $env:USERPROFILE 'Desktop\ComfyUI'),
    (Join-Path $env:USERPROFILE 'Downloads\SwarmUI'),
    (Join-Path $env:USERPROFILE 'Downloads\ComfyUI'),
    (Join-Path $env:LOCALAPPDATA 'Programs\SwarmUI'),
    'C:\SwarmUI', 'C:\ComfyUI', 'C:\AI\SwarmUI', 'C:\AI\ComfyUI',
    'D:\SwarmUI', 'D:\ComfyUI', 'D:\AI\SwarmUI', 'D:\AI\ComfyUI',  # probed only if present. assumption-gate: ok
    # An install anywhere else is named once, not guessed: -SearchRoot, or these.
    $env:SWARMUI_ROOT, $env:COMFYUI_ROOT
  ) }
  $roots = @()
  foreach ($p in $candidates) {
    if ([string]::IsNullOrWhiteSpace($p)) { continue }
    if (-not (Test-Path -LiteralPath $p -PathType Container)) { continue }
    $full = [IO.Path]::GetFullPath($p)
    if ($roots -notcontains $full) { $roots += $full }
  }
  return @($roots)
}

function Get-UabsCachedFrontends {
  # The last successful run records where the frontends live; re-verify the
  # markers and skip discovery entirely when they still hold.
  $path = Join-Path (Get-UabsStateRoot) 'anima-swarmui.json'
  if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return $null }
  try { $state = [IO.File]::ReadAllText($path) | ConvertFrom-Json } catch { return $null }
  $swarm = @(); $comfy = @()
  foreach ($f in @($state.frontends)) {
    if (-not $f.root) { continue }
    if ($f.kind -eq 'SwarmUI' -and (Test-UabsSwarmUIRoot $f.root)) { $swarm += $f.root }
    if ($f.kind -eq 'ComfyUI' -and (Test-UabsComfyUIRoot $f.root)) { $comfy += $f.root }
  }
  if (-not $swarm.Count -and -not $comfy.Count) { return $null }

  return [pscustomobject]@{ SwarmUI = @($swarm); ComfyUI = @($comfy) }
}

function Find-UabsFrontendRoots {
  $swarm = @(); $comfy = @()

  # 1. Explicit overrides win.
  foreach ($scope in @('Process', 'User')) {
    $s = [Environment]::GetEnvironmentVariable('SWARMUI_ROOT', $scope)
    if ($s -and (Test-UabsSwarmUIRoot $s) -and $swarm -notcontains $s) { $swarm += $s }
    $c = [Environment]::GetEnvironmentVariable('COMFYUI_ROOT', $scope)
    if ($c -and (Test-UabsComfyUIRoot $c) -and $comfy -notcontains $c) { $comfy += $c }
  }

  # 2. Check each bounded root itself, then its depth-2 children by name.
  foreach ($root in @(Get-UabsSearchRoots)) {
    if ((Test-UabsSwarmUIRoot $root) -and $swarm -notcontains $root) { $swarm += $root }
    if ((Test-UabsComfyUIRoot $root) -and $comfy -notcontains $root) { $comfy += $root }
    try {
      $dirs = @(Get-ChildItem -LiteralPath $root -Directory -Recurse -Depth 2 -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -ieq 'SwarmUI' -or $_.Name -ieq 'ComfyUI' })
      foreach ($d in $dirs) {
        if ($d.Name -ieq 'SwarmUI') { if ((Test-UabsSwarmUIRoot $d.FullName) -and $swarm -notcontains $d.FullName) { $swarm += $d.FullName } }
        else { if ((Test-UabsComfyUIRoot $d.FullName) -and $comfy -notcontains $d.FullName) { $comfy += $d.FullName } }
      }
    } catch { }
  }

  # 3. A SwarmUI install owns an internal ComfyUI backend.
  foreach ($sroot in @($swarm)) {
    try {
      $inner = @(Get-ChildItem -LiteralPath $sroot -Directory -Recurse -Depth 4 -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -ieq 'ComfyUI' })
      foreach ($d in $inner) { if ((Test-UabsComfyUIRoot $d.FullName) -and $comfy -notcontains $d.FullName) { $comfy += $d.FullName } }
    } catch { }
  }

  # SwarmUI's own backend is not a second frontend: its model tree is shared,
  # so installing into both would duplicate multi-GB files.
  $standalone = @()
  foreach ($c in @($comfy)) {
    $nested = $false
    # Path containment, not a text prefix: X\SwarmUI-Comfy\ComfyUI is not inside X\SwarmUI.
    foreach ($s in @($swarm)) { if (Test-UabsPathWithin -Path $c -Root $s) { $nested = $true; break } }
    if (-not $nested) { $standalone += $c }
  }
  $comfy = @($standalone)
  return [pscustomobject]@{ SwarmUI = @($swarm); ComfyUI = @($comfy) }
}

function Get-UabsSwarmUIModelRoot([string]$SwarmRoot) {
  # SwarmUI's own layout comes from Data\Settings.fds; never guess it.
  $root = 'Models'; $sd = 'Stable-Diffusion'; $vae = 'VAE'; $clip = 'text_encoders'
  $settings = Join-Path $SwarmRoot 'Data\Settings.fds'
  if (Test-Path -LiteralPath $settings -PathType Leaf) {
    foreach ($line in [IO.File]::ReadAllLines($settings)) {
      $t = $line.Trim()
      if ($t.StartsWith('ModelRoot:'))       { $root = $t.Substring(10).Trim() }
      elseif ($t.StartsWith('SDModelFolder:'))   { $sd = $t.Substring(14).Trim() }
      elseif ($t.StartsWith('SDVAEFolder:'))     { $vae = $t.Substring(12).Trim() }
      elseif ($t.StartsWith('SDClipFolder:'))    { $clip = $t.Substring(13).Trim() }
    }
  }
  $root = ($root -split ';')[0].Trim()
  $sd = ($sd -split ';')[0].Trim()
  $vae = ($vae -split ';')[0].Trim()
  $clip = ($clip -split ';')[0].Trim()
  # [IO.Path]::Combine, not Join-Path: a ModelRoot on a drive that is not mounted
  # (a removed USB disk, an unmapped share) made Join-Path throw "Cannot find
  # drive" and abort the whole run. Such a tree is reported and skipped instead.
  try {
    if (-not [IO.Path]::IsPathRooted($root)) { $root = [IO.Path]::Combine($SwarmRoot, $root) }
    $qualifier = [IO.Path]::GetPathRoot($root)
    $reachable = $qualifier -and (Test-Path -LiteralPath $qualifier)
    return [pscustomobject]@{
      Diffusion = [IO.Path]::Combine($root, $sd, 'Anima')
      TextEncoder = [IO.Path]::Combine($root, $clip)
      VAE = [IO.Path]::Combine($root, $vae)
      Root = $root
      Reachable = [bool]$reachable
    }
  } catch {
    return [pscustomobject]@{ Diffusion = $null; TextEncoder = $null; VAE = $null; Root = $root; Reachable = $false }
  }
}

function Get-UabsComfyUIModelRoot([string]$ComfyRoot) {
  $models = Join-Path $ComfyRoot 'models'
  return [pscustomobject]@{
    Diffusion = (Join-Path $models 'diffusion_models')
    TextEncoder = (Join-Path $models 'text_encoders')
    VAE = (Join-Path $models 'vae')
  }
}

function Find-UabsExistingModelFile {
  param([string]$Dir, [string[]]$Names, [long]$Bytes)
  # Any file under the target directory, at any depth, with the same byte length.
  if (-not (Test-Path -LiteralPath $Dir -PathType Container)) { return $null }
  $hits = @(Get-ChildItem -LiteralPath $Dir -File -Recurse -Depth 3 -ErrorAction SilentlyContinue |
    Where-Object { $_.Length -eq $Bytes })
  foreach ($h in $hits) {
    if ($Names -contains $h.Name) { return $h.FullName }
  }
  return $null
}

function Find-UabsNamedModelFile {
  param([string]$Dir, [string[]]$Names)
  # A file of the manifest's name (or an alias) at any size: SwarmUI rewrites a
  # safetensors header when it stores its own metadata, which changes the length.
  if (-not (Test-Path -LiteralPath $Dir -PathType Container)) { return $null }
  $hit = Get-ChildItem -LiteralPath $Dir -File -Recurse -Depth 3 -ErrorAction SilentlyContinue |
    Where-Object { $Names -contains $_.Name } | Select-Object -First 1
  if ($hit) { return $hit.FullName }
  return $null
}

function Get-UabsTensorHash {
  param([string]$Path)
  # SHA-256 of a .safetensors file after its JSON header: the tensor bytes alone,
  # unchanged when SwarmUI re-saves the header with its metadata.
  $fs = [IO.File]::OpenRead($Path)
  try {
    $lenBytes = New-Object byte[] 8
    if ($fs.Read($lenBytes, 0, 8) -ne 8) { return $null }
    $headerLen = [BitConverter]::ToInt64($lenBytes, 0)
    if ($headerLen -le 0 -or $headerLen + 8 -gt $fs.Length) { return $null }
    [void]$fs.Seek(8 + $headerLen, [IO.SeekOrigin]::Begin)
    $sha = [Security.Cryptography.SHA256]::Create()
    try { return ([BitConverter]::ToString($sha.ComputeHash($fs)) -replace '-', '').ToLowerInvariant() }
    finally { $sha.Dispose() }
  } finally { $fs.Dispose() }
}

function Test-UabsFileHash {
  param([string]$Path, [string]$Sha256)
  if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $false }
  $actual = (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
  return ($actual -ieq ([string]$Sha256).ToLowerInvariant())
}

function Get-UabsPreviousFrontends {
  $path = Join-Path (Get-UabsStateRoot) 'anima-swarmui.json'
  if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return @() }
  try {
    $prev = [IO.File]::ReadAllText($path) | ConvertFrom-Json
    return @($prev.frontends | Where-Object { $_.root })
  } catch { return @() }
}

function Get-UabsVerifiedCache {
  # Hashing a 5.8 GB file on every Ensure-Tools pass is wasteful. A file whose
  # size and mtime still match a recorded verification is trusted; anything
  # else is re-hashed before use.
  $map = @{}
  $path = Join-Path (Get-UabsStateRoot) 'anima-swarmui.json'
  if (Test-Path -LiteralPath $path -PathType Leaf) {
    try {
      $state = [IO.File]::ReadAllText($path) | ConvertFrom-Json
      foreach ($p in $state.verified.PSObject.Properties) { $map[$p.Name] = $p.Value }
    } catch { }
  }
  return $map
}

function Test-UabsCachedHash {
  param([string]$Path, [string]$Sha256, [hashtable]$Cache)
  if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $false }
  $item = Get-Item -LiteralPath $Path
  $key = $item.FullName.ToLowerInvariant()
  if ($Cache.ContainsKey($key)) {
    $rec = $Cache[$key]
    if ([long]$rec.bytes -eq $item.Length -and ([string]$rec.sha256) -ieq $Sha256 -and
        ([string]$rec.mtime) -eq $item.LastWriteTimeUtc.ToString('o')) { return $true }
  }
  return $false
}

function Set-UabsCachedHash {
  param([string]$Path, [string]$Sha256, [hashtable]$Cache)
  if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return }
  $item = Get-Item -LiteralPath $Path
  $Cache[$item.FullName.ToLowerInvariant()] = [pscustomobject]@{
    bytes = $item.Length; mtime = $item.LastWriteTimeUtc.ToString('o'); sha256 = $Sha256
  }
}

function Install-UabsAnimaIntoFrontend {
  param([object]$ModelDirs, $Files, [hashtable]$Cache)
  $report = New-Object System.Collections.Generic.List[object]
  $failures = 0

  foreach ($entry in $Files) {
    $destDir = switch ($entry.role) {
      'diffusion_model' { $ModelDirs.Diffusion }
      'text_encoder'    { $ModelDirs.TextEncoder }
      'vae'             { $ModelDirs.VAE }
      default           { $null }
    }
    if (-not $destDir) { continue }
    $dest = [IO.Path]::Combine($destDir, [string]$entry.filename)
    $names = @($entry.filename) + @($entry.aliases)
    $row = [ordered]@{ role = $entry.role; file = $entry.filename; status = ''; path = $dest }

    $existing = $null
    if (-not $Force) {
      $existing = Find-UabsExistingModelFile -Dir $destDir -Names $names -Bytes ([long]$entry.bytes)
      $hashOk = $false
      if ($existing) {
        $cached = Test-UabsCachedHash -Path $existing -Sha256 ([string]$entry.sha256) -Cache $Cache
        $hashOk = $cached -or (Test-UabsFileHash -Path $existing -Sha256 ([string]$entry.sha256))
        # A hash that was recomputed and matched replaces whatever the cache held
        # (a stale mtime included); otherwise every later run hashes the
        # multi-GB file again.
        if ($hashOk -and -not $cached) {
          Set-UabsCachedHash -Path $existing -Sha256 ([string]$entry.sha256) -Cache $Cache
        }
      }
      if (-not $hashOk -and $entry.tensor_sha256) {
        # Not byte-identical: accept a copy whose tensors are the manifest's, the
        # header rewritten by SwarmUI's metadata (checked, never assumed).
        $named = Find-UabsNamedModelFile -Dir $destDir -Names $names
        if ($named) {
          $cached = Test-UabsCachedHash -Path $named -Sha256 ([string]$entry.sha256) -Cache $Cache
          if ($cached -or ((Get-UabsTensorHash -Path $named) -ieq [string]$entry.tensor_sha256)) {
            if (-not $cached) { Set-UabsCachedHash -Path $named -Sha256 ([string]$entry.sha256) -Cache $Cache }
            $row.status = 'already present (verified tensors; header rewritten by SwarmUI)'
            $row.path = $named
            $report.Add([pscustomobject]$row)
            Write-UabsInfo ($entry.filename + ' - already present, tensors verified (SwarmUI rewrote its header)')
            continue
          }
        }
      }
      if ($hashOk) {
        $row.status = 'already present (verified)'
        $row.path = $existing
        $report.Add([pscustomobject]$row)
        Write-UabsInfo ($entry.filename + ' - already present, verified')
        continue
      }
      if ($existing) {
        # Only a file at the manifest name is moved aside; an alias or a copy in a
        # subfolder is left where it is and the verified file is written beside it.
        $atDest = [string]::Equals([IO.Path]::GetFullPath($existing), [IO.Path]::GetFullPath($dest), [StringComparison]::OrdinalIgnoreCase)
        if ($atDest) { Write-UabsWarn ($entry.filename + ' present but hash differs; it will be kept as ' + $entry.filename + '.replaced-<time> and replaced.') }
        else { Write-UabsWarn ($entry.filename + ': ' + $existing + ' differs from the manifest; it is left alone and the verified file is written to ' + $dest) }
      }
    }
    # What is at the destination now, for the status text: nothing, or a file
    # that is not the manifest's (wrong size or wrong hash).
    $present = [bool]$existing -or (Test-Path -LiteralPath $dest -PathType Leaf)

    try {
      if ($CheckOnly) {
        $row.status = 'would download'
        if ($present) { Write-UabsInfo ($entry.filename + ' - would download (present, differs from the manifest)') }
        else { Write-UabsInfo ($entry.filename + ' - would download (missing)') }
      } elseif ($Offline) {
        $row.status = 'not downloaded (offline)'
        if ($present) { Write-UabsInfo ($entry.filename + ' - present but differs from the manifest; offline mode, not downloaded') }
        else { Write-UabsInfo ($entry.filename + ' - missing; offline mode, not downloaded') }
      } else {
        # One transaction: stage, verify, back up, publish, roll back on failure.
        $result = Install-ModelFile -Destination $dest -Url ([string]$entry.url) `
          -ExpectedBytes ([long]$entry.bytes) -ExpectedSha256 ([string]$entry.sha256) `
          -Log { param($m) Write-UabsInfo $m }
        if ($result.State -eq 'failed') { throw $result.Message }
        if ($result.State -eq 'unchanged') {
          # -Force on a file that already verifies: nothing was downloaded.
          $row.status = 'already present (verified)'
          Write-UabsInfo ($entry.filename + ' - already present, verified')
        } else {
          $row.status = 'installed and verified'
          Write-UabsOk ($entry.filename + ' - installed and verified')
        }
        Set-UabsCachedHash -Path $dest -Sha256 ([string]$entry.sha256) -Cache $Cache
      }
    } catch {
      $row.status = 'FAILED: ' + $_.Exception.Message
      $failures++
      Write-UabsBad ($entry.filename + ' - ' + $_.Exception.Message)
    }
    $report.Add([pscustomobject]$row)
  }
  return [pscustomobject]@{ Files = @($report.ToArray()); Failures = $failures }
}

# --- main ------------------------------------------------------------------
function Test-UabsComfyDesktopLayout([string]$ComfyRoot) {
  # Comfy Desktop keeps instances under ...\ComfyUI-Installs\<instance>\ComfyUI,
  # beside a ComfyUI-Shared model tree. A probe: never throws. A ComfyUI directly
  # under a drive root has no grandparent at all (Split-Path -Leaf on that empty
  # string threw and aborted the run before the state was written).
  try {
    $parent = [IO.Path]::GetDirectoryName($ComfyRoot.TrimEnd('\'))
    if (-not $parent) { return $false }
    $grand = [IO.Path]::GetDirectoryName($parent)
    if (-not $grand) { return $false }
    if ([IO.Path]::GetFileName($grand) -ieq 'ComfyUI-Installs') { return $true }
    $above = [IO.Path]::GetDirectoryName($grand)
    if ($above -and (Test-Path -LiteralPath ([IO.Path]::Combine($above, 'ComfyUI-Shared')) -PathType Container)) { return $true }
  } catch { }
  return $false
}

# The repository root is this script's parent folder (presets\ lives there).
$packRoot = $null
try { $packRoot = Split-Path -Parent $PSScriptRoot } catch { $packRoot = $null }
if (-not $packRoot -or -not (Test-Path -LiteralPath $packRoot -PathType Container)) {
  Write-UabsInfo 'Repository root not found; nothing to do.'
  exit 0
}

$presetDir = Join-Path $packRoot 'presets'
$manifestPath = Join-Path $presetDir 'anima-manifest.json'
if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf)) {
  Write-UabsWarn ('Anima manifest missing; optional stack skipped: ' + $manifestPath)
  exit 0
}
$manifest = ([IO.File]::ReadAllText($manifestPath) | ConvertFrom-Json)
$files = @($manifest.files | Where-Object { $IncludeOptional -or -not $_.optional })
if (-not $files.Count) { $files = @($manifest.files) }

Write-UabsStep 'Anima generation stack'
Write-UabsInfo ('manifest: ' + $manifestPath + ' (' + $files.Count + ' files)')

# 1. Locate frontends: explicit > cached > bounded scan (never a drive walk).
#    An explicit root is used or refused. Ignoring one that fails the marker test
#    sent the files to whatever discovery found instead.
if ($SwarmUIRoot -and -not (Test-UabsSwarmUIRoot $SwarmUIRoot)) {
  Write-UabsBad ('-SwarmUIRoot ' + $SwarmUIRoot + ' is not a SwarmUI install: it needs SwarmUI.sln, Data\Backends.fds and a Models folder.')
  Write-UabsInfo 'Fix: pass the folder that holds SwarmUI.sln, or leave -SwarmUIRoot out to search the usual places.'
  exit 1
}
if ($ComfyUIRoot -and -not (Test-UabsComfyUIRoot $ComfyUIRoot)) {
  Write-UabsBad ('-ComfyUIRoot ' + $ComfyUIRoot + ' is not a ComfyUI install: it needs main.py, comfy\samplers.py and a models folder.')
  Write-UabsInfo 'Fix: pass the folder that holds main.py, or leave -ComfyUIRoot out to search the usual places.'
  exit 1
}
$found = $null
if (-not $Refresh) { $found = Get-UabsCachedFrontends }
if (-not $found) { $found = Find-UabsFrontendRoots }
if ($SwarmUIRoot) { $found.SwarmUI = @([IO.Path]::GetFullPath($SwarmUIRoot)) }
if ($ComfyUIRoot) { $found.ComfyUI = @([IO.Path]::GetFullPath($ComfyUIRoot)) }

if (-not $found.SwarmUI.Count -and -not $found.ComfyUI.Count) {
  Write-UabsInfo 'No SwarmUI or ComfyUI install found on this machine; nothing to do.'
  if (-not $CheckOnly) {
    # A transient discovery miss must not erase a working install: the last good
    # frontend list is written back unchanged.
    $state = [ordered]@{ schema = 1; ran_at = (Get-Date).ToString('o'); frontends = @(Get-UabsPreviousFrontends) }
    $statePath = Join-Path (Get-UabsStateRoot) 'anima-swarmui.json'
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $statePath) | Out-Null
    [IO.File]::WriteAllText($statePath, ($state | ConvertTo-Json -Depth 5), (New-Object Text.UTF8Encoding $false))
  }
  exit 0
}
foreach ($s in $found.SwarmUI) { Write-UabsOk ('SwarmUI: ' + $s) }
foreach ($c in $found.ComfyUI) { Write-UabsOk ('ComfyUI: ' + $c) }

$totalFailures = 0
$skipped = 0
$verified = Get-UabsVerifiedCache

# 2. SwarmUI (its own Models tree; its internal ComfyUI backend shares it).
foreach ($sroot in @($found.SwarmUI)) {
  $modelDirs = Get-UabsSwarmUIModelRoot -SwarmRoot $sroot
  if (-not $modelDirs.Reachable) {
    # Settings.fds names a model tree on a drive that is not there right now.
    Write-UabsWarn ('SwarmUI model folder ' + $modelDirs.Root + ' (Data\Settings.fds ModelRoot) is not reachable; skipped: ' + $sroot)
    $skipped++
    continue
  }
  $res = Install-UabsAnimaIntoFrontend -ModelDirs $modelDirs -Files $files -Cache $verified
  $totalFailures += $res.Failures

  # Copy the presets alongside the install so they are easy to import.
  if (-not $CheckOnly) {
    $srcPresets = Join-Path $presetDir 'presets.json'
    $dstPresets = Join-Path $sroot 'Data\presets-uabs-anima.json'
    if (Test-Path -LiteralPath $srcPresets -PathType Leaf) {
      Copy-Item -LiteralPath $srcPresets -Destination $dstPresets -Force
      Write-UabsOk ('presets copied to ' + $dstPresets)
    }
    $note = @(
      '# Anima presets for this SwarmUI',
      '',
      'Generated by comfy-forge (TOOLS\Ensure-AnimaSwarmUI.ps1).',
      '',
      'To load them: open SwarmUI, go to the Presets tab, use Import and choose',
      'presets-uabs-anima.json in this folder.',
      '',
      'Most Anima presets use samplers and schedulers SwarmUI has out of the box.',
      'Three use RES4LYF names (beta57, res_2s, bong_tangent): those appear in SwarmUI',
      'only after the RES4LYF node pack is installed (image-stack.ps1 install does it)',
      'and SwarmUI has been restarted.'
    ) -join "`r`n"
    [IO.File]::WriteAllText((Join-Path $sroot 'Data\PRESETS-IMPORT.md'), ($note + "`r`n"), (New-Object Text.UTF8Encoding $false))
  }
}

# 3. Standalone ComfyUI (not a backend nested inside a SwarmUI root).
#    Comfy Desktop layouts are skipped on purpose: that app keeps its models in
#    a separate ComfyUI-Shared tree and manages them itself, so dropping files
#    into the instance's models folder would strand them.
foreach ($croot in @($found.ComfyUI)) {
  $nested = $false
  foreach ($sroot in @($found.SwarmUI)) {
    if (Test-UabsPathWithin -Path $croot -Root $sroot) { $nested = $true; break }
  }
  if ($nested) {
    Write-UabsInfo ('ComfyUI backend inside SwarmUI, its Models tree is shared: ' + $croot)
    continue
  }
  if (Test-UabsComfyDesktopLayout $croot) {
    Write-UabsInfo ('Comfy Desktop install; it manages its own shared models, skipped: ' + $croot)
    continue
  }
  $modelDirs = Get-UabsComfyUIModelRoot -ComfyRoot $croot
  $res = Install-UabsAnimaIntoFrontend -ModelDirs $modelDirs -Files $files -Cache $verified
  $totalFailures += $res.Failures
}

# 4. Record the run: where the frontends live, and which files verified (so the
#    next run trusts an unchanged file without hashing it again).
if (-not $CheckOnly) {
  $statePath = Join-Path (Get-UabsStateRoot) 'anima-swarmui.json'
  New-Item -ItemType Directory -Force -Path (Split-Path -Parent $statePath) | Out-Null
  $live = @()
  # An explicit -SwarmUIRoot/-ComfyUIRoot says where to install this time, not that
  # the frontends recorded before are gone: the 3D, music and face-video installers
  # read this record first, so dropping them would send those to a test folder. The
  # earlier entries that still pass their marker test stay first, in their order.
  if ($SwarmUIRoot -or $ComfyUIRoot) {
    foreach ($p in @(Get-UabsPreviousFrontends)) {
      $ok = ($p.kind -eq 'SwarmUI' -and (Test-UabsSwarmUIRoot $p.root)) -or
            ($p.kind -eq 'ComfyUI' -and (Test-UabsComfyUIRoot $p.root))
      if ($ok) { $live += [pscustomobject]@{ kind = [string]$p.kind; root = [string]$p.root } }
    }
  }
  foreach ($sroot in @($found.SwarmUI)) { $live += [pscustomobject]@{ kind = 'SwarmUI'; root = $sroot } }
  foreach ($croot in @($found.ComfyUI)) { $live += [pscustomobject]@{ kind = 'ComfyUI'; root = $croot } }
  # One entry per frontend, the first spelling kept (paths compare case-blind on Windows).
  $seenRoots = @{}
  $live = @($live | Where-Object {
    $k = $_.kind + '|' + ([string]$_.root).TrimEnd('\').ToLowerInvariant()
    if ($seenRoots.ContainsKey($k)) { $false } else { $seenRoots[$k] = $true; $true }
  })
  $state = [ordered]@{
    schema = 1
    ran_at = (Get-Date).ToString('o')
    check_only = [bool]$CheckOnly
    include_optional = [bool]$IncludeOptional
    frontends = $live
    verified = $verified
  }
  [IO.File]::WriteAllText($statePath, ($state | ConvertTo-Json -Depth 6), (New-Object Text.UTF8Encoding $false))
  Write-UabsOk ('state: ' + $statePath)
}

if ($totalFailures) {
  Write-UabsWarn ('Anima setup finished with ' + $totalFailures + ' failed download(s).')
  exit 1
}
if ($skipped) {
  Write-UabsWarn ('Anima setup skipped ' + $skipped + ' frontend(s) whose model folder is not reachable; see above.')
  exit 0
}
Write-UabsOk 'Anima generation stack ready.'
exit 0

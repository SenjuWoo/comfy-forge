<#
Optional Anima stack: proves the gate, the bounded discovery and the offline
path without a GPU, a model download or a real frontend.
#>
[CmdletBinding()]
param([string]$PackRoot)
$ErrorActionPreference = 'Stop'
if (-not $PackRoot) { $PackRoot = Split-Path -Parent $PSScriptRoot }
$installer = Join-Path $PackRoot 'TOOLS\Ensure-AnimaSwarmUI.ps1'
$fail = 0
function Check($Condition, [string]$Name) {
  if ($Condition -eq $true) { Write-Host "ok   $Name" } else { Write-Host "FAIL $Name" -ForegroundColor Red; $script:fail++ }
}
$fx = Join-Path ([IO.Path]::GetTempPath()) ('uabs-anima-' + [guid]::NewGuid().ToString('N').Substring(0,8))
$empty = Join-Path $fx 'empty'; New-Item -ItemType Directory -Force -Path $empty | Out-Null
$stateDir = Join-Path $fx 'state'; New-Item -ItemType Directory -Force -Path $stateDir | Out-Null

# 1. No frontend: quiet no-op, no state claim, no download.
$out = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $installer -CheckOnly -Refresh -NoKnownRoots -SearchRoot $empty -StateDir $stateDir 2>&1 | Out-String
Check ($LASTEXITCODE -eq 0) 'no frontend exits 0'
Check ($out -match 'No SwarmUI or ComfyUI') 'no frontend says so and stops'

# 2. Fake SwarmUI is detected by its markers and only reports a would-download.
$swarm = Join-Path $fx 'SwarmUI'
New-Item -ItemType Directory -Force -Path (Join-Path $swarm 'Data'), (Join-Path $swarm 'Models') | Out-Null
New-Item -ItemType File -Force -Path (Join-Path $swarm 'SwarmUI.sln'), (Join-Path $swarm 'Data\Backends.fds') | Out-Null
$out = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $installer -CheckOnly -Refresh -NoKnownRoots -SwarmUIRoot $swarm -StateDir $stateDir 2>&1 | Out-String
Check ($LASTEXITCODE -eq 0) 'fake SwarmUI check exits 0'
Check ($out -match 'SwarmUI: ' + [regex]::Escape($swarm)) 'SwarmUI markers accepted'
Check ($out -match 'would download') 'missing files are reported, not fetched'

# 3. Fake standalone ComfyUI is detected.
$comfy = Join-Path $fx 'ComfyUI'
New-Item -ItemType Directory -Force -Path (Join-Path $comfy 'comfy'), (Join-Path $comfy 'models') | Out-Null
New-Item -ItemType File -Force -Path (Join-Path $comfy 'main.py'), (Join-Path $comfy 'comfy\samplers.py') | Out-Null
$out = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $installer -CheckOnly -Refresh -NoKnownRoots -ComfyUIRoot $comfy -StateDir $stateDir 2>&1 | Out-String
Check ($out -match 'ComfyUI: ' + [regex]::Escape($comfy)) 'ComfyUI markers accepted'

# 4. Offline is not a failure: the optional stack skips instead of erroring.
$out = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $installer -Offline -Refresh -NoKnownRoots -SwarmUIRoot $swarm -StateDir $stateDir 2>&1 | Out-String
Check ($LASTEXITCODE -eq 0) 'offline run exits 0'
Check ($out -match 'offline mode, not downloaded') 'offline says the file was skipped'
Check (@(Get-ChildItem -LiteralPath $swarm -Recurse -Filter '*.part' -ErrorAction SilentlyContinue).Count -eq 0) 'offline wrote no partial file'

# 4a. 0.16.0 audit A05: an explicit root installs there but keeps the frontends the
# record already named; the weight installers read that record first.
$stA5 = Join-Path $fx 'state a05'; New-Item -ItemType Directory -Force -Path $stA5 | Out-Null
$swarm2 = Join-Path $fx 'SwarmUI second'
New-Item -ItemType Directory -Force -Path (Join-Path $swarm2 'Data'), (Join-Path $swarm2 'Models') | Out-Null
New-Item -ItemType File -Force -Path (Join-Path $swarm2 'SwarmUI.sln'), (Join-Path $swarm2 'Data\Backends.fds') | Out-Null
$gone = Join-Path $fx 'SwarmUI gone'
$seed = @{ schema = 1; frontends = @(@{ kind = 'SwarmUI'; root = $swarm }, @{ kind = 'SwarmUI'; root = $gone }) }
[IO.File]::WriteAllText((Join-Path $stA5 'anima-swarmui.json'), ($seed | ConvertTo-Json -Depth 5))
$null = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $installer -Offline -NoKnownRoots -SwarmUIRoot $swarm2 -StateDir $stA5 2>&1 | Out-String
$recA5 = [IO.File]::ReadAllText((Join-Path $stA5 'anima-swarmui.json')) | ConvertFrom-Json
$rootsA5 = @($recA5.frontends | ForEach-Object { [string]$_.root })
Check ($rootsA5.Count -eq 2 -and $rootsA5[0] -eq $swarm -and $rootsA5[1] -eq ([IO.Path]::GetFullPath($swarm2))) ("A05 -SwarmUIRoot keeps the recorded frontend first and adds its own (" + ($rootsA5 -join '; ') + ')')
Check ($rootsA5 -notcontains $gone) 'A05 a recorded frontend that no longer exists is dropped'

# 4b. COMFY_FORGE_STATE_DIR moves the record for the installer too, not only for
# image-stack.ps1: `install` runs this script without -StateDir, so before 0.11.2 an
# isolated state folder was read by one and written by the other.
# LOCALAPPDATA is pointed at a scratch folder as well, so an installer that ignores
# the variable writes there and fails this check instead of replacing the machine's
# real install record (which is what the first run of this check did).
$envState = Join-Path $fx 'env state'
$fakeAppData = Join-Path $fx 'appdata'; New-Item -ItemType Directory -Force -Path $fakeAppData | Out-Null
$savedEnv = $env:COMFY_FORGE_STATE_DIR; $savedAppData = $env:LOCALAPPDATA
try {
  $env:COMFY_FORGE_STATE_DIR = $envState
  $env:LOCALAPPDATA = $fakeAppData
  $out = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $installer -Offline -Refresh -NoKnownRoots -SwarmUIRoot $swarm 2>&1 | Out-String
  Check ($LASTEXITCODE -eq 0 -and (Test-Path -LiteralPath (Join-Path $envState 'anima-swarmui.json'))) 'COMFY_FORGE_STATE_DIR receives the install record'
  Check (@(Get-ChildItem -LiteralPath $fakeAppData -Recurse -Filter 'anima-swarmui.json' -ErrorAction SilentlyContinue).Count -eq 0) 'nothing is written under LOCALAPPDATA when the variable is set'
} finally { $env:COMFY_FORGE_STATE_DIR = $savedEnv; $env:LOCALAPPDATA = $savedAppData }

function Invoke-Installer([string]$Script, [string[]]$ArgList) {
  # A child PowerShell with the state folder and LOCALAPPDATA pointed at scratch,
  # so no run can read or write the machine's real install record.
  # The child's stderr arrives as error records; under EAP=Stop the first one
  # would abort this test instead of being read as output.
  $sE = $env:COMFY_FORGE_STATE_DIR; $sA = $env:LOCALAPPDATA; $eap = $ErrorActionPreference
  try {
    $env:COMFY_FORGE_STATE_DIR = Join-Path $fx 'unused env state'
    $env:LOCALAPPDATA = Join-Path $fx 'unused appdata'
    $ErrorActionPreference = 'Continue'
    $o = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $Script @ArgList 2>&1 | Out-String
    return [pscustomobject]@{ Code = $LASTEXITCODE; Out = $o }
  } finally { $env:COMFY_FORGE_STATE_DIR = $sE; $env:LOCALAPPDATA = $sA; $ErrorActionPreference = $eap }
}
function New-FakeComfy([string]$Path) {
  New-Item -ItemType Directory -Force -Path (Join-Path $Path 'comfy'), (Join-Path $Path 'models') | Out-Null
  New-Item -ItemType File -Force -Path (Join-Path $Path 'main.py'), (Join-Path $Path 'comfy\samplers.py') | Out-Null
}
function New-FakeSwarm([string]$Path) {
  New-Item -ItemType Directory -Force -Path (Join-Path $Path 'Data'), (Join-Path $Path 'Models') | Out-Null
  New-Item -ItemType File -Force -Path (Join-Path $Path 'SwarmUI.sln'), (Join-Path $Path 'Data\Backends.fds') | Out-Null
}
function Get-FreeDriveLetters {
  $used = @([IO.DriveInfo]::GetDrives() | ForEach-Object { $_.Name.Substring(0, 1).ToUpperInvariant() })
  return @([char[]]'QRSTUVWXYPONMLKJIHG' | ForEach-Object { [string]$_ } |
    Where-Object { $used -notcontains $_ -and -not (Test-Path -LiteralPath ($_ + ':\')) })
}
$free = @(Get-FreeDriveLetters)

# 6. An explicit root that fails the marker test is an error, not a silent fallback
#    to whatever discovery finds.
$r = Invoke-Installer $installer @('-CheckOnly', '-Refresh', '-NoKnownRoots', '-SwarmUIRoot', $empty, '-StateDir', $stateDir)
Check ($r.Code -eq 1) 'an explicit -SwarmUIRoot without SwarmUI markers exits 1'
Check ($r.Out -match '-SwarmUIRoot' -and $r.Out -match 'SwarmUI\.sln') 'the error names the parameter and the markers it needs'
$r = Invoke-Installer $installer @('-CheckOnly', '-Refresh', '-NoKnownRoots', '-ComfyUIRoot', $empty, '-StateDir', $stateDir)
Check ($r.Code -eq 1 -and $r.Out -match '-ComfyUIRoot' -and $r.Out -match 'main\.py') 'an explicit -ComfyUIRoot without ComfyUI markers exits 1 and says why'

# 7. A ComfyUI beside a SwarmUI whose name starts the same is not nested in it.
$nest = Join-Path $fx 'nest'
New-FakeSwarm (Join-Path $nest 'SwarmUI')
New-FakeComfy (Join-Path $nest 'SwarmUI-Comfy\ComfyUI')
$r = Invoke-Installer $installer @('-CheckOnly', '-Refresh', '-NoKnownRoots', '-SearchRoot', $nest, '-StateDir', $stateDir)
Check ($r.Out -match ('ComfyUI: ' + [regex]::Escape((Join-Path $nest 'SwarmUI-Comfy\ComfyUI')))) 'a sibling ComfyUI named like the SwarmUI is kept as a standalone frontend'

# 8. SwarmUI's ModelRoot on a drive that is not mounted: warn and skip, no crash.
if ($free.Count -ge 1) {
  $swarm12 = Join-Path $fx 'swarm-missing-drive\SwarmUI'
  New-FakeSwarm $swarm12
  [IO.File]::WriteAllText((Join-Path $swarm12 'Data\Settings.fds'), ("Paths:`r`n  ModelRoot: " + $free[0] + ":\NoSuchModels`r`n"))
  $r = Invoke-Installer $installer @('-CheckOnly', '-Refresh', '-NoKnownRoots', '-SwarmUIRoot', $swarm12, '-StateDir', $stateDir)
  Check ($r.Code -eq 0 -and $r.Out -notmatch 'Cannot find drive') ('a ModelRoot on missing drive ' + $free[0] + ': does not crash (' + $r.Code + ')')
  Check ($r.Out -match 'skipped') 'the unreachable model tree is reported as skipped'
} else { Write-Host 'skip missing-drive ModelRoot case: no free drive letter' }

# 9. ComfyUI one level under a drive root: the Comfy Desktop layout probe must not
#    throw on the empty grandparent, and the run record must still be written.
if ($free.Count -ge 2) {
  $letter = $free[1] + ':'
  $substDir = Join-Path $fx 'subst root'
  New-FakeComfy (Join-Path $substDir 'ComfyUI')
  & subst.exe $letter $substDir | Out-Null
  try {
    $st9 = Join-Path $fx 'state-drive-root'
    $r = Invoke-Installer $installer @('-Offline', '-Refresh', '-NoKnownRoots', '-ComfyUIRoot', ($letter + '\ComfyUI'), '-StateDir', $st9)
    Check ($r.Code -eq 0 -and $r.Out -notmatch 'empty string') ('a ComfyUI directly under ' + $letter + '\ installs without a throw (' + $r.Code + ')')
    Check (Test-Path -LiteralPath (Join-Path $st9 'anima-swarmui.json')) 'the run record is written for a drive-root ComfyUI'
  } finally { & subst.exe $letter /d | Out-Null }
} else { Write-Host 'skip drive-root case: not enough free drive letters' }

# 10. Status text and the hash cache, against a copy of the installer that reads a
#     tiny manifest (its URL is dead: nothing can be downloaded).
$pack = Join-Path $fx 'pack'
New-Item -ItemType Directory -Force -Path (Join-Path $pack 'TOOLS'), (Join-Path $pack 'presets') | Out-Null
foreach ($n in 'Ensure-AnimaSwarmUI.ps1', 'model-install-lib.ps1', 'comfy-root-lib.ps1', 'ps-env.ps1') {
  Copy-Item -LiteralPath (Join-Path $PackRoot ('TOOLS\' + $n)) -Destination (Join-Path $pack 'TOOLS')
}
Copy-Item -LiteralPath (Join-Path $PackRoot 'presets\presets.json') -Destination (Join-Path $pack 'presets')
$tinyBytes = [byte[]](1..64)
$tinySrc = Join-Path $fx 'tiny.bin'; [IO.File]::WriteAllBytes($tinySrc, $tinyBytes)
$tinySha = (Get-FileHash -LiteralPath $tinySrc -Algorithm SHA256).Hash.ToLowerInvariant()
$tinyManifest = [ordered]@{ schema = 1; files = @([ordered]@{
  role = 'diffusion_model'; filename = 'tiny.safetensors'; optional = $false
  url = 'http://127.0.0.1:9/tiny.safetensors'; bytes = $tinyBytes.Length; sha256 = $tinySha }) }
[IO.File]::WriteAllText((Join-Path $pack 'presets\anima-manifest.json'), ($tinyManifest | ConvertTo-Json -Depth 5))
$packInstaller = Join-Path $pack 'TOOLS\Ensure-AnimaSwarmUI.ps1'
$comfy10 = Join-Path $fx 'cache\ComfyUI'
New-FakeComfy $comfy10
$tinyDest = Join-Path $comfy10 'models\diffusion_models\tiny.safetensors'
New-Item -ItemType Directory -Force -Path (Split-Path -Parent $tinyDest) | Out-Null
[IO.File]::WriteAllBytes($tinyDest, $tinyBytes)
$st10 = Join-Path $fx 'state-cache'; New-Item -ItemType Directory -Force -Path $st10 | Out-Null
$key10 = (Get-Item -LiteralPath $tinyDest).FullName.ToLowerInvariant()
$stale = @{ schema = 1; frontends = @(); verified = @{ $key10 = @{ bytes = $tinyBytes.Length; mtime = '2000-01-01T00:00:00.0000000Z'; sha256 = $tinySha } } }
[IO.File]::WriteAllText((Join-Path $st10 'anima-swarmui.json'), ($stale | ConvertTo-Json -Depth 6))
$r = Invoke-Installer $packInstaller @('-Offline', '-Refresh', '-NoKnownRoots', '-ComfyUIRoot', $comfy10, '-StateDir', $st10)
Check ($r.Code -eq 0 -and $r.Out -match 'already present, verified') ('a present file with a stale cache record verifies (' + $r.Code + ')')
$rec = $null
try { $rec = ([IO.File]::ReadAllText((Join-Path $st10 'anima-swarmui.json')) | ConvertFrom-Json).verified.$key10 } catch { }
Check ($null -ne $rec -and [string]$rec.mtime -eq (Get-Item -LiteralPath $tinyDest).LastWriteTimeUtc.ToString('o')) 'a re-hashed file refreshes its stale cache record'

$r = Invoke-Installer $packInstaller @('-Force', '-Refresh', '-NoKnownRoots', '-ComfyUIRoot', $comfy10, '-StateDir', $st10)
Check ($r.Code -eq 0 -and $r.Out -match 'already present, verified' -and $r.Out -notmatch 'installed and verified') '-Force on a file that already verifies says so, not "installed"'

[IO.File]::WriteAllBytes($tinyDest, [byte[]](65..128))
$r = Invoke-Installer $packInstaller @('-CheckOnly', '-Refresh', '-NoKnownRoots', '-ComfyUIRoot', $comfy10, '-StateDir', $st10)
Check ($r.Out -notmatch '\(missing\)' -and $r.Out -match 'differs') '-CheckOnly names a present file with the wrong hash as different, not missing'

# 10b. A copy whose header SwarmUI rewrote (its metadata added, so the length and
#      whole-file hash change) is accepted on its tensor hash; changed tensors are not.
function New-TinySafetensors([string]$Path, [string]$HeaderJson, [byte[]]$Tensors) {
  $h = [Text.Encoding]::UTF8.GetBytes($HeaderJson)
  $ms = New-Object IO.MemoryStream
  $ms.Write([BitConverter]::GetBytes([long]$h.Length), 0, 8); $ms.Write($h, 0, $h.Length); $ms.Write($Tensors, 0, $Tensors.Length)
  [IO.File]::WriteAllBytes($Path, $ms.ToArray())
}
$tensors = [byte[]](1..96)
$origSt = Join-Path $fx 'orig.safetensors'
New-TinySafetensors $origSt '{"w":{"dtype":"U8","shape":[96],"data_offsets":[0,96]}}' $tensors
$origSha = (Get-FileHash -LiteralPath $origSt -Algorithm SHA256).Hash.ToLowerInvariant()
$sha = [Security.Cryptography.SHA256]::Create()
$tensorSha = ([BitConverter]::ToString($sha.ComputeHash($tensors)) -replace '-', '').ToLowerInvariant(); $sha.Dispose()
$rsManifest = [ordered]@{ schema = 1; files = @([ordered]@{
  role = 'diffusion_model'; filename = 'resaved.safetensors'; optional = $false
  url = 'http://127.0.0.1:9/resaved.safetensors'; bytes = (Get-Item -LiteralPath $origSt).Length
  sha256 = $origSha; tensor_sha256 = $tensorSha }) }
[IO.File]::WriteAllText((Join-Path $pack 'presets\anima-manifest.json'), ($rsManifest | ConvertTo-Json -Depth 5))
$comfyRs = Join-Path $fx 'resaved\ComfyUI'
New-FakeComfy $comfyRs
$rsDest = Join-Path $comfyRs 'models\diffusion_models\Anima [v1]\resaved.safetensors'
New-Item -ItemType Directory -Force -Path (Split-Path -Parent $rsDest) | Out-Null
New-TinySafetensors $rsDest '{"__metadata__":{"modelspec.title":"set by SwarmUI","modelspec.architecture":"anima"},"w":{"dtype":"U8","shape":[96],"data_offsets":[0,96]}}' $tensors
$stRs = Join-Path $fx 'state-resaved'; New-Item -ItemType Directory -Force -Path $stRs | Out-Null
$r = Invoke-Installer $packInstaller @('-CheckOnly', '-Refresh', '-NoKnownRoots', '-ComfyUIRoot', $comfyRs, '-StateDir', $stRs)
Check ($r.Code -eq 0 -and $r.Out -match 'tensors verified' -and $r.Out -notmatch 'would download') ('a SwarmUI-resaved header is accepted on its tensor hash, in a folder with [ ] (' + $r.Code + ')')
$tensors[5] = 0
New-TinySafetensors $rsDest '{"__metadata__":{"modelspec.title":"set by SwarmUI"},"w":{"dtype":"U8","shape":[96],"data_offsets":[0,96]}}' $tensors
$r = Invoke-Installer $packInstaller @('-CheckOnly', '-Refresh', '-NoKnownRoots', '-ComfyUIRoot', $comfyRs, '-StateDir', $stRs)
Check ($r.Out -notmatch 'tensors verified' -and $r.Out -match 'would download') 'changed tensor bytes are not accepted'

# 11. The state folder: one resolver, in a fixed order, that creates nothing.
. (Join-Path $PackRoot 'TOOLS\comfy-root-lib.ps1')
if (Get-Command Get-ComfyForgeStateRoot -ErrorAction SilentlyContinue) {
  $sr = Join-Path $fx 'state-root'
  $la = Join-Path $sr 'local'; $up = Join-Path $sr 'profile'
  New-Item -ItemType Directory -Force -Path $la, $up | Out-Null
  $sE = $env:COMFY_FORGE_STATE_DIR; $sA = $env:LOCALAPPDATA; $sU = $env:USERPROFILE
  try {
    $env:LOCALAPPDATA = $la; $env:USERPROFILE = $up
    $env:COMFY_FORGE_STATE_DIR = Join-Path $sr 'explicit'
    Check ((Get-ComfyForgeStateRoot -Packaged) -eq (Join-Path $sr 'explicit')) 'COMFY_FORGE_STATE_DIR wins over everything'
    $env:COMFY_FORGE_STATE_DIR = $null
    $script:ComfyForgeTestPackaged = $false
    Check ((Get-ComfyForgeStateRoot) -eq (Join-Path $la 'comfy-kit')) 'nothing exists, not packaged: %LOCALAPPDATA%\comfy-kit'
    Check ((Get-ComfyForgeStateRoot -Packaged) -eq (Join-Path $up '.comfy-kit')) 'nothing exists, packaged host: %USERPROFILE%\.comfy-kit'
    $script:ComfyForgeTestPackaged = $true
    Check ((Get-ComfyForgeStateRoot) -eq (Join-Path $up '.comfy-kit')) 'the packaged override reaches the probe'
    Check (-not (Test-Path -LiteralPath (Join-Path $la 'comfy-kit')) -and -not (Test-Path -LiteralPath (Join-Path $up '.comfy-kit'))) 'the resolver creates no folder'
    $script:ComfyForgeTestPackaged = $false
    New-Item -ItemType Directory -Force -Path (Join-Path $up '.comfy-kit') | Out-Null
    Check ((Get-ComfyForgeStateRoot) -eq (Join-Path $up '.comfy-kit')) 'an existing %USERPROFILE%\.comfy-kit is used outside a package too'
    New-Item -ItemType Directory -Force -Path (Join-Path $la 'comfy-kit') | Out-Null
    Check ((Get-ComfyForgeStateRoot -Packaged) -eq (Join-Path $la 'comfy-kit')) 'an existing %LOCALAPPDATA%\comfy-kit comes before the profile folder'
    $script:ComfyForgeTestPackaged = $null
    Check (@($true, $false) -contains (Test-ComfyForgePackagedProcess)) 'the real package probe answers without throwing'
  } finally {
    $env:COMFY_FORGE_STATE_DIR = $sE; $env:LOCALAPPDATA = $sA; $env:USERPROFILE = $sU
    $script:ComfyForgeTestPackaged = $null
  }
} else { Check $false 'comfy-root-lib.ps1 defines Get-ComfyForgeStateRoot' }

# 5. The module keeps its safety properties.
$text = [IO.File]::ReadAllText($installer)
Check ($text -notmatch "\@\('C','D','E'") 'no drive-letter scan loop'
Check ($text -match 'Get-UabsCachedFrontends') 'frontends are reused from state'
# The downloader now lives in the shared transaction library, so the property
# is asserted against the file that actually runs curl.
$libText = [IO.File]::ReadAllText((Join-Path $PackRoot 'TOOLS\model-install-lib.ps1'))
Check ($libText -match '-sS') 'curl keeps the silent meter'
Check ($libText -match '-C -') 'curl keeps resumable downloads'
Check ($libText -notmatch 'Write-UabsNote') 'the transaction does not depend on a helper the fallbacks lack'
# PS 5.1 wraps redirected native stderr in error-record text; curl writes its own log.
Check ($libText -match '--stderr' -and $libText -notmatch '2>\s*\$errLog') 'curl errors go through --stderr, not a PowerShell redirect'
# The no-curl fallback writes to the path as given (no progress bar, no 5.1 wildcard
# reading of [ ]); test_installers.py downloads through it into a [x] folder.
Check ($libText -match 'DownloadFile\(' -and -not ($libText -split "`n" | Where-Object { $_ -notmatch '^\s*#' -and $_ -match 'Invoke-WebRequest' })) 'the no-curl fallback downloads to a literal path'
$manifest = [IO.File]::ReadAllText((Join-Path $PackRoot 'presets\anima-manifest.json')) | ConvertFrom-Json
Check (@($manifest.files).Count -ge 3) 'manifest lists the stack'
$bad = @($manifest.files | Where-Object { ([string]$_.sha256) -notmatch '^[0-9a-f]{64}$' -or $_.bytes -le 0 -or $_.url -notmatch '^https://' })
Check ($bad.Count -eq 0) 'every file is https with a pinned 64-hex hash'
$presets = [IO.File]::ReadAllText((Join-Path $PackRoot 'presets\presets.json')) | ConvertFrom-Json
Check (@($presets.PSObject.Properties).Count -ge 35) 'presets parse as entries'

# SwarmUI selects samplers/schedulers by the names ComfyUI reports, so a preset
# must never carry a HaDeS-only alias like anima_beta57 - it would fail at
# generation time. RES4LYF names are fine because install fetches that pack.
$badNames = @($presets.PSObject.Properties | Where-Object {
  $pm = $_.Value.param_map
  ($pm.sampler -eq 'anima_beta57') -or ($pm.scheduler -eq 'anima_beta57') -or
  ($pm.scheduler -eq 'anima_lightning_tdm')
})
Check ($badNames.Count -eq 0) 'no preset uses a HaDeS-only sampler alias'
$beta57 = @($presets.PSObject.Properties | Where-Object { $_.Value.param_map.scheduler -eq 'beta57' })
Check ($beta57.Count -ge 1) 'beta57 presets exist for the RES4LYF path'

Remove-Item -Recurse -Force $fx -ErrorAction SilentlyContinue
if ($fail) { throw "$fail Anima check(s) failed" }
Write-Host 'ANIMA INSTALL GATE: PASS'

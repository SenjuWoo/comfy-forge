<#
.SYNOPSIS
  Regression coverage for the CLI surface of TOOLS/image-stack.ps1.

.DESCRIPTION
  0.5.1-0.5.3 shipped a status verb that threw CommandNotFoundException because a
  refactor deleted Get-NodePackDrift and nothing ran the verb. This test closes
  both holes:

    1. every read-only verb runs and exits 0 (help, presets, status, mcp)
    2. the call graph is scanned: any function the script calls that is not
       defined and does not resolve as a command fails the test - that is the
       exact shape of the deleted-helper bug, caught statically
    3. merge/generate/install error paths are exercised with bad arguments and
       must refuse with a clear message, before any model, GPU or disk work
    4. merge never writes when it refuses

  Nothing here downloads a model, touches a user installation or renders.
#>
[CmdletBinding()]
param([switch]$DiscoveryOnly)
$ErrorActionPreference = 'Stop'

$repo = Split-Path -Parent $PSScriptRoot
$cli = Join-Path $repo 'TOOLS/image-stack.ps1'
$fail = 0
$skip = 0

function Pass($m) { Write-Host "ok   $m" }

# Every place the CLI can discover SwarmUI: env override, both saved-state
# locations (new and legacy), and the conventional installs. A hard-coded pair of
# paths is not a safety check.
function Get-RealSwarmRoot {
  if ($env:SWARMUI_ROOT -and (Test-Path -LiteralPath $env:SWARMUI_ROOT)) { return $env:SWARMUI_ROOT }
  $states = @(
    (Join-Path $env:LOCALAPPDATA 'comfy-kit\anima-swarmui.json'),
    (Join-Path $env:LOCALAPPDATA 'Ultimate-AI-Starter-Bundle\anima-swarmui.json')
  )
  foreach ($state in $states) {
    if (-not (Test-Path -LiteralPath $state)) { continue }
    try {
      $json = Get-Content -LiteralPath $state -Raw | ConvertFrom-Json
      foreach ($f in @($json.frontends)) {
        if ($f.kind -eq 'SwarmUI' -and $f.root -and (Test-Path -LiteralPath $f.root)) { return $f.root }
      }
    } catch { }
  }
  foreach ($p in @($env:SWARMUI_ROOT, 'C:\SwarmUI', (Join-Path $env:USERPROFILE 'SwarmUI'))) {
    if ($p -and (Test-Path -LiteralPath $p)) { return $p }
  }
  return $null
}

if ($DiscoveryOnly) {
  $found = Get-RealSwarmRoot
  if ($found) { "swarm=$found" } else { "swarm=none" }
  exit 0
}
function Fail($m) { Write-Host "FAIL $m"; $script:fail++ }
function Skip($m) { Write-Host "skip $m"; $script:skip++ }

function Invoke-Cli {
  param([string[]]$CliArgs)
  # Native stderr becomes an ErrorRecord; with Stop that would abort the suite on
  # the first bad verb instead of reporting every check.
  $ErrorActionPreference = 'Continue'
  try {
    $out = & powershell -NoProfile -ExecutionPolicy Bypass -File $cli @CliArgs 2>&1
    $code = $LASTEXITCODE
  } catch {
    $out = $_.Exception.Message
    $code = 1
  } finally {
    $ErrorActionPreference = 'Stop'
  }
  [pscustomobject]@{ Exit = $code; Text = ($out | Out-String) }
}

# --- 1. read-only verbs -----------------------------------------------------
$checks = @(
  @{ Name = 'help';    Args = @('help');    Match = 'image-stack' },
  @{ Name = 'presets'; Args = @('presets'); Match = 'Anima' },
  @{ Name = 'status';  Args = @('status');  Match = 'image stack status' },
  @{ Name = 'mcp';     Args = @('mcp');     Match = 'mcpServers' }
)
foreach ($c in $checks) {
  $r = Invoke-Cli $c.Args
  if ($r.Exit -eq 0 -and $r.Text -match [regex]::Escape($c.Match)) {
    Pass "verb $($c.Name) exits 0"
  } else {
    Fail "verb $($c.Name) exit=$($r.Exit) expected text '$($c.Match)'"
  }
}

# `comfy-forge --help` is the first thing an agent runs. The registered command
# passes its arguments straight to this script, where --help used to be an unknown
# parameter and the command failed.
foreach ($flag in @('--help', '-h', '-Help')) {
  $r = Invoke-Cli @($flag)
  if ($r.Exit -eq 0 -and $r.Text -match 'capabilities' -and $r.Text -match 'model3d\.ps1') {
    Pass "$flag prints the help, every verb and the sibling tools"
  } else {
    Fail "$flag exit=$($r.Exit): $($r.Text.Trim())"
  }
}

# capabilities: one JSON object, every lane, on any machine (no backend needed).
$r = Invoke-Cli @('capabilities')
$caps = $null
try { $caps = $r.Text | ConvertFrom-Json } catch { }
$lanes = @()
if ($caps -and $caps.lanes) { $lanes = @($caps.lanes.PSObject.Properties.Name) }
$wanted = @('image', 'workflow', 'model3d', 'music', 'facevideo', 'dataset', 'merge', 'mcp')
if ($r.Exit -eq 0 -and $caps -and -not @($wanted | Where-Object { $lanes -notcontains $_ }).Count -and
    $caps.version -eq (Get-Content -LiteralPath (Join-Path $repo 'VERSION') -Raw).Trim() -and $caps.backend.start -match 'start') {
  Pass 'capabilities is valid JSON with every lane, the version and the start command'
} else {
  Fail "capabilities exit=$($r.Exit) lanes=$($lanes -join ',')"
}
foreach ($lane in $wanted) {
  if ($caps -and $caps.lanes.$lane.command -and $caps.lanes.$lane.ready -is [bool]) { continue }
  Fail "capabilities lane '$lane' lacks a command or a ready flag"
}
# Bounded listings: capabilities (and doctor, below) are one compact line under 8 KB
# by default; -Full (or --full) carries the route keywords and the rest.
function Test-Listing($Verb, $Result) {
  $bytes = [Text.Encoding]::UTF8.GetByteCount($Result.Text.Trim())
  if ($Result.Exit -eq 0 -and $bytes -lt 8192 -and $Result.Text.Trim() -notmatch "`n") { Pass "$Verb is one compact line of $bytes bytes (< 8192)" }
  else { Fail "$Verb default listing: exit=$($Result.Exit) bytes=$bytes" }
}
Test-Listing 'capabilities' $r

# --version: every command prints "comfy-forge <VERSION>" and exits 0. The ps1 CLI
# used to answer with a PowerShell parameter-binding error.
$ver = (Get-Content -LiteralPath (Join-Path $repo 'VERSION') -Raw).Trim()
$expect = "comfy-forge $ver"
$r = Invoke-Cli @('--version')
if ($r.Exit -eq 0 -and $r.Text.Trim() -eq $expect) {
  Pass "image-stack.ps1 --version prints '$expect'"
} else {
  Fail "image-stack.ps1 --version exit=$($r.Exit): $($r.Text.Trim())"
}
$pyExe = if ($env:COMFY_PYTHON) { $env:COMFY_PYTHON } else { 'python' }
foreach ($tool in 'music.py', 'model3d.py', 'anima_dataset.py') {
  $ErrorActionPreference = 'Continue'
  $o = (& $pyExe (Join-Path $repo "TOOLS/$tool") --version 2>&1 | Out-String).Trim()
  $c = $LASTEXITCODE
  $ErrorActionPreference = 'Stop'
  if ($c -eq 0 -and $o -eq $expect) { Pass "$tool --version prints '$expect'" }
  else { Fail "$tool --version exit=$c : $o" }
}
# doctor: the health-check alias. Same machine-readable report as capabilities, and
# it must exit 0 even with no backend, so a cold stack is data, not a failed command.
$r = Invoke-Cli @('doctor')
$doc = $null
try { $doc = $r.Text | ConvertFrom-Json } catch { }
$badArea = @()
if ($doc -and $doc.health) { $badArea = @($doc.health.problems | Where-Object { @('toolchain', 'discovery', 'payload') -notcontains $_.area -or -not $_.fix -or -not $_.problem }) }
if ($r.Exit -eq 0 -and $doc -and $doc.ready -and $r.Text.Length -lt 6000 -and $doc.version -and $null -ne $doc.health.ok -and @($doc.health.checked.PSObject.Properties).Count -eq 3 -and
    -not $badArea.Count -and ($doc.health.ok -eq (-not @($doc.health.problems | Where-Object { $_.severity -eq 'error' }).Count))) {
  Pass 'doctor exits 0 with a short health verdict: problems split by cause, each with its fix, and the lanes that are ready'
} else {
  Fail "doctor exit=$($r.Exit) is not a clean health report: $($r.Text.Trim())"
}
Test-Listing 'doctor' $r

# capabilities.gpu: read-only GPU-Forge state. A stand-in gpuforge prints the JSON the
# real one does; 'none' turns the probe off; a broken one is an error field, never a crash.
$gfDir = Join-Path ([IO.Path]::GetTempPath()) ('cf-gpuforge-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $gfDir -Force | Out-Null
$savedGf = $env:COMFY_FORGE_GPUFORGE
try {
  $fake = Join-Path $gfDir 'gpuforge.cmd'
  [IO.File]::WriteAllText($fake, "@echo {""ok"": true, ""command"": ""oc status"", ""data"": {""identity"": {""name"": ""Test GPU""}, ""core_offset"": {""offset"": 135}, ""mem_offset_nvml"": {""offset"": 1000}, ""power"": {""limit_w"": 352.0, ""default_w"": 320.0}}, ""errors"": []}`r`n")
  $broken = Join-Path $gfDir 'broken.cmd'
  [IO.File]::WriteAllText($broken, "@echo not json`r`n@exit /b 3`r`n")
  $env:COMFY_FORGE_GPUFORGE = $fake
  $g = $null; try { $g = (Invoke-Cli @('capabilities')).Text | ConvertFrom-Json } catch { }
  if ($g -and $g.gpu.available -eq $true -and $g.gpu.card -eq 'Test GPU' -and $g.gpu.core_offset_mhz -eq 135 -and $g.gpu.mem_offset_nvml -eq 1000 -and $g.gpu.power_limit_w -eq 352) {
    Pass 'capabilities reports the GPU-Forge card state (read-only)'
  } else { Fail "capabilities gpu with a stand-in gpuforge: $($g.gpu | ConvertTo-Json -Compress)" }
  $env:COMFY_FORGE_GPUFORGE = 'none'
  $g = $null; try { $g = (Invoke-Cli @('capabilities')).Text | ConvertFrom-Json } catch { }
  if ($g -and $g.gpu.available -eq $false -and -not $g.gpu.command -and $g.gpu.unlock) {
    Pass 'capabilities without gpuforge says gpu.available false and still names the commands'
  } else { Fail "capabilities gpu without gpuforge: $($g.gpu | ConvertTo-Json -Compress)" }
  $env:COMFY_FORGE_GPUFORGE = $broken
  $r = Invoke-Cli @('doctor'); $g = $null; try { $g = $r.Text | ConvertFrom-Json } catch { }
  if ($r.Exit -eq 0 -and $g -and $g.gpu.available -eq $false -and $g.gpu.error) {
    Pass 'a gpuforge that prints no JSON is an error field, and doctor still exits 0'
  } else { Fail "doctor with a broken gpuforge: exit=$($r.Exit) $($r.Text.Trim())" }
} finally {
  $env:COMFY_FORGE_GPUFORGE = $savedGf
  Remove-Item -LiteralPath $gfDir -Recurse -Force -ErrorAction SilentlyContinue
}

# An unreadable install record (a half-written or hand-edited anima-swarmui.json)
# used to crash every verb with a ConvertFrom-Json traceback, doctor included. Now it
# is reported: status says so and exits 0, doctor puts it in the JSON and exits 0.
$badState = Join-Path ([IO.Path]::GetTempPath()) ('cf-badstate-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $badState -Force | Out-Null
$savedState = $env:COMFY_FORGE_STATE_DIR; $savedPorts = $env:COMFY_FORGE_PROBE_PORTS; $savedSwarm = $env:SWARMUI_ROOT
try {
  [IO.File]::WriteAllText((Join-Path $badState 'anima-swarmui.json'), '{not json')
  $env:COMFY_FORGE_STATE_DIR = $badState
  $env:COMFY_FORGE_PROBE_PORTS = '1'
  $env:SWARMUI_ROOT = ''
  $r = Invoke-Cli @('doctor')
  $doc = $null
  try { $doc = $r.Text | ConvertFrom-Json } catch { }
  $hit = @()
  if ($doc -and $doc.health) { $hit = @($doc.health.problems | Where-Object { $_.area -eq 'discovery' -and $_.check -eq 'install record' -and $_.fix }) }
  if ($r.Exit -eq 0 -and $doc -and $doc.ready -and $doc.install_record.readable -eq $false -and $doc.install_record.error -and $hit.Count) {
    Pass 'doctor exits 0 and reports an unreadable install record in the JSON, as a discovery problem with its fix'
  } else {
    Fail "doctor with an unreadable install record: exit=$($r.Exit) $($r.Text.Trim())"
  }
  $r = Invoke-Cli @('status')
  if ($r.Exit -eq 0 -and $r.Text -match 'install record' -and $r.Text -notmatch 'ConvertFrom-Json') {
    Pass 'status exits 0 and names the unreadable install record'
  } else {
    Fail "status with an unreadable install record: exit=$($r.Exit) $($r.Text.Trim())"
  }
} finally {
  $env:COMFY_FORGE_STATE_DIR = $savedState; $env:COMFY_FORGE_PROBE_PORTS = $savedPorts; $env:SWARMUI_ROOT = $savedSwarm
  Remove-Item -LiteralPath $badState -Recurse -Force -ErrorAction SilentlyContinue
}

# The three Python launchers share TOOLS\py-launch.ps1; each must still forward its
# arguments untouched (a param block would swallow --out) and pass the exit code on.
$launchTmp = Join-Path ([IO.Path]::GetTempPath()) ('cf-launch-' + [guid]::NewGuid().ToString('N').Substring(0, 8) + '.json')
try {
  foreach ($l in @(@{ File = 'music.ps1'; Args = @('build', '--tags', 'test', '--out', $launchTmp) },
                   @{ File = 'model3d.ps1'; Args = @('build', '--image', 'x.png', '--out', $launchTmp) },
                   @{ File = 'dataset.ps1'; Args = @('--help') })) {
    Remove-Item -LiteralPath $launchTmp -Force -ErrorAction SilentlyContinue
    $ErrorActionPreference = 'Continue'
    $out = & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $repo "TOOLS\$($l.File)") @($l.Args) 2>&1 | Out-String
    $code = $LASTEXITCODE
    $ErrorActionPreference = 'Stop'
    $ok = $code -eq 0 -and ($l.File -eq 'dataset.ps1' -or (Test-Path -LiteralPath $launchTmp))
    if ($ok) { Pass "$($l.File) forwards its arguments and exit code" } else { Fail "$($l.File) exit=$code $($out.Trim())" }
  }
  $ErrorActionPreference = 'Continue'
  $null = & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $repo 'TOOLS\music.ps1') generate --bpm notanumber 2>&1
  $code = $LASTEXITCODE
  $ErrorActionPreference = 'Stop'
  if ($code -eq 2) { Pass 'a launcher passes the tool''s own exit code on (2 = bad arguments)' } else { Fail "music.ps1 bad argument exit=$code, expected 2" }
  # 0.16.0 audit A21: a name that is not a working interpreter (the Microsoft Store
  # alias stub prints a message and exits 9009) is skipped for the next candidate.
  $stubDir = Join-Path ([IO.Path]::GetTempPath()) ('cf-stub-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
  New-Item -ItemType Directory -Path $stubDir | Out-Null
  $stub = Join-Path $stubDir 'python.cmd'
  [IO.File]::WriteAllText($stub, "@echo Python was not found; run without arguments to install from the Microsoft Store`r`n@exit /b 9009`r`n")
  $savedPy = $env:COMFY_FORGE_PYTHON
  try {
    $env:COMFY_FORGE_PYTHON = $stub
    $ErrorActionPreference = 'Continue'
    $out = & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $repo 'TOOLS\music.ps1') --help 2>&1 | Out-String
    $code = $LASTEXITCODE
    $ErrorActionPreference = 'Stop'
    if ($code -eq 0 -and $out -match 'usage: music\.py' -and $out -notmatch 'Microsoft Store') { Pass 'A21 a Store-stub interpreter is skipped for a working one' }
    else { Fail "A21 Store stub: exit=$code $($out.Trim())" }
  } finally {
    $env:COMFY_FORGE_PYTHON = $savedPy
    Remove-Item -LiteralPath $stubDir -Recurse -Force -ErrorAction SilentlyContinue
  }
} finally { Remove-Item -LiteralPath $launchTmp -Force -ErrorAction SilentlyContinue }

# --- 2. call graph: no call to a missing helper ------------------------------
$files = @($cli) + @(Get-ChildItem (Join-Path $repo 'TOOLS') -Filter '*-lib.ps1' | ForEach-Object FullName) + @(Join-Path $repo 'TOOLS\py-launch.ps1')
$defined = @{}
$calls = @{}
foreach ($f in $files) {
  $errs = $null
  $ast = [System.Management.Automation.Language.Parser]::ParseFile($f, [ref]$null, [ref]$errs)
  if ($errs -and $errs.Count) { Fail "parse $([IO.Path]::GetFileName($f)): $($errs[0].Message)" }
  foreach ($fn in $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true)) {
    $defined[$fn.Name] = $true
  }
  foreach ($cmd in $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] }, $true)) {
    $head = $cmd.GetCommandName()
    if (-not $head) { continue }                       # $var | & { }
    if ($head -match '^(foreach|if|while|switch|return|throw)$') { continue }
    $calls[$head] = $true
  }
}
$missing = @()
foreach ($name in $calls.Keys) {
  if ($defined.ContainsKey($name)) { continue }
  if (Get-Command $name -ErrorAction SilentlyContinue) { continue }
  $missing += $name
}
if ($missing.Count -eq 0) {
  Pass "call graph resolves ($($calls.Count) commands, $($defined.Count) local functions)"
} else {
  Fail "calls to undefined helpers: $($missing -join ', ')"
}

# The specific regression this test exists for.
if ($defined.ContainsKey('Get-NodePackDrift')) {
  Pass 'Get-NodePackDrift is defined'
} else {
  Fail 'Get-NodePackDrift missing - status will throw'
}

# --- 3. error paths refuse cleanly, before side effects ---------------------
$r = Invoke-Cli @('merge')
if ($r.Exit -ne 0 -and $r.Text -match 'donor') {
  Pass 'merge without donors refuses'
} else {
  Fail "merge without donors: exit=$($r.Exit)"
}

# Weight-count validation sits behind the base check, and reaching it honestly
# needs a real checkpoint - that path is covered by TESTS/test_merge.py.

$r = Invoke-Cli @('merge', '-Donors', 'no-such-file.safetensors', '-Weights', '0.5', '-Out', (Join-Path $env:TEMP 'should-not-exist.safetensors'))
$written = Test-Path -LiteralPath (Join-Path $env:TEMP 'should-not-exist.safetensors')
if ($r.Exit -ne 0 -and -not $written) {
  Pass 'merge with a missing donor refuses and writes nothing'
} else {
  Fail "merge missing donor: exit=$($r.Exit) wrote=$written"
}

$r = Invoke-Cli @('generate', '-Preset', 'no such preset', '-Count', '1')
# The contract is "refuse, and say why". Which reason comes first depends on the
# machine: without SwarmUI the backend check fires before the preset is looked at,
# so the message is about SwarmUI rather than the preset name.
if ($r.Exit -ne 0 -and $r.Text) {
  Pass "generate with an unknown preset refuses ($($r.Text.Trim()))"
} else {
  Fail "generate unknown preset: exit=$($r.Exit) text=$($r.Text)"
}

# -Weights 0.85,0.75 typed in a PowerShell session arrives as an array; a [string]
# parameter refused it with "Cannot convert value to type System.String".
$weightsType = (Get-Command $cli).Parameters['Weights'].ParameterType
if ($weightsType -eq [string[]]) { Pass '-Weights accepts a list typed in a PowerShell session' }
else { Fail "-Weights is $weightsType; a session call with 0.85,0.75 will not bind" }

# --- 3b. mcp -Write edits a config without damaging the rest of it -----------
$mcpDir = Join-Path ([IO.Path]::GetTempPath()) ('mcp-write-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $mcpDir -Force | Out-Null
try {
  $agentFile = Join-Path $mcpDir 'agent.json'
  $accent = [string][char]0xE9
  # 16 levels: deeper than the depth the old ConvertTo-Json call kept.
  $nested = '"leaf"'
  foreach ($i in 1..16) { $nested = '{"n' + $i + '":' + $nested + '}' }
  $body = '{"name":"caf' + $accent + '","tree":' + $nested + ',"mcpServers":{"other":{"command":"x"}}}'
  [IO.File]::WriteAllText($agentFile, $body, (New-Object Text.UTF8Encoding $false))
  $r = Invoke-Cli @('mcp', '-Write', '-Agent', $agentFile, '-Port', '8188')
  $bytes = [IO.File]::ReadAllBytes($agentFile)
  $text = [Text.Encoding]::UTF8.GetString($bytes)
  $backup = @(Get-ChildItem -LiteralPath $mcpDir -Filter 'agent.json.bak-*')
  if ($r.Exit -eq 0 -and $text -match '"comfyui"' -and $text -match '"other"') {
    Pass 'mcp -Write adds the server and keeps the others'
  } else { Fail "mcp -Write: exit=$($r.Exit) $($r.Text.Trim())" }
  if ($text -match '"COMFYUI_MCP_PANEL_AUTOINSTALL":\s*"0"') {
    Pass 'mcp -Write keeps the server from installing its panel into ComfyUI'
  } else { Fail 'mcp -Write left the panel auto-install on' }
  if ($text.Contains('caf' + $accent) -and $bytes[0] -eq 0x7B) {
    Pass 'mcp -Write keeps non-ASCII text and adds no BOM'
  } else { Fail 'mcp -Write changed the text encoding of the config' }
  if ($text -match '"n1":\s*"leaf"' -and $text -notmatch '@\{') {
    Pass 'mcp -Write keeps deeply nested values'
  } else { Fail 'mcp -Write flattened a nested value' }
  if ($backup.Count -eq 1 -and [IO.File]::ReadAllText($backup[0].FullName, (New-Object Text.UTF8Encoding $false)) -eq $body) {
    Pass 'mcp -Write keeps the previous config as a backup'
  } else { Fail "mcp -Write backup count=$($backup.Count)" }
} finally {
  Remove-Item -LiteralPath $mcpDir -Recurse -Force -ErrorAction SilentlyContinue
}

# --- 4. install: only safe where no real SwarmUI exists ---------------------
$swarm = Get-RealSwarmRoot
if ($swarm) {
  Skip "install not run: a real SwarmUI exists at $swarm (would install for real)"
} else {
  $r = Invoke-Cli @('install')
  if ($r.Exit -ne 0 -and $r.Text -match 'SwarmUI|not found') {
    Pass 'install refuses without a SwarmUI install'
  } else {
    Fail "install without SwarmUI: exit=$($r.Exit)"
  }
}

# --- 4b. the machine contract: named errors, JSON on failure, routing, health --
function Get-LastJson([string]$Text) {
  # The closing JSON line of a run that also printed text before it.
  $lines = @($Text -split "`r?`n" | Where-Object { $_.Trim().StartsWith('{') })
  if (-not $lines.Count) { return $null }
  try { return ($lines[-1] | ConvertFrom-Json) } catch { return $null }
}

$r = Invoke-Cli @('genrate', '-Prompt', 'x')
if ($r.Exit -eq 2 -and $r.Text -match "unknown verb 'genrate'" -and $r.Text -match 'example:' -and $r.Text -match 'next: comfy-forge generate ' -and
    $r.Text -notmatch 'ParameterBinding|CategoryInfo') {
  Pass 'an unknown verb is a usage error (exit 2) with a working example and the verb it was close to'
} else { Fail "unknown verb: exit=$($r.Exit) $($r.Text.Trim())" }

$r = Invoke-Cli @('status', 'stray-word')
if ($r.Exit -eq 2 -and $r.Text -match 'stray-word' -and $r.Text -match 'example:' -and $r.Text -notmatch 'CategoryInfo') {
  Pass 'a stray argument is named, with an example (exit 2)'
} else { Fail "stray argument: exit=$($r.Exit) $($r.Text.Trim())" }

# The fleet usage contract: with --json a usage error is one JSON object on stdout,
# stderr empty, exit 2, with error, fix and the next command (naming a verb).
$errFile = [IO.Path]::GetTempFileName()
try {
  # An unknown verb and `plan` without a request: TESTS/test_agent_contract.py, on both entries.
  foreach ($case in @(@('route', '-Json'), @('status', 'stray', '--json'))) {
    $ErrorActionPreference = 'Continue'
    $out = & powershell -NoProfile -ExecutionPolicy Bypass -File $cli @case 2>$errFile | Out-String
    $code = $LASTEXITCODE
    $ErrorActionPreference = 'Stop'
    $err = [IO.File]::ReadAllText($errFile)
    $j = $null; try { $j = $out | ConvertFrom-Json } catch { }
    if ($code -eq 2 -and -not $err.Trim() -and $j -and $j.ok -eq $false -and $j.usage -eq $true -and $j.error.message -and $j.fix -and
        $j.next -match '^comfy-forge [a-z]+') {
      Pass "usage error '$($case -join ' ')' is one JSON envelope, exit 2, stderr empty, next: $($j.next)"
    } else { Fail "usage envelope '$($case -join ' ')': exit=$code stderr=$($err.Trim()) out=$($out.Trim())" }
  }
} finally { Remove-Item -LiteralPath $errFile -Force -ErrorAction SilentlyContinue }

# plan: the request as several plain words (one quoted request: test_agent_contract.py; -Prompt: route below).
foreach ($planArgs in @(, @('plan', 'make', 'a', 'sprite', '--json'))) {
  $r = Invoke-Cli $planArgs
  $j = $null; try { $j = $r.Text | ConvertFrom-Json } catch { }
  if ($r.Exit -eq 0 -and $j -and $j.ok -eq $true -and $j.request -eq 'make a sprite' -and $j.routes[0].lane -eq 'image' -and $j.next) {
    Pass "plan routes '$($planArgs -join ' ')' to the image lane with the next command"
  } else { Fail "plan '$($planArgs -join ' ')': exit=$($r.Exit) $($r.Text.Substring(0, [Math]::Min(300, $r.Text.Length)))" }
}

$r = Invoke-Cli @('generate', '-Preset', 'no such preset', '-NoStart', '-Json')
$j = Get-LastJson $r.Text
if ($r.Exit -eq 1 -and $j -and $j.ok -eq $false -and $j.verb -eq 'generate' -and $j.error.message -match 'no preset named|no SwarmUI install found') {
  Pass 'a failed -Json run still ends with one JSON object (ok=false, the message)'
} else { Fail "generate failure JSON: exit=$($r.Exit) $($r.Text.Trim())" }

# 0.16.0 audit A20: a number option given text is a refusal with the JSON line, not
# a PowerShell binding error that ends the run before -Json can answer.
foreach ($case in @(@('-Width', 'abc', 'whole number'), @('-Cfg', '1,5', 'a number'), @('-Seed', '1.5', 'whole number'),
    @('-Cfg', 'NaN', 'a number'), @('-Upscale', 'Infinity', 'a number'))) {
  $r = Invoke-Cli @('generate', '-Prompt', 'x', $case[0], $case[1], '-NoStart', '-Json')
  $j = Get-LastJson $r.Text
  if ($r.Exit -eq 1 -and $j -and $j.ok -eq $false -and $j.error.message -match [regex]::Escape($case[0]) -and
      $j.error.message -match $case[2] -and $j.error.example -match [regex]::Escape($case[0]) -and $r.Text -notmatch 'ParameterArgument|CategoryInfo') {
    Pass "A20 $($case[0]) $($case[1]) is refused with the JSON line and an example"
  } else { Fail "A20 $($case[0]) $($case[1]): exit=$($r.Exit) $($r.Text.Trim())" }
}

$r = Invoke-Cli @('presets', '-Json')
$j = $null; try { $j = $r.Text | ConvertFrom-Json } catch { }
if ($r.Exit -eq 0 -and $j -and $j.count -ge 1 -and @($j.presets).Count -eq $j.count -and $j.presets[0].name -and $j.presets[0].family) {
  Pass 'presets -Json is JSON only: every preset with its family and settings'
} else { Fail "presets -Json: exit=$($r.Exit) $($r.Text.Substring(0, [Math]::Min(200, $r.Text.Length)))" }

$r = Invoke-Cli @('mcp', '-Json')
$j = $null; try { $j = $r.Text | ConvertFrom-Json } catch { }
if ($r.Exit -eq 0 -and $j -and $j.mcpServers.comfyui.command -eq 'npx') { Pass 'mcp -Json is JSON only' }
else { Fail "mcp -Json: exit=$($r.Exit) $($r.Text.Trim())" }
if ($j -and $j.mcpServers.comfyui.env.COMFYUI_MCP_PANEL_AUTOINSTALL -ceq '0') { Pass 'mcp -Json switches the panel auto-install off' }
else { Fail 'mcp -Json leaves the panel auto-install on' }

# The lane, and a command that does what was asked: `next` used to be one fixed line per
# lane, so a song with vocals came back --instrumental and an edit without -InitImage.
foreach ($case in @(
    @{ Ask = 'restyle my character portrait and remove the background'; Lane = 'image'; Has = '-InitImage <file> -Transparent '; Not = '-Upscale' },
    @{ Ask = 'a mesh from this concept picture'; Lane = 'model3d'; Has = '--image <file>'; Not = '--prompt|--budget' },
    @{ Ask = 'a 3D model of a dragon creature'; Lane = 'model3d'; Has = '--prompt "<object>"|--budget character'; Not = '--image' },
    @{ Ask = 'a lofi song with vocals, 2.5 minutes'; Lane = 'music'; Has = '--lyrics-file|--duration 150 '; Not = '--instrumental' },
    @{ Ask = 'boss theme, no vocals, 90 seconds of music'; Lane = 'music'; Has = '--instrumental|--duration 90 '; Not = '--lyrics' },
    @{ Ask = 'a 10 second video of a dragon flying'; Lane = 'workflow'; Has = 'templates "|video|dragon'; Not = ' of ' },
    @{ Ask = 'animate this portrait to wink'; Lane = 'facevideo'; Has = 'pose --image'; Not = 'templates' },
    @{ Ask = 'prepare a tagged folder for LoRA training'; Lane = 'dataset'; Has = 'inspect'; Not = 'generate' })) {
  $r = Invoke-Cli @('route', '-Prompt', $case.Ask)
  $j = $null; try { $j = $r.Text | ConvertFrom-Json } catch { }
  # The command itself, not `next`: on a machine without the lane's models next is its fix.
  $has = $j -and -not @($case.Has -split '\|' | Where-Object { -not "$($j.routes[0].command)".Contains($_) }).Count
  if ($r.Exit -eq 0 -and $has -and @($j.routes).Count -ge 1 -and $j.routes[0].lane -eq $case.Lane -and $j.routes[0].guide -and
      ($j.next -eq $j.routes[0].command -or $j.next -eq $j.routes[0].fix) -and $j.routes[0].command -notmatch $case.Not) {
    Pass "route sends '$($case.Ask)' to $($case.Lane) with the options it asks for"
  } else { Fail "route '$($case.Ask)': exit=$($r.Exit) first=$(if ($j) { $j.routes[0].lane }) $($r.Text.Substring(0, [Math]::Min(200, $r.Text.Length)))" }
}
$r = Invoke-Cli @('plan', 'turn', 'day', 'into', 'dusk')
$j = $null; try { $j = $r.Text | ConvertFrom-Json } catch { }
if ($r.Exit -eq 0 -and $j -and -not @($j.routes).Count -and $j.next -match 'workflow(\.py)?.* templates "day dusk"') { Pass 'a request no lane names becomes a search over the ComfyUI workflows' }
else { Fail "plan without a lane: exit=$($r.Exit) $($r.Text.Trim())" }
$r = Invoke-Cli @('music', 'build', '--tags', 'dub techno, slow', '--duration', '30', '--set', 'cfg=2')
if ($r.Exit -eq 0 -and $r.Text -match 'dub techno, slow') { Pass 'a lane name runs that lane with its options as typed' }
else { Fail "music through the CLI: exit=$($r.Exit) $($r.Text.Substring(0, [Math]::Min(300, $r.Text.Length)))" }
$r = Invoke-Cli @('route')
if ($r.Exit -eq 2 -and $r.Text -match 'example:') { Pass 'route without -Prompt is a usage error that says how to call it' }
else { Fail "route without -Prompt: exit=$($r.Exit) $($r.Text.Trim())" }

$r = Invoke-Cli @('doctor', '-Full')
$j = $null; try { $j = $r.Text | ConvertFrom-Json } catch { }
foreach ($lane in @('image', 'model3d', 'music', 'dataset')) {
  if (-not ($r.Exit -eq 0 -and $j -and (Test-Path -LiteralPath $j.lanes.$lane.guide) -and @($j.lanes.$lane.keywords).Count)) {
    Fail "doctor -Full lane $lane has no guide file or no keywords"
  }
}

$r = Invoke-Cli @('verify', '-Json', '-Only', 'Test-Version')
$j = $null; try { $j = $r.Text | ConvertFrom-Json } catch { }
if ($r.Exit -eq 0 -and $j -and $j.mode -eq 'only' -and $j.passed -eq 1 -and $null -ne $j.failures -and @($j.failures).Count -eq 0 -and $j.checks[0].seconds -ge 0) {
  Pass 'verify -Json runs the gate and ends with a failures list'
} else { Fail "verify -Json: exit=$($r.Exit) $($r.Text.Substring(0, [Math]::Min(300, $r.Text.Length)))" }

# --- 5. a nonstandard install is still discovered ----------------------------
$fake = Join-Path ([IO.Path]::GetTempPath()) ('swarm-probe-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $fake -Force | Out-Null
$savedRoot = $env:SWARMUI_ROOT
try {
  $env:SWARMUI_ROOT = $fake
  $out = & powershell -NoProfile -ExecutionPolicy Bypass -File $PSCommandPath -DiscoveryOnly 2>&1 | Out-String
  if ($out -match [regex]::Escape($fake)) {
    Pass 'a nonstandard install via SWARMUI_ROOT is discovered (install would be skipped)'
  } else {
    Fail "nonstandard install not discovered: $($out.Trim())"
  }
} finally {
  $env:SWARMUI_ROOT = $savedRoot
  Remove-Item -LiteralPath $fake -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host ''
if ($fail -gt 0) {
  Write-Host "CLI SURFACE: FAIL ($fail failed, $skip skipped)"
  exit 1
}
Write-Host "CLI SURFACE: PASS ($skip skipped)"
exit 0

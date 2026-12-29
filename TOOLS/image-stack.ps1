<#
.SYNOPSIS
  One entry point for generation through a local SwarmUI / ComfyUI: images, any ComfyUI
  workflow, 3D models, music, face video, datasets, checkpoint merges and the install.

.DESCRIPTION
  Each verb does one job and reports the real result. The presets, lanes and routing
  are shortcuts: `workflow` runs any graph the installed ComfyUI can run, and
  `generate -Set key=value` reaches every parameter SwarmUI has.

  Verbs:
    status                        what is installed, running, and available
    capabilities [-Full]          the same as one compact JSON object: every lane (image,
                                 music, 3D, dataset, merge, MCP), whether it is ready, and
                                 the command that runs it or fixes it. Brief by default
                                 (under 8 KB); -Full adds route keywords, every missing
                                 file, every checkpoint and the GPU notes
    plan <request>                which lane and command fit a request, as JSON (the same
                                 as route; the request may be -Prompt or plain words)
    start [-Wait <seconds>]       start SwarmUI headless (no window, no browser) and wait
                                 for its API and its ComfyUI backend; standalone ComfyUI
                                 when there is no SwarmUI
    stop [-Force]                 stop the backend `start` launched; one you started
                                 yourself is left alone, and one that is rendering is
                                 not stopped unless -Force is given
    install [-IncludeOptional]    fetch everything missing: models, node pack, deps
    presets [-Name <preset>]      list presets, or show one preset's settings
    generate -Prompt <text> [-Preset <name>] [-Model <name>] [-Negative <text>] [-NegativeAppend <text>]
             [-Width n -Height n] [-Seed n] [-Count n] [-Steps n] [-Cfg n] [-Out <dir>]
             [-Edit <file>[,<file>]]     change a picture by instruction ("make the jacket red"):
                                 the pictures go to an instruction-edit model, picked with its
                                 preset when neither is named
             [-InitImage <file> [-Creativity 0..1] [-Mask <file>]]   image to image, inpaint
             [-Lora name[:weight],...] [-Transparent] [-Tileable] [-Upscale 1.5]
             [-Set key=value,...] [-Json] [-NoStart]
                                 render through SwarmUI's API. The backend is started
                                 when it is down (-NoStart refuses instead). Without
                                 -Model the preset's model is used, else one SwarmUI has
                                 for that preset's family; with -Model and no -Preset, a
                                 preset of that model's family, else SwarmUI's own
                                 defaults (-Preset none asks for those). -Set reaches
                                 every SwarmUI parameter; key=@file sends a picture or a
                                 text file. Every image gets a .json sidecar; -Json ends
                                 the output with one JSON line.
    workflow templates|show|fetch|run|build|nodes|models ...
                                 run any ComfyUI workflow: the templates ComfyUI ships
                                 (video, edits, audio, 3D, upscaling), a workflow file or
                                 the graph inside a PNG. `workflow --help` has the options
    model3d | music | facevideo | dataset | window ...
                                 the other lanes; everything after the name goes to that
                                 tool unchanged (`comfy-forge music --help`)
    merge -Donors a,b [-Weights 0.85,0.75] [-Out <file>] [-Scale 1.0]
                                 4-way Anima checkpoint merge to a real file
    mcp [-Write -Agent <claude|path>]
                                 print a ComfyUI MCP client config, or write it into
                                 a JSON agent config (the old file is kept as a backup)
    python                        print the interpreter this stack uses (the one
                                 that has torch); exit 1 when none is found
    doctor [-Full]                `health`: problems by cause (toolchain, discovery, payload),
                                 each with its fix, and which lanes are ready.
                                 Always exits 0; read `health.ok`
    route -Prompt <request>       which lane fits a request: its command, its guide and
                                 what to avoid, as JSON
    verify [-Quick] [-Only P] [-Json]  run every local check (TOOLS\preflight.ps1) and end with
                                 a `failures` list; -Quick skips the slow suites

  -Json: `generate`, `start`, `stop` and `merge` end with one JSON line; `presets`, `mcp`,
  `route`, `plan`, `verify`, `capabilities` and `doctor` print JSON only. A command that fails
  with -Json prints {"ok":false,"error":{"message":...,"example":...}} last. Exit 0 done,
  1 refused or failed, 2 usage (unknown verb or argument, a missing request): with -Json
  that is one JSON object only, {"ok":false,"usage":true,"error":...,"fix":...,"next":...}.

  Each lane also has its own launcher: TOOLS\workflow.ps1, model3d.ps1, music.ps1,
  facevideo.ps1, dataset.ps1. TOOLS\game-ready.ps1 takes a generated .glb to a mesh
  under the triangle budget (Asset Forge). Weights are opt-in: `workflow fetch`,
  TOOLS\Install-3DModels.ps1, Install-MusicModels.ps1, Install-FaceVideoModels.ps1.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File TOOLS\image-stack.ps1 status
  powershell -ExecutionPolicy Bypass -File TOOLS\image-stack.ps1 generate -Prompt "neon rain city" -Preset "Anima - Author Daily (Euler + SGM)"
  powershell -ExecutionPolicy Bypass -File TOOLS\image-stack.ps1 merge -Donors "a.safetensors","b.safetensors" -Weights 0.85,0.75
#>
[CmdletBinding()]
param(
  # Checked in the body, not by ValidateSet: a wrong verb then gets one line that
  # names the verbs and an example, not a PowerShell error record.
  [Parameter(Position = 0)]
  [string]$Verb = 'status',

  [string]$Preset = 'Anima - Author Daily (Euler + SGM)',
  [string]$Prompt = 'a weathered stone lighthouse on a basalt cliff at dawn, sea spray, volumetric light, cinematic',
  # Empty means "choose": the preset's own model, else one SwarmUI lists for the
  # preset's family. A fixed default named a file many installs do not have.
  [string]$Model = '',
  [string]$Negative = '',
  # Added to the negative prompt (the preset's, or -Negative's) instead of replacing it.
  [string]$NegativeAppend = '',
  [string]$InitImage = '',
  [string[]]$Edit = @(),
  # The numbers below bind as [object] and are checked after the verb (Assert-NumberParams):
  # a typed [int] turned `-Width abc` into a PowerShell binding error before this script
  # ran, with no JSON line and no example. They are real numbers again after the check.
  # Keep a [type] on every parameter: Asset Forge finds the options by `[type]$Name`.
  [object]$Creativity = -1,
  [string]$Mask = '',
  [string[]]$Lora = @(),
  [switch]$Transparent,
  [switch]$Tileable,
  [object]$Upscale = 0,
  [switch]$Json,
  [switch]$NoStart,
  [object]$Wait = 300,
  [object]$Width = 1024,
  [object]$Height = 1024,
  [object]$Steps = 0,
  [object]$Cfg = 0,
  [object]$Seed = -1,
  [object]$Count = 1,
  [string]$Out = '',
  [string]$Name = '',
  [string[]]$Donors = @(),
  # A list, so `-Weights 0.85,0.75` binds from a PowerShell session as well as
  # from `powershell -File`, where the same text arrives as one string.
  [string[]]$Weights = @(),
  [string]$Base = '',
  [object]$Scale = 1.0,
  [string]$Method = 'task-arithmetic',
  [switch]$IncludeOptional,
  [switch]$Force,
  [switch]$AcceptFallbackAnchor,
  [switch]$Write,
  [switch]$NoMirror,
  [string]$Agent = 'hermes',
  [object]$Port = 0,
  # `comfy-forge --help` arrives here as a parameter named "-help".
  [Alias('-help', 'h')]
  [switch]$Help,
  # `comfy-forge --version` arrives here as a parameter named "-version".
  [Alias('-version')]
  [switch]$Version,
  [switch]$Quick,
  # capabilities / doctor / status -Json: the whole report (route keywords, every
  # missing file, every checkpoint, GPU notes). The default is the brief report.
  [switch]$Full,
  # verify: run only the checks whose name or file matches this pattern.
  [string]$Only = '',
  # Anything that matched no parameter lands here and is reported by name.
  [Parameter(ValueFromRemainingArguments = $true)]
  [object[]]$Rest = @()
)

# -Set is read here and not bound above, because PowerShell stops before the script when an
# option comes twice, and `--set a=1 --set b=2` is how the lanes' own options are written.
[string[]]$Set = @()
[bool]$setValues = $false
$Rest = @(foreach ($word in $Rest) {
    if ("$word" -match '^--?set:?$') { $setValues = $true }
    elseif ("$word" -match '^-\D') { $setValues = $false; $word }
    elseif ($setValues) { $Set += @($word | ForEach-Object { "$_" }) }
    else { $word }
  })

$ErrorActionPreference = 'Stop'
$BoundParams = $PSBoundParameters                 # inside a function that name means the function's own
$Root = Split-Path -Parent $PSScriptRoot          # repo root (this file lives in TOOLS\)
. (Join-Path $PSScriptRoot 'mirror-lib.ps1')      # hard-link/copy primitives
. (Join-Path $PSScriptRoot 'node-pack-lib.ps1')   # node-pack state + clone guard
. (Join-Path $PSScriptRoot 'comfy-root-lib.ps1')  # ComfyUI candidate folders, Asset Forge locator
# Standalone by default; a record left by the old bundle path is still honoured.
# COMFY_FORGE_STATE_DIR moves the whole state folder (install record, backend
# record, logs); the tests use it so they never read or write the real one.
# One resolver for every script (comfy-root-lib.ps1): it also knows where the folder
# goes when this runs inside a packaged host that redirects %LOCALAPPDATA%.
$StateDir = Get-ComfyForgeStateRoot
# The install record: the first of comfy-root-lib.ps1's places that exists (so the
# installers and this script always read the same file), else where install writes it.
$recordPaths = @(Get-InstallRecordPaths)
$StatePath = @($recordPaths | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1)[0]
if (-not $StatePath) { $StatePath = Join-Path $StateDir 'anima-swarmui.json' }
$BackendStatePath = Join-Path $StateDir 'backend.json'

function Invoke-Native([string]$Exe, [object[]]$Arguments) {
  # Run a program whose stderr is expected and return @{ Code; Text }. Under
  # ErrorActionPreference 'Stop', Windows PowerShell 5.1 turns a redirected stderr
  # line into a terminating error, so `& python -c "import torch" 2>$null` ended
  # `status` with a traceback on any Python without torch instead of reporting it.
  $prev = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  try {
    $text = (& $Exe @Arguments 2>&1 | Out-String)
    return @{ Code = [int]$LASTEXITCODE; Text = $text.Trim() }
  }
  catch { return @{ Code = 1; Text = "$_" } }
  finally { $ErrorActionPreference = $prev }
}

function Say($Message) { Write-Host $Message }
function Fail($Message, [string]$Example = '') {
  # doctor must exit 0 whatever happens, so there a refusal becomes an error it reports.
  if ($script:DoctorMode) { throw $Message }
  Write-Host "error  $Message" -ForegroundColor Red
  if ($Example) { Write-Host "       example: $Example" }
  # With -Json the last line is always JSON, so a caller that reads the closing line
  # learns why there is no result without parsing the text above it.
  if ($Json) {
    $line = ConvertTo-AsciiJson ([ordered]@{
        ok = $false; verb = $Verb
        error = [ordered]@{ message = "$Message"; example = $(if ($Example) { $Example } else { $null }) } })
    # Written past the pipeline: a refusal inside `$x = Some-Function` would end up in $x.
    # Only a caller inside a PowerShell session reads this script through its pipeline.
    if (@([Environment]::GetCommandLineArgs() | Where-Object { (Split-Path -Leaf $_ -ErrorAction SilentlyContinue) -eq 'image-stack.ps1' }).Count) { [Console]::Out.WriteLine($line) }
    else { Write-Output $line }
  }
  exit 1
}
function Stop-Usage([string]$Message, [string]$Example, [string]$Fix, [string]$Next) {
  # A command line that cannot become an action: exit 2, before anything runs. With
  # -Json the envelope is the only output, so a caller parses one object and stderr
  # stays empty; without it a person gets the same facts as text.
  if ($Json) {
    Write-Output (ConvertTo-AsciiJson ([ordered]@{
          ok = $false; verb = $Verb; usage = $true
          error = [ordered]@{ message = $Message; example = $(if ($Example) { $Example } else { $null }) }
          fix = $Fix; next = $Next }))
  }
  else {
    Write-Host "error  $Message" -ForegroundColor Red
    if ($Example) { Write-Host "       example: $Example" }
    if ($Next) { Write-Host "       next: $Next" }
  }
  exit 2
}
function Ok($Message) { Write-Host "ok     $Message" -ForegroundColor Green }
function Note($Message) { Write-Host "..     $Message" }

# ---------------------------------------------------------------------------
# Discovery - read what the installer already recorded instead of re-scanning
# every drive. The installer owns detection; this only reads its result.
# ---------------------------------------------------------------------------
function Test-Frontend {
  # Same markers the installer uses, so a recorded path that has since been
  # moved or deleted is not trusted just because it is written in the state file.
  param([string]$Kind, [string]$Root)
  if (-not $Root -or -not (Test-Path -LiteralPath $Root)) { return $false }
  if ($Kind -eq 'SwarmUI') {
    return (Test-Path -LiteralPath (Join-Path $Root 'SwarmUI.sln')) -and
           (Test-Path -LiteralPath (Join-Path $Root 'Data\Backends.fds')) -and
           (Test-Path -LiteralPath (Join-Path $Root 'Models'))
  }
  return (Test-Path -LiteralPath (Join-Path $Root 'main.py')) -and
         (Test-Path -LiteralPath (Join-Path $Root 'comfy\samplers.py')) -and
         (Test-Path -LiteralPath (Join-Path $Root 'models'))
}

function Read-JsonFile([string]$Path) {
  # Every JSON file this tool reads is UTF-8 without a BOM. Windows PowerShell's
  # Get-Content reads that as ANSI and mangles a non-ASCII path inside it.
  return ([IO.File]::ReadAllText($Path, [Text.Encoding]::UTF8) | ConvertFrom-Json)
}
function Read-InstallRecord {
  # The installer's record, read once per run. A half-written or hand-edited file
  # used to end every verb (doctor included) with a ConvertFrom-Json traceback; now
  # it counts as "no record" and the reason is kept for status and capabilities.
  if ($script:InstallRecordRead) { return $script:InstallRecord }
  $script:InstallRecordRead = $true
  $script:InstallRecord = $null
  $script:InstallRecordError = $null
  if (-not (Test-Path -LiteralPath $StatePath)) { return $null }
  try { $script:InstallRecord = Read-JsonFile $StatePath }
  catch { $script:InstallRecordError = $_.Exception.Message }
  return $script:InstallRecord
}

function Get-Frontends {
  $state = Read-InstallRecord
  if (-not $state) { return @() }
  return @($state.frontends | Where-Object { Test-Frontend -Kind $_.kind -Root $_.root })
}

function Get-SwarmRoot {
  $swarm = Get-Frontends | Where-Object { $_.kind -eq 'SwarmUI' } | Select-Object -First 1
  if ($swarm) { return $swarm.root }
  if ($env:SWARMUI_ROOT -and (Test-Path -LiteralPath $env:SWARMUI_ROOT)) { return $env:SWARMUI_ROOT }
  return $null
}

function Get-ComfyRoot {
  $comfy = Get-Frontends | Where-Object { $_.kind -eq 'ComfyUI' } | Select-Object -First 1
  if ($comfy) { return $comfy.root }
  if ($env:COMFYUI_ROOT -and (Test-Path -LiteralPath $env:COMFYUI_ROOT)) { return $env:COMFYUI_ROOT }
  # Standalone installs (portable, venv or plain checkout) are not in the state
  # file, so look in the usual places before giving up. One list, in comfy-root-lib.ps1.
  foreach ($c in @(Get-ComfyCandidateRoots)) {
    if (Test-Frontend -Kind 'ComfyUI' -Root $c) { return $c }
  }
  return $null
}

function Read-BackendRecord {
  # The backend `start` launched, or $null. A record whose process is gone, or
  # whose pid now belongs to a different process, is stale and is removed, so
  # `stop` can never end something this tool did not start.
  if (-not (Test-Path -LiteralPath $BackendStatePath)) { return $null }
  $rec = $null
  try { $rec = Read-JsonFile $BackendStatePath } catch { }
  if ($rec -and $rec.pid -and $rec.started) {
    try {
      $proc = Get-Process -Id ([int]$rec.pid) -ErrorAction Stop
      if ($proc.StartTime.ToUniversalTime().Ticks -eq [int64]$rec.started) { return $rec }
    }
    catch { }
  }
  Remove-Item -LiteralPath $BackendStatePath -Force -ErrorAction SilentlyContinue
  return $null
}

# SwarmUI's web port comes from its own settings file, not a guess. A SwarmUI this
# tool started may have moved to the next free port; its record says which.
function Get-SwarmPort {
  $rec = Read-BackendRecord
  if ($rec -and $rec.kind -eq 'SwarmUI' -and $rec.port) { return [int]$rec.port }
  $swarm = Get-SwarmRoot
  if (-not $swarm) { return 7801 }
  $settings = Join-Path $swarm 'Data\Settings.fds'
  if (Test-Path -LiteralPath $settings) {
    $line = Select-String -LiteralPath $settings -Pattern '^\s*Port\s*:\s*(\d+)' | Select-Object -First 1
    if ($line) { return [int]$line.Matches[0].Groups[1].Value }
  }
  return 7801
}

function Get-OpenLocalPorts([int[]]$Ports, [int]$TimeoutMs = 500) {
  # Windows takes about two seconds to report a refused connection to 127.0.0.1,
  # so asking 14 ports one after another cost `status` half a minute whenever no
  # backend was up. Every port is asked at once and the wait is shared.
  # status, capabilities and doctor ask the same ports several times within one
  # second; they take one snapshot (Use-PortSnapshot) and every later question in
  # that run is answered from it. Verbs that start or stop a backend never set it.
  if ($script:PortSnapshot -and -not @($Ports | Where-Object { $script:PortSnapshot.Asked -notcontains $_ }).Count) {
    return , @($Ports | Where-Object { $script:PortSnapshot.Open -contains $_ })
  }
  $pending = @()
  foreach ($p in $Ports) {
    $client = New-Object Net.Sockets.TcpClient
    try { $pending += @{ Port = $p; Client = $client; Async = $client.BeginConnect('127.0.0.1', $p, $null, $null) } }
    catch { $client.Close() }
  }
  $deadline = [DateTime]::UtcNow.AddMilliseconds($TimeoutMs)
  $open = @()
  foreach ($item in $pending) {
    $left = [int][Math]::Max(0, ($deadline - [DateTime]::UtcNow).TotalMilliseconds)
    try { if ($item.Async.AsyncWaitHandle.WaitOne($left) -and $item.Client.Connected) { $open += $item.Port } }
    catch { }
    finally { $item.Client.Close() }
  }
  return , @($open)
}

function Use-PortSnapshot {
  # One probe of SwarmUI's port and every ComfyUI port for a read-only report.
  $script:PortSnapshot = $null
  [int[]]$asked = @($(if ($Port) { $Port } else { Get-SwarmPort }))
  foreach ($p in (Get-ProbePorts)) { if ($asked -notcontains [int]$p) { $asked += [int]$p } }
  $open = Get-OpenLocalPorts $asked
  $script:PortSnapshot = @{ Asked = $asked; Open = $open }
}

function Test-SwarmUp([int]$P) {
  if (-not (Get-OpenLocalPorts @($P)).Count) { return $false }
  try {
    $null = Invoke-RestMethod -Uri "http://127.0.0.1:$P/API/GetNewSession" -Method Post `
      -ContentType 'application/json' -Body '{}' -TimeoutSec 4 -UseBasicParsing
    return $true
  }
  catch { return $false }
}

function New-SwarmSession([int]$P, [int]$TimeoutSec = 10) {
  $r = Invoke-RestMethod -Uri "http://127.0.0.1:$P/API/GetNewSession" -Method Post `
    -ContentType 'application/json' -Body '{}' -TimeoutSec $TimeoutSec -UseBasicParsing
  return $r.session_id
}

# ComfyUI can be a standalone install (8188) or SwarmUI's own backend, which
# starts at BackendStartingPort (7820). Probe for /system_stats instead of
# assuming a port number.
function Get-ComfyUIPort {
  # Asked more than once per run (status prints it twice); the answer does not change.
  if ($null -ne $script:ComfyUIPortCache) { return $script:ComfyUIPortCache }
  $found = 0
  $open = Get-OpenLocalPorts (Get-ProbePorts)
  $orphans = Get-OrphanedPorts $open
  # An open socket is not a ComfyUI: only a port that answers /system_stats counts.
  # An orphaned backend answers too but cannot sample, so it is passed over.
  foreach ($p in $open) {
    if ($orphans.ContainsKey($p)) { continue }
    try {
      $r = Invoke-RestMethod -Uri "http://127.0.0.1:$p/api/system_stats" -TimeoutSec 5 -UseBasicParsing
      if ($r.system) { $found = $p; break }
    }
    catch { }
  }
  $script:ComfyUIPortCache = $found
  return $found
}

function Get-OrphanedPorts([int[]]$Ports) {
  # Map port -> pid (hashtable: an ordered map indexes an int key by position) of listeners whose launcher is gone. A ComfyUI that
  # outlived the SwarmUI that started it still answers /system_stats and
  # /object_info but lost its console: every sampler fails with OSError [Errno 22]
  # and it holds VRAM. Its parent process no longer exists, or the parent id now
  # belongs to a younger process; python launchers in between are walked through.
  # Same rule as orphaned_ports in TOOLS\music.py. Cached per run; unknown = none.
  if ($null -eq $script:OrphanCache) { $script:OrphanCache = @{} }
  $result = @{}
  $todo = @($Ports | Where-Object { -not $script:OrphanCache.ContainsKey([int]$_) })
  if ($todo.Count) {
    foreach ($p in $todo) { $script:OrphanCache[[int]$p] = 0 }
    try {
      $listeners = @{}
      foreach ($line in (& netstat -ano 2>$null)) {
        $parts = -split $line
        if ($parts.Count -ge 5 -and $parts[0] -eq 'TCP' -and $parts[2] -in @('0.0.0.0:0', '[::]:0')) {
          $lp = 0; $lpid = 0
          if ([int]::TryParse(($parts[1] -split ':')[-1], [ref]$lp) -and [int]::TryParse($parts[-1], [ref]$lpid) -and $lpid -and $todo -contains $lp -and -not $listeners.ContainsKey($lp)) { $listeners[$lp] = $lpid }
        }
      }
      if ($listeners.Count) {
        $procs = @{}
        foreach ($pr in (Get-CimInstance Win32_Process -ErrorAction Stop)) { $procs[[int]$pr.ProcessId] = $pr }
        foreach ($lp in $listeners.Keys) {
          $cur = $listeners[$lp]
          for ($i = 0; $i -lt 4; $i++) {
            $row = $procs[[int]$cur]
            if (-not $row) { break }
            $parent = $procs[[int]$row.ParentProcessId]
            if (-not $parent -or ($parent.CreationDate -and $row.CreationDate -and $parent.CreationDate -gt $row.CreationDate)) { $script:OrphanCache[$lp] = $listeners[$lp]; break }
            if ($parent.Name -notlike 'python*') { break }
            $cur = [int]$row.ParentProcessId
          }
        }
      }
    }
    catch { }
  }
  foreach ($p in $Ports) { if ($script:OrphanCache[[int]$p]) { $result[[int]$p] = $script:OrphanCache[[int]$p] } }
  return $result
}

function Get-ProbePorts {
  # 8188 is a standalone ComfyUI, 7820-7832 SwarmUI's backend. The tests narrow
  # the search with the variable TOOLS\music.py and TOOLS\model3d.py also read.
  if ($env:COMFY_FORGE_PROBE_PORTS) {
    return , @($env:COMFY_FORGE_PROBE_PORTS -split ',' | Where-Object { $_.Trim() } | ForEach-Object { [int]$_ })
  }
  return , (@(8188) + (7820..7832))
}

# ---------------------------------------------------------------------------
# SwarmUI API. Requests and replies are UTF-8 on the wire: Windows PowerShell 5.1
# sends a string body as ISO-8859-1 and decodes a reply the same way, which turned
# every non-Latin character of a prompt into "?" and broke the path of any image
# SwarmUI named after that prompt.
# ---------------------------------------------------------------------------
function Invoke-SwarmApi([int]$P, [string]$Route, [hashtable]$Body, [int]$TimeoutSec = 60) {
  $bytes = [Text.Encoding]::UTF8.GetBytes(($Body | ConvertTo-Json -Depth 8 -Compress))
  $resp = Invoke-WebRequest -Uri "http://127.0.0.1:$P/API/$Route" -Method Post `
    -ContentType 'application/json; charset=utf-8' -Body $bytes -TimeoutSec $TimeoutSec -UseBasicParsing
  return ([Text.Encoding]::UTF8.GetString($resp.RawContentStream.ToArray()) | ConvertFrom-Json)
}

function Get-SwarmBackendState([int]$P) {
  # 'running' once SwarmUI's ComfyUI backend has loaded; 'loading' before that.
  try {
    $r = Invoke-SwarmApi $P 'GetCurrentStatus' @{ session_id = (New-SwarmSession $P) } 10
    return [string]$r.backend_status.status
  }
  catch { return '' }
}

# ---------------------------------------------------------------------------
# Backend lifecycle. An agent cannot click launch-windows.bat, and SwarmUI's
# normal launch opens a browser. `start` runs the same launcher with
# --launch_mode none, hidden, and waits until a render would actually work.
# ---------------------------------------------------------------------------
function New-BackendLog {
  $dir = Join-Path $StateDir 'logs'
  New-Item -ItemType Directory -Force -Path $dir | Out-Null
  # Keep the last few runs; a log per start would otherwise grow without bound.
  @(Get-ChildItem -LiteralPath $dir -Filter 'backend-*.log*' -File -ErrorAction SilentlyContinue |
    Sort-Object LastWriteTime -Descending | Select-Object -Skip 10) |
    ForEach-Object { Remove-Item -LiteralPath $_.FullName -Force -ErrorAction SilentlyContinue }
  return (Join-Path $dir ("backend-{0}-{1}.log" -f (Get-Date -Format 'yyyyMMdd-HHmmss'), $PID))
}

function Get-LogTail([string]$Path, [int]$Lines = 12) {
  if (-not (Test-Path -LiteralPath $Path)) { return '' }
  return (@(Get-Content -LiteralPath $Path -Tail $Lines -ErrorAction SilentlyContinue) -join "`n")
}

function Start-HiddenProcess([string]$CommandLine, [string]$WorkDir, [string]$Log) {
  # The backend outlives this command, so it must not hold this command's output.
  # Start-Process with -Redirect* lets the child inherit every open handle, the
  # caller's stdout pipe included: a program that captures `image-stack.ps1 start`
  # (an agent, Asset Forge, a test) then waits for that pipe until the backend
  # exits. Without -Redirect* the process is created through the shell and inherits
  # nothing; cmd.exe does the redirection itself.
  # stdin is NUL: the launcher ends in `pause` when SwarmUI fails, and a hidden
  # window waiting for a key would never report that failure.
  $line = '/d /s /c "{0} > "{1}" 2>&1 < NUL"' -f $CommandLine, $Log
  return (Start-Process -FilePath $env:ComSpec -ArgumentList $line -WorkingDirectory $WorkDir -WindowStyle Hidden -PassThru)
}

function Save-BackendRecord([string]$Kind, $Proc, [int]$BackendPort, [string]$BackendRoot, [string]$Log) {
  $rec = [ordered]@{
    kind = $Kind; pid = $Proc.Id; started = $Proc.StartTime.ToUniversalTime().Ticks
    port = $BackendPort; root = $BackendRoot; log = $Log
    since = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
  }
  New-Item -ItemType Directory -Force -Path $StateDir | Out-Null
  [IO.File]::WriteAllText($BackendStatePath, ($rec | ConvertTo-Json), (New-Object Text.UTF8Encoding $false))
}

function Start-Backend {
  # One start at a time on this machine. Two jobs that both found no backend used to
  # launch two: SwarmUI took the next port for the second, each loaded its models into
  # the same GPU, and the second record replaced the first, so `stop` could no longer
  # end the first one. The second caller now waits here and then finds the backend
  # the first one started. The lock is a file held open; it is released when this
  # process ends, however it ends.
  New-Item -ItemType Directory -Force -Path $StateDir | Out-Null
  $lockPath = Join-Path $StateDir 'start.lock'
  $deadline = (Get-Date).AddSeconds($Wait + 60)
  $lock = $null; $said = $false
  while (-not $lock) {
    try { $lock = [IO.File]::Open($lockPath, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None) }
    catch [IO.IOException] {
      if ((Get-Date) -ge $deadline) { Fail "another comfy-forge command has been starting the backend for over $($Wait + 60)s (it holds $lockPath); check it with: image-stack.ps1 status" }
      if (-not $said) { Note 'another comfy-forge command is starting the backend; waiting for it'; $said = $true }
      Start-Sleep -Milliseconds 400
    }
  }
  try { Start-BackendLocked } finally { $lock.Dispose() }
}

function Get-BackendSummary {
  # What `start -Json` and `stop -Json` report: the backend as it is now.
  $script:ComfyUIPortCache = $null
  $rec = Read-BackendRecord
  $swarmPort = if ($Port) { $Port } else { Get-SwarmPort }
  $swarmUp = [bool]((Get-SwarmRoot) -and (Test-SwarmUp $swarmPort))
  $cp = Get-ComfyUIPort
  return [ordered]@{
    swarmui = $(if ($swarmUp) { "http://127.0.0.1:$swarmPort" } else { $null })
    comfyui = $(if ($cp) { "http://127.0.0.1:$cp" } else { $null })
    started_by_comfy_forge = [bool]$rec
    pid = $(if ($rec) { $rec.pid } else { $null }); log = $(if ($rec) { $rec.log } else { $null })
  }
}

function Start-BackendLocked {
  # Idempotent: a backend that already answers is used as it is, whoever started it.
  $swarm = Get-SwarmRoot
  if ($swarm) {
    $port = if ($Port) { $Port } else { Get-SwarmPort }
    if (Test-SwarmUp $port) {
      if ((Get-SwarmBackendState $port) -ne 'running') { Wait-SwarmBackend $port $null '' }
      Ok "SwarmUI is already answering on http://127.0.0.1:$port"
      return
    }
    $launcher = Join-Path $swarm 'launch-windows.bat'
    if (-not (Test-Path -LiteralPath $launcher)) { Fail "missing $launcher" }
    $log = New-BackendLog
    Note "starting SwarmUI headless from $swarm (log: $log)"
    # The launcher is named by its full path: with NoDefaultCurrentDirectoryInExePath
    # set, cmd.exe does not look in the working directory for a bare name.
    $proc = Start-HiddenProcess ('"{0}" --launch_mode none' -f $launcher) $swarm $log
    $deadline = (Get-Date).AddSeconds($Wait)
    $webPort = 0
    while ((Get-Date) -lt $deadline) {
      if ($proc.HasExited) {
        Fail ("SwarmUI exited during startup (code {0}). Log: {1}`n{2}" -f $proc.ExitCode, $log, (Get-LogTail $log))
      }
      # SwarmUI takes the next port when its own is busy, and says so in the log.
      $candidate = $port
      $line = Select-String -LiteralPath $log -Pattern 'Starting webserver on https?://[^:\s]+:(\d+)' -ErrorAction SilentlyContinue | Select-Object -Last 1
      if ($line) { $candidate = [int]$line.Matches[0].Groups[1].Value }
      if (Test-SwarmUp $candidate) { $webPort = $candidate; break }
      Start-Sleep -Milliseconds 700
    }
    if (-not $webPort) {
      $null = Invoke-Native 'taskkill' @('/PID', $proc.Id, '/T', '/F')
      Fail ("SwarmUI did not answer within {0}s; it was stopped again. Log: {1}`n{2}" -f $Wait, $log, (Get-LogTail $log))
    }
    Save-BackendRecord 'SwarmUI' $proc $webPort $swarm $log
    Wait-SwarmBackend $webPort $proc $log $deadline
    Ok "SwarmUI is up on http://127.0.0.1:$webPort (headless; stop it with: image-stack.ps1 stop)"
    return
  }

  $script:ComfyUIPortCache = $null
  $cp = Get-ComfyUIPort
  if ($cp) { Ok "ComfyUI is already answering on http://127.0.0.1:$cp"; return }
  $comfy = Get-ComfyRoot
  if (-not $comfy) { Fail 'no SwarmUI or ComfyUI install found, so there is nothing to start; see: image-stack.ps1 install' }
  $py = Find-Python
  if (-not $py) { Fail "no python interpreter was found for $comfy" }
  $busy = Get-OpenLocalPorts (Get-ProbePorts)
  $free = 0
  foreach ($candidate in (Get-ProbePorts)) { if ($busy -notcontains $candidate) { $free = [int]$candidate; break } }
  if (-not $free) { Fail 'every port ComfyUI is looked for on (8188, 7820-7832) is taken by something else' }
  $log = New-BackendLog
  Note "starting ComfyUI headless from $comfy on port $free (log: $log)"
  $proc = Start-HiddenProcess ('"{0}" -s main.py --listen 127.0.0.1 --port {1} --disable-auto-launch' -f $py, $free) $comfy $log
  Save-BackendRecord 'ComfyUI' $proc $free $comfy $log
  $deadline = (Get-Date).AddSeconds($Wait)
  while ((Get-Date) -lt $deadline) {
    if ($proc.HasExited) {
      Remove-Item -LiteralPath $BackendStatePath -Force -ErrorAction SilentlyContinue
      Fail ("ComfyUI exited during startup (code {0}). Log: {1}`n{2}" -f $proc.ExitCode, $log, (Get-LogTail $log))
    }
    $script:ComfyUIPortCache = $null
    if ((Get-ComfyUIPort) -eq $free) {
      Ok "ComfyUI is up on http://127.0.0.1:$free (headless; stop it with: image-stack.ps1 stop)"
      return
    }
    Start-Sleep -Milliseconds 700
  }
  $null = Invoke-Native 'taskkill' @('/PID', $proc.Id, '/T', '/F')
  Remove-Item -LiteralPath $BackendStatePath -Force -ErrorAction SilentlyContinue
  Fail ("ComfyUI did not answer within {0}s; it was stopped again. Log: {1}`n{2}" -f $Wait, $log, (Get-LogTail $log))
}

function Wait-SwarmBackend([int]$P, $Proc, [string]$Log, $Deadline) {
  # The web server answers within seconds; the ComfyUI behind it takes most of a
  # minute, and a render sent before then is refused.
  if (-not $Deadline) { $Deadline = (Get-Date).AddSeconds($Wait) }
  $said = $false
  $badSince = $null
  while ((Get-Date) -lt $Deadline) {
    $state = Get-SwarmBackendState $P
    if ($state -eq 'running') { $script:ComfyUIPortCache = $null; return }
    if ($state -in @('errored', 'disabled', 'empty')) {
      # SwarmUI restarts a backend that failed to come up, so one bad reading is
      # not a verdict; fifteen seconds of it is.
      if (-not $badSince) { $badSince = Get-Date }
      if (((Get-Date) - $badSince).TotalSeconds -ge 15) {
        Fail ("SwarmUI is up on port {0} but its backend is '{1}'. {2}" -f $P, $state, $(if ($Log) { "Log: $Log`n" + (Get-LogTail $Log) } else { 'Open its Server > Backends tab.' }))
      }
    }
    else { $badSince = $null }
    if ($Proc -and $Proc.HasExited) { Fail ("SwarmUI exited while its backend was loading (code {0}). Log: {1}`n{2}" -f $Proc.ExitCode, $Log, (Get-LogTail $Log)) }
    if (-not $said) { Note 'waiting for the ComfyUI backend to load'; $said = $true }
    Start-Sleep -Milliseconds 1000
  }
  Fail ("SwarmUI's backend was still loading after {0}s{1}" -f $Wait, $(if ($Log) { ". Log: $Log" } else { '' }))
}

function Get-BackendJobCount($Rec) {
  # Jobs in flight: SwarmUI's own renders, plus whatever is queued on the ComfyUI
  # behind it (music and 3D go there directly, and SwarmUI does not count them).
  $count = 0
  if ($Rec.kind -eq 'SwarmUI') {
    try {
      $r = Invoke-SwarmApi ([int]$Rec.port) 'GetCurrentStatus' @{ session_id = (New-SwarmSession ([int]$Rec.port)) } 10
      $count += [int]$r.status.waiting_gens + [int]$r.status.live_gens
    }
    catch { }
  }
  $script:ComfyUIPortCache = $null
  $cp = Get-ComfyUIPort
  if ($cp) {
    try {
      $q = Invoke-RestMethod -Uri "http://127.0.0.1:$cp/api/queue" -TimeoutSec 10 -UseBasicParsing
      $count = [Math]::Max($count, @($q.queue_running).Count + @($q.queue_pending).Count)
    }
    catch { }
  }
  return $count
}

function Stop-Backend {
  $rec = Read-BackendRecord
  if (-not $rec) {
    Ok 'nothing to stop: no backend started by comfy-forge is running (one you started yourself is left alone)'
    return
  }
  if (-not $Force) {
    # Another tool may be rendering on this backend right now (Asset Forge uses a
    # running SwarmUI as it finds it); ending it would fail that job.
    $busy = Get-BackendJobCount $rec
    if ($busy -gt 0) {
      Fail "the backend is working on $busy job(s); wait for them to finish, or stop it anyway with: image-stack.ps1 stop -Force"
    }
  }
  $proc = Get-Process -Id ([int]$rec.pid) -ErrorAction SilentlyContinue
  if ($rec.kind -eq 'SwarmUI' -and (Test-SwarmUp ([int]$rec.port))) {
    # Ask first, so SwarmUI saves its state and ends its own ComfyUI.
    try { $null = Invoke-SwarmApi ([int]$rec.port) 'ShutdownServer' @{ session_id = (New-SwarmSession ([int]$rec.port)) } 10 } catch { }
    if ($proc) { $null = $proc.WaitForExit(20000) }
  }
  $proc = Get-Process -Id ([int]$rec.pid) -ErrorAction SilentlyContinue
  if ($proc) {
    $null = Invoke-Native 'taskkill' @('/PID', $rec.pid, '/T', '/F')
    $null = $proc.WaitForExit(15000)
  }
  Remove-Item -LiteralPath $BackendStatePath -Force -ErrorAction SilentlyContinue
  $script:ComfyUIPortCache = $null
  Ok ("stopped the {0} that comfy-forge started (pid {1})" -f $rec.kind, $rec.pid)
}

function Find-Python {
  # Returns a verified executable path, or $null. A bare name like 'python' is
  # not a path, so Test-Path on it is always false and every caller that used
  # one silently skipped its work; resolve through Get-Command instead.
  $swarm = Get-SwarmRoot
  $candidates = @()
  if ($swarm) {
    $candidates += (Join-Path $swarm 'dlbackend\comfy\python_embeded\python.exe')
    $candidates += (Join-Path $swarm 'dlbackend\comfy\ComfyUI\venv\Scripts\python.exe')
  }
  $comfy = Get-ComfyRoot
  if ($comfy) {
    $candidates += (Join-Path $comfy 'venv\Scripts\python.exe')
    $candidates += (Join-Path (Split-Path -Parent $comfy) 'python_embeded\python.exe')
  }
  foreach ($c in $candidates) { if (Test-Path -LiteralPath $c) { return $c } }

  # No frontend interpreter. A ComfyUI root that exists without a python is a
  # broken install, not an invitation to use the user's global interpreter.
  if ($comfy) {
    Write-Host "warning    $comfy has no python interpreter; not falling back to the global python" -ForegroundColor Yellow
    return $null
  }
  $cmd = Get-Command python -ErrorAction SilentlyContinue
  if ($cmd) { return $cmd.Source }
  return $null
}

function Read-Presets {
  $path = Join-Path $Root 'presets\presets.json'
  if (-not (Test-Path -LiteralPath $path)) { Fail "missing $path" }
  return (Read-JsonFile $path)
}

# SwarmUI rejects a literal VAE named "Automatic"; that preset value means
# "let the server choose", so it is dropped before the request goes out.
function Convert-PresetParams($paramMap) {
  $body = @{}
  foreach ($prop in $paramMap.PSObject.Properties) {
    if ([string]$prop.Value -eq 'Automatic') { continue }
    $body[$prop.Name] = $prop.Value
  }
  return $body
}

# ---------------------------------------------------------------------------
# Verbs
# ---------------------------------------------------------------------------
function Get-DiskModels {
  # Every model SwarmUI offers for a render, named as it lists them: its checkpoint folder and
  # the folders for models that come without their encoders (Program.cs of SwarmUI).
  $swarm = Get-SwarmRoot
  if (-not $swarm) { return @() }
  $set = @{ ModelRoot = 'Models'; SDModelFolder = 'Stable-Diffusion' }
  $file = Join-Path $swarm 'Data\Settings.fds'
  if (Test-Path -LiteralPath $file -PathType Leaf) {
    foreach ($line in [IO.File]::ReadAllLines($file)) {
      if ($line -match '^\s*(ModelRoot|SDModelFolder):\s*(\S.*?)\s*$') { $set[$Matches[1]] = $Matches[2] }
    }
  }
  $seen = [ordered]@{}
  foreach ($base in $set.ModelRoot.Split(';')) {
    if (-not [IO.Path]::IsPathRooted($base)) { $base = Join-Path $swarm $base }
    foreach ($leaf in @($set.SDModelFolder.Split(';')) + @('tensorrt', 'diffusion_models', 'unet')) {
      $dir = if ([IO.Path]::IsPathRooted($leaf)) { $leaf } else { [IO.Path]::Combine($base, $leaf) }
      if (-not (Test-Path -LiteralPath $dir -PathType Container)) { continue }
      $dir = (Resolve-Path -LiteralPath $dir).Path.TrimEnd('\')
      foreach ($m in @(Get-ChildItem -LiteralPath $dir -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -in '.safetensors', '.sft', '.gguf', '.ckpt' })) {
        $rel = $m.FullName.Substring($dir.Length + 1) -replace '\\', '/'
        if (-not $seen.Contains($rel)) { $seen[$rel] = [pscustomobject]@{ name = $rel; Length = $m.Length } }
      }
    }
  }
  return @($seen.Values)
}

function Show-Status {
  Say '== image stack status =='
  Use-PortSnapshot
  $swarm = Get-SwarmRoot
  if ($script:InstallRecordError) {
    Write-Host ("warning  install record {0} is unreadable ({1}); run image-stack.ps1 install to write it again" -f $StatePath, $script:InstallRecordError) -ForegroundColor Yellow
  }
  $comfy = Get-ComfyRoot
  if ($swarm) { Ok "SwarmUI  $swarm" } else { Note 'SwarmUI  not found (run install once it exists)' }
  $cp = Get-ComfyUIPort
  if ($comfy) { Ok "ComfyUI  $comfy (standalone)" }
  elseif ($cp) { Note "ComfyUI  none standalone; SwarmUI's backend answers on $cp" }
  else { Note 'ComfyUI  not found' }

  $presets = Read-Presets
  $animaCount = @($presets.PSObject.Properties | Where-Object { $_.Name -like 'Anima*' }).Count
  Ok ("presets  {0} total, {1} Anima" -f @($presets.PSObject.Properties).Count, $animaCount)

  if ($swarm) {
    $found = @(Get-DiskModels)
    if ($found.Count) {
      Ok ("models   {0} image model(s)" -f $found.Count)
      foreach ($m in $found | Select-Object -First 8) { Say ("         {0}  {1:N1} GB" -f $m.name, ($m.Length / 1GB)) }
    }
    else { Note 'models   no image model yet' }
  }

  $port = if ($Port) { $Port } else { Get-SwarmPort }
  $rec = Read-BackendRecord
  $owner = if ($rec) { ' (started by comfy-forge; `image-stack.ps1 stop` ends it)' } else { '' }
  if (Test-SwarmUp $port) { Ok "server   SwarmUI answering on http://127.0.0.1:$port$owner" }
  elseif ($swarm) { Note 'server   SwarmUI is not running - `image-stack.ps1 start` starts it headless (generate does that itself)' }
  else { Note 'server   SwarmUI is not running - start it with <SwarmUI>\launch-windows.bat' }

  $cp = Get-ComfyUIPort
  if ($cp) { Ok "comfyui  ComfyUI API on port $cp (MCP, music and 3D target)" } else { Note 'comfyui  no ComfyUI API port answered' }
  $orphans = Get-OrphanedPorts (Get-OpenLocalPorts (Get-ProbePorts))
  foreach ($op in $orphans.Keys) {
    Write-Host ("warning  ComfyUI on port {0} (pid {1}) outlived the SwarmUI that started it: it answers but cannot sample (no console) and holds VRAM. Stop it: taskkill /PID {1} /T /F" -f $op, $orphans[$op]) -ForegroundColor Yellow
  }

  Show-Requirements
  Show-Music
  Show-3D
  Show-FaceVideo
  $gpu = Get-GpuForgeState
  if ($gpu.available) {
    Ok ("gpu      {0}: core {1:+0;-0;0} MHz, memory {2:+0;-0;0} (NVML), power limit {3} W  (GPU-Forge: gpuforge preset list)" -f $gpu.card, [int]$gpu.core_offset_mhz, [int]$gpu.mem_offset_nvml, $gpu.power_limit_w)
  }
}

# Music (ACE Music V1 Flash, ACE-Step 1.5) and 3D (Pixal3D, TRELLIS.2, Idol): read-only. Which variants
# have every file on disk. The file lists come from TOOLS\music.py and
# TOOLS\model3d.py, so there is one table per lane, not two.
function Get-VariantReadiness([string]$Script) {
  # @{ Ready = names; Missing = @{ name = files } }, or $null when it cannot be told.
  $py = Find-Python
  if (-not $py) { return $null }
  $roots = @()
  $swarm = Get-SwarmRoot
  if ($swarm) { $roots += (Join-Path $swarm 'dlbackend\comfy\ComfyUI') }
  $comfy = Get-ComfyRoot
  if ($comfy) { $roots += $comfy }
  $roots = @($roots | Where-Object { Test-Path -LiteralPath (Join-Path $_ 'models') })
  if (-not $roots.Count) { return $null }
  try { $table = (& $py (Join-Path $PSScriptRoot $Script) variants --json) -join "`n" | ConvertFrom-Json }
  catch { return $null }
  if (-not $table) { return $null }
  $ready = @(); $missing = [ordered]@{}
  foreach ($variant in $table.PSObject.Properties) {
    $absent = @()
    foreach ($f in @($variant.Value.files)) {
      $found = $false
      foreach ($r in $roots) { if (Test-Path -LiteralPath (Join-Path $r (Join-Path 'models' (Join-Path $f[0] $f[1])))) { $found = $true; break } }
      if (-not $found) { $absent += ("{0}/{1}" -f $f[0], $f[1]) }
    }
    if ($absent.Count) { $missing[$variant.Name] = $absent } else { $ready += $variant.Name }
  }
  return @{ Ready = $ready; Missing = $missing }
}

function Show-Music {
  $state = Get-VariantReadiness 'music.py'
  if (-not $state) { return }
  if ($state.Ready.Count) { Ok ("music    song models ready: {0}  (TOOLS\music.ps1)" -f ($state.Ready -join ', ')) }
  else { Note 'music    song weights not installed (TOOLS\Install-MusicModels.ps1 -WhatIf shows the list)' }
}

function Show-3D {
  $state = Get-VariantReadiness 'model3d.py'
  if (-not $state) { return }
  if ($state.Ready.Count) { Ok ("3d       image to 3D ready: {0}  (TOOLS\model3d.ps1)" -f ($state.Ready -join ', ')) }
  else { Note '3d       image-to-3D weights not installed (TOOLS\Install-3DModels.ps1 -WhatIf shows the list)' }
}

function Show-FaceVideo {
  $state = Get-VariantReadiness 'facevideo.py'
  if (-not $state) { return }
  $packs = (Test-NodePack 'ComfyUI-Sapiens2') -and (Test-NodePack 'ComfyUI-SYSTMS-Pose')
  if ($state.Ready.Count -and $packs) { Ok ("facevideo  portrait face video ready: {0}  (TOOLS\facevideo.ps1)" -f ($state.Ready -join ', ')) }
  elseif (-not $packs) { Note 'facevideo  SYSTMS-Pose node packs not installed (image-stack.ps1 install installs the pins)' }
  else { Note 'facevideo  pose weights not installed (TOOLS\Install-FaceVideoModels.ps1 -WhatIf shows the list)' }
}

function Get-GpuForgeState {
  # Read-only: what GPU-Forge (`gpuforge`, a separate owner forge) reports about the
  # card - clock offsets and power limit - plus the commands that change speed. Never
  # applies anything: presets and the tensor unlock need elevation or reboots, which
  # are the operator's. COMFY_FORGE_GPUFORGE names the command (tests), 'none' turns
  # the probe off. $null fields when gpuforge is absent or does not answer.
  $cmd = $env:COMFY_FORGE_GPUFORGE
  if ($cmd -eq 'none') { $cmd = $null }
  elseif (-not $cmd) { $found = Get-Command gpuforge -ErrorAction SilentlyContinue | Select-Object -First 1; if ($found) { $cmd = $found.Source } }
  $state = [ordered]@{
    available = $false; command = $cmd; card = $null; core_offset_mhz = $null; mem_offset_nvml = $null
    power_limit_w = $null; power_default_w = $null; error = $null
    notes = @('music time is mostly the language-model planning pass (Flash score writer, ACE-Step LM), which is launch-bound: clock presets move it by a few percent at most',
      'image diffusion is compute-bound (near the power limit); the RTX 40 tensor unlock (gpuforge unlock: FP16/BF16 tensor rate) is the one GPU change that can raise it - untested here, and it needs Secure Boot off',
      'the biggest saving for a batch is keeping the backend running between jobs (image-stack.ps1 start once; stop at the end)')
    status = 'gpuforge oc status'; presets = 'gpuforge preset list'; unlock = 'gpuforge unlock check'
  }
  if (-not $cmd) { return $state }
  $r = Invoke-Native $cmd @('oc', 'status')
  try {
    $j = $r.Text | ConvertFrom-Json
    if ($j.ok -and $j.data) {
      $state.available = $true
      $state.card = [string]$j.data.identity.name
      $state.core_offset_mhz = $j.data.core_offset.offset
      $state.mem_offset_nvml = $j.data.mem_offset_nvml.offset
      $state.power_limit_w = $j.data.power.limit_w
      $state.power_default_w = $j.data.power.default_w
    }
    else { $state.error = (@($j.errors | ForEach-Object { $_.message }) -join '; ') }
  }
  catch { $state.error = "gpuforge oc status did not print JSON (exit $($r.Code))" }
  return $state
}

# Everything `status` says, as one JSON object an agent can read: each lane, whether
# it is ready, the command that runs it and the command that fixes what is missing.
# One compact line; brief unless -Full (the full report was 24 KB pretty-printed).
function Show-Capabilities {
  $report = Get-CapabilitiesReport
  if (-not $Full) { $report = ConvertTo-BriefReport $report }
  Write-Output (ConvertTo-AsciiJson $report)
}

function ConvertTo-BriefReport($Report) {
  # The same object minus what an agent reads only when it digs: route keywords (route
  # and plan use them), the file list of each missing variant (its installer lists
  # them), checkpoints past the first 20 and the GPU speed notes (docs/SPEED.md); each
  # lane's guide is relative to `root`.
  foreach ($lane in @($Report.lanes.Keys)) {
    $entry = $Report.lanes[$lane]
    foreach ($key in @('keywords', 'hint_words')) { if ($entry.Contains($key)) { $entry.Remove($key) } }
    # Guides relative to `root` (printed once at the top) instead of seven absolute paths.
    $guide = [string]$entry['guide']
    if ($guide.StartsWith($Root + '\')) { $entry['guide'] = $guide.Substring($Root.Length + 1) -replace '\\', '/' }
    if ($entry.Contains('variants_missing') -and $entry['variants_missing'] -is [Collections.IDictionary]) {
      [string[]]$names = @($entry['variants_missing'].Keys)
      $entry['variants_missing'] = $names
    }
  }
  $image = $Report.lanes['image']
  if ($image -and @($image['checkpoints']).Count -gt 20) {
    $image['checkpoints_total'] = @($image['checkpoints']).Count
    [string[]]$first = @($image['checkpoints'] | Select-Object -First 20)
    $image['checkpoints'] = $first
  }
  if ($Report.gpu -is [Collections.IDictionary] -and $Report.gpu.Contains('notes')) { $Report.gpu.Remove('notes') }
  $Report['full'] = 'add -Full for route keywords, the files of each missing variant, every checkpoint and the GPU notes'
  return $Report
}

function Get-CapabilitiesReport([switch]$LanesOnly) {
  # -LanesOnly: what `route` and `plan` print, without the GPU query and the health checks.
  Use-PortSnapshot
  $swarm = Get-SwarmRoot
  $comfy = Get-ComfyRoot
  $port = if ($Port) { $Port } else { Get-SwarmPort }
  $swarmUp = [bool]($swarm -and (Test-SwarmUp $port))
  $cp = Get-ComfyUIPort
  $orphanMap = Get-OrphanedPorts (Get-OpenLocalPorts (Get-ProbePorts))
  $rec = Read-BackendRecord
  $py = Find-Python
  $ps = 'powershell -NoProfile -ExecutionPolicy Bypass -File'
  $tool = { param($name) '{0} "{1}"' -f $ps, (Join-Path $PSScriptRoot $name) }
  $cli = & $tool 'image-stack.ps1'
  if (Test-CommandExists 'comfy-forge') { $cli = 'comfy-forge' }
  $pyTool = { param($name) if ($cli -eq 'comfy-forge') { 'comfy-forge ' + ($name -replace '\.py$', '' -replace '^anima_', '') } else { 'python "{0}"' -f (Join-Path $PSScriptRoot $name) } }

  $diskModels = @(Get-DiskModels)
  $checkpoints = @($diskModels | ForEach-Object { $_.name })
  # A missing or broken payload file is a `health` problem, not the end of the report.
  $presets = $null
  try { $presets = Read-JsonFile (Join-Path $Root 'presets\presets.json') } catch { }
  $music = Get-VariantReadiness 'music.py'
  $model3d = Get-VariantReadiness 'model3d.py'
  $facevideo = Get-VariantReadiness 'facevideo.py'
  $templateRoot = Get-WorkflowTemplateRoot
  # Typed, so one ready variant is still a list in the JSON and not a bare string.
  [string[]]$musicReady = @(); if ($music) { $musicReady = @($music.Ready) }
  [string[]]$model3dReady = @(); if ($model3d) { $model3dReady = @($model3d.Ready) }
  [string[]]$facevideoReady = @(); if ($facevideo) { $facevideoReady = @($facevideo.Ready) }
  $facePacks = (Test-NodePack 'ComfyUI-Sapiens2') -and (Test-NodePack 'ComfyUI-SYSTMS-Pose')
  [string[]]$checkpoints = @($checkpoints)
  $forge = Resolve-AssetForgeRoot $Root
  $node = (Test-CommandExists 'node') -and (Test-CommandExists 'npx')

  $report = [ordered]@{
    tool    = 'comfy-forge'
    version = $(try { (Get-Content -LiteralPath (Join-Path $Root 'VERSION') -Raw -ErrorAction Stop).Trim() } catch { $null })
    root    = $Root
    install_record = [ordered]@{
      path     = $StatePath
      present  = [bool](Test-Path -LiteralPath $StatePath)
      readable = -not [bool]$script:InstallRecordError
      error    = $script:InstallRecordError
    }
    backend = [ordered]@{
      swarmui                = [ordered]@{ root = $swarm; running = $swarmUp; url = $(if ($swarmUp) { "http://127.0.0.1:$port" } else { $null }) }
      comfyui                = [ordered]@{ root = $comfy; running = [bool]$cp; url = $(if ($cp) { "http://127.0.0.1:$cp" } else { $null }) }
      orphaned               = @(foreach ($op in $orphanMap.Keys) { [ordered]@{ port = [int]$op; pid = [int]$orphanMap[$op]; stop = "taskkill /PID $($orphanMap[$op]) /T /F" } })
      started_by_comfy_forge = [bool]$rec
      log                    = $(if ($rec) { $rec.log } else { $null })
      start                  = "$cli start"
      stop                   = "$cli stop"
      note                   = 'generate, model3d and music start the backend themselves when none answers; stop ends only a backend comfy-forge started'
    }
    lanes   = [ordered]@{
      image   = [ordered]@{
        ready       = [bool]($swarm -and $checkpoints.Count)
        command     = "$cli generate -Prompt ""<text>"" -Out <folder> -Json"
        does        = @('text to image', 'change a picture by instruction (-Edit)', 'image to image (-InitImage, -Creativity)', 'inpaint (-Mask)', 'LoRA (-Lora name:weight)',
          'transparent background (-Transparent)', 'tileable texture (-Tileable, UNet models)', 'upscale pass (-Upscale)',
          'any other SwarmUI parameter (-Set key=value)')
        presets     = @($presets.PSObject.Properties).Count
        list_presets = "$cli presets"
        # What an instruction edit and a photo render take on this machine; null when none is installed.
        edit_preset  = $(if ($presets) { Select-EditPreset $presets $diskModels } else { $null })
        photo_preset = $(if ($presets) { @($presets.PSObject.Properties | Where-Object { $_.Name -like 'Z-Image*' -or $_.Name -like 'FLUX3 Klein*' } | Where-Object {
                $keys = @(Get-PresetKeys $_.Name); $_.Name -notmatch ' - Edit\b' -and @($diskModels | Where-Object { Test-ModelFamily $_ $keys }).Count } | ForEach-Object { $_.Name } | Sort-Object { $_ -notlike 'Z-Image*' })[0] } else { $null })
        checkpoints = $checkpoints
        fix         = $(if (-not $swarm) { 'install SwarmUI and run its launch-windows.bat once, then: ' + "$cli install" } elseif (-not $checkpoints.Count) { "$cli install" } else { $null })
      }
      workflow = [ordered]@{
        ready   = [bool]$templateRoot
        command = (& $pyTool 'workflow.py') + ' run <template|file.json|image.png> --prompt "<text>" --out <folder>'
        find    = (& $pyTool 'workflow.py') + ' templates "<words>"'
        does    = @('any ComfyUI workflow: the templates the installed ComfyUI ships, a workflow file, the graph inside a PNG',
          'text or image to video, edits, control nets, upscaling, audio, speech, segmentation, new model families',
          'missing models with sizes, and the download on request (fetch)', 'the node and model catalog of the backend (nodes, models)')
        fix     = $(if ($templateRoot) { $null } else { "$cli install   (or update ComfyUI: its python has no workflow templates); a workflow file runs without them" })
      }
      model3d = [ordered]@{
        ready      = [bool]($model3d -and $model3d.Ready.Count)
        command    = (& $pyTool 'model3d.py') + ' generate --image <file> --name <name> --out <folder> --game-ready'
        from_text  = (& $pyTool 'model3d.py') + ' generate --prompt "<object>" --name <name> --out <folder> --game-ready'
        does       = @('one image to a textured PBR .glb (pixal3d)', 'turnaround sheet or 1-4 views to a .glb (pixal3d-multi)',
          'text to image to .glb (--prompt)', 'mesh under an engine triangle budget (--game-ready --budget NAME, Asset Forge)',
          'Gaussian splat preview (idol)')
        variants_ready   = $model3dReady
        variants_missing = $(if ($model3d) { $model3d.Missing } else { $null })
        game_ready = [ordered]@{ available = [bool]$forge; asset_forge = $forge; fix = $(if ($forge) { $null } else { 'install Asset Forge beside this folder, or set ASSETFORGE_ROOT' }) }
        fix        = $(if ($model3d -and $model3d.Ready.Count) { $null } else { (& $tool 'Install-3DModels.ps1') + ' -WhatIf   (lists the downloads; then -Set pixal3d)' })
      }
      music   = [ordered]@{
        ready            = [bool]($music -and $music.Ready.Count)
        command          = (& $pyTool 'music.py') + ' generate --tags "<style>" --instrumental --duration 60 --out <folder>'
        does             = @('song with lyrics', 'instrumental', 'replay or vary a take (--from, --reseed)')
        variants_ready   = $musicReady
        variants_missing = $(if ($music) { $music.Missing } else { $null })
        fix              = $(if ($music -and $music.Ready.Count) { $null } else { (& $tool 'Install-MusicModels.ps1') + ' -WhatIf   (lists the downloads; then -Set flash)' })
      }
      facevideo = [ordered]@{
        ready            = [bool]($facevideo -and $facevideo.Ready.Count -and $facePacks)
        command          = (& $pyTool 'facevideo.py') + ' pose --image <portrait.png> --out <folder>'
        video            = (& $pyTool 'facevideo.py') + ' video --image <portrait.png> --out <folder>'
        morph            = (& $pyTool 'facevideo.py') + ' morph --image <portrait.png> --expression <face.png> --out <folder>'
        does             = @('facial pose video from a portrait (Sapiens2 dots driven by a FaceFX template)', 'keypose morph retargeted between expression references', 'portrait to video with Wan 2.2 VACE FP8')
        variants_ready   = $facevideoReady
        variants_missing = $(if ($facevideo) { $facevideo.Missing } else { $null })
        packs            = [ordered]@{ sapiens2 = [bool](Test-NodePack 'ComfyUI-Sapiens2'); systms_pose = [bool](Test-NodePack 'ComfyUI-SYSTMS-Pose') }
        fix              = $(if ($facevideo -and $facevideo.Ready.Count -and $facePacks) { $null } elseif (-not $facePacks) { "$cli install   (installs the pinned ComfyUI-Sapiens2 and ComfyUI-SYSTMS-Pose packs), then " + (& $tool 'Install-FaceVideoModels.ps1') + ' -WhatIf' } else { (& $tool 'Install-FaceVideoModels.ps1') + ' -WhatIf   (lists the downloads; then -Set pose or video)' })
      }
      dataset = [ordered]@{
        ready   = $true
        command = (& $pyTool 'anima_dataset.py') + ' inspect --images <folder> --json'
        does    = @('tagged image folder to a verified LoRA training archive (no training, no upload)')
      }
      merge   = [ordered]@{
        ready   = [bool](Test-PythonDeps $py)
        command = "$cli merge -Donors ""a.safetensors"",""b.safetensors"" -Weights 0.6,0.4"
        does    = @('task-arithmetic merge of up to four checkpoints into one loadable file')
        fix     = $(if (Test-PythonDeps $py) { $null } else { "$cli install" })
      }
      mcp     = [ordered]@{
        ready   = [bool]$node
        command = "$cli mcp -Write -Agent claude"
        does    = @('ComfyUI MCP server config pointed at the backend port that is answering')
        fix     = $(if ($node) { $null } else { 'install the current Node.js LTS (22.14 or newer)' })
      }
    }
    gpu         = $(if (-not $LanesOnly) { Get-GpuForgeState })
    not_covered = @('training', 'uploads', 'rigging and skeletal animation (Asset Forge)')
  }
  # Where each lane's guide is, the words that name the lane, the mistake to avoid and
  # the words that only hint at it. A naming word outweighs a hint: "a mesh from this
  # concept picture" is 3D, "restyle my character portrait" is an image. One table, read
  # by `route` and by agents. It is a hint: the workflow lane takes whatever fits no other.
  $routes = [ordered]@{
    image   = @('docs/IMAGES.md', 'render draw art artwork illustration texture sprite icon logo poster portrait wallpaper inpaint outpaint edit restyle retouch upscale transparent tileable',
      'a preset is sampler settings, not a model: keep the preset and the model in the same family',
      'image picture photo drawing concept background lora anime')
    workflow = @('docs/WORKFLOWS.md', 'workflow workflows template node nodes comfyui graph video clip movie footage t2v i2v t2i controlnet depth-map openpose segment segmentation mask-out interpolate relight reframe foley sfx speech tts voice voiceover transcribe',
      'run show first: it lists every input to set and the models that are missing; fetch downloads only with --yes',
      'animate depth sound effect effects audio upscale camera')
    model3d = @('docs/3D-MODELS.md', '3d mesh glb gltf turnaround sculpt game-ready triangles splat',
      'the raw .glb is a 700,000-triangle sculpt: add --game-ready, do not retune the template to shrink it',
      'model prop object character')
    music   = @('docs/MUSIC.md', 'music song instrumental lyrics vocals soundtrack bgm melody ace-step ace-music flash',
      'sound effects and voice are the workflow lane, or Asset Forge (audio-sfx, audio-voice)',
      'track theme')
    facevideo = @('docs/FACE-VIDEO.md', 'wink dots sapiens vace facefx lip-sync talking expression',
      'a run starts from a portrait: feed one frontal face (crop it first), not a crowd shot; pose runs need no video weights',
      'face portrait pose head animate video clip')
    dataset = @('docs/DATASET.md', 'dataset training captions tagger archive booru',
      'run inspect first; comfy-forge prepares the archive and does not train or upload',
      'lora tags tagged folder')
    merge   = @('docs/MERGE.md', 'merge checkpoint blend donors task-arithmetic',
      'donors must share the base lineage; -AcceptFallbackAnchor is opt-in',
      'weights')
    mcp     = @('README.md', 'mcp comfyui-mcp',
      'the MCP server is opt-in; every lane works without it',
      'agent server config tools')
  }
  foreach ($lane in $routes.Keys) {
    $report.lanes[$lane]['guide'] = (Join-Path $Root ($routes[$lane][0] -replace '/', '\'))
    $report.lanes[$lane]['keywords'] = @($routes[$lane][1] -split ' ')
    $report.lanes[$lane]['hint_words'] = @($routes[$lane][3] -split ' ')
    $report.lanes[$lane]['avoid'] = $routes[$lane][2]
  }
  if (-not $LanesOnly) { $report['health'] = Get-Health $report $py }
  return $report
}

function Get-Health($Report, [string]$Python) {
  # Why something does not work, by cause, each with its fix: the toolchain (programs
  # this tool calls), discovery (what it found on this machine) and its own payload
  # (files that ship with it). `ok` is false only for a problem that stops a lane.
  $problems = @()
  $add = { param($area, $check, $problem, $fix, $severity = 'error')
    [ordered]@{ area = $area; check = $check; severity = $severity; problem = $problem; fix = $fix } }
  $checked = [ordered]@{ toolchain = @(); discovery = @(); payload = @() }

  $checked.toolchain = @('powershell', 'python', 'merge modules', 'git', 'node')
  if ($PSVersionTable.PSVersion -lt [version]'5.1') { $problems += & $add 'toolchain' 'powershell' "PowerShell $($PSVersionTable.PSVersion) is older than 5.1" 'update Windows PowerShell, or run with pwsh 7' }
  if (-not $Python) { $problems += & $add 'toolchain' 'python' 'no Python interpreter was found (the frontend has none and python is not on PATH)' 'install SwarmUI or ComfyUI (their own Python is used), or put python on PATH' }
  elseif (-not (Test-PythonDeps $Python)) { $problems += & $add 'toolchain' 'merge modules' "torch, safetensors or numpy is missing from $Python" "$($Report.backend.start -replace ' start$', ' install')" 'warning' }
  if (-not (Test-CommandExists 'git')) { $problems += & $add 'toolchain' 'git' 'git is not on PATH; node packs cannot be installed or checked' 'install Git for Windows' 'warning' }
  if (-not $Report.lanes.mcp.ready) { $problems += & $add 'toolchain' 'node' 'node or npx is not on PATH; the MCP server cannot start' $Report.lanes.mcp.fix 'warning' }

  $checked.discovery = @('install record', 'frontend', 'checkpoints', 'node packs', 'orphaned backend')
  foreach ($o in @($Report.backend.orphaned)) {
    $problems += & $add 'discovery' 'orphaned backend' "ComfyUI on port $($o.port) (pid $($o.pid)) outlived the SwarmUI that started it: it answers /system_stats but every sampler fails (OSError 22, no console) and it holds VRAM; music, 3D and MCP skip it" "$($o.stop), then $($Report.backend.start) if a backend is wanted" 'warning'
  }
  if ($script:InstallRecordError) { $problems += & $add 'discovery' 'install record' "$($Report.install_record.path) is unreadable: $script:InstallRecordError" "$($Report.backend.start -replace ' start$', ' install') writes it again" }
  if (-not $Report.backend.swarmui.root -and -not $Report.backend.comfyui.root) {
    $problems += & $add 'discovery' 'frontend' 'no SwarmUI or ComfyUI install was found' 'install SwarmUI and run its launch-windows.bat once, or set SWARMUI_ROOT / COMFYUI_ROOT to the install folder'
  }
  elseif ($Report.backend.swarmui.root -and -not @($Report.lanes.image.checkpoints).Count) {
    $problems += & $add 'discovery' 'checkpoints' "no image model under $($Report.backend.swarmui.root)\Models (Stable-Diffusion, diffusion_models, unet)" $Report.lanes.image.fix
  }
  foreach ($p in @(Get-NodePackDrift)) {
    if ($p.State -notin @('locked', 'dirty')) {
      $problems += & $add 'discovery' 'node packs' "$($p.Name) is '$($p.State)'$(if ($p.Detail) { " ($($p.Detail))" })$(if ($p.State -ne 'missing') { ': it is used as it is; this release was tested with ' + $p.Pin.Substring(0, 7) })" "$($Report.backend.start -replace ' start$', ' install') installs a missing pack and moves an older clean checkout forward; a newer or edited one stays" 'warning'
    }
  }

  $checked.payload = @('VERSION', 'presets', 'dependency lock', '3D templates', 'music templates', 'face video templates', 'tools')
  $need = @('VERSION', 'presets\presets.json', 'presets\anima-manifest.json', 'config\dependencies.lock.json', 'presets\3d\generation.json',
    'TOOLS\music.py', 'TOOLS\workflow.py', 'TOOLS\model3d.py', 'TOOLS\facevideo.py', 'TOOLS\anima_dataset.py', 'TOOLS\merge_anima.py', 'TOOLS\Ensure-AnimaSwarmUI.ps1', 'TOOLS\game-ready.ps1')
  foreach ($rel in $need) {
    if (-not (Test-Path -LiteralPath (Join-Path $Root $rel) -PathType Leaf)) {
      $problems += & $add 'payload' $rel "$rel is missing from this comfy-forge" 'restore the checkout: git -C "<comfy-forge>" checkout -- . (or install the release archive again)'
    }
  }
  foreach ($rel in @('presets\presets.json', 'presets\anima-manifest.json', 'config\dependencies.lock.json', 'presets\3d\generation.json')) {
    $file = Join-Path $Root $rel
    if (Test-Path -LiteralPath $file -PathType Leaf) {
      try { $null = Read-JsonFile $file }
      catch { $problems += & $add 'payload' $rel "$rel is not valid JSON" "git -C `"<comfy-forge>`" checkout -- $($rel -replace '\\', '/')" }
    }
  }
  foreach ($dir in @('presets\3d', 'presets\music', 'presets\facevideo')) {
    if (-not @(Get-ChildItem -LiteralPath (Join-Path $Root $dir) -Filter '*.json' -File -ErrorAction SilentlyContinue).Count) {
      $problems += & $add 'payload' $dir "$dir holds no template" 'restore the checkout: git -C "<comfy-forge>" checkout -- presets'
    }
  }
  return [ordered]@{
    ok       = -not @($problems | Where-Object { $_.severity -eq 'error' }).Count
    problems = @($problems)
    checked  = $checked
    note     = 'a backend that is not running is not a problem: generate, model3d and music start it'
  }
}

function Get-TemplateSearch([string]$Find, [string]$Request) {
  # The template search for a request, without the words that carry no meaning for it.
  $skip = 'a an the of to in on at my your this that with from for and or into it is me i some please make create generate render turn want need'.Split(' ')
  $words = @($Request.ToLowerInvariant() -split '[^\p{L}\p{Nd}\-]+' | Where-Object { $_ -and $skip -notcontains $_ } | Select-Object -First 8)
  return $Find.Replace('<words>', $(if ($words.Count) { $words -join ' ' } else { '<words>' }))
}

function Get-WorkflowTemplateRoot {
  # ComfyUI's templates are python packages beside its interpreter; workflow.py reads the same folder.
  if ($env:COMFY_FORGE_TEMPLATES) { return $env:COMFY_FORGE_TEMPLATES }
  $python = Find-Python
  if (-not $python -or -not (Test-Path -LiteralPath $python)) { return $null }
  $home1 = Split-Path -Parent $python
  foreach ($site in @((Join-Path $home1 'Lib\site-packages'), (Join-Path (Split-Path -Parent $home1) 'Lib\site-packages'))) {
    $found = @(Get-ChildItem -LiteralPath $site -Directory -Filter 'comfyui_workflow_templates*' -ErrorAction SilentlyContinue |
      Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'templates') })
    if ($found.Count) { return $site }
  }
  return $null
}

function Get-RouteCommand([string]$Lane, $Entry, [string]$Request) {
  # The lane's command with the options this request asks for, so `next` does the job
  # instead of a generic one (a song with vocals used to come back as --instrumental).
  # What only the caller knows stays a <placeholder>. Returns @{ command; note }.
  $t = $Request.ToLowerInvariant()
  $command = [string]$Entry.command
  $note = $null
  switch ($Lane) {
    'workflow' {
      $command = Get-TemplateSearch $Entry.find $Request
      $note = 'pick a template from the list, then `workflow show NAME` and `workflow run NAME`; --ready lists only those whose models are installed'
    }
    'image' {
      $flags = @()
      $picture = $t -match '\b(my|this|that|the|existing|attached)\s+([\w-]+\s+){0,3}(photo|picture|image|portrait|drawing|sketch|screenshot|render)\b'
      $repaint = $t -match '\b(inpaint|outpaint|repaint|mask|restyle|img2img|upscale|enlarge)\b'
      if (-not $repaint -and ($t -match '\b(edit|retouch|recolou?r)\b' -or ($picture -and $t -match '\b(change|replace|remove|erase|swap|add|put|turn|make)\b')) -and $Entry.edit_preset) {
        # The instruction goes to a model that follows one, not to a repaint of the whole picture.
        $flags += '-Edit <file>'
        $note = "-Edit takes $($Entry.edit_preset); for a restyle or a loose repaint use -InitImage <file> -Creativity 0.5"
      }
      elseif ($t -match '\b(edit|restyle|retouch|inpaint|outpaint|repaint|recolou?r|upscale|enlarge|img2img)\b' -or
        $t -match '\b(my|this|existing|attached)\s+([\w-]+\s+){0,3}(photo|picture|image|portrait|drawing|sketch|screenshot|render|sprite|texture)\b') { $flags += '-InitImage <file>' }
      if ($t -match '\b(inpaint|repaint|mask)\b') { $flags += '-Mask <white-where-repainted.png>' }
      if (-not $flags.Count -and $Entry.photo_preset -and $t -match '\b(photorealistic|photo-?realistic|photograph|photo of|realistic (photo|portrait)|portrait photo|product photo)\b') {
        $flags += "-Preset ""$($Entry.photo_preset)"""
      }
      if ($t -match '\b(transparent|transparency|cut-?out|sprites?)\b|\b(no|without( an?| the)?|remov\w*( an?| the| its)?) background\b') { $flags += '-Transparent' }
      if ($t -match '\b(upscale|enlarge)\b') { $flags += '-Upscale 1.5' }
      if ($t -match '\b(phone wallpaper|9:16|vertical)\b') { $flags += '-Set aspectratio=9:16' }
      elseif ($t -match '\b(wallpaper|widescreen|16:9)\b') { $flags += '-Set aspectratio=16:9' }
      if ($flags.Count) { $command = $command.Replace(' -Out ', ' ' + ($flags -join ' ') + ' -Out ') }
      if ($t -match '\b(seamless|tile?able|tiling|repeating)\b') {
        $note = 'to make it repeat without a seam, run Asset Forge texture-tileable on the PNG (-Tileable here needs an SDXL or SD 1.5 model)'
      }
    }
    'model3d' {
      if ($t -match '\b(turnaround|views|(character|model|reference) sheet)\b') {
        $command = $command.Replace(' --image <file>', ' --variant pixal3d-multi --image <sheet: front, left, back, right>')
      }
      elseif ($t -notmatch '\b(images?|pictures?|photos?|drawing|sketch|concept|render|screenshot|png|jpe?g|webp)\b') { $command = [string]$Entry.from_text }
      if ($t -match '\b(character|creature|npc|monster|body)\b') { $command += ' --budget character' }
      $note = 'pick --budget for the target engine (docs/GAME-READY.md); without --game-ready the full sculpt is kept'
    }
    'music' {
      $sung = $t -match '\b(songs?|lyrics?|vocals?|vocalist|sing|sings|singing|singer|sung|choir|chorus|verse|rap|duet)\b' -and
        $t -notmatch '\b(instrumental|bgm|(no|without) (vocals?|lyrics|singing|voice))\b'
      $seconds = if ($sung) { 150 } else { 60 }   # two verses and two choruses need 120-150 s (docs/MUSIC.md)
      if ($t -match '\b(\d{1,3}(?:\.\d+)?)[\s-]*(seconds?|secs?|s|minutes?|mins?|m)\b') {
        $seconds = [double]::Parse($Matches[1], [Globalization.CultureInfo]::InvariantCulture)
        if ($Matches[2][0] -eq 'm') { $seconds *= 60 }
        $seconds = [int][Math]::Max(1, [Math]::Min(600, $seconds))
      }
      $command = $command.Replace('--duration 60', "--duration $seconds")
      if ($sung) {
        $command = $command.Replace('--instrumental', '--lyrics-file <lyrics.txt>')
        $note = 'write the lyrics first, with [Verse] / [Chorus] tags on their own lines (docs/MUSIC.md, "Writing a prompt")'
      }
    }
  }
  return @{ command = $command; note = $note }
}

function Show-Route([string]$Request) {
  # The lane that fits a request, best first: its command, its guide and what to avoid.
  # `route` and `plan` both land here; the request was checked before anything ran.
  $report = Get-CapabilitiesReport -LanesOnly
  $words = @($Request.ToLowerInvariant() -split '[^a-z0-9\-]+' | Where-Object { $_ })
  $ranked = @()
  foreach ($lane in $report.lanes.Keys) {
    $entry = $report.lanes[$lane]
    $heard = { param($k) $words -contains $k -or $words -contains ($k + 's') }
    $named = @($entry.keywords | Where-Object { & $heard $_ })
    $hinted = @($entry.hint_words | Where-Object { & $heard $_ })
    $hits = @($named) + @($hinted)
    if ($hits.Count) {
      $fit = Get-RouteCommand $lane $entry $Request
      $row = [ordered]@{ lane = $lane; score = 3 * $named.Count + $hinted.Count; matched = $hits; ready = $entry.ready; command = $fit.command }
      if ($fit.note) { $row['note'] = $fit.note }
      $row['fix'] = $entry.fix; $row['guide'] = $entry.guide; $row['avoid'] = $entry.avoid; $row['does'] = $entry.does
      $row['order'] = $ranked.Count
      $ranked += $row
    }
  }
  # Sort-Object is not stable in Windows PowerShell 5.1: equal scores keep the lane order.
  $ranked = @($ranked | Sort-Object { - $_.score }, { $_.order })
  foreach ($row in $ranked) { $row.Remove('order') }
  $t = $Request.ToLowerInvariant()
  # Sounds and voices are Asset Forge's: its recipes pick the best of several takes.
  $sound = if ($t -match '\b(sfx|foley|sound[\s-]effects?)\b') { 'audio-sfx' } elseif ($t -match '\b(tts|text[\s-]to[\s-]speech|speech|voice-?over|voice[\s-]lines?|narrat\w+|clone)\b' -and $t -notmatch '\btranscrib') { 'audio-voice' } else { $null }
  if ($sound) {
    $there = [bool]$report.lanes.model3d.game_ready.available
    $ranked = @([ordered]@{ lane = 'assetforge'; score = 9; matched = @($sound); ready = $there
        command = $(if ($sound -eq 'audio-sfx') { 'assetforge run audio-sfx --set "prompt=<sound>" --json' } else { 'assetforge run audio-voice --set "text=<line>" --json' })
        fix = $(if ($there) { $null } else { 'install Asset Forge beside this folder, or set ASSETFORGE_ROOT' })
        does = @('several takes, the best one kept, trimmed and levelled') }) + $ranked
  }
  $search = Get-TemplateSearch $report.lanes.workflow.find $Request
  # Jobs the lanes only approximate or do not have: name the ComfyUI templates that do them.
  $templates = @()
  $only = $t -match '\bcover\b.*\b(song|track|music)\b|\b(song|track|music)\b.*\bcover\b|\b(texture|paint|retexture)\b.*\b(mesh|model|glb)\b|\b(pbr|material|normal map|roughness)\b.*\b(photo|picture|image)\b|\brefine\b.*\b(mesh|model)\b'
  $beyond = $only -or $t -match '\b(upscale|enlarge)\b|\bvideo\b|\b(pose|depth|line-?art|structure)\b.*\breference\b'
  if ($report.lanes.workflow.ready -and ($beyond -or -not $ranked.Count -or $ranked[0].lane -eq 'workflow')) {
    $py = Find-Python
    if (-not $py) { $py = 'python' }
    $asked = $search -replace '^.* templates "', '' -replace '"$', ''
    $before = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    try {
      $answer = ((& $py -P (Join-Path $PSScriptRoot 'workflow.py') templates $asked --json --limit 3 2>$null) -join '') | ConvertFrom-Json
      $templates = @($answer.templates | ForEach-Object { [ordered]@{ name = $_.name; title = $_.title; size_gb = $_.size_gb; ready = $_.ready; show = "comfy-forge workflow show $($_.name)" } })
    } catch { $templates = @() } finally { $ErrorActionPreference = $before }
  }
  Write-Output (ConvertTo-AsciiJson ([ordered]@{
        ok = $true; verb = $Verb; request = $Request; routes = $ranked
        # The best lane's command, or its fix when that lane is not ready yet. A request no
        # lane names is still a search over every workflow the installed ComfyUI ships.
        next = $(if ($only -and $templates.Count) { $templates[0].show } elseif (-not $ranked.Count) { $search } elseif ($ranked[0].ready -or -not $ranked[0].fix) { $ranked[0].command } else { $ranked[0].fix })
        note = $(if ($ranked.Count) { 'matched by words, best first: a hint, take another lane when it fits better; fill in each <placeholder>; the guide has the options' }
          else { 'no lane is named by this request; `next` searches the ComfyUI workflows for it, `capabilities` lists every lane' })
        templates = $templates
        any_workflow = $search
        not_covered = $report.not_covered }))
}

# ---------------------------------------------------------------------------
# Requirements - everything the kit needs beyond the model files. `status`
# reports them, `install` fixes every one it can without changing an existing
# ComfyUI install's own packages.
# ---------------------------------------------------------------------------
function Get-ComfyModelDir {
  # Model category matters: ComfyUI's checkpoint loaders read `models/checkpoints`
  # and diffusion-only loaders read `models/diffusion_models`. Putting a full
  # checkpoint in diffusion_models leaves CheckpointLoaderSimple unable to see it.
  param([ValidateSet('checkpoint', 'diffusion')] [string]$Kind = 'diffusion')
  $leaf = if ($Kind -eq 'checkpoint') { 'checkpoints' } else { 'diffusion_models' }
  $roots = @()
  $swarm = Get-SwarmRoot
  if ($swarm) { $roots += (Join-Path $swarm 'dlbackend\comfy\ComfyUI') }
  $comfy = Get-ComfyRoot
  if ($comfy) { $roots += $comfy }
  foreach ($r in $roots) {
    $p = Join-Path $r (Join-Path 'models' $leaf)
    if (Test-Path -LiteralPath $p) { return $p }
    # Create the registered category folder when the tree exists but the folder
    # does not yet: ComfyUI reads whatever is under models/.
    $models = Join-Path $r 'models'
    if (Test-Path -LiteralPath $models) {
      try { New-Item -ItemType Directory -Path $p -Force | Out-Null; return $p } catch { }
    }
  }
  return $null
}

function Get-ComfyNodeDir {
  $swarm = Get-SwarmRoot
  if ($swarm) {
    # SwarmUI's Extensions folder is NOT ComfyUI's custom_nodes; a ComfyUI node
    # pack installed there registers nothing.
    foreach ($p in @((Join-Path $swarm 'dlbackend\comfy\ComfyUI\custom_nodes'))) {
      if (Test-Path -LiteralPath $p) { return $p }
    }
  }
  # Standalone ComfyUI: custom_nodes sits directly under its root.
  $comfy = Get-ComfyRoot
  if ($comfy) {
    $nodes = Join-Path $comfy 'custom_nodes'
    if (Test-Path -LiteralPath $nodes) { return $nodes }
  }
  return $null
}

# Custom node packs this kit relies on. RES4LYF is what puts beta57 / res_2s /
# rk_beta into ComfyUI's scheduler list, which SwarmUI then merges into its own
# Scheduler dropdown on startup (ComfyUIBackendExtension.AssignValuesFromRaw).
function Get-NodePacks {
  # The lock is the only list. A second hardcoded copy drifts silently, and a
  # missing lock must not degrade into "install whatever main has today".
  $lock = Get-DependencyLock
  if (-not $lock) { return @() }
  return @($lock.node_packs | ForEach-Object {
    @{ Name = $_.name; Url = $_.url; Sha = $_.sha
       Why = (@($_.provides) -join ', ') }
  })
}

function Get-PackDependencyReport([string]$Python, [string]$NodeDir) {
  # One resolver reads requirements.txt AND pyproject.toml (HaDeS ships only the
  # latter, which the old requirements.txt-only parser never saw). Native stderr
  # is captured without EAP=Stop turning an expected pip message into a crash.
  $script = Join-Path $Root 'TOOLS\check_deps.py'
  $packs = @(@(Get-NodePacks) | ForEach-Object { Join-Path $NodeDir $_.Name } |
             Where-Object { Test-Path -LiteralPath $_ })
  if ($packs.Count -eq 0) { return @() }
  # --report-only: the installer installs what is missing, so a nonzero
  # "requirements unmet" exit would be misread as a resolver failure.
  $argv = @($script, '--report-only')
  foreach ($p in $packs) { $argv += @('--pack', $p) }
  $prev = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  try {
    $raw = & $Python @argv 2>&1 | Out-String
    $code = $LASTEXITCODE
  } finally {
    $ErrorActionPreference = $prev
  }
  if ($code -ne 0) {
    Write-Host ("error      dependency resolution failed for {0}" -f $NodeDir) -ForegroundColor Red
    return $null
  }
  return ($raw | ConvertFrom-Json)
}

function Install-NodePackDeps([string]$Python) {
  # Installs only what the resolver reports missing, as argv (never a shell
  # string), into the frontend's own interpreter. torch is never replaced.
  $nodeDir = Get-ComfyNodeDir
  if (-not $nodeDir) { return 0 }
  $report = Get-PackDependencyReport $Python $nodeDir
  if ($null -eq $report) { return 1 }

  $failures = 0
  foreach ($pack in $report) {
    if (-not $pack.present) { continue }
    if ($pack.status -eq 'failed') {
      # A resolver that cannot check is not a resolver that passed.
      Write-Host ("error      {0}: {1}" -f $pack.pack, $pack.error) -ForegroundColor Red
      $failures++
      continue
    }
    foreach ($u in @($pack.unsupported)) {
      # Reported requirements that pip cannot replay are unresolved by
      # definition; saying "installed" here would be a false claim.
      Write-Host ("blocked    {0}: '{1}' cannot be installed automatically - install it yourself" -f $pack.pack, $u) -ForegroundColor Red
      $failures++
    }
    $missing = @($pack.missing)
    if ($missing.Count -eq 0) {
      if ($pack.requirements.Count -gt 0) { Ok ("deps verified -> {0}" -f $pack.pack) }
      continue
    }

    $safe = @()
    foreach ($r in $missing) {
      $name = (($r -split '[<>=!~;\[ ]')[0]).Trim().ToLower()
      if ($name -in @('torch', 'torchvision', 'torchaudio', 'xformers')) {
        # A node pack that wants a different torch build is a compatibility
        # question, not something the installer may decide alone.
        Write-Host ("blocked    {0} requires {1}; the installed CUDA torch is kept. Upgrade it yourself if the node needs it." -f $pack.pack, $r) -ForegroundColor Red
        $failures++
        continue
      }
      $safe += $r
    }
    if ($safe.Count -eq 0) { continue }

    Note ("installing for {0}: {1}" -f $pack.pack, ($safe -join ', '))
    & $Python @('-m', 'pip', 'install', '--quiet', '--disable-pip-version-check') @safe
    if ($LASTEXITCODE -ne 0) {
      Write-Host ("error      pip install failed for {0}" -f $pack.pack) -ForegroundColor Red
      $failures++
      continue
    }
    $after = Get-PackDependencyReport $Python $nodeDir
    if ($null -eq $after) {
      Write-Host ("error      {0}: post-install verification could not run" -f $pack.pack) -ForegroundColor Red
      $failures++
      continue
    }
    $entry = @($after | Where-Object { $_.pack -eq $pack.pack })[0]
    if ($entry.status -eq 'failed') {
      Write-Host ("error      {0}: {1}" -f $pack.pack, $entry.error) -ForegroundColor Red
      $failures++
      continue
    }
    $still = @($entry.missing)
    if ($still.Count -gt 0) {
      Write-Host ("error      still unsatisfied after install: {0}" -f ($still -join ', ')) -ForegroundColor Red
      $failures++
    } else {
      Ok ("deps installed -> {0}" -f $pack.pack)
    }
  }
  return $failures
}

# ---------------------------------------------------------------------------
# Node packs - pinned in config\dependencies.lock.json, judged by state.
# ---------------------------------------------------------------------------
function Get-DependencyLock {
  # The tested revision of each external pack. Absent file means "unpinned", and
  # callers must say so rather than pretending the install is reproducible.
  $path = Join-Path $Root 'config\dependencies.lock.json'
  if (-not (Test-Path -LiteralPath $path)) { return $null }
  try { return (Read-JsonFile $path) }
  catch { Write-Host 'warning    config\dependencies.lock.json is not valid JSON' -ForegroundColor Yellow; return $null }
}

function Get-McpPackage {
  # The pinned npm package, from the lock. The fallback is what the lock held when
  # this file was written; TESTS/test_repo_contract.py keeps the two the same.
  $version = '1.3.3'
  $lock = Get-DependencyLock
  if ($lock) { foreach ($p in @($lock.npm_packages)) { if ($p.name -eq 'comfyui-mcp' -and $p.version) { $version = "$($p.version)" } } }
  return "comfyui-mcp@$version"
}

function Get-NodePackDrift {
  # Read-only. Never resets, cleans or checks out anything.
  $lock = Get-DependencyLock
  $dir = Get-ComfyNodeDir
  if (-not $lock -or -not $dir) { return @() }
  return @($lock.node_packs | ForEach-Object { Get-CachedPackState $dir $_ })
}

function Get-CachedPackState([string]$Dir, $Pin) {
  # The read-only verbs ask about the same packs several times in one run (the drift
  # table, then each lane); one evaluation is three git processes. A verb that can
  # change a pack (install) always asks again.
  if (@('status', 'capabilities', 'doctor', 'route', 'plan') -notcontains $Verb) { return Get-NodePackState $Dir $Pin }
  if ($null -eq $script:PackStateCache) { $script:PackStateCache = @{} }
  $key = "$Dir|$($Pin.name)|$($Pin.url)|$($Pin.sha)"
  if (-not $script:PackStateCache.ContainsKey($key)) { $script:PackStateCache[$key] = Get-NodePackState $Dir $Pin }
  return $script:PackStateCache[$key]
}

function Test-NodePack([string]$Name) {
  # Is the pack there for ComfyUI to load? Which commit it is on is a separate
  # question (Get-NodePackDrift): the pin is the tested commit, not a requirement.
  $lock = Get-DependencyLock
  $dir = Get-ComfyNodeDir
  if (-not $lock -or -not $dir) { return $false }
  $pin = @($lock.node_packs | Where-Object { $_.name -eq $Name })[0]
  if (-not $pin) { return $false }
  return (Test-PackUsable $dir (Get-CachedPackState $dir $pin))
}

function Test-PythonDeps([string]$Python) {
  # Are the merge modules installed? Asked without importing them: importing torch
  # takes about two seconds, and status and capabilities asked twice per run. A
  # torch that is installed but broken is reported by the merge itself.
  if (-not $Python) { return $false }
  if ($null -eq $script:PythonDepsCache) { $script:PythonDepsCache = @{} }
  if (-not $script:PythonDepsCache.ContainsKey($Python)) {
    $probe = "import importlib.util as u, sys; sys.exit(0 if all(u.find_spec(m) for m in ('torch', 'safetensors', 'numpy')) else 1)"
    $script:PythonDepsCache[$Python] = ((Invoke-Native $Python @('-c', $probe)).Code -eq 0)
  }
  return $script:PythonDepsCache[$Python]
}

function Test-CommandExists([string]$Name) {
  return [bool](Get-Command $Name -ErrorAction SilentlyContinue)
}

function Show-Requirements {
  $py = Find-Python
  $rows = @()

  # Find-Python returns $null when no interpreter exists, and Test-Path on
  # $null throws, so the check has to name the condition explicitly.
  foreach ($p in @(Get-NodePackDrift)) {
    $short = if ($p.Sha) { $p.Sha.Substring(0, 7) } else { '?' }
    $line = 'packs    {0} {1}' -f $p.Name, $p.State
    if ($p.State -eq 'locked') { Ok $line }
    elseif ($p.State -eq 'drift') { Note ($line + " ($short, lock pins " + $p.Pin.Substring(0, 7) + ')') }
    elseif ($p.Detail) { Note ($line + ' (' + $p.Detail + ')') }
    else { Note $line }
  }
  $rows += @{ Name = 'python'; Ok = [bool]($py -and (Test-Path -LiteralPath $py));
              Detail = $(if ($py) { $py } else { 'not found' });
              Fix = 'install ComfyUI or put python on PATH' }
  $rows += @{ Name = 'merge deps'; Ok = (Test-PythonDeps $py); Detail = 'torch, safetensors, numpy';
              Fix = 'image-stack.ps1 install' }
  $rows += @{ Name = 'node/npx'; Ok = ((Test-CommandExists 'node') -and (Test-CommandExists 'npx')); Detail = 'for the ComfyUI MCP server';
              Fix = 'install the current Node.js LTS (22.14 or newer)' }
  foreach ($pack in @(Get-NodePacks)) {
    $rows += @{ Name = 'nodes'; Ok = (Test-NodePack $pack.Name); Detail = $pack.Why;
                Fix = 'image-stack.ps1 install' }
  }
  $rows += @{ Name = 'git'; Ok = (Test-CommandExists 'git'); Detail = 'for node-pack installs';
              Fix = 'install Git' }

  foreach ($r in $rows) {
    if ($r.Ok) { Ok ("{0,-11} {1}" -f $r.Name, $r.Detail) }
    else { Write-Host ("missing    {0,-11} {1}  -> {2}" -f $r.Name, $r.Detail, $r.Fix) -ForegroundColor Yellow }
  }
}

function Install-MissingRequirements {
  $fixed = 0

  # Python merge dependencies. torch is never replaced: ComfyUI ships a CUDA
  # build that must match its own setup, so only the small modules are added.
  $py = Find-Python
  if ($py -and (Test-Path -LiteralPath $py)) {
    $missing = @()
    foreach ($mod in @('torch', 'safetensors', 'numpy')) {
      if ((Invoke-Native $py @('-c', "import $mod")).Code -ne 0) { $missing += $mod }
    }
    if ($missing -contains 'torch') {
      Write-Host 'note       torch is missing from the ComfyUI python; install ComfyUI/its requirements first' -ForegroundColor Yellow
    }
    $pip = @($missing | Where-Object { $_ -ne 'torch' })
    if ($pip.Count) {
      Note ("installing python modules: " + ($pip -join ', '))
      & $py -m pip install --quiet --disable-pip-version-check @pip
      if ($LASTEXITCODE -eq 0) { Ok 'python modules installed'; $fixed++ }
      else { Write-Host 'warning    pip install failed; merges will not run' -ForegroundColor Yellow }
    }
  }
  else { Write-Host 'warning    no python found; merges are unavailable' -ForegroundColor Yellow }

  # Node packs. The CLI merge does not need them, but the ComfyUI workflow does,
  # and RES4LYF is what makes beta57 selectable in SwarmUI.
  $dir = Get-ComfyNodeDir
  $cloneFailures = 0
  if (-not (Get-DependencyLock)) {
    # Without pins this install is not reproducible; refuse instead of cloning
    # whatever upstream main happens to be today.
    Write-Host 'error      config\dependencies.lock.json is missing or invalid; refusing to install unpinned node packs' -ForegroundColor Red
    $cloneFailures++
  }
  foreach ($pack in @($(if (Get-DependencyLock) { Get-NodePacks } else { @() }))) {
    if ($dir -and (Test-CommandExists 'git')) {
      $dest = Join-Path $dir $pack.Name
      $packPin = @((Get-DependencyLock).node_packs | Where-Object { $_.name -eq $pack.Name })[0]
      $now = Get-NodePackState $dir $packPin
      if ($now.State -in @('locked', 'dirty')) { continue }
      if ($now.State -eq 'drift') {
        # A checkout this tool installed earlier moves to the commit this release was
        # tested with; one that is newer, edited or diverged belongs to the user.
        $moved = Update-DriftedPack $dir $packPin
        if ($moved -eq 'updated') { Ok ("node pack -> {0} moved to {1}" -f $dest, $packPin.sha.Substring(0, 7)); $fixed++ }
        elseif ($moved -like 'kept:*') { Note ("{0} stays at {1}: {2}" -f $pack.Name, $now.Sha.Substring(0, 7), $moved.Substring(5)) }
        else { Write-Host ("error      {0}: {1}" -f $pack.Name, $moved.Substring(7)) -ForegroundColor Red; $cloneFailures++ }
        continue
      }
      if (Test-PackUsable $dir $now) {
        # A fork, or a copy without git: ComfyUI loads it, and it is not this tool's to replace.
        Note ("{0} stays as it is ({1}{2})" -f $pack.Name, $now.State, $(if ($now.Detail) { ', ' + $now.Detail }))
        continue
      }
      Note ("installing node pack {0} ({1})" -f $pack.Name, $pack.Why)
      # A folder with no .git is a failed clone, not a working copy: move it
      # aside so the clone can proceed. A real checkout is never touched.
      $occupied = Clear-OccupiedPackDir $dest
      if ($occupied -eq 'checkout') {
        Write-Host ("error      {0}: a checkout exists but holds no loadable node pack ({1}); inspect or remove it yourself" -f $pack.Name, $now.State) -ForegroundColor Red
        $cloneFailures++
        continue
      }
      if ($occupied -like 'aside:*') {
        Note ("moved an incomplete {0} to {1}" -f $pack.Name, (Split-Path -Leaf $occupied.Substring(6)))
      }
      # Clone then check out the locked commit: tracking upstream main means two
      # users installing the same release get different node behaviour.
      & git clone --quiet $pack.Url $dest
      if ($LASTEXITCODE -ne 0) {
        # A failed clone is a failed install, not a warning that vanishes from
        # the exit code.
        Write-Host ("error      {0}: clone failed" -f $pack.Name) -ForegroundColor Red
        $cloneFailures++
        continue
      }
      $lock = Get-DependencyLock
      $pin = $null
      if ($lock) { $pin = @($lock.node_packs | Where-Object { $_.name -eq $pack.Name })[0] }
      if ($pin -and $pin.sha) {
        $null = Invoke-Native 'git' @('-C', $dest, 'checkout', '--quiet', $pin.sha)
        $rev = Invoke-Native 'git' @('-C', $dest, 'rev-parse', 'HEAD')
        $head = $rev.Text
        if ($rev.Code -ne 0 -or $head -ne $pin.sha) {
          # A failed checkout is a failed install; reporting success here is
          # how an unreachable pin looked fine for a whole release.
          Write-Host ("error      {0}: could not check out {1} (HEAD is {2})" -f $pack.Name, $pin.sha, $head) -ForegroundColor Red
          $cloneFailures++
          continue
        }
        # Verify by state, not by the commands having returned 0: a stray
        # .git or a foreign origin must not read as installed.
        $state = Get-NodePackState $dir $pin
        if ($state.State -eq 'locked' -or $state.State -eq 'dirty') {
          Ok ("node pack -> {0} @ {1}" -f $dest, $pin.sha.Substring(0, 7))
        } else {
          Write-Host ("error      {0}: checkout verification says '{1}'" -f $pack.Name, $state.State) -ForegroundColor Red
          $cloneFailures++
          continue
        }
      } else {
        Ok "node pack -> $dest (unpinned: no lock entry)"
      }
      $fixed++
    } else {
      Write-Host 'warning    cannot install node packs: needs a ComfyUI custom_nodes folder and git' -ForegroundColor Yellow
      break
    }
  }
  $pyForDeps = Find-Python
  $depFailures = $cloneFailures
  if ($pyForDeps) { $depFailures += Install-NodePackDeps $pyForDeps }
  $packsAdded = @(@(Get-NodePacks) | Where-Object { -not (Test-NodePack $_.Name) }).Count -eq 0
  if ($packsAdded -and $fixed -gt 0) {
    Note 'restart SwarmUI so it re-reads the sampler/scheduler list from ComfyUI'
  }

  if (-not (Test-CommandExists 'node')) {
    Write-Host 'warning    Node.js is missing; the ComfyUI MCP server needs it (https://nodejs.org/)' -ForegroundColor Yellow
  }

  if ($fixed -eq 0) { Ok 'nothing to install' } else { Ok "$fixed component(s) installed" }
  if ($depFailures -gt 0) {
    # A node pack that cannot import is not an installed node pack.
    Write-Host ("error      {0} installation failure(s): node pack checkout or dependency set" -f $depFailures) -ForegroundColor Red
    exit 1
  }
}

function Invoke-Install {
  # With no SwarmUI there is nothing to install into. Saying "done" and exiting 0
  # hides that, so refuse and name the launcher the README asks for.
  if (-not (Get-SwarmRoot)) {
    Fail 'no SwarmUI install found - run launch-windows.bat in your SwarmUI folder first'
  }
  $script = Join-Path $PSScriptRoot 'Ensure-AnimaSwarmUI.ps1'
  if (-not (Test-Path -LiteralPath $script)) { Fail "missing $script" }
  $cliArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $script)
  if ($IncludeOptional) { $cliArgs += '-IncludeOptional' }
  & powershell @cliArgs
  if ($LASTEXITCODE -ne 0) { Fail "installer exited $LASTEXITCODE" }
  Write-Host ''
  Say '== remaining requirements =='
  Install-MissingRequirements
}

function Show-Presets {
  $presets = Read-Presets
  if ($Json) {
    # JSON only: every preset (or the one named) with its family and settings.
    # The settings come with -Name (or -Full): all of them at once are 16 KB.
    $list = @($presets.PSObject.Properties | Where-Object { -not $Name -or $_.Name -eq $Name } | ForEach-Object {
        $pn = $_.Name
        $row = [ordered]@{ name = $pn; family = @($script:PresetFamilies.Keys | Where-Object { $pn -like "$_*" })[0] }
        if ($Name -or $Full) { $row['description'] = $_.Value.description; $row['params'] = $_.Value.param_map }
        $row })
    if ($Name -and -not $list.Count) { Fail "no preset named '$Name'" 'image-stack.ps1 presets -Json' }
    Write-Output (ConvertTo-AsciiJson ([ordered]@{ count = $list.Count; presets = $list }))
    return
  }
  if ($Name) {
    $entry = $presets.PSObject.Properties | Where-Object { $_.Name -eq $Name } | Select-Object -First 1
    if (-not $entry) { Fail "no preset named '$Name' (run: image-stack.ps1 presets)" }
    Say $entry.Name
    Say ("  " + $entry.Value.description)
    foreach ($p in $entry.Value.param_map.PSObject.Properties) { Say ("  {0,-18} {1}" -f $p.Name, $p.Value) }
    return
  }
  Say ("{0} presets:" -f @($presets.PSObject.Properties).Count)
  foreach ($p in $presets.PSObject.Properties) { Say ("  " + $p.Name) }
}

# ---------------------------------------------------------------------------
# generate
# ---------------------------------------------------------------------------
function Get-ModelKey([string]$Name) {
  return (($Name -replace '\\', '/') -replace '\.(safetensors|sft|ckpt|gguf)$', '').ToLowerInvariant()
}

function Get-SwarmModels([int]$P, [string]$Session, [string]$Subtype) {
  $r = Invoke-SwarmApi $P 'ListModels' @{ session_id = $Session; path = ''; depth = 10; subtype = $Subtype; sortBy = 'Name'; allowRemote = $true }
  # Shallow before deep, then by name: a model at the top of its folder is the
  # stable pick, and the order is the same on every run.
  return @(@($r.files) | Sort-Object @{ Expression = { ($_.name -split '/').Count } }, @{ Expression = { $_.name } })
}

function Resolve-SwarmModelName($Files, [string]$Wanted, [string]$What) {
  # The exact name, or a bare file name that matches one entry. Two matches are
  # an error, never a guess.
  $want = Get-ModelKey $Wanted
  $exact = @($Files | Where-Object { (Get-ModelKey $_.name) -eq $want })
  if ($exact.Count -eq 1) { return [string]$exact[0].name }
  $leaf = ($want -split '/')[-1]
  $hits = @($Files | Where-Object { ((Get-ModelKey $_.name) -split '/')[-1] -eq $leaf })
  if ($hits.Count -eq 1) { return [string]$hits[0].name }
  if ($hits.Count -gt 1) {
    Fail ("$What '$Wanted' matches $($hits.Count) entries; pass the full name: " + (($hits | ForEach-Object { $_.name }) -join '; '))
  }
  $have = if (@($Files).Count) { (@($Files | ForEach-Object { $_.name }) -join '; ') } else { 'nothing' }
  Fail "$What '$Wanted' is not in SwarmUI's list. It has: $have"
}

# Preset name prefix -> text found in the name, architecture or compatibility
# class of a model of that family (compared with punctuation removed). Only for the
# names that need an alias; any other preset "Family Words - What" uses its first word,
# so a preset for a new model family works without a change here.
$script:PresetFamilies = [ordered]@{
  'Anima'   = @('anima')
  'FLUX2'   = @('flux2')
  'FLUX3'   = @('flux3')
  'Z-Image' = @('zimage')
  'Krea'    = @('krea')
  'SDXL'    = @('sdxl', 'stablediffusionxl', 'illustrious')
}

function Get-PresetKeys([string]$PresetName) {
  foreach ($family in $script:PresetFamilies.Keys) {
    if ($PresetName -like "$family*") { return @($script:PresetFamilies[$family]) }
  }
  $at = $PresetName.IndexOf(' - ')
  if ($at -lt 1) { return @() }
  $first = ($PresetName.Substring(0, $at).Trim() -split '\s+')[0].ToLowerInvariant() -replace '[^a-z0-9]', ''
  if ($first.Length -lt 3) { return @() }
  return @($first)
}

function Test-ModelFamily($File, [string[]]$Keys) {
  $text = ("{0} {1} {2}" -f $File.name, $File.architecture, $File.compat_class).ToLowerInvariant() -replace '[^a-z0-9]', ''
  foreach ($k in $Keys) { if ($text.Contains($k)) { return $true } }
  return $false
}

function Select-ModelPreset($Presets, $File, [string]$Default) {
  # -Model without -Preset: the default preset when it is of that model's family, else the
  # family's preset whose name says most of the model's name (turbo with turbo, raw with
  # raw), else $null: SwarmUI's own defaults are better than another family's settings.
  if (Test-ModelFamily $File (Get-PresetKeys $Default)) { return $Default }
  $text = ([string]$File.name).ToLowerInvariant() -replace '[^a-z0-9]', ''
  $best = $null; $bestScore = -1
  foreach ($p in $Presets.PSObject.Properties) {
    $keys = @(Get-PresetKeys $p.Name)
    # A preset that names its own model belongs to that model.
    if (-not $keys.Count -or $p.Value.param_map.model -or -not (Test-ModelFamily $File $keys)) { continue }
    $score = 0
    foreach ($word in @(($p.Name -split ' - ')[0].ToLowerInvariant() -split '[^a-z0-9]+' | Where-Object { $_.Length -gt 2 })) {
      if ($text.Contains($word)) { $score++ } else { $score -= 0.5 }
    }
    if ($null -eq $best -or $score -gt $bestScore) { $best = $p.Name; $bestScore = $score }
  }
  return $best
}

function Get-EditPresets($Presets) {
  # The presets for changing a picture by instruction say so after the dash: "Family - Edit ...".
  return @($Presets.PSObject.Properties | Where-Object { $_.Name -match ' - Edit\b' } | ForEach-Object { $_.Name })
}

function Select-EditPreset($Presets, $Files) {
  foreach ($name in Get-EditPresets $Presets) {
    $keys = @(Get-PresetKeys $name)
    if ($keys.Count -and @($Files | Where-Object { Test-ModelFamily $_ $keys }).Count) { return $name }
  }
  return $null
}

function Select-PresetModel($Files, [string]$PresetName, [string]$Preferred = '', [switch]$Optional) {
  # No -Model and the preset names none: take a model of the preset's family.
  # A render with a model of another family is noise, so no match is a refusal.
  # $Preferred (COMFY_FORGE_MODEL, resolved) wins when it is of the preset's family,
  # so one default model per family never drags a Z-Image preset onto an Anima model.
  if (@($Files).Count -eq 0) { Fail 'SwarmUI lists no checkpoints; run: image-stack.ps1 install' }
  $keys = @(Get-PresetKeys $PresetName)
  if ($Preferred -and -not $keys.Count) { return $Preferred }
  $hits = @()
  if ($keys.Count) { $hits = @($Files | Where-Object { Test-ModelFamily $_ $keys }) }
  elseif (@($Files).Count -eq 1) { $hits = @($Files) }
  if (-not $hits.Count) {
    if ($Optional) { return $null }
    Fail ("no installed model fits the preset '$PresetName'; pass -Model. SwarmUI has: " + (@($Files | ForEach-Object { $_.name }) -join '; '))
  }
  if ($Preferred) {
    if (@($hits | Where-Object { $_.name -eq $Preferred }).Count) { return $Preferred }
    Note ("model   COMFY_FORGE_MODEL ({0}) is not of this preset's family; picking one that is" -f $Preferred)
  }
  if ($hits.Count -gt 1) {
    Note ("model   {0} (first of {1} that fit this preset; choose with -Model)" -f $hits[0].name, $hits.Count)
  }
  return [string]$hits[0].name
}

function Resolve-SetValue([string]$Key, [string]$Value) {
  # `-Set key=@file`: a picture is sent as SwarmUI takes one (a data URL; several joined
  # with | for a list such as promptimages), any other file as its text.
  # `@@text` is a text that starts with @.
  if ($Value.StartsWith('@@')) { return $Value.Substring(1) }
  if (-not $Value.StartsWith('@')) { return $Value }
  $parts = @($Value.Split('|') | ForEach-Object { $_.Trim().TrimStart('@') })
  if (@($parts | Where-Object { $_ -notmatch '\.(png|jpe?g|webp)$' }).Count) {
    $file = $Value.Substring(1)
    if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { Fail "-Set ${Key}: file not found: $file" }
    return [IO.File]::ReadAllText((Resolve-Path -LiteralPath $file).Path, [Text.Encoding]::UTF8)
  }
  return (@($parts | ForEach-Object { ConvertTo-DataUrl $_ "-Set $Key" }) -join '|')
}

function ConvertTo-DataUrl([string]$Path, [string]$What) {
  if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { Fail "$What not found: $Path" }
  $mime = switch ([IO.Path]::GetExtension($Path).ToLowerInvariant()) {
    '.png' { 'image/png' } '.jpg' { 'image/jpeg' } '.jpeg' { 'image/jpeg' } '.webp' { 'image/webp' }
    default { $null }
  }
  if (-not $mime) { Fail "$What must be a .png, .jpg or .webp file: $Path" }
  return ("data:$mime;base64," + [Convert]::ToBase64String([IO.File]::ReadAllBytes((Resolve-Path -LiteralPath $Path).Path)))
}

function Get-ImageSize([string]$Path) {
  # Width and height, or $null when the format is not one GDI+ reads (WebP).
  try {
    Add-Type -AssemblyName System.Drawing
    $img = [System.Drawing.Image]::FromFile((Resolve-Path -LiteralPath $Path).Path)
    try { return @($img.Width, $img.Height) } finally { $img.Dispose() }
  }
  catch { return $null }
}

function Split-List([string[]]$Values) {
  # `-Lora a,b` typed in a session is an array; through `powershell -File` the same
  # text is one string.
  return @($Values | ForEach-Object { "$_" -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })
}

function ConvertTo-AsciiJson($Object) {
  # One line any console code page can carry: non-ASCII becomes \uXXXX.
  $json = $Object | ConvertTo-Json -Depth 8 -Compress
  return [regex]::Replace($json, '[^\x00-\x7F]', { param($m) '\u{0:x4}' -f [int][char]$m.Value })
}

function ConvertTo-SafeLeaf([string]$Name, [int]$MaxStem = 60) {
  # A file name that is safe on any Windows shell: characters the file system refuses
  # and the 5.1 wildcard characters ([ ] * ?) become '_', the stem is capped, and
  # trailing dots and spaces go. Letters of any script are kept.
  $bad = [IO.Path]::GetInvalidFileNameChars() + [char[]]'[]*?'
  $ext = [IO.Path]::GetExtension($Name)
  if ($ext.Length -gt 10 -or $ext -notmatch '^\.[A-Za-z0-9]+$') { $ext = '.png' }
  $stem = [IO.Path]::GetFileNameWithoutExtension($Name)
  $clean = -join @($stem.ToCharArray() | ForEach-Object { if ($bad -contains $_) { '_' } else { $_ } })
  if ($clean.Length -gt $MaxStem) {
    $cut = if ([char]::IsHighSurrogate($clean[$MaxStem - 1])) { $MaxStem - 1 } else { $MaxStem }
    $clean = $clean.Substring(0, $cut)
  }
  $clean = $clean.TrimEnd('.', ' ')
  if (-not $clean) { $clean = 'image' }
  return $clean + $ext
}

function Save-HttpFile([string]$Url, [string]$Path, [int]$TimeoutSec = 300) {
  # Stream a URL to a file opened by its literal path; no cmdlet path parsing involved.
  $req = [Net.WebRequest]::Create($Url)
  $req.Timeout = $TimeoutSec * 1000
  if ($req -is [Net.HttpWebRequest]) { $req.ReadWriteTimeout = $TimeoutSec * 1000 }
  $resp = $req.GetResponse()
  try {
    $in = $resp.GetResponseStream()
    $sink = [IO.File]::Create($Path)
    try { $in.CopyTo($sink) } finally { $sink.Dispose(); $in.Dispose() }
  }
  finally { $resp.Close() }
}

function Get-AspectSize([string]$Aspect, [double]$Side) {
  # Width and height for 'W:H' at the area of a Side x Side square, in steps of 16. The
  # listed ratios are SwarmUI's own (T2IParamTypes.AspectRatioToSizeReference, 512 base);
  # any other ratio is computed. $null for 'Custom' or text that is not a ratio.
  $known = @{ '1:1' = @(512, 512); '4:3' = @(576, 448); '3:2' = @(608, 416); '8:5' = @(608, 384); '16:9' = @(672, 384); '21:9' = @(768, 320)
    '3:4' = @(448, 576); '2:3' = @(416, 608); '5:8' = @(384, 608); '9:16' = @(384, 672); '9:21' = @(320, 768) }
  $key = $Aspect.Trim()
  if ($known.ContainsKey($key)) { $w = $known[$key][0]; $h = $known[$key][1] }
  elseif ($key -match '^([1-9]\d{0,4}):([1-9]\d{0,4})$') {
    $ratio = [Math]::Sqrt([double]$Matches[1] / [double]$Matches[2])
    $w = 512 * $ratio; $h = 512 / $ratio
  }
  else { return $null }
  return @($w, $h | ForEach-Object { [Math]::Max(64, [int]([Math]::Round($_ * $Side / 512 / 16) * 16)) })
}

function Invoke-Generate {
  $swarm = Get-SwarmRoot
  if (-not $swarm) { Fail 'no SwarmUI install found; see: image-stack.ps1 install' }

  # Everything that can be refused without a backend is refused first.
  $presets = Read-Presets
  $entry = $presets.PSObject.Properties | Where-Object { $_.Name -eq $Preset } | Select-Object -First 1
  $plain = $Preset -eq 'none'                                  # SwarmUI's own defaults
  if (-not $entry -and -not $plain) { Fail "no preset named '$Preset' (run: image-stack.ps1 presets; or -Preset none for SwarmUI's defaults)" }
  $chosenPreset = $BoundParams.ContainsKey('Preset')
  if ($Count -lt 1) { Fail '-Count must be 1 or more' }
  if ($Creativity -ne -1 -and ($Creativity -lt 0 -or $Creativity -gt 1)) { Fail '-Creativity is a number from 0 (keep the image) to 1 (ignore it)' }
  if ($Mask -and -not $InitImage) { Fail '-Mask needs -InitImage: the mask says which part of that image to repaint' }
  $editFiles = @(Split-List $Edit)
  if ($editFiles.Count -and $InitImage) { Fail '-Edit and -InitImage are two ways to use a picture: -Edit follows an instruction, -InitImage paints over it. Pass one' }
  if ($Upscale -ne 0 -and $Upscale -lt 1) { Fail '-Upscale is a factor of 1 or more, for example 1.5' }
  $extra = [ordered]@{}; $sendExtra = [ordered]@{}
  # A comma separates two pairs only where another key= follows it, so a value
  # may hold commas of its own.
  foreach ($pair in @($Set | ForEach-Object { "$_" -split ',(?=\s*[A-Za-z_]\w*=)' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })) {
    $at = $pair.IndexOf('=')
    if ($at -lt 1) { Fail "-Set takes key=value pairs (a SwarmUI parameter id and its value); got '$pair'" }
    $key = $pair.Substring(0, $at).Trim().ToLowerInvariant()
    $extra[$key] = $pair.Substring($at + 1)
    $sendExtra[$key] = Resolve-SetValue $key $extra[$key]
  }
  if ($editFiles.Count) {
    $extra['promptimages'] = (@($editFiles | ForEach-Object { "@$_" }) -join '|')
    $sendExtra['promptimages'] = (@($editFiles | ForEach-Object { ConvertTo-DataUrl $_ '-Edit' }) -join '|')
  }
  $loraNames = @(); $loraWeights = @()
  foreach ($item in (Split-List $Lora)) {
    $name = $item; $weight = '1'
    if ($item -match '^(.*):(-?\d+(?:\.\d+)?)$') { $name = $matches[1]; $weight = $matches[2] }
    $loraNames += $name; $loraWeights += $weight
  }
  $initData = $null; $maskData = $null
  if ($InitImage) { $initData = ConvertTo-DataUrl $InitImage '-InitImage' }
  if ($Mask) { $maskData = ConvertTo-DataUrl $Mask '-Mask' }

  $port = if ($Port) { $Port } else { Get-SwarmPort }
  if (-not (Test-SwarmUp $port)) {
    # -Port names a server the caller runs (Asset Forge starts one per job on a
    # free port); starting a second one on the default port would not help it.
    # ($BoundParams, not $Port: variable names ignore case, and $port just above is
    # the same variable once it has been assigned in this function.)
    if ($NoStart -or $BoundParams.ContainsKey('Port') -or $env:COMFY_FORGE_NO_AUTOSTART) {
      Fail "SwarmUI is not running on port $port - run ``image-stack.ps1 start`` (headless), or $(Join-Path $swarm 'launch-windows.bat'), and retry"
    }
    Start-Backend
    $port = Get-SwarmPort   # the record `start` just wrote: SwarmUI may have taken the next free port
  }
  elseif ((Get-SwarmBackendState $port) -eq 'loading') { Wait-SwarmBackend $port $null '' }

  $session = New-SwarmSession $port 60   # as long as every other request of a render
  $models = Get-SwarmModels $port $session 'Stable-Diffusion'
  if ($editFiles.Count -and -not $chosenPreset -and -not $Model) {
    $pick = Select-EditPreset $presets $models
    if (-not $pick) {
      Fail ("no instruction-edit model is installed (its presets: $((Get-EditPresets $presets) -join '; ')). " +
        "`comfy-forge workflow templates ""image edit""` lists others; -InitImage with -Creativity repaints a picture with any model") `
        'image-stack.ps1 generate -Prompt "make the jacket red" -Edit photo.png -Model <edit model> -Out out -Json'
    }
    $script:Preset = $pick; $chosenPreset = $true
    $entry = $presets.PSObject.Properties | Where-Object { $_.Name -eq $pick } | Select-Object -First 1
    Note "preset  $pick (picked for -Edit; choose with -Preset)"
  }
  if (-not $chosenPreset) {
    # Nobody asked for the default preset by name: keep it only for a model it fits.
    $byName = if ($Model) { $Model } elseif ($env:COMFY_FORGE_MODEL) { $env:COMFY_FORGE_MODEL } else { '' }
    $wanted = if ($byName) { Resolve-SwarmModelName $models $byName 'model' } else { Select-PresetModel $models $Preset -Optional }
    if (-not $wanted) { $wanted = [string]$models[0].name }
    $fits = Select-ModelPreset $presets @($models | Where-Object { $_.name -eq $wanted })[0] $Preset
    if ($fits -ne $Preset) {
      $script:Model = $wanted
      if ($fits) { $script:Preset = $fits; $entry = $presets.PSObject.Properties | Where-Object { $_.Name -eq $fits } | Select-Object -First 1 }
      else { $script:Preset = 'none'; $plain = $true }
      Note ("preset  {0} (picked for {1}; choose with -Preset)" -f $(if ($fits) { $fits } else { "none, SwarmUI's defaults" }), $wanted)
    }
  }
  $body = if ($plain) { @{} } else { Convert-PresetParams $entry.Value.param_map }
  if ($Model) { $useModel = Resolve-SwarmModelName $models $Model 'model' }
  elseif ($body['model']) { $useModel = Resolve-SwarmModelName $models ([string]$body['model']) "the model of preset '$Preset'" }
  elseif ($env:COMFY_FORGE_MODEL) {
    $useModel = Select-PresetModel $models $Preset (Resolve-SwarmModelName $models $env:COMFY_FORGE_MODEL 'COMFY_FORGE_MODEL')
  }
  else { $useModel = Select-PresetModel $models $Preset }
  $modelFile = @($models | Where-Object { $_.name -eq $useModel })[0]
  if ($Tileable) {
    # SwarmUI's seamless mode patches UNet convolutions. A transformer model (Anima,
    # FLUX, Z-Image...) fails inside the backend with an error that names neither
    # the model nor the option, so say it here, before anything is sent.
    $family = ("{0} {1} {2}" -f $useModel, $modelFile.architecture, $modelFile.compat_class).ToLowerInvariant() -replace '[^a-z0-9]', ''
    if ($family -match 'anima|flux|zimage|krea|sd3|stablediffusionv3|hidream|qwen|chroma|lumina|hunyuan|wan2|auraflow|pixart|cascade') {
      Fail ("-Tileable works with UNet models (SDXL, SD 1.5), and $useModel is a transformer model. " +
            "Pass an SDXL model with -Model, or render without -Tileable and make the texture tile in Asset Forge (texture-tileable).")
    }
  }

  if ($loraNames.Count) {
    $loras = Get-SwarmModels $port $session 'LoRA'
    $resolved = @($loraNames | ForEach-Object { (Resolve-SwarmModelName $loras $_ 'LoRA') -replace '\.(safetensors|sft|ckpt)$', '' })
    $body['loras'] = ($resolved -join ',')
    $body['loraweights'] = ($loraWeights -join ',')
  }

  # An edit keeps the size of the image it edits unless a size was asked for.
  if ($InitImage -and -not $BoundParams.ContainsKey('Width') -and -not $BoundParams.ContainsKey('Height')) {
    $size = Get-ImageSize $InitImage
    if ($size) {
      $script:Width = [Math]::Max(64, [int]([Math]::Floor($size[0] / 16) * 16))
      $script:Height = [Math]::Max(64, [int]([Math]::Floor($size[1] / 16) * 16))
    }
  }
  elseif (-not $BoundParams.ContainsKey('Width') -and -not $BoundParams.ContainsKey('Height')) {
    # No size asked for: the preset's own, else the one the model was trained at (512 for
    # SD 1.5, 1024 for most).
    if ([int]"$($body['width'])" -ge 64 -and [int]"$($body['height'])" -ge 64) {
      $script:Width = [int]"$($body['width'])"; $script:Height = [int]"$($body['height'])"
    }
    elseif ([int]$modelFile.standard_width -ge 256 -and [int]$modelFile.standard_height -ge 256) {
      $script:Width = [int]$modelFile.standard_width; $script:Height = [int]$modelFile.standard_height
    }
    # An edit of one reference picture keeps its shape, at that same pixel area.
    if ("$($extra['promptimages'])" -match '^@[^|]+$' -and -not @('width', 'height', 'aspectratio', 'sidelength' | Where-Object { $extra.Contains($_) }).Count) {
      $size = Get-ImageSize "$($extra['promptimages'])".Substring(1)
      if ($size) { $size = Get-AspectSize ('{0}:{1}' -f $size[0], $size[1]) ([Math]::Sqrt([double]$Width * $Height)) }
      if ($size) { $script:Width = $size[0]; $script:Height = $size[1] }
    }
  }
  $useSeed = if ($Seed -lt 0) { Get-Random -Minimum 0 -Maximum 2147483647 } else { $Seed }

  $body['session_id'] = $session
  # A preset may carry a prompt of its own (a pose sheet, for instance); it is kept
  # unless a prompt was given.
  if ($BoundParams.ContainsKey('Prompt') -or -not $body['prompt']) { $body['prompt'] = $Prompt }
  $body['images'] = $Count
  $body['model'] = $useModel
  $body['width'] = $Width
  $body['height'] = $Height
  if ($extra['aspectratio'] -and -not $extra.Contains('width') -and -not $extra.Contains('height')) {
    # SwarmUI's API reads `aspectratio` only together with `sidelength`; alone it was
    # ignored and a 16:9 request came back square. Turn it into the size SwarmUI's own
    # table gives, at the same pixel area, so the request and the result line agree.
    $size = Get-AspectSize $extra['aspectratio'] $(if ($extra['sidelength']) { [double]$extra['sidelength'] } else { [Math]::Sqrt([double]$Width * $Height) })
    if ($size) { $body['width'] = $size[0]; $body['height'] = $size[1] }
  }
  $body['seed'] = $useSeed
  if ($Steps -gt 0) { $body['steps'] = $Steps }
  if ($Cfg -gt 0) { $body['cfgscale'] = $Cfg }
  if ($Negative) { $body['negativeprompt'] = $Negative }
  # -Negative replaces the preset's quality negative; -NegativeAppend keeps it and adds
  # to it, so a scene-specific "no people" list does not silently drop the rest.
  if ($NegativeAppend) {
    $baseNeg = ([string]$body['negativeprompt']).Trim().TrimEnd(',')
    $body['negativeprompt'] = $(if ($baseNeg) { "$baseNeg, $($NegativeAppend.Trim())" } else { $NegativeAppend.Trim() })
  }
  if ($initData) {
    $body['initimage'] = $initData
    if ($Creativity -ne -1) { $body['initimagecreativity'] = $Creativity }
  }
  if ($maskData) { $body['maskimage'] = $maskData }
  if ($Transparent) { $body['removebackground'] = $true }
  if ($Tileable) { $body['seamlesstileable'] = 'true' }
  if ($Upscale -gt 1) {
    # SwarmUI runs its refiner stage, which is where the upscale happens, only when
    # both a refiner method and a control percentage are present, and it resizes only
    # when an upscale method is named (its API reads a missing one as "None"). With the
    # factor alone it silently rendered at the base size.
    $body['refinerupscale'] = $Upscale
    if (-not $body['refinermethod']) { $body['refinermethod'] = 'PostApply' }
    if (-not $body['refinerupscalemethod']) { $body['refinerupscalemethod'] = 'pixel-lanczos' }
    if (-not $body['refinercontrolpercentage']) { $body['refinercontrolpercentage'] = 0.4 }
  }
  foreach ($k in $sendExtra.Keys) { $body[$k] = $sendExtra[$k] }

  Note ("preset {0} -> {1} at {2}x{3}, {4} image(s), seed {5}" -f $Preset, $useModel, $body['width'], $body['height'], $Count, $useSeed)
  $r = Invoke-SwarmApi $port 'GenerateText2Image' $body 1800
  if ($r.error) { Fail ("SwarmUI refused: " + $r.error) }
  if (-not @($r.images).Count) { Fail 'SwarmUI finished without returning an image' }

  if (-not $Out) { $script:Out = Join-Path $Root 'out' }
  # A literal path from here on: PowerShell 5.1 reads [ ] in a -Path as a wildcard.
  $script:Out = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Out)
  [void][IO.Directory]::CreateDirectory($Out)
  $record = [ordered]@{
    tool = 'comfy-forge generate'; tool_version = (Get-Content -LiteralPath (Join-Path $Root 'VERSION') -Raw).Trim()
    preset = $Preset; model = $useModel; prompt = [string]$body['prompt']; negative = [string]$body['negativeprompt']
    width = $body['width']; height = $body['height']; steps = $body['steps']; cfg = $body['cfgscale']
    sampler = $body['sampler']; scheduler = $body['scheduler']; seed = $useSeed
    init_image = $(if ($InitImage) { (Resolve-Path -LiteralPath $InitImage).Path } else { $null })
    creativity = $(if ($initData) { $body['initimagecreativity'] } else { $null })
    mask = $(if ($Mask) { (Resolve-Path -LiteralPath $Mask).Path } else { $null })
    loras = $body['loras']; lora_weights = $body['loraweights']
    transparent = [bool]$Transparent; tileable = [bool]$Tileable; upscale = $(if ($Upscale -gt 1) { $Upscale } else { $null })
    set = $extra
    created = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
  }
  $files = @(); $seeds = @(); $index = 0
  foreach ($rel in $r.images) {
    # SwarmUI's names repeat across restarts and days; an earlier image (and its
    # sidecar) in -Out is never overwritten. Same rule as model3d.py and music.py.
    # The local name comes from server text (up to 40 prompt characters, the model name,
    # SwarmUI's pattern): a safe, short stem, so [ ] * ? and an over-long path never
    # reach the file system (5.1 has a 260-character limit).
    $leaf = ConvertTo-SafeLeaf ($rel -split '/' | Select-Object -Last 1)
    # SwarmUI gives every image of a batch the same name. Name each by its seed, so the
    # files sort in batch order and a take is picked by name ("-1" sorted before the
    # unsuffixed first image and once shipped the wrong take).
    if ($Count -gt 1) {
      $leaf = '{0}-s{1}{2}' -f [IO.Path]::GetFileNameWithoutExtension($leaf), ($useSeed + $index), [IO.Path]::GetExtension($leaf)
    }
    $file = Join-Path $Out $leaf
    $n = 1
    while ((Test-Path -LiteralPath $file) -or (Test-Path -LiteralPath ($file + '.json')) -or (Test-Path -LiteralPath ($file + '.part'))) {
      $file = Join-Path $Out ('{0}-{1}{2}' -f [IO.Path]::GetFileNameWithoutExtension($leaf), $n, [IO.Path]::GetExtension($leaf))
      $n++
    }
    # SwarmUI returns paths like "View/local/raw/<date>/<file>.png"; older
    # builds return the bare "local/raw/..." path. Handle both.
    $viewPath = if ($rel -like 'View/*') { $rel } else { "View/$rel" }
    $parts = @($viewPath -split '/' | ForEach-Object { [uri]::EscapeDataString($_) })
    $url = "http://127.0.0.1:$port/" + ($parts -join '/')
    # Downloaded under a .part name and renamed when complete: a connection that drops
    # halfway must not leave a truncated image that looks like a finished one. Every
    # step takes the path literally (Invoke-WebRequest -OutFile and Move-Item
    # -Destination read [ ] as a wildcard on 5.1, and the image was lost).
    $part = $file + '.part'
    try {
      Save-HttpFile $url $part 300
      if (-not [IO.File]::Exists($part)) { Fail "the download of $url wrote nothing to $part" }
      [IO.File]::Move($part, $file)
    }
    catch [Net.WebException] { Fail "could not download $url to ${file}: $($_.Exception.Message)" }
    finally { if ([IO.File]::Exists($part)) { [IO.File]::Delete($part) } }
    # SwarmUI counts the seed up by one for each image of a batch.
    $record['seed'] = $useSeed + $index
    [IO.File]::WriteAllText(($file + '.json'), ($record | ConvertTo-Json -Depth 6), (New-Object Text.UTF8Encoding $false))
    $files += (Resolve-Path -LiteralPath $file).Path; $seeds += ($useSeed + $index); $index++
    Ok ("wrote {0}  ({1:N0} KB)" -f $file, ((Get-Item -LiteralPath $file).Length / 1KB))
  }
  if ($Json) {
    Write-Output (ConvertTo-AsciiJson ([ordered]@{
          ok = $true; files = $files; seed = $useSeed; seeds = $seeds; model = $useModel; preset = $Preset
          width = $body['width']; height = $body['height'] }))
  }
}

function Resolve-CheckpointPath([string]$Path, [string]$What) {
  # A path that exists is used as given. A bare file name is looked up in the
  # model trees, so `-Donors "name.safetensors"` works from any folder; two files
  # with that name are an error rather than a guess.
  if (Test-Path -LiteralPath $Path -PathType Leaf) { return $Path }
  if ((Split-Path -Leaf $Path) -ne $Path) { Fail "$What checkpoint not found: $Path" }
  $trees = @()
  $swarm = Get-SwarmRoot
  if ($swarm) {
    $trees += , @((Join-Path $swarm 'Models\Stable-Diffusion'))
    $trees += , @((Join-Path $swarm 'dlbackend\comfy\ComfyUI\models\checkpoints'),
                  (Join-Path $swarm 'dlbackend\comfy\ComfyUI\models\diffusion_models'))
  }
  $comfy = Get-ComfyRoot
  if ($comfy) { $trees += , @((Join-Path $comfy 'models\checkpoints'), (Join-Path $comfy 'models\diffusion_models')) }
  foreach ($tree in $trees) {
    $hits = @()
    foreach ($dir in $tree) {
      if (-not (Test-Path -LiteralPath $dir -PathType Container)) { continue }
      $hits += @(Get-ChildItem -LiteralPath $dir -Recurse -File -ErrorAction SilentlyContinue |
                 Where-Object { $_.Name -eq $Path })
    }
    if ($hits.Count -eq 1) { return $hits[0].FullName }
    if ($hits.Count -gt 1) {
      Fail ("$What checkpoint name '$Path' matches $($hits.Count) files; pass the full path: " +
            (($hits | ForEach-Object { $_.FullName }) -join '; '))
    }
  }
  Fail "$What checkpoint not found: $Path"
}

function Invoke-MergeEngine([string]$Python, [string]$Script, [object[]]$Arguments) {
  # merge_anima.py reports refusals on stderr and the exit code says which one
  # (3 = different lineage, which the caller may retry). Under EAP=Stop, PS 5.1
  # can turn that stderr line into a terminating error, so the retry never ran.
  $prev = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  try {
    & $Python $Script @Arguments 2>&1 | ForEach-Object { Write-Host "$_" }
    return [int]$LASTEXITCODE
  }
  finally { $ErrorActionPreference = $prev }
}

function Invoke-Merge {
  # Accept -Donors a,b as well as -Donors a,b,c: some shells (and copy-paste
  # from a comma list) deliver the whole list as one string.
  $DonorPaths = @($Donors | ForEach-Object { $_ -split ',' } |
                  ForEach-Object { $_.Trim().Trim('"') } | Where-Object { $_ })
  if ($DonorPaths.Count -lt 1) { Fail 'merge needs -Donors (one path per checkpoint, up to 4)' }
  $weightText = (@($Weights | ForEach-Object { "$_" -split '[,\s]+' } | Where-Object { $_ }) -join ',')
  # Remember whether the caller chose a base before the default fills it in:
  # a default base must not block the same-lineage retry below.
  $explicitBase = [bool]$Base
  $swarm = Get-SwarmRoot
  if (-not $Base) {
    if (-not $swarm) { Fail 'merge needs -Base, or a SwarmUI install to find Anima-2.9B-preview-v1' }
    $Base = Join-Path $swarm 'Models\Stable-Diffusion\Anima\Anima-2.9B-preview-v1.safetensors'
  }
  $Base = Resolve-CheckpointPath $Base 'base'
  $DonorPaths = @($DonorPaths | ForEach-Object { Resolve-CheckpointPath $_ 'donor' })

  if (-not $Out) {
    $dir = if ($swarm) { Join-Path $swarm 'Models\Stable-Diffusion\Anima' } else { Join-Path $Root 'out' }
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $Out = Join-Path $dir ("Anima-4way-{0}.safetensors" -f $stamp)
  }

  $python = Find-Python
  if (-not $python) { Fail 'no python interpreter was found for the merge; `image-stack.ps1 status` shows what is missing' }
  $mergeScript = Join-Path $PSScriptRoot 'merge_anima.py'
  $reportPath = Join-Path ([IO.Path]::GetTempPath()) ("comfy-forge-merge-" + [guid]::NewGuid().ToString('N').Substring(0,8) + '.json')
  # One builder for every execution: the fallback retry used to rebuild this list
  # by hand and forget --report, so a full checkpoint was routed as UNET-only.
  $buildArgs = {
    param($Anchor)
    $a = @('--base', $Anchor, '--out', $Out, '--method', $Method, '--scale', $Scale,
           '--report', $reportPath)
    foreach ($d in $DonorPaths) { $a += @('--donor', $d) }
    if ($weightText) { $a += @('--weights', $weightText) }
    if ($Force) { $a += '--force' }
    return ,$a
  }
  $argv = & $buildArgs $Base

  Note ("merging {0} donor(s) onto {1}" -f $DonorPaths.Count, (Split-Path -Leaf $Base))
  $exit = Invoke-MergeEngine $python $mergeScript $argv

  # Exit 3 means the base is a different Anima lineage than the donors. Those
  # cannot be blended, and there is no verified ancestor to use instead.
  #
  # The only honest fallback is to treat one donor as the computational anchor
  # and KEEP IT IN THE DONOR LIST with its original weight: its task vector is
  # then zero, but its weight still counts in the denominator, so at scale 1 the
  # blend is exactly sum(w_i*D_i)/sum(w_i) - the recipe the caller asked for.
  # Dropping the anchor and renormalising over the rest silently rewrites the
  # recipe (31.5/27.8/22.2/18.5 becomes 0/40.5/32.4/27.0), so it is opt-in.
  if ($exit -eq 3 -and -not $explicitBase) {
    if (-not $AcceptFallbackAnchor) {
      $msg = ("the base {0} is a different Anima lineage from the donors, so they cannot be blended. " +
              "Pass -Base with a checkpoint from the donors' lineage, or -AcceptFallbackAnchor to anchor " +
              "on {1} while keeping all {2} donors and their weights.") -f `
              (Split-Path -Leaf $Base), (Split-Path -Leaf $DonorPaths[0]), $DonorPaths.Count
      Fail $msg
    }
    $Base = $DonorPaths[0]
    Say ''
    Note ("anchoring on {0}: a different lineage from the requested base, so it becomes both the anchor and donor #1" -f (Split-Path -Leaf $Base))
    Note 'all donors keep their original weights; the anchor contributes a zero task vector rather than being removed'
    $argv = & $buildArgs $Base
    $exit = Invoke-MergeEngine $python $mergeScript $argv
  }
  if ($exit -ne 0) { Fail "merge failed (python exit $exit)" }

  # Make the merge visible in ComfyUI too. A hard link costs no disk space and
  # keeps both trees in sync; a cross-volume fallback copies the file.
  $script:MergeWasFullCheckpoint = $false
  $report = $null
  if (Test-Path -LiteralPath $reportPath) {
    try { $report = Read-JsonFile $reportPath } catch { $report = $null }
    Remove-Item -LiteralPath $reportPath -Force -ErrorAction SilentlyContinue
  }
  if ($null -eq $report -or -not $report.out -or -not $report.tensors) {
    # Guessing here is how a full checkpoint ends up in diffusion_models and
    # becomes invisible to CheckpointLoaderSimple. Keep the file, refuse to route.
    Fail ("the merge wrote {0}, but its report is missing or unreadable; not mirroring it anywhere. Re-run with the same arguments." -f $Out)
  }
  if ((Resolve-Path -LiteralPath $report.out -ErrorAction SilentlyContinue).Path -ne (Resolve-Path -LiteralPath $Out -ErrorAction SilentlyContinue).Path) {
    Fail ("merge report describes {0}, not {1}; not mirroring." -f $report.out, $Out)
  }
  # CheckpointLoaderSimple needs model + clip + vae. One of the two is a partial
  # checkpoint: usable by a diffusion loader, not by "load checkpoint".
  $hasEncoder = [bool]$report.roles.encoder
  $hasVae = [bool]$report.roles.vae
  if ($report.full_checkpoint -and -not ($hasEncoder -and $hasVae)) {
    Note ("checkpoint has {0}; treating it as diffusion-only" -f $(if ($hasEncoder) { 'an encoder but no VAE' } else { 'a VAE but no encoder' }))
  }
  $script:MergeWasFullCheckpoint = ($hasEncoder -and $hasVae)
  Note ("output is a {0} ({1} tensors)" -f $(if ($script:MergeWasFullCheckpoint) { 'full checkpoint' } else { 'diffusion-only model' }), $report.tensors)

  $mirror = $null
  if (-not $NoMirror) {
    # A merge made from a full checkpoint carries encoder + VAE and is loadable
    # by CheckpointLoaderSimple; a UNET-only merge is not.
    $kind = if ($script:MergeWasFullCheckpoint) { 'checkpoint' } else { 'diffusion' }
    $comfyDir = Get-ComfyModelDir -Kind $kind
    if ($comfyDir) {
      $r = Set-ModelMirror -Source $Out -DestinationDirectory $comfyDir
      $mirror = [ordered]@{ kind = "$($r.Kind)"; message = "$($r.Message)" }
      switch ($r.Kind) {
        'linked'    { Ok ("ComfyUI: " + $r.Message) }
        'in-place'  { Note ("ComfyUI: " + $r.Message) }
        'copied'    { Ok ("ComfyUI: " + $r.Message) }
        default     { Write-Host ("warning    ComfyUI: " + $r.Message) -ForegroundColor Yellow }
      }
    }
  }

  if ($swarm -and $Out.StartsWith($swarm, [StringComparison]::OrdinalIgnoreCase)) {
    Note 'refreshing the SwarmUI model list so the merge appears in the UI'
    try { Invoke-RestMethod -Uri "http://127.0.0.1:$(Get-SwarmPort)/API/TriggerRefresh" -Method Post `
            -ContentType 'application/json' -Body (@{ session_id = (New-SwarmSession (Get-SwarmPort)) } | ConvertTo-Json) `
            -TimeoutSec 30 -UseBasicParsing | Out-Null } catch { Note 'SwarmUI not running; refresh happens on next start' }
    Ok ("model appears as: " + [IO.Path]::GetFileNameWithoutExtension($Out))
  }
  if ($Json) {
    Write-Output (([ordered]@{ ok = $true; verb = 'merge'; out = $Out; full_checkpoint = $script:MergeWasFullCheckpoint
          tensors = $report.tensors; mirror = $mirror }) | ConvertTo-Json -Compress -Depth 4)
  }
}

function Show-Mcp {
  $cp = if ($Port) { $Port } else { Get-ComfyUIPort }
  if (-not $cp) { $cp = 8188 }

  # Compact mode registers 3 meta-tools instead of ~200 schemas: the right
  # choice for a chat agent, and the only sane one for a local model.
  $config = [ordered]@{
    mcpServers = [ordered]@{
      'comfyui' = [ordered]@{
        command = 'npx'
        # --comfyui-url is what the server actually honours; COMFYUI_HOST/PORT
        # are ignored and it falls back to 8188, which is rarely where SwarmUI's
        # backend lives. COMFYUI_URL alone was also ignored on 0.52.206.
        args    = @('-y', (Get-McpPackage), '--comfyui-url', "http://127.0.0.1:$cp")
        env     = [ordered]@{
          COMFYUI_MCP_TOOL_MODE = 'compact'
          # Without this the server installs its browser panel, a node pack, into the
          # user's ComfyUI on its first start. An agent does not need that panel.
          COMFYUI_MCP_PANEL_AUTOINSTALL = '0'
        }
      }
    }
  }
  $json = $config | ConvertTo-Json -Depth 8
  if (-not $Write -and $Json) { Write-Output $json; return }
  if (-not $Write) {
    Say ('# ComfyUI MCP client config ({0}, compact mode)' -f (Get-McpPackage))
    Say ("# target: http://127.0.0.1:{0}/" -f $cp)
    Say $json
    Say ''
    Say '# write it with:  image-stack.ps1 mcp -Write -Agent claude   (or -Agent <path to a JSON config>)'
    return
  }
  $target = switch ($Agent) {
    'hermes' { Join-Path $env:LOCALAPPDATA 'hermes\config.yaml' }
    'claude' { Join-Path $HOME '.claude.json' }
    'codex'  { Join-Path $HOME '.codex\config.toml' }
    default  { $Agent }
  }
  if ($Agent -in @('hermes', 'codex')) {
    Note "Hermes and Codex do not read a JSON mcpServers block; add this to $target by hand:"
    Say $json
    return
  }
  # The config is the user's file and holds far more than this one entry, so the
  # edit goes through TOOLS\mcp_config.py. PowerShell 5.1's JSON cmdlets read
  # UTF-8 as ANSI, turn anything nested past their depth limit into a string and
  # write a BOM; that round trip damaged a real config and kept no backup.
  $py = Find-Python
  if (-not $py) {
    Write-Host "error  no python was found, so $target was not edited; add this block to it by hand:" -ForegroundColor Red
    Say $json
    exit 1
  }
  $serverFile = Join-Path ([IO.Path]::GetTempPath()) ('comfy-forge-mcp-' + [guid]::NewGuid().ToString('N').Substring(0, 8) + '.json')
  # A file, not an argument: PowerShell 5.1 strips the quotes out of JSON passed to a native command.
  [IO.File]::WriteAllText($serverFile, ($config.mcpServers.comfyui | ConvertTo-Json -Depth 8), (New-Object Text.UTF8Encoding $false))
  try {
    & $py (Join-Path $PSScriptRoot 'mcp_config.py') --target $target --name comfyui --server-file $serverFile
    $code = $LASTEXITCODE
  }
  finally { Remove-Item -LiteralPath $serverFile -Force -ErrorAction SilentlyContinue }
  if ($code -ne 0) { Fail "the comfyui server was not written into $target" }
  Ok "comfyui server is in $target (port $cp)"
}

if ($Version) {
  Write-Output ('comfy-forge ' + (Get-Content -LiteralPath (Join-Path $Root 'VERSION') -Raw).Trim())
  exit 0
}
if ($Help -and @('workflow', 'model3d', 'music', 'facevideo', 'dataset', 'window') -notcontains $Verb) { $Verb = 'help' }
$verbs = @('status', 'capabilities', 'doctor', 'plan', 'route', 'start', 'stop', 'install', 'presets', 'generate', 'merge', 'mcp',
  'python', 'verify', 'help')
# The Python lanes. PowerShell has already bound their --out, --set and --json to the
# parameters above, so the tool gets the command line as it was typed instead.
$toolLanes = [ordered]@{ workflow = 'workflow.py'; model3d = 'model3d.py'; music = 'music.py'; facevideo = 'facevideo.py'
  dataset = 'anima_dataset.py'; window = 'image_window.py' }
# Usage errors (exit 2) are found here, before any lane runs. `next` is the one command
# that fits: the verb a typo was close to, else `plan`, which routes a request.
$usageNext = @{
  generate = 'comfy-forge generate -Prompt "a red apple" -Out out -Json'
  plan     = 'comfy-forge plan "a seamless brick wall texture" -Json'
  route    = 'comfy-forge route -Prompt "a seamless brick wall texture"'
  merge    = 'comfy-forge merge -Donors a.safetensors,b.safetensors -Weights 0.6,0.4 -Json'
  presets  = 'comfy-forge presets -Json'
  verify   = 'comfy-forge verify -Quick -Json'
}
function Get-UsageNext([string]$For) {
  if ($usageNext.ContainsKey($For)) { return $usageNext[$For] }
  if ($toolLanes.Contains($For)) { return "comfy-forge $For --help" }
  return "comfy-forge $For -Json"
}
if ($toolLanes.Contains($Verb)) {
  $typedLine = @([Environment]::GetCommandLineArgs())
  $at = -1
  for ($i = 0; $i -lt $typedLine.Count - 1; $i++) {
    if ((Split-Path -Leaf $typedLine[$i]) -eq (Split-Path -Leaf $PSCommandPath) -and $typedLine[$i + 1] -eq $Verb) { $at = $i + 2; break }
  }
  if ($at -lt 0) {
    # Called from inside a PowerShell session: the host's command line is not this call.
    $launcher = if ($Verb -eq 'window') { 'python TOOLS\image_window.py' } else { "TOOLS\$Verb.ps1" }
    Stop-Usage "from inside a PowerShell session, call the $Verb lane through $launcher (this script's parameters would swallow its options)" `
      "$launcher --help" "run $launcher with the same arguments" "$launcher --help"
  }
  . (Join-Path $PSScriptRoot 'py-launch.ps1')
  [object[]]$forLane = @(if ($at -lt $typedLine.Count) { $typedLine[$at..($typedLine.Count - 1)] })
  Invoke-ForgePython (Join-Path $PSScriptRoot $toolLanes[$Verb]) $forLane
}
if ($verbs -notcontains $Verb) {
  $typed = "$Verb".ToLowerInvariant()
  $near = @(@($verbs) + @($toolLanes.Keys) | Where-Object { $typed.Length -ge 3 -and ($_.StartsWith($typed.Substring(0, 3)) -or $typed.Contains($_)) }) | Select-Object -First 1
  Stop-Usage "unknown verb '$Verb'. Verbs: $((@($verbs) + @($toolLanes.Keys)) -join ', ')" 'image-stack.ps1 generate -Prompt "a red apple" -Out out -Json' `
    $(if ($near) { "did you mean '$near'? Otherwise plan names the lane for a request" } else { 'use one of the verbs; plan names the lane and command for a request' }) `
    $(if ($near) { Get-UsageNext $near } else { Get-UsageNext 'plan' })
}
# `plan` takes its request as plain words (`plan "make a sprite"`) or as -Prompt.
$request = $null
if ($Verb -eq 'plan' -and -not $BoundParams.ContainsKey('Prompt')) { $request = ($Rest -join ' ').Trim(); $Rest = @() }
elseif ($Verb -in @('plan', 'route') -and $BoundParams.ContainsKey('Prompt')) { $request = "$Prompt".Trim() }
if ($Rest.Count) {
  Stop-Usage "unknown argument(s) for ${Verb}: $($Rest -join ' '). --help lists every option" 'image-stack.ps1 generate -Prompt "a red apple" -Out out -Json' `
    "drop the stray argument(s); options take a dash (-Out, -Json)" (Get-UsageNext $Verb)
}
if ($Verb -in @('plan', 'route') -and -not $request) {
  Stop-Usage "$Verb needs the request$(if ($Verb -eq 'route') { ' as -Prompt' })" "image-stack.ps1 $Verb $(if ($Verb -eq 'route') { '-Prompt ' })`"a seamless brick wall texture`"" `
    'say what you want made, in plain words' (Get-UsageNext $Verb)
}
function Assert-NumberParams {
  # Each numeric option, read with the invariant culture (1.5, not 1,5), becomes an
  # [int] or [double] again; text that is not one is a refusal through Fail, so -Json
  # still ends with the JSON line, and the fault names the option and an example.
  $kinds = [ordered]@{ Creativity = 'double'; Upscale = 'double'; Wait = 'int'; Width = 'int'; Height = 'int'
    Steps = 'int'; Cfg = 'double'; Seed = 'int'; Count = 'int'; Scale = 'double'; Port = 'int' }
  $samples = @{ Creativity = '0.6'; Upscale = '1.5'; Wait = '300'; Width = '1024'; Height = '1024'; Steps = '30'
    Cfg = '4.5'; Seed = '42'; Count = '2'; Scale = '1.0'; Port = '7801' }
  foreach ($name in $kinds.Keys) {
    $raw = Get-Variable -Name $name -Scope Script -ValueOnly
    $text = ("$raw").Trim()
    $number = 0.0
    $ok = [double]::TryParse($text, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$number)
    # TryParse also takes NaN and Infinity; neither is a setting anybody means.
    if ($ok -and ([double]::IsNaN($number) -or [double]::IsInfinity($number))) { $ok = $false }
    $whole = $kinds[$name] -eq 'int'
    if ($ok -and $whole) { $ok = $number -eq [math]::Truncate($number) -and $number -ge [int]::MinValue -and $number -le [int]::MaxValue }
    if (-not $ok) {
      $what = if ($whole) { 'a whole number' } else { 'a number' }
      Fail "-$name takes $what, not '$text'" "image-stack.ps1 generate -Prompt `"a red apple`" -$name $($samples[$name]) -Out out -Json"
    }
    $value = if ($whole) { [int]$number } else { [double]$number }
    Set-Variable -Name $name -Scope Script -Value $value
  }
}
Assert-NumberParams
# An error nobody planned for (a dropped connection, a full disk) is one named line
# and exit 1, not a PowerShell error record. COMFY_FORGE_DEBUG=1 shows where it came from.
trap {
  if ($script:DoctorMode) { break }
  $where = if ($env:COMFY_FORGE_DEBUG) { "`n" + $_.ScriptStackTrace } else { " (line $($_.InvocationInfo.ScriptLineNumber); set COMFY_FORGE_DEBUG=1 for the stack)" }
  Fail ("${Verb} failed: " + $_.Exception.Message + $where)
}
switch ($Verb) {
  'status'   { if ($Json) { Show-Capabilities } else { Show-Status } }
  'route'    { Show-Route $request }
  'plan'     { Show-Route $request }
  'verify'   {
    $gate = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $PSScriptRoot 'preflight.ps1'))
    if ($Quick) { $gate += '-Quick' }
    if ($Json) { $gate += '-Json' }
    if ($Only) { $gate += @('-Only', $Only) }
    & (Get-Process -Id $PID).Path @gate
    exit $LASTEXITCODE
  }
  'capabilities' { Show-Capabilities }
  # Health-check alias: the same machine-readable report as `capabilities`, and it
  # always exits 0. A lane being not-ready (backend down) is data in the JSON, not a
  # failed command, so an automated check that runs `doctor` does not read a cold
  # stack as broken. `generate` starts the backend on its own.
  'doctor'   {
    # "Always exits 0" holds even when the report itself cannot be built: the
    # failure is one JSON object with an error field, not a traceback.
    $script:DoctorMode = $true
    try {
      if ($Full) { Show-Capabilities }
      else {
        # Health only; `capabilities` has the lanes.
        $report = Get-CapabilitiesReport
        $ready = [ordered]@{}
        foreach ($lane in $report.lanes.Keys) { $ready[$lane] = $report.lanes[$lane].ready }
        Write-Output (ConvertTo-AsciiJson ([ordered]@{
              tool = 'comfy-forge'; version = $report.version; root = $Root; health = $report.health; ready = $ready
              install_record = $report.install_record
              gpu = [ordered]@{ available = $report.gpu.available; error = $report.gpu.error }
              running = [ordered]@{ swarmui = $report.backend.swarmui.url; comfyui = $report.backend.comfyui.url }
              full = 'capabilities lists the lanes and their commands; doctor -Full prints both' }))
      }
    }
    catch {
      Write-Output (ConvertTo-AsciiJson ([ordered]@{
            tool = 'comfy-forge'; root = $Root; error = $_.Exception.Message
            note = 'doctor could not build the capabilities report; run image-stack.ps1 status for details' }))
    }
    exit 0
  }
  'start'    { Start-Backend; if ($Json) { Write-Output (ConvertTo-AsciiJson ([ordered]@{ ok = $true; verb = 'start'; backend = (Get-BackendSummary) })) } }
  'stop'     { Stop-Backend; if ($Json) { Write-Output (ConvertTo-AsciiJson ([ordered]@{ ok = $true; verb = 'stop'; backend = (Get-BackendSummary) })) } }
  'install'  { Invoke-Install }
  'presets'  { Show-Presets }
  'generate' { Invoke-Generate }
  'merge'    { Invoke-Merge }
  'mcp'      { Show-Mcp }
  'python'   {
    # Machine-readable on purpose: one line, the path, nothing else.
    $found = Find-Python
    if (-not $found) { exit 1 }
    Write-Output $found
  }
  'help'     { Get-Help $PSCommandPath -Detailed }
}

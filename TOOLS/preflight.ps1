# The gate: run every local check and say plainly whether this tree is releasable.
# It never fakes a pass: a check that cannot run is UNVERIFIED and blocks a release,
# it does not silently count as green. CI runs this same script.
#
#   powershell -NoProfile -ExecutionPolicy Bypass -File TOOLS\preflight.ps1            every check
#   ... TOOLS\preflight.ps1 -Quick             skip the slow suites (for iterating; never a release verdict)
#   ... TOOLS\preflight.ps1 -Only music        only checks whose name or file matches the pattern
#   ... TOOLS\preflight.ps1 -Json              one JSON object on stdout, ending in a `failures` list
#   ... TOOLS\preflight.ps1 -AllowUnverified   exit 0 when the only gaps are UNVERIFIED (CI: no backend, no models)
#   ... TOOLS\preflight.ps1 -Parallel 1        one check at a time (default: by CPU threads, 3 to 8)
#
# Also reachable as `image-stack.ps1 verify [-Quick] [-Json]`.
# Exit 0 = every check that ran passed (full mode: and none was unverified, and the
# tree is clean). Exit 1 = a failure, or a full run that is not releasable.
[CmdletBinding()]
param(
  [switch]$Quick,
  [switch]$Json,
  [switch]$AllowUnverified,
  [string]$Only = '',
  [int]$Parallel = [Math]::Max(3, [Math]::Min(8, [int]([Environment]::ProcessorCount / 2)))
)

. (Join-Path $PSScriptRoot 'ps-env.ps1')

$ErrorActionPreference = 'Continue'
$repo = Split-Path -Parent $PSScriptRoot
$started = [Diagnostics.Stopwatch]::StartNew()
$shell = (Get-Process -Id $PID).Path      # the PowerShell running this: 5.1 and 7 both run the PowerShell suites

# The merge checks need torch, which lives in the stack's own interpreter and
# usually not in the Python on PATH. Ask the CLI which interpreter that is.
$py = $env:COMFY_PYTHON
if (-not $py) {
  $py = (& $shell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'image-stack.ps1') python 2>$null | Select-Object -Last 1)
  if ($LASTEXITCODE -ne 0 -or -not $py -or -not (Test-Path -LiteralPath $py)) { $py = 'python' }
}

# name, kind (ps = PowerShell suite, py = Python), file, extra arguments, the exit
# code that means "could not run here" (UNVERIFIED), slow (left out by -Quick).
$checks = @(
  @{ Name = 'powershell syntax';     Kind = 'ps'; File = 'TESTS\Test-PsSyntax.ps1' }
  @{ Name = 'repository contract';   Kind = 'py'; File = 'TESTS\test_repo_contract.py' }
  @{ Name = 'release identity';      Kind = 'ps'; File = 'TESTS\Test-Release.ps1' }
  @{ Name = 'version';               Kind = 'ps'; File = 'TESTS\Test-Version.ps1' }
  @{ Name = 'installer gate';        Kind = 'ps'; File = 'TESTS\Test-AnimaInstall.ps1' }
  @{ Name = 'cli surface';           Kind = 'ps'; File = 'TESTS\Test-CliSurface.ps1'; Slow = $true }
  @{ Name = 'mirror';                Kind = 'ps'; File = 'TESTS\Test-Mirror.ps1' }
  @{ Name = 'model install';         Kind = 'ps'; File = 'TESTS\Test-ModelInstall.ps1'; Slow = $true }
  @{ Name = 'node pack state';       Kind = 'ps'; File = 'TESTS\Test-NodePackState.ps1' }
  @{ Name = 'mcp config write';      Kind = 'py'; File = 'TESTS\test_mcp_config.py' }
  @{ Name = 'weight installers';     Kind = 'py'; File = 'TESTS\test_installers.py' }
  @{ Name = 'node pack compat';      Kind = 'py'; File = 'TESTS\test_nodepack_compat.py' }
  @{ Name = 'merge math';            Kind = 'py'; File = 'TESTS\test_merge.py' }
  @{ Name = 'merge artifacts';       Kind = 'py'; File = 'TESTS\test_merge_artifacts.py' }
  @{ Name = 'deps resolver';         Kind = 'py'; File = 'TOOLS\check_deps.py'; Args = @('--self-test') }
  @{ Name = 'workflow structure';    Kind = 'py'; File = 'TESTS\validate_workflows.py'; Unverified = 3 }
  @{ Name = 'workflow lineage gate'; Kind = 'py'; File = 'TESTS\validate_workflows.py'; Args = @('--self-test') }
  @{ Name = 'workflow convert';      Kind = 'py'; File = 'TESTS\test_workflow_convert.py' }
  @{ Name = 'workflow lane';         Kind = 'py'; File = 'TESTS\test_workflow.py' }
  @{ Name = '3d generation lock';    Kind = 'py'; File = 'TESTS\test_3d_generation.py' }
  @{ Name = '3d tool (model3d)';     Kind = 'py'; File = 'TESTS\test_model3d.py' }
  @{ Name = 'generate/start/stop';   Kind = 'py'; File = 'TESTS\test_generate.py'; Unverified = 3; Slow = $true }
  @{ Name = 'image window';          Kind = 'py'; File = 'TESTS\test_image_window.py'; Unverified = 3 }
  @{ Name = 'music';                 Kind = 'py'; File = 'TESTS\test_music.py'; Slow = $true }
  @{ Name = 'music installer';       Kind = 'py'; File = 'TESTS\test_music_install.py'; Slow = $true }
  @{ Name = 'face video';            Kind = 'py'; File = 'TESTS\test_facevideo.py'; Unverified = 3 }
  @{ Name = 'dataset captions';      Kind = 'py'; File = 'TESTS\test_dataset_prep.py'; Slow = $true }
  @{ Name = 'dataset pipeline';      Kind = 'py'; File = 'TESTS\test_dataset_pipeline.py' }
  @{ Name = 'dataset regress';       Kind = 'py'; File = 'TESTS\test_dataset_regressions.py' }
  @{ Name = 'lock validator';        Kind = 'py'; File = 'TOOLS\validate-lock.py'; Args = @('--self-test') }
  @{ Name = 'dependency lock';       Kind = 'py'; File = 'TOOLS\validate-lock.py'; Unverified = 3 }
  @{ Name = 'release build';         Kind = 'py'; File = 'TESTS\test_release_build.py'; Unverified = 3 }
  @{ Name = 'MCP surface';           Kind = 'py'; File = 'TESTS\test_mcp_handshake.py'; Unverified = 3 }
  @{ Name = 'agent contract';        Kind = 'py'; File = 'TESTS\test_agent_contract.py' }
)

function Quote-Arg([string]$a) { if ($a -match '[\s"]') { '"' + ($a -replace '"', '\"') + '"' } else { $a } }

$results = New-Object System.Collections.ArrayList
$queue = New-Object System.Collections.Queue
foreach ($c in $checks) {
  $label = $c.Name + ' ' + $c.File + ' ' + (@($c.Args) -join ' ')
  if ($Only -and $label -notmatch $Only) { continue }
  if (-not (Test-Path -LiteralPath (Join-Path $repo $c.File))) {
    # A release archive ships no TESTS folder: say so instead of failing on a missing file.
    $null = $results.Add([pscustomobject]@{ Check = $c.Name; State = 'SKIPPED'; Seconds = 0; File = $c.File; Detail = 'not in this install (the full gate runs from a Git checkout)' })
    continue
  }
  if ($Quick -and $c.Slow) {
    $null = $results.Add([pscustomobject]@{ Check = $c.Name; State = 'SKIPPED'; Seconds = 0; File = $c.File; Detail = 'slow suite, left out by -Quick' })
    continue
  }
  $queue.Enqueue($c)
}

if ($Only -and -not $queue.Count -and -not $results.Count) {
  # A typo in -Only must not read as green.
  $names = ($checks | ForEach-Object { $_.Name }) -join ', '
  if ($Json) { Write-Output (([ordered]@{ ok = $false; error = [ordered]@{ message = "no check matches -Only '$Only'"; example = 'TOOLS\preflight.ps1 -Only music' }; failures = @() }) | ConvertTo-Json -Depth 4) }
  else { Write-Host "error  no check matches -Only '$Only'"; Write-Host '       example: TOOLS\preflight.ps1 -Only music'; Write-Host "       checks: $names" }
  exit 1
}

$scratch = Join-Path ([IO.Path]::GetTempPath()) ('comfy-forge-preflight-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force -Path $scratch | Out-Null
$running = @()
$index = 0
if (-not $Json) { Write-Host '== comfy-forge preflight ==' }
try {
  while ($queue.Count -or $running.Count) {
    while ($queue.Count -and $running.Count -lt [Math]::Max(1, $Parallel)) {
      $c = $queue.Dequeue(); $index++
      $log = Join-Path $scratch ("{0:d2}.log" -f $index)
      if ($c.Kind -eq 'ps') { $exe = $shell; $argv = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $c.File) + @($c.Args) }
      else { $exe = $py; $argv = @($c.File) + @($c.Args) }
      $argv = @($argv | Where-Object { $_ })
      # cmd.exe does the redirection: both streams into one file, in order, and the
      # child holds no handle of this script's own output.
      $line = '/d /s /c "{0} {1} > {2} 2>&1 < NUL"' -f (Quote-Arg $exe), (($argv | ForEach-Object { Quote-Arg $_ }) -join ' '), (Quote-Arg $log)
      $proc = $null
      try { $proc = Start-Process -FilePath $env:ComSpec -ArgumentList $line -WorkingDirectory $repo -WindowStyle Hidden -PassThru }
      catch { $null = $results.Add([pscustomobject]@{ Check = $c.Name; State = 'FAIL'; Seconds = 0; File = $c.File; Detail = "could not run: $($_.Exception.Message)" }); continue }
      $null = $proc.Handle   # keeps the exit code readable after the process ends
      $running += @{ Check = $c; Proc = $proc; Log = $log; Watch = [Diagnostics.Stopwatch]::StartNew() }
    }
    $still = @()
    foreach ($r in $running) {
      if (-not $r.Proc.HasExited) { $still += $r; continue }
      $r.Watch.Stop()
      $code = $r.Proc.ExitCode
      $lines = @(Get-Content -LiteralPath $r.Log -ErrorAction SilentlyContinue | Where-Object { $_ -match '\S' })
      $tail = if ($lines.Count) { "$($lines[-1])".Trim() } else { '' }
      $state = if ($code -eq 0) { 'PASS' } elseif ($null -ne $r.Check.Unverified -and $code -eq $r.Check.Unverified) { 'UNVERIFIED' } else { 'FAIL' }
      $detail = $tail
      if ($state -eq 'FAIL') {
        # The cause is the first line the suite marked as failed, not its closing tally.
        $first = @($lines | Where-Object { $_ -match '^\s*(FAIL|XX|error)\b|Traceback|Exception' } | Select-Object -First 1)
        if ($first.Count) { $detail = "$($first[0])".Trim() }
        if (-not $detail) { $detail = "exit $code with no output" }
      }
      $null = $results.Add([pscustomobject]@{ Check = $r.Check.Name; State = $state; Seconds = [Math]::Round($r.Watch.Elapsed.TotalSeconds, 1); File = $r.Check.File; Detail = $detail; Log = $r.Log })
    }
    $running = $still
    if ($running.Count) { Start-Sleep -Milliseconds 100 }
  }

  $order = @{}; $i = 0; foreach ($c in $checks) { $order[$c.Name] = $i; $i++ }
  $sorted = @($results | Sort-Object { $order[$_.Check] })
  $failed = @($sorted | Where-Object { $_.State -eq 'FAIL' })
  $unverified = @($sorted | Where-Object { $_.State -eq 'UNVERIFIED' })
  $skipped = @($sorted | Where-Object { $_.State -eq 'SKIPPED' })
  $passed = @($sorted | Where-Object { $_.State -eq 'PASS' })

  Push-Location -LiteralPath $repo
  $head = (& git rev-parse --short HEAD 2>$null | Out-String).Trim()
  $dirty = [bool]((& git status --porcelain 2>$null | Out-String).Trim())
  Pop-Location
  $version = (Get-Content -LiteralPath (Join-Path $repo 'VERSION') -Raw).Trim()
  $partial = [bool]($Quick -or $Only)
  $releaseReady = ($failed.Count -eq 0 -and -not $dirty -and $unverified.Count -eq 0 -and $skipped.Count -eq 0 -and -not $partial)
  $verdict =
    if ($failed.Count) { 'BLOCKED (failures)' }
    elseif ($partial) { "NOT A RELEASE VERDICT ($(if ($Quick) { '-Quick' } else { '-Only' }): $($skipped.Count) skipped, $($checks.Count - $sorted.Count) filtered out)" }
    elseif ($dirty) { 'BLOCKED (uncommitted changes)' }
    elseif ($unverified.Count) { 'BLOCKED (unverified checks - run the live integration test where a backend exists)' }
    elseif ($skipped.Count) { 'BLOCKED (checks missing from this install)' }
    else { 'ELIGIBLE (all local checks passed; live GPU test is separate)' }

  $machine = [ordered]@{
    tool = 'comfy-forge preflight'; version = $version; commit = $head; dirty = $dirty
    mode = $(if ($Quick) { 'quick' } elseif ($Only) { 'only' } else { 'full' })
    seconds = [Math]::Round($started.Elapsed.TotalSeconds, 1)
    passed = $passed.Count; failed = $failed.Count; unverified = $unverified.Count; skipped = $skipped.Count
    local_pass = ($failed.Count -eq 0 -and -not $dirty)
    release_ready = $releaseReady
    verdict = $verdict
    checks = @($sorted | ForEach-Object { [ordered]@{ check = $_.Check; state = $_.State; seconds = $_.Seconds; file = ($_.File -replace '\\', '/'); detail = $_.Detail } })
    unverified_checks = @($unverified | ForEach-Object { [ordered]@{ check = $_.Check; file = ($_.File -replace '\\', '/'); cause = $_.Detail } })
    skipped_checks = @($skipped | ForEach-Object { [ordered]@{ check = $_.Check; file = ($_.File -replace '\\', '/'); cause = $_.Detail } })
    failures = @($failed | ForEach-Object { [ordered]@{ check = $_.Check; file = ($_.File -replace '\\', '/'); cause = $_.Detail } })
  }
  $text = $machine | ConvertTo-Json -Depth 5
  $text = [regex]::Replace($text, '[^\x00-\x7F]', { param($m) '\u{0:x4}' -f [int][char]$m.Value })
  if ($env:COMFY_PREFLIGHT_JSON) { [IO.File]::WriteAllText($env:COMFY_PREFLIGHT_JSON, $text, (New-Object Text.UTF8Encoding $false)) }

  if ($Json) { Write-Output $text }
  else {
    Write-Host ''
    foreach ($r in $sorted) {
      $mark = switch ($r.State) { 'PASS' { 'ok  ' } 'UNVERIFIED' { '??  ' } 'SKIPPED' { '--  ' } default { 'XX  ' } }
      Write-Host ("{0} {1,-22} {2,5:N1}s  {3}" -f $mark, $r.Check, $r.Seconds, $r.Detail)
    }
    foreach ($r in $failed) {
      # Enough of the failing suite's own output to act on, so nobody reruns it to see why.
      Write-Host ''
      Write-Host ("---- {0} ({1}) ----" -f $r.Check, $r.File)
      @(Get-Content -LiteralPath $r.Log -ErrorAction SilentlyContinue | Where-Object { $_ -match '^\s*(FAIL|XX|error)\b|Traceback|Exception|^\s+File |Error' } | Select-Object -First 25) | ForEach-Object { Write-Host "  $_" }
    }
    Write-Host ''
    Write-Host ("version  {0}" -f $version)
    Write-Host ("commit   {0}{1}" -f $head, $(if ($dirty) { ' (working tree dirty)' } else { '' }))
    Write-Host ("checks   {0} passed, {1} failed, {2} unverified, {3} skipped in {4:N0}s" -f $passed.Count, $failed.Count, $unverified.Count, $skipped.Count, $started.Elapsed.TotalSeconds)
    if ($failed.Count) { Write-Host 'failures:'; foreach ($r in $failed) { Write-Host ("  {0} ({1}): {2}" -f $r.Check, $r.File, $r.Detail) } }
    Write-Host "RELEASE: $verdict"
  }
}
finally {
  foreach ($r in $running) { try { & taskkill /PID $r.Proc.Id /T /F *> $null } catch { } }
  Remove-Item -LiteralPath $scratch -Recurse -Force -ErrorAction SilentlyContinue
}

if ($failed.Count) { exit 1 }
if ($partial) { exit 0 }
if ($dirty) { exit 1 }
if ($unverified.Count -and -not $AllowUnverified) { exit 1 }
if ($skipped.Count) { exit 1 }
exit 0

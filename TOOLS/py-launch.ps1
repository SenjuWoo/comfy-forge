# One launcher body for the Python tools (music.ps1, model3d.ps1, dataset.ps1,
# facevideo.ps1). Dot-sourced; those keep no param block on purpose, because a PowerShell
# script with parameters binds --out, --mode, --seed and --format to them and
# swallows the Python tool's own flags.
#
#   . (Join-Path $PSScriptRoot 'py-launch.ps1')
#   Invoke-ForgePython (Join-Path $PSScriptRoot 'music.py') $args

function ConvertTo-ForgeNativeArgument([string]$Value) {
  # Windows PowerShell 5.1 (and 7.x before 7.3, or with
  # $PSNativeCommandArgumentPassing = 'Legacy') joins native arguments itself: it drops
  # an empty string and leaves an embedded double quote for the C runtime to eat. Quote
  # each argument by the rules python.exe parses with, so it arrives as typed. Wrapping
  # in quotes also keeps PowerShell from adding a second pair around a value with spaces.
  if ($Value.Length -gt 0 -and $Value -notmatch '[\s"]') { return $Value }
  $sb = New-Object System.Text.StringBuilder
  [void]$sb.Append('"')
  $bs = [char]92
  $slashes = 0
  foreach ($ch in $Value.ToCharArray()) {
    if ($ch -eq $bs) { $slashes++; continue }
    if ($ch -eq [char]34) {
      # Backslashes before a quote are doubled, and the quote itself escaped.
      [void]$sb.Append($bs, 2 * $slashes + 1)
      [void]$sb.Append([char]34)
    } else {
      if ($slashes) { [void]$sb.Append($bs, $slashes) }
      [void]$sb.Append($ch)
    }
    $slashes = 0
  }
  # Backslashes before the closing quote are doubled so they stay backslashes.
  if ($slashes) { [void]$sb.Append($bs, 2 * $slashes) }
  [void]$sb.Append('"')
  return $sb.ToString()
}

function Invoke-ForgePython([string]$Script, [object[]]$Forward) {
  $python = $null
  foreach ($name in @($env:COMFY_FORGE_PYTHON, 'python', 'python3', 'py')) {
    if (-not $name) { continue }
    $found = Get-Command $name -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $found) { continue }
    # A name on PATH is not an interpreter: the Microsoft Store alias stub in
    # WindowsApps answers to `python` and prints a Store message instead. One
    # cheap run proves the candidate starts and is new enough.
    $prevPref = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
      & $found.Source -c 'import sys; sys.exit(0 if sys.version_info >= (3, 10) else 1)' 2>$null | Out-Null
      $works = ($LASTEXITCODE -eq 0)
    } catch { $works = $false }
    finally { $ErrorActionPreference = $prevPref }
    if ($works) { $python = $found.Source; break }
  }
  if (-not $python) {
    Write-Host 'error  Python 3.10 or newer was not found. Install it, or set COMFY_FORGE_PYTHON to python.exe.' -ForegroundColor Red
    exit 3
  }
  # Typed in PowerShell, `--exclude a,b` arrives as one array argument; the tool wants
  # the text a,b back, so an array is joined with commas.
  $forward = @(@($Forward) | ForEach-Object {
      if ($_ -is [array]) { (@($_) | ForEach-Object { [string]$_ }) -join ',' } else { $_ } })
  if ($forward.Count -eq 0) { $forward = @('--help') }
  # Only Standard/Windows argument passing (PowerShell 7.3+) hands arguments over as
  # they are; everywhere else they are quoted here.
  $passing = Get-Variable -Name PSNativeCommandArgumentPassing -ValueOnly -ErrorAction SilentlyContinue
  if (-not $passing -or "$passing" -eq 'Legacy') {
    $forward = @($forward | ForEach-Object { ConvertTo-ForgeNativeArgument ([string]$_) })
  }
  # The launchers set $ErrorActionPreference = 'Stop'. A caller that runs one in-process
  # with stderr redirected (& dataset.ps1 ... 2>&1) would then get the tool's first
  # stderr line as a terminating NativeCommandError. The tool's own exit code is the
  # verdict, so the native call runs under Continue (this function's scope only).
  $ErrorActionPreference = 'Continue'
  & $python $Script @forward
  # $LASTEXITCODE is $null when the interpreter never started; `exit $null` is 0.
  if ($null -eq $LASTEXITCODE) { exit 1 }
  exit $LASTEXITCODE
}

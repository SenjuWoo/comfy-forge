# Model-file installation as one transaction.
#
# History worth keeping: the installer once moved an existing checkpoint aside
# and then called a logging helper that did not exist, outside the try block, so
# a logging failure could leave the user with no file at the destination. It also
# claimed resumable downloads while staging to a fresh GUID name every run, which
# makes `curl -C -` a no-op - there was never a partial to resume from.
#
# Rules this file now enforces:
#   * the lock is taken before anything is examined or mutated;
#   * staging lives in an installer-owned directory whose name IS the expected
#     artifact identity, so a file we did not create can never be mistaken for
#     our partial and is never deleted;
#   * a staging directory is provably ours only when its `id` file hashes to the
#     tag in its own name; only those (from an older manifest identity) are
#     removed, and the fallback name is fixed, so failed runs do not pile up;
#   * crash recovery reads a transaction marker, never a filename timestamp, so a
#     historical backup is not restored over a destination the user removed; a
#     parked file named in the marker goes back whenever the destination is gone;
#   * a verified staged file is published without another network request.
#
# Dot-sourced by TOOLS/Ensure-AnimaSwarmUI.ps1, TOOLS/Install-3DModels.ps1,
# TOOLS/Install-MusicModels.ps1, TOOLS/Install-FaceVideoModels.ps1,
# TOOLS/Install-Tagger.ps1 and TESTS/Test-ModelInstall.ps1, so the tests exercise
# this code rather than a copy of it.

function Get-ModelPartialIdentity {
    param([string]$Sha256, [long]$Bytes)
    # Ties a partial file to one exact expected artifact: a changed manifest must
    # never resume onto the previous build's bytes.
    return ("$Sha256|$Bytes")
}

function Get-ModelStageTag {
    param([string]$Identity)
    return [BitConverter]::ToString(
        [Security.Cryptography.SHA256]::Create().ComputeHash(
            [Text.Encoding]::UTF8.GetBytes($Identity))).Replace('-', '').Substring(0, 12).ToLowerInvariant()
}

function Get-ModelStageRoot {
    param([string]$Destination, [string]$Identity)
    # The directory name encodes the identity, so ownership is structural rather
    # than asserted by a sidecar a user could create by accident.
    return ($Destination + '.stage-' + (Get-ModelStageTag -Identity $Identity))
}

function Read-ModelStageId {
    param([string]$Stage)
    # '' for a missing, empty or unreadable id file (a crash between creating the
    # directory and writing the id leaves a zero-byte file; Get-Content -Raw
    # returns $null for it, and .Trim() on $null threw on every later run).
    $idFile = Join-Path $Stage 'id'
    try {
        if (-not (Test-Path -LiteralPath $idFile -PathType Leaf)) { return '' }
        return ([string][IO.File]::ReadAllText($idFile)).Trim()
    } catch { return '' }
}

function Read-ModelTransaction {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    try { return ([IO.File]::ReadAllText($Path) | ConvertFrom-Json) } catch { return $null }
}

function Remove-StaleModelStages {
    <#
      Removes staging directories this installer provably created for the same
      destination under another (older) manifest identity: `<dest>.stage-<tag>`
      or `<dest>.stage-<tag>-alt` whose id file is a well-formed identity that
      hashes to <tag>. Also removes the per-run `.comfy-forge-stage-<guid>`
      folders older versions made for this exact artifact (id equals the current
      identity). Anything else - no id, a garbage id, a name that does not match
      its id - is not provably ours and stays.
    #>
    param([string]$Destination, [string]$Identity, [scriptblock]$Log = $null)
    $parent = Split-Path -Parent $Destination
    $leaf = Split-Path -Leaf $Destination
    if (-not $parent -or -not (Test-Path -LiteralPath $parent -PathType Container)) { return }
    $prefix = $leaf + '.stage-'
    foreach ($d in @(Get-ChildItem -LiteralPath $parent -Directory -Force -ErrorAction SilentlyContinue)) {
        $id = $null
        if ($d.Name.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) {
            $id = Read-ModelStageId -Stage $d.FullName
            if ($id -notmatch '^[0-9A-Fa-f]{64}\|\d+$' -or $id -eq $Identity) { continue }
            $tag = Get-ModelStageTag -Identity $id
            $mine = ($d.Name -ieq ($prefix + $tag)) -or ($d.Name -ieq ($prefix + $tag + '-alt'))
            if (-not $mine) { continue }
        }
        elseif ($d.Name.StartsWith('.comfy-forge-stage-', [StringComparison]::OrdinalIgnoreCase)) {
            $id = Read-ModelStageId -Stage $d.FullName
            if ($id -ne $Identity) { continue }
        }
        else { continue }
        try {
            Remove-Item -LiteralPath $d.FullName -Recurse -Force -ErrorAction Stop
            if ($Log) { try { & $Log ('removed a stale staging directory: ' + $d.Name) } catch { } }
        } catch { }
    }
}

function Invoke-ModelCurl {
    <#
      One download into $Path with curl, resuming whatever is already there.
      Throws with curl's exit code (and its last error lines when quiet) when the
      download cannot finish.

      * Retries live here, not in curl's --retry, which restarts the file at
        byte 0. A new curl with -C - recomputes the offset from the file.
      * -MinSpeedMB / -SlowSeconds: a connection that stays under the floor is
        dropped and resumed on a new one, up to -Reconnects times; after that
        the floor is off, so a genuinely slow line still finishes.
      * curl 33 (the server cannot resume) drops the partial once and starts
        from zero, instead of failing every later run on the same partial.
      * Quiet mode writes curl's errors with its own --stderr: under PowerShell
        5.1 a `2>` redirect turns each line into error-record text.
    #>
    param(
        [Parameter(Mandatory)] [string]$Url,
        [Parameter(Mandatory)] [string]$Path,
        [double]$MinSpeedMB = 0,
        [int]$SlowSeconds = 30,
        [int]$Reconnects = 0,
        [int]$NetRetries = 3,
        [switch]$ShowProgress,
        [scriptblock]$Log = $null
    )
    function Write-CurlLog([string]$m) { if ($Log) { try { & $Log $m } catch { } } }
    $slowLeft = $Reconnects
    $netLeft = $NetRetries
    $restarted = $false
    while ($true) {
        $resume = (Test-Path -LiteralPath $Path -PathType Leaf) -and ((Get-Item -LiteralPath $Path).Length -gt 0)
        $floor = ($slowLeft -gt 0 -and $MinSpeedMB -gt 0)
        $curlArgs = @('-L', '--fail')
        if ($resume) { $curlArgs += @('-C', '-') }
        if ($floor) { $curlArgs += @('--speed-limit', [string][long]($MinSpeedMB * 1MB), '--speed-time', [string]$SlowSeconds) }
        $errLog = $null
        if (-not $ShowProgress) {
            # -sS: no meter, errors still written (to the file below).
            $errLog = Join-Path ([IO.Path]::GetTempPath()) ('comfy-forge-curl-' + [guid]::NewGuid().ToString('N') + '.log')
            $curlArgs += @('-sS', '--stderr', $errLog)
        }
        $curlArgs += @('--output', $Path, $Url)
        $tail = ''
        try {
            $prevEap = $ErrorActionPreference
            $ErrorActionPreference = 'Continue'
            try { & curl.exe @curlArgs }
            finally { $ErrorActionPreference = $prevEap }
            $code = [int]$LASTEXITCODE
            if ($errLog -and (Test-Path -LiteralPath $errLog)) {
                $tail = ((Get-Content -LiteralPath $errLog -Tail 3) -join ' | ').Trim()
            }
        }
        finally { if ($errLog) { Remove-Item -LiteralPath $errLog -Force -ErrorAction SilentlyContinue } }

        if ($code -eq 0) { return }
        if (($code -eq 33 -or $code -eq 36) -and $resume -and -not $restarted) {
            Write-CurlLog ('the server cannot resume this file (curl exit ' + $code + '); dropping the partial and starting from zero')
            Remove-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
            $restarted = $true
            continue
        }
        if ($code -eq 28 -and $floor) {
            $slowLeft--
            Write-CurlLog ("slow connection (under {0} MB/s for {1} s), reconnecting; {2} left" -f $MinSpeedMB, $SlowSeconds, $slowLeft)
            continue
        }
        # Network hiccups (resolve, connect, TLS, reset, empty reply): wait and resume.
        if (@(6, 7, 18, 28, 35, 52, 55, 56, 92) -contains $code -and $netLeft -gt 0) {
            $netLeft--
            Write-CurlLog ("network error (curl exit {0}), resuming in 5 s; {1} left" -f $code, $netLeft)
            Start-Sleep -Seconds 5
            continue
        }
        # An HTTP error (22) or anything else is a real failure.
        throw ('curl download failed (' + $code + ')' + $(if ($tail) { ': ' + $tail } else { '' }))
    }
}

function Get-WeightOverride {
    <#
      COMFY_FORGE_WEIGHTS_OVERRIDE names a JSON list of rows
      {rel, path (optional), bytes, sha256} that replace the weight installers'
      built-in rows with the same rel (a mirror that serves other files, and the
      tests that serve small payloads from a stub). Every row needs a byte count
      and a 64-hex SHA-256: an override changes what is expected, never whether it
      is checked. Returns a hashtable keyed by the normalised rel; throws on a bad file.
    #>
    $map = @{}
    $p = $env:COMFY_FORGE_WEIGHTS_OVERRIDE
    if (-not $p) { return $map }
    if (-not (Test-Path -LiteralPath $p -PathType Leaf)) { throw ('COMFY_FORGE_WEIGHTS_OVERRIDE names a file that does not exist: ' + $p) }
    $parsed = [IO.File]::ReadAllText($p, [Text.Encoding]::UTF8) | ConvertFrom-Json
    foreach ($e in $parsed) {
        $rel = ([string]$e.rel).Replace('/', '\').ToLowerInvariant()
        if (-not $rel -or ([string]$e.sha256) -notmatch '^[0-9A-Fa-f]{64}$' -or [long]$e.bytes -le 0) {
            throw ('COMFY_FORGE_WEIGHTS_OVERRIDE: every row needs rel, bytes and a 64-hex sha256: ' + ($e | ConvertTo-Json -Compress))
        }
        $map[$rel] = $e
    }
    return $map
}

function Resolve-WeightRow {
    # One installer row (Rel, Path or Repo, Bytes, Sha256) with any override applied.
    param($Row, [hashtable]$Override)
    $out = [pscustomobject]@{
        Rel = [string]$Row.Rel
        Path = $(if ($Row.Path) { [string]$Row.Path } else { [string]$Row.Repo })
        Bytes = [long]$Row.Bytes
        Sha256 = ([string]$Row.Sha256).ToLowerInvariant()
    }
    $key = $out.Rel.Replace('/', '\').ToLowerInvariant()
    if ($Override -and $Override.ContainsKey($key)) {
        $o = $Override[$key]
        if ($o.path) { $out.Path = [string]$o.path }
        $out.Bytes = [long]$o.bytes
        $out.Sha256 = ([string]$o.sha256).ToLowerInvariant()
    }
    return $out
}

function Install-ModelFile {
    <#
      Returns a hashtable: @{ State = 'unchanged'|'installed'|'failed'; Message = '...' }
      Never throws for an expected failure, so the caller can keep going.
    #>
    param(
        [Parameter(Mandatory)] [string]$Destination,
        [Parameter(Mandatory)] [string]$Url,
        [Parameter(Mandatory)] [long]$ExpectedBytes,
        [Parameter(Mandatory)] [string]$ExpectedSha256,
        # Download policy for the built-in curl path (see Invoke-ModelCurl).
        [double]$MinSpeedMB = 0,
        [int]$SlowSeconds = 30,
        [int]$Reconnects = 0,
        [int]$NetRetries = 3,
        [switch]$ShowProgress,
        # A partial file an older installer left under its own name (`<dest>.part`):
        # moved into the staging directory and resumed instead of re-downloaded.
        [string]$AdoptPartial = $null,
        # Test seams: the download and the publication step. Everything else is
        # the real implementation.
        [scriptblock]$Downloader = $null,
        [scriptblock]$Publish = $null,
        [scriptblock]$Log = $null
    )

    function Write-Log([string]$m) {
        # Logging must never break the transaction.
        if ($null -eq $Log) { return }
        try { & $Log $m } catch { }
    }

    $identity = Get-ModelPartialIdentity -Sha256 $ExpectedSha256 -Bytes $ExpectedBytes
    $stage = Get-ModelStageRoot -Destination $Destination -Identity $identity
    $data = Join-Path $stage 'data'
    $idFile = Join-Path $stage 'id'
    $txn = $Destination + '.install-txn.json'
    $lockPath = $Destination + '.install-lock'
    $backup = $null
    $movedAside = $false
    $resumed = $false
    $lock = $null

    if (Test-Path -LiteralPath $Destination -PathType Container) {
        return @{ State = 'failed'; Message = 'destination is a directory: ' + $Destination }
    }

    # Fresh ComfyUI installs often have `models/` and nothing under it. The
    # staging directory lives beside the destination, so the category folder has
    # to exist before the first download or the install fails on a missing path.
    $parentDir = Split-Path -Parent $Destination
    if ($parentDir -and -not (Test-Path -LiteralPath $parentDir)) {
        try { New-Item -ItemType Directory -Path $parentDir -Force | Out-Null }
        catch { return @{ State = 'failed'; Message = 'cannot create ' + $parentDir } }
    }

    # One installer at a time per destination, taken before any inspection so two
    # processes cannot both decide the transaction state.
    try { $lock = [IO.File]::Open($lockPath, 'OpenOrCreate', 'ReadWrite', 'None') }
    catch { return @{ State = 'failed'; Message = 'another install is already writing ' + $Destination } }

    try {
        # Crash recovery, inside the lock and only from a recorded transaction.
        # A `.replaced-*` file with no marker is a historical backup - the user
        # may have deleted the destination on purpose, so it stays where it is.
        # With a marker, the parked file goes back whenever the destination is
        # missing, whatever identity the marker names: the identity only decides
        # whether a partial download is resumed, never whether the user's model
        # comes back.
        $pending = Read-ModelTransaction -Path $txn
        if ($pending) {
            $parked = [string]$pending.backup
            # Ours: <dest>.replaced-* in the destination's own folder. Compared as
            # full paths, so a destination spelled differently on this run
            # (relative, other case, trailing separator) still matches.
            $parkedOurs = $false
            try {
                $parkedOurs = $parked -and
                    ([IO.Path]::GetFullPath((Split-Path -Parent $parked)).TrimEnd('\') -ieq
                     [IO.Path]::GetFullPath($parentDir).TrimEnd('\')) -and
                    ((Split-Path -Leaf $parked).StartsWith((Split-Path -Leaf $Destination) + '.replaced-', [StringComparison]::OrdinalIgnoreCase))
            } catch { $parkedOurs = $false }
            if (-not (Test-Path -LiteralPath $Destination) -and $parkedOurs -and (Test-Path -LiteralPath $parked -PathType Leaf)) {
                Move-Item -LiteralPath $parked -Destination $Destination -Force
                Write-Log ('recovered ' + (Split-Path -Leaf $Destination) + ' from an interrupted install')
            }
            Remove-Item -LiteralPath $txn -Force -ErrorAction SilentlyContinue
        }

        # Already correct: leave it completely alone.
        if (Test-Path -LiteralPath $Destination) {
            if ((Get-FileHash -LiteralPath $Destination -Algorithm SHA256).Hash -eq $ExpectedSha256) {
                return @{ State = 'unchanged'; Message = 'already present and verified' }
            }
        }

        # Choose the staging directory. Stale ones this installer provably made
        # go first, so a manifest change does not leave multi-GB partials behind.
        Remove-StaleModelStages -Destination $Destination -Identity $identity -Log $Log
        $candidates = @($stage, ($stage + '-alt'))
        $chosen = $null
        foreach ($cand in $candidates) {
            if (-not (Test-Path -LiteralPath $cand)) { $chosen = $cand; break }
            $known = Read-ModelStageId -Stage $cand
            if ($known -eq $identity) { $chosen = $cand; break }
            if (-not $known -and -not (Test-Path -LiteralPath (Join-Path $cand 'data'))) {
                # No id and no data: an interrupted start of ours, nothing to lose.
                $chosen = $cand; break
            }
            # Resume only from our own staging directory. Anything else is left
            # untouched: a partial we did not create may be another tool's file.
            Write-Log ('leaving an unrecognised staging directory alone: ' + (Split-Path -Leaf $cand))
        }
        if (-not $chosen) {
            # Both fixed names are taken by something we cannot vouch for.
            $chosen = Join-Path $parentDir ('.comfy-forge-stage-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
        }
        $stage = $chosen
        $data = Join-Path $stage 'data'
        $idFile = Join-Path $stage 'id'
        if (-not (Test-Path -LiteralPath $stage)) { New-Item -ItemType Directory -Path $stage -Force | Out-Null }
        if ((Read-ModelStageId -Stage $stage) -ne $identity) {
            # Identity first: a directory without it is not ours to resume.
            [IO.File]::WriteAllText($idFile, $identity, (New-Object Text.ASCIIEncoding))
        }

        # A partial an older installer left under `<dest>.part` is continued here
        # instead of downloaded again. The name is not proof of ownership (browsers
        # use it for their own downloads), so a partial that cannot be continued -
        # longer than the file, or a stage already holding bytes - is left alone,
        # never deleted. One that is continued and then fails its hash is the same
        # bytes a fresh download would have overwritten.
        if ($AdoptPartial -and (Test-Path -LiteralPath $AdoptPartial -PathType Leaf)) {
            $len = (Get-Item -LiteralPath $AdoptPartial).Length
            if (-not (Test-Path -LiteralPath $data) -and $len -le $ExpectedBytes) {
                Move-Item -LiteralPath $AdoptPartial -Destination $data -Force
                Write-Log ('continuing from ' + (Split-Path -Leaf $AdoptPartial) + ' (' + $len + ' bytes)')
            } else {
                Write-Log ('leaving ' + (Split-Path -Leaf $AdoptPartial) + ' alone (' + $len + ' bytes; not a partial of this file)')
            }
        }

        $have = 0
        if (Test-Path -LiteralPath $data) { $have = (Get-Item -LiteralPath $data).Length }

        # A staged file that already verifies is published without a network call.
        $stagedOk = $have -eq $ExpectedBytes -and
                    (Get-FileHash -LiteralPath $data -Algorithm SHA256).Hash -eq $ExpectedSha256
        if ($stagedOk) {
            Write-Log 'staged file already verifies; publishing without downloading'
        }
        else {
            if ($have -ge $ExpectedBytes -and $have -gt 0) {
                # Full length (or longer) and wrong: nothing in it can be resumed.
                Write-Log 'staged file is complete but does not verify; downloading from scratch'
                Remove-Item -LiteralPath $data -Force -ErrorAction SilentlyContinue
                $have = 0
            }
            $resumed = $have -gt 0
            if ($resumed) { Write-Log ('resuming at ' + $have + ' bytes') }

            for ($attempt = 1; $attempt -le 2; $attempt++) {
                if ($Downloader) { & $Downloader $Url $data $resumed }
                elseif (Get-Command curl.exe -ErrorAction SilentlyContinue) {
                    Invoke-ModelCurl -Url $Url -Path $data -MinSpeedMB $MinSpeedMB -SlowSeconds $SlowSeconds `
                        -Reconnects $Reconnects -NetRetries $NetRetries -ShowProgress:$ShowProgress -Log $Log
                }
                else {
                    # No curl means no range support: this is a full restart, not a
                    # resume, and the code says so rather than pretending. The
                    # progress bar makes Invoke-WebRequest many times slower in 5.1.
                    $headers = @{ 'User-Agent' = 'comfy-forge' }
                    $prevProgress = $ProgressPreference
                    $ProgressPreference = 'SilentlyContinue'
                    try { Invoke-WebRequest -Uri $Url -OutFile $data -Headers $headers -TimeoutSec 3600 -UseBasicParsing }
                    finally { $ProgressPreference = $prevProgress }
                }

                $size = 0
                if (Test-Path -LiteralPath $data) { $size = (Get-Item -LiteralPath $data).Length }
                if ($size -eq $ExpectedBytes -and
                    (Get-FileHash -LiteralPath $data -Algorithm SHA256).Hash -eq $ExpectedSha256) { break }

                if ($attempt -eq 1 -and ($resumed -or $size -gt $ExpectedBytes)) {
                    # A server that ignored the range appends duplicate bytes, and a
                    # stale partial can belong to another revision; start clean
                    # once instead of publishing a longer or different file.
                    Write-Log 'staged file did not verify; downloading from scratch'
                    Remove-Item -LiteralPath $data -Force -ErrorAction SilentlyContinue
                    $resumed = $false
                    continue
                }
                if ($attempt -eq 1 -and $size -lt $ExpectedBytes) {
                    # A fresh download that stopped short: continue it once from
                    # where it stopped rather than fetch the first bytes again.
                    if ($size -gt 0) { Write-Log ('download stopped at ' + $size + ' bytes; continuing') }
                    $resumed = $size -gt 0
                    continue
                }
                # A fresh, complete download with the wrong hash is the file the URL
                # serves: a second full download (gigabytes) would fetch the same
                # bytes, so it fails here.
                if ($size -eq $ExpectedBytes) {
                    throw ('download verification failed: SHA-256 differs from the manifest (' + $size + ' bytes)')
                }
                throw ('download verification failed: got ' + $size + ' bytes, expected ' + $ExpectedBytes)
            }
        }

        if (Test-Path -LiteralPath $Destination) {
            $backup = $Destination + '.replaced-' + (Get-Date -Format 'yyyyMMdd-HHmmss') +
                      '-' + [guid]::NewGuid().ToString('N').Substring(0, 6)
            # Marker before the move: recovery needs proof of which transaction
            # this backup belongs to, not a timestamp guess.
            @{ identity = $identity; backup = $backup; destination = $Destination } |
                ConvertTo-Json -Compress | Set-Content -LiteralPath $txn -NoNewline -Encoding utf8
            Move-Item -LiteralPath $Destination -Destination $backup -Force
            $movedAside = $true
            Write-Log ('previous file kept as ' + (Split-Path -Leaf $backup))
        }

        # Publication seam: tests inject a failure here, after the backup exists
        # and before the destination is replaced.
        if ($Publish) { & $Publish $data $Destination }
        else { Move-Item -LiteralPath $data -Destination $Destination -Force }

        Remove-Item -LiteralPath $txn -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue
        Write-Log ('installed ' + (Split-Path -Leaf $Destination))
        return @{ State = 'installed'; Message = 'verified and installed' }
    }
    catch {
        # Keep the staged bytes as a resume point unless they are provably wrong.
        if ((Test-Path -LiteralPath $data) -and
            (Get-Item -LiteralPath $data).Length -gt $ExpectedBytes) {
            Remove-Item -LiteralPath $data -Force -ErrorAction SilentlyContinue
        }
        # A staging directory with nothing to resume is clutter, not a resume point.
        if ((Test-Path -LiteralPath $stage) -and -not (Test-Path -LiteralPath $data) -and
            (Read-ModelStageId -Stage $stage) -eq $identity) {
            Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue
        }
        if ($movedAside) {
            if (Test-Path -LiteralPath $Destination) {
                Remove-Item -LiteralPath $Destination -Force -ErrorAction SilentlyContinue
            }
            if ($backup -and (Test-Path -LiteralPath $backup)) {
                try {
                    Move-Item -LiteralPath $backup -Destination $Destination -Force
                    Remove-Item -LiteralPath $txn -Force -ErrorAction SilentlyContinue
                }
                catch {
                    # Never lose the old file silently: name where it is.
                    return @{ State = 'failed'
                              Message = ('publication failed and the previous file could not be restored; it is at ' + $backup) }
                }
            }
        }
        return @{ State = 'failed'; Message = $_.Exception.Message }
    }
    finally {
        if ($lock) { $lock.Dispose() }
        Remove-Item -LiteralPath $lockPath -Force -ErrorAction SilentlyContinue
    }
}

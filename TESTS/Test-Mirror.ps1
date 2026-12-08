# Mirror regression tests: prove a merge output can never be deleted by the
# ComfyUI mirror step, that links are verified by file identity, and that
# collisions are set aside rather than overwritten.
# Run: powershell -NoProfile -ExecutionPolicy Bypass -File TESTS\Test-Mirror.ps1

$ErrorActionPreference = 'Stop'
$lib = Join-Path (Split-Path -Parent $PSScriptRoot) 'TOOLS\mirror-lib.ps1'
. $lib

$script:FAIL = 0
function Check([bool]$Condition, [string]$Name) {
  if ($Condition) { Write-Host "ok   $Name" } else { Write-Host "FAIL $Name"; $script:FAIL++ }
}

$root = Join-Path $env:TEMP ("mirror-test-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
$srcDir = Join-Path $root 'models with spaces'
$dstDir = Join-Path $root 'other tree'
New-Item -ItemType Directory -Path $srcDir, $dstDir -Force | Out-Null

$model = Join-Path $srcDir 'My Model v1.safetensors'
[IO.File]::WriteAllBytes($model, (1..4096 | ForEach-Object { $_ % 251 }))

# 1. Hard link on the same volume.
$r = Set-ModelMirror -Source $model -DestinationDirectory $dstDir
$mirror = Join-Path $dstDir 'My Model v1.safetensors'
Check ($r.Kind -eq 'linked') 'same-volume mirror reports a link'
Check (Test-SameFile $model $mirror) 'mirror shares the source file identity'
Check ((Get-Item $mirror).Length -eq (Get-Item $model).Length) 'mirror length matches'

# 2. Same directory as the source: the old bug deleted the output here.
$r2 = Set-ModelMirror -Source $model -DestinationDirectory $srcDir
Check ($r2.Kind -eq 'in-place') 'source inside destination tree is detected'
Check (Test-Path -LiteralPath $model) 'source survives an in-place mirror'
Check ((Get-Item $model).Length -eq 4096) 'source is untouched by the in-place mirror'

# 3. Collision with an unrelated file of the same name.
$otherDir = Join-Path $root 'third tree'
New-Item -ItemType Directory -Path $otherDir -Force | Out-Null
$unrelated = Join-Path $otherDir 'My Model v1.safetensors'
[IO.File]::WriteAllBytes($unrelated, [byte[]](1..64))
$r3 = Set-ModelMirror -Source $model -DestinationDirectory $otherDir
$aside = Get-ChildItem -LiteralPath $otherDir -Filter '*.replaced-*' | Select-Object -First 1
Check (($r3.Kind -eq 'linked') -and ($r3.Message -match 'earlier file kept')) 'existing unrelated checkpoint is reported'
Check ($null -ne $aside -and (Get-Item $aside.FullName).Length -eq 64) 'unrelated file is preserved, not destroyed'
Check (Test-SameFile $model (Join-Path $otherDir 'My Model v1.safetensors')) 'link replaced the earlier file after setting it aside'

# 4. Cross-volume: linking is impossible, so it must copy and say so.
$crossSrc = Join-Path $env:TEMP ("cross-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $crossSrc -Force | Out-Null
$crossFile = Join-Path $crossSrc 'cross model.safetensors'
[IO.File]::WriteAllBytes($crossFile, (1..4096 | ForEach-Object { $_ % 251 }))
# Pick a destination on a different drive than the source, when one exists.
$otherDrive = @('S:','D:','E:') | Where-Object { (Test-Path "$_\") -and ($_ -ne ([IO.Path]::GetPathRoot($crossFile).TrimEnd('\'))) } | Select-Object -First 1
if ($otherDrive) {
  $crossDst = Join-Path "$otherDrive\" ("crossdst-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
  New-Item -ItemType Directory -Path $crossDst -Force | Out-Null
  $r4 = Set-ModelMirror -Source $crossFile -DestinationDirectory $crossDst
  Check ($r4.Kind -eq 'copied' -and $r4.Message -match 'different volume') 'cross-volume falls back to a copy and says so'
  Check (-not (Test-SameFile $crossFile (Join-Path $crossDst 'cross model.safetensors'))) 'copy is a separate file, not a false link'
  Check ((Get-Item (Join-Path $crossDst 'cross model.safetensors')).Length -eq (Get-Item $crossFile).Length) 'copy length matches'
  Remove-Item -LiteralPath $crossDst -Recurse -Force -ErrorAction SilentlyContinue
} else {
  Write-Host 'skip cross-volume case (no second writable volume)'
}

# 5. The identity carries the volume serial, not a drive-letter stand-in.
$id = Get-FileIdentity $model
Check ($id -and $id -notmatch '^[A-Za-z](:\\)?:') "file identity names the volume serial ($id)"

# 5b. Names a shell would rewrite: %VAR% expands under cmd /c, and [ ] are wildcards
#     to PowerShell's -Path / -Value. A sibling the bracket pattern matches proves the
#     link points at the right file, not at whatever the pattern found.
$odd = Join-Path $root 'odd names'
New-Item -ItemType Directory -Path $odd -Force | Out-Null
$pct = Join-Path $srcDir 'm %TEMP% x.safetensors'
[IO.File]::WriteAllBytes($pct, [byte[]](10..90))
Check ($null -ne (Get-FileIdentity $pct)) 'a %VAR% in a file name does not lose the file identity'
$rp = Set-ModelMirror -Source $pct -DestinationDirectory $odd
Check ($rp.Kind -eq 'linked') ("a %VAR% file name is hard-linked, not copied ($($rp.Kind): $($rp.Message))")
Check (Test-SameFile $pct (Join-Path $odd 'm %TEMP% x.safetensors')) 'the %VAR% link shares the source identity'
$brk = Join-Path $srcDir 'b[1].safetensors'
$sib = Join-Path $srcDir 'b1.safetensors'
[IO.File]::WriteAllBytes($brk, [byte[]](1..77))
[IO.File]::WriteAllBytes($sib, [byte[]](200..250))
$rb = Set-ModelMirror -Source $brk -DestinationDirectory $odd
$brkDst = Join-Path $odd 'b[1].safetensors'
Check ($rb.Kind -eq 'linked') ("a [ ] file name is hard-linked ($($rb.Kind): $($rb.Message))")
Check ((Test-SameFile $brk $brkDst) -and -not (Test-SameFile $sib $brkDst)) 'the [ ] link points at the named file, not at a wildcard match'
Check (-not (Test-Path -LiteralPath (Join-Path $odd 'b1.safetensors'))) 'no file was created under the wildcard-matched name'
Check ([IO.File]::ReadAllText($lib) -notmatch 'cmd(\.exe)?\s+/c') 'the mirror runs no cmd /c command string'

# 6. Missing source must not create anything.
$r5 = Set-ModelMirror -Source (Join-Path $root 'nope.safetensors') -DestinationDirectory $dstDir
Check ($r5.Kind -eq 'error') 'missing source is reported as an error'
Check (-not (Test-Path (Join-Path $dstDir 'nope.safetensors'))) 'missing source creates no destination'

# 0.16.0 audit A08: a copy that fails after staging leaves no staging file behind.
$blocked = Join-Path $dstDir 'blocked.safetensors'
New-Item -ItemType Directory -Path $blocked -Force | Out-Null   # the final move cannot land on a folder
$threw = $false
try { Copy-FileVerified $model $blocked } catch { $threw = $true }
$left = @(Get-ChildItem -LiteralPath $dstDir -Filter 'blocked.safetensors.staging-*')
Check ($threw -and $left.Count -eq 0) "A08 a failed copy removes its staging file ($($left.Count) left)"

Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
Remove-Item -LiteralPath $crossSrc -Recurse -Force -ErrorAction SilentlyContinue

Write-Host ("MIRROR TESTS: " + $(if ($script:FAIL -eq 0) { 'PASS' } else { "$script:FAIL FAILED" }))
exit $(if ($script:FAIL -eq 0) { 0 } else { 1 })

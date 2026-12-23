# Mirror helpers: expose a finished checkpoint in a second model tree.
# Dot-sourced by image-stack.ps1 and by TESTS\Test-Mirror.ps1, so the logic can
# be exercised without running the CLI.
#
# No command string goes through a shell. Running fsutil and mklink through cmd
# expanded a %VAR% inside a file name, so the identity of such a file was never read and the
# mirror fell back to a copy labelled "different volume"; fsutil's output was also
# parsed with an English-only pattern. The identity now comes from the file handle
# (kernel32), and the link from New-Item with the target escaped, because
# PowerShell 5.1 resolves New-Item's -Value as a wildcard ([ ] in a name).

. (Join-Path $PSScriptRoot 'ps-env.ps1')

function Initialize-FileIdApi {
  if ('ComfyForge.FileId' -as [type]) { return $true }
  try {
    Add-Type -ErrorAction Stop -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;
namespace ComfyForge {
  public static class FileId {
    [StructLayout(LayoutKind.Sequential)]
    struct FILE_ID_INFO {
      public ulong VolumeSerialNumber;
      [MarshalAs(UnmanagedType.ByValArray, SizeConst = 16)] public byte[] FileId;
    }
    [StructLayout(LayoutKind.Sequential)]
    struct BY_HANDLE_FILE_INFORMATION {
      public uint FileAttributes;
      public System.Runtime.InteropServices.ComTypes.FILETIME CreationTime, LastAccessTime, LastWriteTime;
      public uint VolumeSerialNumber, FileSizeHigh, FileSizeLow, NumberOfLinks, FileIndexHigh, FileIndexLow;
    }
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern SafeFileHandle CreateFileW(string name, uint access, uint share, IntPtr sa, uint disposition, uint flags, IntPtr template);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool GetFileInformationByHandleEx(SafeFileHandle h, int infoClass, out FILE_ID_INFO info, uint size);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool GetFileInformationByHandle(SafeFileHandle h, out BY_HANDLE_FILE_INFORMATION info);

    // "<volume serial>:<file id>", or null when the file cannot be opened.
    // Zero access rights and full sharing: a model another process holds open
    // still answers. FileIdInfo (class 18) carries the 128-bit id ReFS needs;
    // the older call covers file systems that do not implement it.
    public static string Get(string path) {
      if (path.Length >= 248 && !path.StartsWith(@"\\?\")) {
        path = path.StartsWith(@"\\") ? @"\\?\UNC\" + path.Substring(2) : @"\\?\" + path;
      }
      using (SafeFileHandle h = CreateFileW(path, 0, 7, IntPtr.Zero, 3, 0x02000000, IntPtr.Zero)) {
        if (h.IsInvalid) return null;
        FILE_ID_INFO fi;
        if (GetFileInformationByHandleEx(h, 18, out fi, (uint)Marshal.SizeOf(typeof(FILE_ID_INFO))) && fi.FileId != null) {
          return fi.VolumeSerialNumber.ToString("X16") + ":" + BitConverter.ToString(fi.FileId).Replace("-", "");
        }
        BY_HANDLE_FILE_INFORMATION bi;
        if (GetFileInformationByHandle(h, out bi)) {
          return ((ulong)bi.VolumeSerialNumber).ToString("X16") + ":" +
                 bi.FileIndexHigh.ToString("X8") + bi.FileIndexLow.ToString("X8");
        }
      }
      return null;
    }
  }
}
'@
    return $true
  } catch { return $false }
}

function Get-FileIdentity([string]$Path) {
  # (volume serial, file id) is the only reliable Windows answer to "same file?".
  # Length and name say nothing: a copy and a hard link look identical to both.
  # A probe: $null when the file is missing or the identity cannot be read.
  try {
    $full = [IO.Path]::GetFullPath($Path)
    if (-not (Test-Path -LiteralPath $full)) { return $null }
    if (-not (Initialize-FileIdApi)) { return $null }
    return [ComfyForge.FileId]::Get($full)
  } catch { return $null }
}

function Get-VolumeSerial([string]$Path) {
  # The volume part of the identity; works for a directory too.
  $id = Get-FileIdentity $Path
  if (-not $id) { return $null }
  return $id.Split(':')[0]
}

function Test-SameFile([string]$A, [string]$B) {
  if (-not (Test-Path -LiteralPath $A) -or -not (Test-Path -LiteralPath $B)) { return $false }
  $ia = Get-FileIdentity $A; $ib = Get-FileIdentity $B
  if (-not $ia -or -not $ib) { return $false }
  return ($ia -eq $ib)
}

function Get-FileHash256([string]$Path) {
  (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash
}

function Copy-FileVerified([string]$Source, [string]$Destination) {
  # Stage then move, so a failed copy never leaves a truncated file in place.
  # Verified by SHA-256, not length: equal sizes say nothing about equal bytes.
  # The staging name is ours alone (GUID), so whatever stops the copy - disk full,
  # a locked destination, a mismatch - removes it: a partial multi-GB file must
  # never be left in the model tree for nobody to clean up.
  $staging = "$Destination.staging-" + [guid]::NewGuid().ToString('N').Substring(0, 8)
  try {
    [IO.File]::Copy($Source, $staging, $true)
    if ((Get-FileHash256 $staging) -ne (Get-FileHash256 $Source)) {
      throw 'copy checksum mismatch'
    }
    [IO.File]::Move($staging, $Destination)
  }
  finally {
    if (Test-Path -LiteralPath $staging) { Remove-Item -LiteralPath $staging -Force -ErrorAction SilentlyContinue }
  }
}

function Set-ModelMirror {
  param(
    [Parameter(Mandatory)][string]$Source,
    [Parameter(Mandatory)][string]$DestinationDirectory
  )
  $src = [IO.Path]::GetFullPath($Source)
  $dst = [IO.Path]::GetFullPath([IO.Path]::Combine($DestinationDirectory, [IO.Path]::GetFileName($src)))

  if (-not (Test-Path -LiteralPath $src)) { return @{ Kind = 'error'; Message = "source not found: $src" } }
  if ($src -ieq $dst) {
    # -Out already lives in the destination tree: mirroring would delete it.
    return @{ Kind = 'in-place'; Message = 'already in the destination tree; nothing to mirror' }
  }
  if ((Test-Path -LiteralPath $dst) -and (Test-SameFile $src $dst)) {
    return @{ Kind = 'linked'; Message = 'already the same file; nothing to do' }
  }
  $aside = $null
  $asideName = $null
  if (Test-Path -LiteralPath $dst) {
    # Never destroy a checkpoint we did not create: set it aside, then continue.
    # GUID suffix so two replacements in one second cannot overwrite each other.
    $aside = "$dst.replaced-" + (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + [guid]::NewGuid().ToString('N').Substring(0, 6)
    Move-Item -LiteralPath $dst -Destination $aside -Force
    $asideName = Split-Path -Leaf $aside
  }
  # -Path is taken literally; -Value (the target) is resolved as a wildcard in
  # PowerShell 5.1, so it is escaped or `b[1].x` would link `b1.x`.
  $linkError = $null
  # PowerShell 7 takes -Value literally, so the escaped form names no file there.
  # Each form is tried in the order that fits the host, and the result is judged by
  # file identity below, never by the call returning.
  $forms = @([WildcardPattern]::Escape($src), $src)
  if ($PSVersionTable.PSVersion.Major -ge 6) { $forms = @($src, [WildcardPattern]::Escape($src)) }
  foreach ($form in ($forms | Select-Object -Unique)) {
    try { New-Item -ItemType HardLink -Path $dst -Value $form -ErrorAction Stop | Out-Null; $linkError = $null }
    catch { $linkError = $_.Exception.Message }
    if ((Test-Path -LiteralPath $dst) -and (Test-SameFile $src $dst)) { break }
    # A link this call just made to some other file (a wildcard match) is ours to remove.
    if (-not $linkError -and (Test-Path -LiteralPath $dst)) { Remove-Item -LiteralPath $dst -Force -ErrorAction SilentlyContinue }
  }
  if ((Test-Path -LiteralPath $dst) -and (Test-SameFile $src $dst)) {
    $msg = if ($asideName) { "hard link verified; earlier file kept as $asideName" } else { 'hard link verified' }
    return @{ Kind = 'linked'; Message = $msg }
  }
  # Not the same file id. Say why only when it is known: different volume serials,
  # or the link call's own error.
  $why = 'the hard link did not take'
  $sv = Get-VolumeSerial $src
  $dv = Get-VolumeSerial $DestinationDirectory
  if ($sv -and $dv -and $sv -ne $dv) { $why = 'different volume' }
  elseif ($linkError) { $why = 'hard link failed: ' + $linkError }
  if (Test-Path -LiteralPath $dst) { Remove-Item -LiteralPath $dst -Force }
  try {
    Copy-FileVerified $src $dst
  }
  catch {
    if (Test-Path -LiteralPath $dst) { Remove-Item -LiteralPath $dst -Force -ErrorAction SilentlyContinue }
    # Put back the file we displaced: a failed mirror must not cost the user a
    # checkpoint that was already there.
    if ($aside -and (Test-Path -LiteralPath $aside)) {
      Move-Item -LiteralPath $aside -Destination $dst -Force
      return @{ Kind = 'error'; Message = 'copy failed; previous file restored' }
    }
    return @{ Kind = 'error'; Message = 'copy failed; destination removed' }
  }
  return @{ Kind = 'copied'; Message = "copied and verified by SHA-256 ($why)" }
}

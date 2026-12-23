<#
.SYNOPSIS
  Download the model files `workflow.py fetch --yes` planned, each verified by SHA-256.

.DESCRIPTION
  The plan is JSON: { "files": [ { "Rel": "vae/x.safetensors", "Url": "https://...", "Bytes": 1, "Sha256": "..." } ] }.
  Files go under the models folder the other weight installers use. A file that is
  already there is never replaced. An interrupted run resumes when it is started again.

.EXAMPLE
  python TOOLS\workflow.py fetch image_z_image_turbo --yes
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Plan,
    [string]$ComfyRoot = '',
    [string]$SwarmRoot = ''
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
. (Join-Path $PSScriptRoot 'comfy-root-lib.ps1')
. (Join-Path $PSScriptRoot 'model-install-lib.ps1')

$root = Resolve-ComfyModelsRoot $ComfyRoot $SwarmRoot
if (-not $root) {
    Write-Host 'error  Could not locate a ComfyUI root with a models/ directory (-ComfyRoot or -SwarmRoot).' -ForegroundColor Red
    exit 1
}
$files = @(([IO.File]::ReadAllText($Plan, [Text.Encoding]::UTF8) | ConvertFrom-Json).files)
$models = [IO.Path]::GetFullPath([IO.Path]::Combine($root, 'models'))
$need = 0L
foreach ($f in $files) { $need += [long]$f.Bytes }
$free = (New-Object IO.DriveInfo ([IO.Path]::GetPathRoot($models))).AvailableFreeSpace
if ($free -lt $need) {
    Write-Host ("error  {0:n1} GB to download, {1:n1} GB free on {2}" -f ($need / 1GB), ($free / 1GB), [IO.Path]::GetPathRoot($models)) -ForegroundColor Red
    exit 1
}
$failed = 0
foreach ($f in $files) {
    $dest = [IO.Path]::GetFullPath([IO.Path]::Combine($models, ($f.Rel -replace '/', '\')))
    if (-not $dest.StartsWith($models + '\', [StringComparison]::OrdinalIgnoreCase)) {
        Write-Host "error  $($f.Rel) points outside the models folder; skipped" -ForegroundColor Red
        $failed++; continue
    }
    if (Test-Path -LiteralPath $dest) { Write-Host "have   $($f.Rel) (left as it is)"; continue }
    Write-Host ("get    {0} ({1:n2} GB)" -f $f.Rel, ($f.Bytes / 1GB))
    $r = Install-ModelFile -Destination $dest -Url $f.Url -ExpectedBytes ([long]$f.Bytes) -ExpectedSha256 $f.Sha256 `
        -ShowProgress -Log { param($m) Write-Host ('       ' + $m) }
    if ($r.State -in 'installed', 'unchanged') { Write-Host '  ok   SHA-256 verified' }
    else { Write-Host "error  $($f.Rel): $($r.Message) - run again to resume" -ForegroundColor Red; $failed++ }
}
if ($failed) { exit 1 }
Write-Host 'done'
exit 0

# Windows PowerShell 5.1 started from a PowerShell 7 session inherits 7's PSModulePath
# and then loads 7's Microsoft.PowerShell.Utility, which it cannot run: Get-FileHash is
# gone and every verified download fails. Drop 7's module folders for this process and
# its children. Dot-sourced first by each library that hashes or installs.
if ($PSVersionTable.PSEdition -ne 'Core') {
  $own = Join-Path $PSHOME 'Modules'
  $kept = @("$env:PSModulePath" -split ';' | Where-Object { $_ -and $_ -notmatch '[\\/]PowerShell[\\/]|Microsoft\.PowerShell_' })
  if ($kept -notcontains $own) { $kept += $own }
  $env:PSModulePath = $kept -join ';'
}

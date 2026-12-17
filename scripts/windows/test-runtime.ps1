# Exercise the installer prerequisite without changing the machine's shared runtime.
param([Parameter(Mandatory)][string]$Makensis)
$ErrorActionPreference = 'Stop'
$work = New-Item -ItemType Directory -Path (Join-Path $env:TEMP ("CPA-WebView2-" + [guid]::NewGuid()))
$key = "Software\$($work.Name)"
$work = $work.FullName
$reg = "HKCU:\$key"
Copy-Item "$PSScriptRoot\WebView2.nsh" $work
Push-Location $work
try {
  @'
Unicode True
Name "CPA prerequisite test"
RequestExecutionLevel user
SilentInstall silent
!define CPA_RUNTIME_KEY "REG_PLACEHOLDER"
!ifdef MOCK
  OutFile "MicrosoftEdgeWebview2Setup.exe"
  !include "FileFunc.nsh"
  Section
    ${GetParameters} $0
    WriteRegStr HKCU "${CPA_RUNTIME_KEY}" "args" "$0"
    ReadRegStr $1 HKCU "${CPA_RUNTIME_KEY}" "fail"
    StrCmp $1 "1" skip
    WriteRegStr HKCU "${CPA_RUNTIME_KEY}" "pv" "123.0.1.2"
    skip:
  SectionEnd
!else
  OutFile "prerequisite.exe"
  !include "WebView2.nsh"
  Section
    Call EnsureWebView2
  SectionEnd
!endif
'@.Replace('REG_PLACEHOLDER',$key) | Set-Content -Encoding utf8 harness.nsi
  & $Makensis /V2 /DMOCK harness.nsi
  if ($LASTEXITCODE) { throw 'Cannot build mock' }
  & $Makensis /V2 harness.nsi
  if ($LASTEXITCODE) { throw 'Cannot build harness' }
  function Invoke-Check([int]$Expected) {
    $p = Start-Process -FilePath "$work\prerequisite.exe" -PassThru -Wait
    if ($p.ExitCode -ne $Expected) { throw "Unexpected prerequisite exit $($p.ExitCode)" }
  }
  Invoke-Check 0
  if ((Get-ItemPropertyValue $reg args) -ne '/silent /install') { throw 'Missing install arguments' }
  Remove-ItemProperty $reg args
  Invoke-Check 0
  if ((Get-ItemProperty $reg).args) { throw 'Reinstalled existing runtime' }
  Set-ItemProperty $reg pv '0.0.0.0'
  Set-ItemProperty $reg fail '1'
  Invoke-Check 2
  Write-Host 'Missing, installed and failed runtime cases passed'
} finally {
  Pop-Location
  if (Test-Path $reg) { Remove-Item -LiteralPath $reg -Recurse }
  Remove-Item -LiteralPath $work.FullName -Recurse
}

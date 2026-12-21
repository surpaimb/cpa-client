Unicode True
!include "MUI2.nsh"
!include "x64.nsh"
!include "FileFunc.nsh"
Var Update
Var Fresh
Name "CPA"
!ifdef CPA_CHANNEL
OutFile "CPA-${CPA_VERSION}-${CPA_CHANNEL}-windows-x64-setup.exe"
!else
OutFile "CPA-${CPA_VERSION}-windows-x64-setup.exe"
!endif
InstallDir "$LOCALAPPDATA\Programs\Aishui CPA"
RequestExecutionLevel user
SetCompressor /SOLID lzma
BrandingText "CPA ${CPA_VERSION}"
Icon "icon.ico"
UninstallIcon "icon.ico"
VIProductVersion ${CPA_VERSION}.0
VIAddVersionKey ProductName "CPA"
VIAddVersionKey ProductVersion "${CPA_VERSION}"
VIAddVersionKey FileVersion "${CPA_VERSION}"
VIAddVersionKey FileDescription "CPA · Windows x64"
VIAddVersionKey LegalCopyright "Aishui"
!define MUI_FINISHPAGE_RUN "$INSTDIR\CPA.exe"
!define MUI_FINISHPAGE_RUN_TEXT "打开 CPA"
!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "SimpChinese"
!include "WebView2.nsh"
Section
  ${IfNot} ${RunningX64}
    MessageBox MB_ICONSTOP "CPA 需要 64 位 Windows。" /SD IDOK
    SetErrorLevel 3
    Abort
  ${EndIf}
  Call EnsureWebView2
  SetShellVarContext current
  StrCpy $Fresh "0"
  IfFileExists "$INSTDIR\CPA.exe" not_new
  IfFileExists "$LOCALAPPDATA\AishuiCPA\*.*" not_new
  ReadRegStr $0 HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\AishuiCPA" "DisplayVersion"
  StrCmp $0 "" 0 not_new
  StrCpy $Fresh "1"
  not_new:
  StrCpy $Update "0"
  ${GetParameters} $0
  ClearErrors
  ${GetOptions} $0 "/CPAUPDATE" $1
  IfErrors regular
  StrCpy $Update "1"
  IfFileExists "$INSTDIR\CPA.exe" 0 failed
  StrCpy $2 150
  wait_for_exit:
    ClearErrors
    Rename "$INSTDIR\CPA.exe" "$INSTDIR\CPA.previous"
    IfErrors 0 unlocked
    Sleep 200
    IntOp $2 $2 - 1
    IntCmp $2 0 failed failed wait_for_exit
  unlocked:
    ClearErrors
    Rename "$INSTDIR\WebView2Loader.dll" "$INSTDIR\WebView2Loader.previous"
    IfErrors restore_exe
  regular:
  SetOutPath "$INSTDIR"
  SetOverwrite try
  ClearErrors
  File "CPA.exe"
  IfErrors restore
  File "WebView2Loader.dll"
  IfErrors restore
  SetOverwrite on
  File "THIRD-PARTY.txt"
  File "README.txt"
  CreateShortcut "$DESKTOP\CPA.lnk" "$INSTDIR\CPA.exe"
  CreateShortcut "$SMPROGRAMS\CPA.lnk" "$INSTDIR\CPA.exe"
  WriteUninstaller "$INSTDIR\Uninstall.exe"
  ReadRegStr $0 HKCU "Software\Classes\cpaclient\shell\open\command" ""
  StrCmp $0 "" register_scheme
  StrCmp $0 '"$INSTDIR\CPA.exe" --setup "%1"' register_scheme scheme_done
  register_scheme:
    WriteRegStr HKCU "Software\Classes\cpaclient" "" "URL:CPA Client"
    WriteRegStr HKCU "Software\Classes\cpaclient" "URL Protocol" ""
    WriteRegStr HKCU "Software\Classes\cpaclient\shell\open\command" "" '"$INSTDIR\CPA.exe" --setup "%1"'
  scheme_done:
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\AishuiCPA" "DisplayName" "CPA"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\AishuiCPA" "DisplayVersion" "${CPA_VERSION}"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\AishuiCPA" "UninstallString" '"$INSTDIR\Uninstall.exe"'
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\AishuiCPA" "DisplayIcon" "$INSTDIR\CPA.exe"
  ; Generic installers and every upgrade remove any outstanding channel attribution.
  Delete "$INSTDIR\campaign.txt"
  !ifdef CPA_CHANNEL
    StrCmp $Fresh "1" 0 skip_source
    StrCmp $Update "0" 0 skip_source
    File /oname=campaign.txt "source-${CPA_CHANNEL}.txt"
    skip_source:
  !endif
  StrCmp $Update "1" 0 done
  ClearErrors
  Exec '"$INSTDIR\CPA.exe"'
  IfErrors restore
  Delete "$INSTDIR\CPA.previous"
  Delete "$INSTDIR\WebView2Loader.previous"
  Goto done
  restore:
    StrCmp $Update "1" 0 failed
    Delete "$INSTDIR\WebView2Loader.dll"
    Rename "$INSTDIR\WebView2Loader.previous" "$INSTDIR\WebView2Loader.dll"
    Delete "$INSTDIR\CPA.exe"
  restore_exe:
    Rename "$INSTDIR\CPA.previous" "$INSTDIR\CPA.exe"
    Exec '"$INSTDIR\CPA.exe"'
  failed:
    MessageBox MB_ICONSTOP "无法更新 CPA。请退出托盘后重新安装。" /SD IDOK
    SetErrorLevel 4
    Abort
  done:
SectionEnd
Section "Uninstall"
  SetShellVarContext current
  FindFirst $0 $1 "$LOCALAPPDATA\AishuiCPA\profiles\*"
  loop:
    StrCmp $1 "" done
    IfFileExists "$LOCALAPPDATA\AishuiCPA\profiles\$1\profile.dpapi" blocked
    IfFileExists "$LOCALAPPDATA\AishuiCPA\profiles\$1\rollback.dpapi" blocked
    FindNext $0 $1
    Goto loop
  blocked:
    FindClose $0
    MessageBox MB_OK|MB_ICONEXCLAMATION "仍有工具依赖 CPA。请先在 CPA 恢复所有工具的原配置，退出托盘程序后再卸载。" /SD IDOK
    Abort
  done:
  FindClose $0
  ClearErrors
  Delete "$INSTDIR\CPA.exe"
  IfErrors 0 +3
    MessageBox MB_OK "请退出托盘中的 CPA 再卸载。" /SD IDOK
    Abort
  Delete "$DESKTOP\CPA.lnk"
  Delete "$SMPROGRAMS\CPA.lnk"
  Delete "$INSTDIR\WebView2Loader.dll"
  Delete "$INSTDIR\THIRD-PARTY.txt"
  Delete "$INSTDIR\README.txt"
  Delete "$INSTDIR\campaign.txt"
  Delete "$INSTDIR\Uninstall.exe"
  RMDir "$INSTDIR"
  ReadRegStr $0 HKCU "Software\Classes\cpaclient\shell\open\command" ""
  StrCmp $0 '"$INSTDIR\CPA.exe" --setup "%1"' 0 +2
    DeleteRegKey HKCU "Software\Classes\cpaclient"
  DeleteRegKey HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\AishuiCPA"
SectionEnd

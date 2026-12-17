Unicode True
!include "MUI2.nsh"
!include "x64.nsh"
Name "CPA"
OutFile "CPA-${CPA_VERSION}-windows-x64-setup.exe"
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
  SetOutPath "$INSTDIR"
  File "CPA.exe"
  File "WebView2Loader.dll"
  File "THIRD-PARTY.txt"
  File "README.txt"
  CreateShortcut "$DESKTOP\CPA.lnk" "$INSTDIR\CPA.exe"
  CreateShortcut "$SMPROGRAMS\CPA.lnk" "$INSTDIR\CPA.exe"
  WriteUninstaller "$INSTDIR\Uninstall.exe"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\AishuiCPA" "DisplayName" "CPA"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\AishuiCPA" "DisplayVersion" "${CPA_VERSION}"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\AishuiCPA" "UninstallString" '"$INSTDIR\Uninstall.exe"'
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\AishuiCPA" "DisplayIcon" "$INSTDIR\CPA.exe"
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
    MessageBox MB_OK|MB_ICONEXCLAMATION "Codex 仍依赖 CPA。请先在 CPA 恢复原配置，退出托盘程序后再卸载。" /SD IDOK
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
  Delete "$INSTDIR\Uninstall.exe"
  RMDir "$INSTDIR"
  DeleteRegKey HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\AishuiCPA"
SectionEnd

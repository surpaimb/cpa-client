; Microsoft Evergreen registers machine installations in the 32-bit registry
; view, and per-user installations under HKCU. The harness uses a private key.
!ifndef CPA_RUNTIME_KEY
  !define CPA_RUNTIME_KEY "Software\Microsoft\EdgeUpdate\Clients\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}"
!endif

Function CheckWebView2
  SetRegView 32
  ReadRegStr $0 HKLM "${CPA_RUNTIME_KEY}" "pv"
  StrCmp $0 "" user
  StrCmp $0 "0.0.0.0" user found
  user:
    ReadRegStr $0 HKCU "${CPA_RUNTIME_KEY}" "pv"
    StrCmp $0 "0.0.0.0" 0 found
    StrCpy $0 ""
  found:
    ClearErrors
FunctionEnd

Function EnsureWebView2
  Call CheckWebView2
  StrCmp $0 "" 0 done
  DetailPrint "正在安装 Microsoft Edge WebView2 运行时…"
  InitPluginsDir
  File "/oname=$PLUGINSDIR\MicrosoftEdgeWebview2Setup.exe" "MicrosoftEdgeWebview2Setup.exe"
  ClearErrors
  ExecWait '"$PLUGINSDIR\MicrosoftEdgeWebview2Setup.exe" /silent /install' $1
  IfErrors failed
  ; A concurrent installation can succeed even if the bootstrapper returned an error.
  Call CheckWebView2
  StrCmp $0 "" failed done
  failed:
    MessageBox MB_ICONSTOP|MB_OK "无法安装 WebView2。请检查网络后重新安装 CPA，或从微软官网下载 WebView2 运行时。" /SD IDOK
    SetErrorLevel 2
    Abort
  done:
FunctionEnd

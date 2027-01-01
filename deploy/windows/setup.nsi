Unicode true
RequestExecutionLevel user
Name "Rovin 0.1.4 Beta"
OutFile "Rovin-0.1.4-beta-windows-x64-setup.exe"
InstallDir "$LOCALAPPDATA\Programs\Rovin"
SetCompressor /SOLID zlib
SetDatablockOptimize off
VIProductVersion "0.1.4.0"
VIAddVersionKey "ProductName" "Rovin"
VIAddVersionKey "FileDescription" "Rovin 0.1.4 Beta Setup"
VIAddVersionKey "FileVersion" "0.1.4-beta"
VIAddVersionKey "LegalCopyright" "Rovin contributors"
!include "MUI2.nsh"
!include "x64.nsh"
!define MUI_ICON "payload\client\desktop\app.ico"
!define MUI_UNICON "payload\client\desktop\app.ico"
!define KEY "Software\Microsoft\Windows\CurrentVersion\Uninstall\Rovin"
!define MUI_WELCOMEPAGE_TITLE "$(WelcomeTitle)"
!define MUI_WELCOMEPAGE_TEXT "$(WelcomeText)"
!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_INSTFILES
!define MUI_FINISHPAGE_RUN
!define MUI_FINISHPAGE_RUN_FUNCTION StartApp
!define MUI_FINISHPAGE_RUN_TEXT "$(RunText)"
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "English"
!insertmacro MUI_LANGUAGE "SimpChinese"
LangString WelcomeTitle ${LANG_ENGLISH} "Install Rovin 0.1.4 Beta"
LangString WelcomeTitle ${LANG_SIMPCHINESE} "安装 Rovin 0.1.4 Beta"
LangString WelcomeText ${LANG_ENGLISH} "Install the desktop app and local host. Python and Node.js are included.$\r$\n$\r$\nChoose your models in Settings and enable collection when ready. The host keeps running when you close the window. To stop it, open Stop Rovin Host from the Start menu."
LangString WelcomeText ${LANG_SIMPCHINESE} "安装桌面客户端和本地主机，无需另外安装 Python 或 Node.js。$\r$\n$\r$\n首次启动后，请在设置中连接模型并按需开启采集。关闭窗口后，主机会继续运行。如需完全退出，请在开始菜单选择「停止 Rovin 主机」。"
LangString StopName ${LANG_ENGLISH} "Stop Rovin Host"
LangString StopName ${LANG_SIMPCHINESE} "停止 Rovin 主机"
LangString RunText ${LANG_ENGLISH} "Start Rovin"
LangString RunText ${LANG_SIMPCHINESE} "启动 Rovin"
LangString HostBusy ${LANG_ENGLISH} "Open Stop Rovin Host in the Start menu, wait a few seconds and try again. Older installations may call it 停止 Rovin 主机."
LangString HostBusy ${LANG_SIMPCHINESE} "请先在开始菜单中选择「停止 Rovin 主机」，等待几秒后重试。"
LangString NeedX64 ${LANG_ENGLISH} "Rovin requires 64-bit Windows."
LangString NeedX64 ${LANG_SIMPCHINESE} "需要 64 位 Windows。"
!macro checkHost
System::Call 'kernel32::OpenEventW(i 0x100000, i 0, w "Local\Rovin.Beta.Stop") p.r0'
StrCmp $0 0 ready
System::Call 'kernel32::CloseHandle(p r0)'
MessageBox MB_OK|MB_ICONEXCLAMATION "$(HostBusy)" /SD IDOK
Abort
ready:
!macroend
Function .onInit
  !ifdef TEST_LOCALE
    StrCpy $LANGUAGE ${TEST_LOCALE}
  !endif
  ${IfNot} ${RunningX64}
    MessageBox MB_OK "$(NeedX64)" /SD IDOK
    Abort
  ${EndIf}
  !insertmacro checkHost
FunctionEnd
Function un.onInit
  !insertmacro checkHost
FunctionEnd
Function StartApp
  SetOutPath "$INSTDIR\app"
  Exec '"$INSTDIR\app\python\pythonw.exe" -B -X utf8 "$INSTDIR\app\launcher.py"'
FunctionEnd
Section
  SetOutPath "$INSTDIR\app"
  File /r "payload\*.*"
  WriteUninstaller "$INSTDIR\Uninstall.exe"
  CreateDirectory "$SMPROGRAMS\Rovin"
  CreateShortcut "$SMPROGRAMS\Rovin\Rovin.lnk" "$INSTDIR\app\python\pythonw.exe" '-B -X utf8 "$INSTDIR\app\launcher.py"' "$INSTDIR\app\client\desktop\app.ico"
  Delete "$SMPROGRAMS\Rovin\停止 Rovin 主机.lnk"
  Delete "$SMPROGRAMS\Rovin\Stop Rovin Host.lnk"
  CreateShortcut "$SMPROGRAMS\Rovin\$(StopName).lnk" "$INSTDIR\app\python\pythonw.exe" '-B -X utf8 "$INSTDIR\app\launcher.py" --stop' "$INSTDIR\app\client\desktop\app.ico"
  CreateShortcut "$DESKTOP\Rovin Beta.lnk" "$INSTDIR\app\python\pythonw.exe" '-B -X utf8 "$INSTDIR\app\launcher.py"' "$INSTDIR\app\client\desktop\app.ico"
  WriteRegStr HKCU "${KEY}" "DisplayName" "Rovin"
  WriteRegStr HKCU "${KEY}" "DisplayVersion" "0.1.4-beta"
  WriteRegStr HKCU "${KEY}" "DisplayIcon" "$INSTDIR\app\client\desktop\app.ico"
  WriteRegStr HKCU "${KEY}" "UninstallString" '"$INSTDIR\Uninstall.exe"'
  WriteRegStr HKCU "${KEY}" "InstallLocation" "$INSTDIR"
  WriteRegDWORD HKCU "${KEY}" "NoModify" 1
  WriteRegDWORD HKCU "${KEY}" "NoRepair" 1
SectionEnd
Section "Uninstall"
  Delete "$DESKTOP\Rovin Beta.lnk"
  Delete "$SMPROGRAMS\Rovin\Rovin.lnk"
  Delete "$SMPROGRAMS\Rovin\停止 Rovin 主机.lnk"
  Delete "$SMPROGRAMS\Rovin\Stop Rovin Host.lnk"
  RMDir "$SMPROGRAMS\Rovin"
  !include "remove.nsh"
  RMDir "$INSTDIR\app"
  Delete "$INSTDIR\Uninstall.exe"
  DeleteRegKey HKCU "${KEY}"
  RMDir "$INSTDIR"
SectionEnd
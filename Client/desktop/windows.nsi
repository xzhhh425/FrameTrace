Unicode true
!include "MUI2.nsh"
!include "x64.nsh"
!include "LogicLib.nsh"

Name "FrameTrace"
OutFile "FrameTrace-@VERSION@-Windows-@ARCH@.exe"
InstallDir "$LOCALAPPDATA\Programs\FrameTrace"
RequestExecutionLevel user
SetCompressor /SOLID lzma
SetCompressorDictSize 12
ShowInstDetails show
ShowUninstDetails show
!define MUI_ICON "FrameTrace.ico"
!define MUI_UNICON "FrameTrace.ico"
!define MUI_FINISHPAGE_RUN "$INSTDIR\FrameTrace.exe"
!define MUI_ABORTWARNING
!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "SimpChinese"
!insertmacro MUI_LANGUAGE "English"

VIProductVersion "@VERSION@.0"
VIAddVersionKey "FileVersion" "@VERSION@"
VIAddVersionKey "FileDescription" "FrameTrace @ARCH@"
VIAddVersionKey "ProductName" "FrameTrace"
VIAddVersionKey "LegalCopyright" "FrameTrace contributors"
!define APP_UNINSTALL "Software\Microsoft\Windows\CurrentVersion\Uninstall\FrameTrace"

Function .onInit
  ${IfNot} ${@CPU@}
    MessageBox MB_OK|MB_ICONSTOP "This installer requires Windows @ARCH@."
    Abort
  ${EndIf}
FunctionEnd

Section "FrameTrace"
  SetShellVarContext current
  SetOutPath "$INSTDIR"
  File /r "package\*"
  WriteUninstaller "$INSTDIR\Uninstall.exe"
  CreateShortcut "$SMPROGRAMS\FrameTrace.lnk" "$INSTDIR\FrameTrace.exe"
  CreateShortcut "$DESKTOP\FrameTrace.lnk" "$INSTDIR\FrameTrace.exe"
  WriteRegStr HKCU "${APP_UNINSTALL}" "DisplayName" "帧探 FrameTrace"
  WriteRegStr HKCU "${APP_UNINSTALL}" "DisplayVersion" "@VERSION@"
  WriteRegStr HKCU "${APP_UNINSTALL}" "DisplayIcon" "$INSTDIR\FrameTrace.exe"
  WriteRegStr HKCU "${APP_UNINSTALL}" "InstallLocation" "$INSTDIR"
  WriteRegStr HKCU "${APP_UNINSTALL}" "UninstallString" '"$INSTDIR\Uninstall.exe"'
  WriteRegDWORD HKCU "${APP_UNINSTALL}" "NoModify" 1
  WriteRegDWORD HKCU "${APP_UNINSTALL}" "NoRepair" 1
SectionEnd

Section "Uninstall"
  SetShellVarContext current
  Delete "$SMPROGRAMS\FrameTrace.lnk"
  Delete "$DESKTOP\FrameTrace.lnk"
  DeleteRegKey HKCU "${APP_UNINSTALL}"
  !include "remove-files.nsh"
  Delete "$INSTDIR\Uninstall.exe"
  RMDir "$INSTDIR"
SectionEnd

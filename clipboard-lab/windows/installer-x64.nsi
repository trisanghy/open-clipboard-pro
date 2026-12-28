Unicode True
!include "MUI2.nsh"

Name "Open Clipboard Pro"
!ifndef SETUP_PATH
!define SETUP_PATH "OpenClipboardPro-x86_64-setup.exe"
!endif
!ifndef PORTABLE_PATH
!define PORTABLE_PATH "OpenClipboardPro-x86_64-portable.exe"
!endif
OutFile "${SETUP_PATH}"
InstallDir "$LOCALAPPDATA\Open Clipboard Pro"
InstallDirRegKey HKCU "Software\OpenClipboardPro" "InstallDir"
RequestExecutionLevel user
ShowInstDetails show
SetCompressor /SOLID lzma

!define MUI_ABORTWARNING
!define MUI_ICON "app.ico"
!define MUI_UNICON "app.ico"
!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_DIRECTORY
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES

!insertmacro MUI_LANGUAGE "English"

Section "Open Clipboard Pro" SEC01
  ; Release the old binary so a preview/stable update can be installed in place.
  ExecWait '"$SYSDIR\taskkill.exe" /IM OpenClipboardPro.exe /T /F'
  SetOutPath "$INSTDIR"
  File "${PORTABLE_PATH}"
  Rename "$INSTDIR\OpenClipboardPro-x86_64-portable.exe" "$INSTDIR\OpenClipboardPro.exe"
  WriteRegStr HKCU "Software\OpenClipboardPro" "InstallDir" "$INSTDIR"
  WriteUninstaller "$INSTDIR\Uninstall Open Clipboard Pro.exe"
  CreateDirectory "$SMPROGRAMS\Open Clipboard Pro"
  CreateShortCut "$SMPROGRAMS\Open Clipboard Pro\Open Clipboard Pro.lnk" "$INSTDIR\OpenClipboardPro.exe"
  CreateShortCut "$DESKTOP\Open Clipboard Pro.lnk" "$INSTDIR\OpenClipboardPro.exe"
  Exec '"$INSTDIR\OpenClipboardPro.exe"'
SectionEnd

Section "Uninstall"
  Delete "$DESKTOP\Open Clipboard Pro.lnk"
  Delete "$SMPROGRAMS\Open Clipboard Pro\Open Clipboard Pro.lnk"
  RMDir "$SMPROGRAMS\Open Clipboard Pro"
  Delete "$INSTDIR\OpenClipboardPro.exe"
  Delete "$INSTDIR\Uninstall Open Clipboard Pro.exe"
  RMDir "$INSTDIR"
  DeleteRegKey HKCU "Software\OpenClipboardPro"
SectionEnd

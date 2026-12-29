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
InstallDir "$LOCALAPPDATA\Programs\OpenClipboardPro"
InstallDirRegKey HKCU "Software\OpenClipboardPro" "InstallDirV2"
RequestExecutionLevel user
ShowInstDetails show
SetCompressor /SOLID lzma
SetOverwrite on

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
  ; Release any running copies so an upgrade replaces the binary cleanly in place.
  ExecWait '"$SYSDIR\taskkill.exe" /IM OpenClipboardPro.exe /T /F'
  ExecWait '"$SYSDIR\taskkill.exe" /IM OpenClipboardPro-x86_64.exe /T /F'
  ExecWait '"$SYSDIR\taskkill.exe" /IM OpenClipboardPro-i686.exe /T /F'
  ExecWait '"$SYSDIR\taskkill.exe" /IM OpenClipboardPro-x86_64-portable.exe /T /F'
  Sleep 400
  SetOutPath "$INSTDIR"
  Delete "$INSTDIR\OpenClipboardPro.exe"
  Delete "$INSTDIR\OpenClipboardPro-x86_64-portable.exe"
  File "/oname=OpenClipboardPro.exe" "${PORTABLE_PATH}"
  ; Remove stale legacy NSIS copy so old v0.3.1 cannot be launched by old shortcuts.
  StrCmp "$INSTDIR" "$LOCALAPPDATA\Open Clipboard Pro" skip_legacy
  Delete "$LOCALAPPDATA\Open Clipboard Pro\OpenClipboardPro.exe"
  Delete "$LOCALAPPDATA\Open Clipboard Pro\OpenClipboardPro-x86_64-portable.exe"
  Delete "$LOCALAPPDATA\Open Clipboard Pro\Uninstall Open Clipboard Pro.exe"
  RMDir "$LOCALAPPDATA\Open Clipboard Pro"
  skip_legacy:
  WriteRegStr HKCU "Software\OpenClipboardPro" "InstallDir" "$INSTDIR"
  WriteRegStr HKCU "Software\OpenClipboardPro" "InstallDirV2" "$INSTDIR"
  ReadRegStr $0 HKCU "Software\Microsoft\Windows\CurrentVersion\Run" "OpenClipboardPro"
  StrCmp $0 "" skip_run
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Run" "OpenClipboardPro" '"$INSTDIR\OpenClipboardPro.exe" --background'
  skip_run:
  WriteUninstaller "$INSTDIR\Uninstall Open Clipboard Pro.exe"
  CreateDirectory "$SMPROGRAMS\Open Clipboard Pro"
  CreateShortCut "$SMPROGRAMS\Open Clipboard Pro.lnk" "$INSTDIR\OpenClipboardPro.exe" "" "$INSTDIR\OpenClipboardPro.exe" 0
  CreateShortCut "$SMPROGRAMS\Open Clipboard Pro\Open Clipboard Pro.lnk" "$INSTDIR\OpenClipboardPro.exe" "" "$INSTDIR\OpenClipboardPro.exe" 0
  CreateShortCut "$DESKTOP\Open Clipboard Pro.lnk" "$INSTDIR\OpenClipboardPro.exe" "" "$INSTDIR\OpenClipboardPro.exe" 0
  System::Call 'shell32::SHChangeNotify(i 0x8000000, i 0, i 0, i 0)'
  Exec '"$INSTDIR\OpenClipboardPro.exe"'
SectionEnd

Section "Uninstall"
  ExecWait '"$SYSDIR\taskkill.exe" /IM OpenClipboardPro.exe /T /F'
  Delete "$DESKTOP\Open Clipboard Pro.lnk"
  Delete "$SMPROGRAMS\Open Clipboard Pro.lnk"
  Delete "$SMPROGRAMS\Open Clipboard Pro\Open Clipboard Pro.lnk"
  RMDir "$SMPROGRAMS\Open Clipboard Pro"
  Delete "$INSTDIR\OpenClipboardPro.exe"
  Delete "$INSTDIR\Uninstall Open Clipboard Pro.exe"
  RMDir "$INSTDIR"
  DeleteRegValue HKCU "Software\Microsoft\Windows\CurrentVersion\Run" "OpenClipboardPro"
  DeleteRegKey HKCU "Software\OpenClipboardPro"
  System::Call 'shell32::SHChangeNotify(i 0x8000000, i 0, i 0, i 0)'
SectionEnd

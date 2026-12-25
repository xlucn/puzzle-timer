#ifndef AppVersion
  #define AppVersion "0.0.0"
#endif
#ifndef AppVersionNumeric
  #define AppVersionNumeric "0.0.0"
#endif
#ifndef SourceDir
  #define SourceDir "..\..\stage\puzzle-timer"
#endif
#ifndef OutputDir
  #define OutputDir "..\.."
#endif
#ifndef IconFile
  #define IconFile "..\..\packaging\windows\puzzle-timer.ico"
#endif

#ifdef Lite
  #define AppDisplayName "Puzzle Timer Lite"
  #define AppIdValue "{{C29695B3-571C-4A11-B0DA-FC93D05F55F4}"
  #define DefaultInstallDir "{localappdata}\Programs\PuzzleTimerLite"
  #define DefaultOutputBaseFilename "puzzle-timer-windows-x86_64-lite-setup"
#else
  #define AppDisplayName "Puzzle Timer"
  #define AppIdValue "{{1E435FF8-D379-4689-BAC9-822C2E825935}"
  #define DefaultInstallDir "{localappdata}\Programs\PuzzleTimer"
  #define DefaultOutputBaseFilename "puzzle-timer-windows-x86_64-setup"
#endif
#ifndef OutputBaseFilename
  #define OutputBaseFilename DefaultOutputBaseFilename
#endif

[Setup]
AppId={#AppIdValue}
AppName={#AppDisplayName}
AppVersion={#AppVersion}
AppVerName={#AppDisplayName} {#AppVersion}
VersionInfoVersion={#AppVersionNumeric}.0
AppPublisher=Lu Xu
AppPublisherURL=https://github.com/xlucn/puzzle-timer
AppSupportURL=https://github.com/xlucn/puzzle-timer/issues
AppUpdatesURL=https://github.com/xlucn/puzzle-timer
DefaultDirName={#DefaultInstallDir}
DefaultGroupName={#AppDisplayName}
DisableProgramGroupPage=yes
DisableDirPage=auto
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir={#OutputDir}
OutputBaseFilename={#OutputBaseFilename}
SetupIconFile={#IconFile}
UninstallDisplayIcon={app}\Puzzle Timer.exe
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
ChangesAssociations=no

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\{#AppDisplayName}"; Filename: "{app}\Puzzle Timer.exe"
Name: "{autodesktop}\{#AppDisplayName}"; Filename: "{app}\Puzzle Timer.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\Puzzle Timer.exe"; Description: "{cm:LaunchProgram,{#StringChange(AppDisplayName, '&', '&&')}}"; Flags: nowait postinstall skipifsilent

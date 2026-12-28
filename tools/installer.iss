#ifndef AppVersion
  #define AppVersion "1.2.2"
#endif
[Setup]
AppId={{6A8C44AF-78B1-468B-8F7F-1EAAB4F2F472}
AppName=AstraNCM Dump
AppVersion={#AppVersion}
AppPublisher=AstraNCM
DefaultDirName={localappdata}\Programs\AstraNCM
DefaultGroupName=AstraNCM
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=..\dist
OutputBaseFilename=AstraNCM-{#AppVersion}-Windows-Setup
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
UninstallDisplayIcon={app}\astra_ncm.exe
CloseApplications=yes
RestartApplications=no
DisableProgramGroupPage=yes
[Tasks]
Name: "desktopicon"; Description: "Create a desktop shortcut"; Flags: unchecked
[Files]
Source: "..\dist\AstraNCM-{#AppVersion}-Windows-x64\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
[Icons]
Name: "{autoprograms}\AstraNCM Dump"; Filename: "{app}\astra_ncm.exe"
Name: "{autodesktop}\AstraNCM Dump"; Filename: "{app}\astra_ncm.exe"; Tasks: desktopicon
[Run]
Filename: "{app}\astra_ncm.exe"; Description: "Open AstraNCM Dump"; Flags: nowait postinstall skipifsilent

; Peel Windows Per-User Installer (Inno Setup 6)
; Builds a single self-contained Peel-Setup-x64.exe (no admin rights required).

#ifndef AppVersion
  #define AppVersion "2.4.2"
#endif

[Setup]
AppId={{8F5E3A2C-91C4-4F6D-B2A7-64D21E7A50C1}
AppName=Peel
AppVersion={#AppVersion}
AppPublisher=Debajyoti Adhikari
AppPublisherURL=https://github.com/debajyotiadhikari/peel
AppSupportURL=https://github.com/debajyotiadhikari/peel/issues
DefaultDirName={localappdata}\Peel
DefaultGroupName=Peel
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=..\..\dist-windows
OutputBaseFilename=Peel-Setup-{#AppVersion}-x64
Compression=lzma2/ultra64
SolidCompression=yes
WizardStyle=modern
UninstallDisplayIcon={app}\PeelApp.exe
ChangesEnvironment=yes

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "Create a Peel shortcut on my Desktop (drag files onto it anytime)"; Flags: checkedonce
Name: "sendto"; Description: "Add 'Peel' to File Explorer's right-click Send to menu"; Flags: checkedonce
Name: "addpath"; Description: "Add Peel CLI (peel.exe) to your user PATH"; Flags: checkedonce

[Files]
Source: "..\..\dist-windows\PeelApp.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\..\target\release\peel.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "peel-sendto.cmd"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\..\dist-windows\vendor\bin\*"; DestDir: "{app}\vendor\bin"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "..\..\THIRD_PARTY_LICENSES.md"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\..\LICENSE"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{userprograms}\Peel"; Filename: "{app}\PeelApp.exe"; Comment: "Peel — Offline File Converter (Ctrl+Alt+Space)"
Name: "{userprograms}\Peel CLI"; Filename: "{app}\peel.exe"; Parameters: "--help"
Name: "{autodesktop}\Peel"; Filename: "{app}\PeelApp.exe"; Tasks: desktopicon; Comment: "Drag files onto Peel or press Ctrl+Alt+Space"
Name: "{usersendto}\Peel"; Filename: "{app}\PeelApp.exe"; Tasks: sendto

[Run]
Filename: "{app}\PeelApp.exe"; Description: "Launch Peel now (opens quick tutorial & system tray icon)"; Flags: nowait postinstall skipifsilent

[Registry]
; Add {app} to current user's PATH cleanly when selected
Root: HKCU; Subkey: "Environment"; ValueType: expandsz; ValueName: "Path"; ValueData: "{olddata};{app}"; Check: NeedsAddPath(ExpandConstant('{app}')); Tasks: addpath

[Code]
function NeedsAddPath(Param: string): boolean;
var
  OrigPath: string;
begin
  if not RegQueryStringValue(HKEY_CURRENT_USER, 'Environment', 'Path', OrigPath) then
  begin
    Result := True;
    exit;
  end;
  Result := Pos(';' + Uppercase(Param) + ';', ';' + Uppercase(OrigPath) + ';') = 0;
end;

; Inno Setup script for Zahi Distribution Manager (Windows installer).
; Built by .github/workflows/build.yml after `flutter build windows --release`.
; Unverified until installed on a real Windows PC.
#define AppName "Zahi Distribution Manager"
#define AppVersion "1.4.16"
#define Src "..\apps\zdm_app\build\windows\x64\runner\Release"

[Setup]
AppId={{6E4B6F0E-3C1B-4D7C-9B58-2D5A1C7E9F10}
AppName={#AppName}
AppVersion={#AppVersion}
AppPublisher=Zahi Tech
DefaultDirName={autopf}\Zahi Tech\Zahi Distribution Manager
DefaultGroupName=Zahi Tech
OutputBaseFilename=ZDM-Setup-{#AppVersion}
Compression=lzma2
SolidCompression=yes
ArchitecturesInstallIn64BitMode=x64compatible
ArchitecturesAllowed=x64compatible
; Company data never lives in the program folder, so upgrading never deletes
; it. Installed on C: it is in the user's AppData; installed on another drive
; (D:, E:) it is in X:\ZDM Data on that drive, with its backups.
UninstallDisplayName={#AppName}
SetupIconFile=..\apps\zdm_app\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\zdm_app.exe

[Files]
Source: "{#Src}\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion

[Dirs]
Name: "{code:DriveDataDir}"; Permissions: users-modify; Check: NotOnSystemDrive; Flags: uninsneveruninstall

[Icons]
Name: "{group}\{#AppName}"; Filename: "{app}\zdm_app.exe"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\zdm_app.exe"; Tasks: desktopicon

[Tasks]
Name: "desktopicon"; Description: "Create a desktop shortcut"; GroupDescription: "Shortcuts:"

[Run]
Filename: "{app}\zdm_app.exe"; Description: "Start {#AppName}"; Flags: nowait postinstall skipifsilent

[Code]
function NotOnSystemDrive: Boolean;
begin
  Result := CompareText(ExtractFileDrive(ExpandConstant('{app}')), 'C:') <> 0;
end;

function DriveDataDir(Param: String): String;
begin
  Result := ExtractFileDrive(ExpandConstant('{app}')) + '\ZDM Data';
end;

var
  UninstallDrive: String;

// Asks once at uninstall whether to remove this PC's ZDM data as well, so a
// fresh start is possible. "No" (the default) keeps everything for a reinstall.
procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
var
  DataDir, DriveDir: String;
begin
  if CurUninstallStep = usUninstall then
    UninstallDrive := ExtractFileDrive(ExpandConstant('{app}'));
  if (CurUninstallStep = usPostUninstall) and (not UninstallSilent) then
  begin
    DataDir := ExpandConstant('{userappdata}\Zahi Tech\Zahi Distribution Manager');
    DriveDir := '';
    if (UninstallDrive <> '') and (CompareText(UninstallDrive, 'C:') <> 0) then
      DriveDir := UninstallDrive + '\ZDM Data';
    if DirExists(DataDir) or ((DriveDir <> '') and DirExists(DriveDir)) then
      if MsgBox('Also delete all ZDM data on this PC (company, users, sales, stock, license and backups)?' + #13#10 + #13#10 +
                'Choose Yes only for a completely fresh start. Choose No to keep your data for the next install.',
                mbConfirmation, MB_YESNO or MB_DEFBUTTON2) = IDYES then
      begin
        DelTree(DataDir, True, True, True);
        if DriveDir <> '' then DelTree(DriveDir, True, True, True);
      end;
  end;
end;

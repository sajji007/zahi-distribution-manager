; Inno Setup script for Zahi Distribution Manager (Windows installer).
; Built by .github/workflows/build.yml after `flutter build windows --release`.
; Unverified until installed on a real Windows PC.
#define AppName "Zahi Distribution Manager"
#define AppVersion "1.2.0"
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
; Company data lives in the user's AppData and backups, never in the program
; folder, so uninstalling or upgrading never deletes it.
UninstallDisplayName={#AppName}
SetupIconFile=..\apps\zdm_app\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\zdm_app.exe

[Files]
Source: "{#Src}\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion

[Icons]
Name: "{group}\{#AppName}"; Filename: "{app}\zdm_app.exe"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\zdm_app.exe"; Tasks: desktopicon

[Tasks]
Name: "desktopicon"; Description: "Create a desktop shortcut"; GroupDescription: "Shortcuts:"

[Run]
Filename: "{app}\zdm_app.exe"; Description: "Start {#AppName}"; Flags: nowait postinstall skipifsilent

[Code]
// Asks once at uninstall whether to remove this PC's ZDM data as well, so a
// fresh start is possible. "No" (the default) keeps everything for a reinstall.
procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
var
  DataDir: String;
begin
  if (CurUninstallStep = usPostUninstall) and (not UninstallSilent) then
  begin
    DataDir := ExpandConstant('{userappdata}\Zahi Tech\Zahi Distribution Manager');
    if DirExists(DataDir) then
      if MsgBox('Also delete all ZDM data on this PC (company, users, sales, stock, license)?' + #13#10 + #13#10 +
                'Choose Yes only for a completely fresh start. Choose No to keep your data for the next install.',
                mbConfirmation, MB_YESNO or MB_DEFBUTTON2) = IDYES then
        DelTree(DataDir, True, True, True);
  end;
end;

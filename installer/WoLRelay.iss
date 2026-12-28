; ---------------------------------------------------------------
; WoL Relay for Windows（Flutter 版）— Inno Setup 6 安裝腳本
; 編譯：ISCC.exe WoLRelay.iss
; ---------------------------------------------------------------
#define MyAppName "WoL Relay"
#define MyAppVersion "1.6.6"
#define MyAppExeName "wolrelay.exe"
#define MyAppGUID "8E2A5C31-7B4E-4C1E-9A3D-2F6B1C7D9E40"
#define ReleaseDir "..\build\windows\x64\runner\Release"

[Setup]
AppId={{8E2A5C31-7B4E-4C1E-9A3D-2F6B1C7D9E40}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
VersionInfoVersion={#MyAppVersion}
AppPublisher=WoL Relay
DefaultDirName={autopf}\WoL Relay Flutter
UsePreviousAppDir=no
DefaultGroupName={#MyAppName}
AllowNoIcons=yes
OutputDir=..\..
OutputBaseFilename=WoLRelay-Setup-{#MyAppVersion}
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
DisableProgramGroupPage=yes
DisableWelcomePage=no
UninstallDisplayIcon={app}\{#MyAppExeName}
UninstallDisplayName={#MyAppName} {#MyAppVersion}
SetupIconFile=..\windows\runner\resources\app_icon.ico

[Languages]
Name: "chinesetraditional"; MessagesFile: "compiler:languages\ChineseTraditional.isl"
Name: "chinesesimplified"; MessagesFile: "compiler:languages\ChineseSimplified.isl"
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"
Name: "autostart"; Description: "開機時自動啟動中繼服務（--relay）"; GroupDescription: "啟動方式:"; Flags: unchecked

[Files]
Source: "{#ReleaseDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"
Name: "{group}\{cm:UninstallProgram,{#MyAppName}}"; Filename: "{uninstallexe}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Tasks: desktopicon
Name: "{userstartup}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Parameters: "--relay"; Tasks: autostart

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "{cm:LaunchProgram,{#MyAppName}}"; Flags: nowait postinstall skipifsilent

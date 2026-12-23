; Windows installer for Flipix (built by .github/workflows/windows.yml)
#define AppVersion GetEnv("FLIPIX_VERSION")

[Setup]
AppId={{C3A1F6D2-8B4E-4F7A-9D2C-6E1B5A7F3D90}
AppName=Flipix
AppVersion={#AppVersion}
AppPublisher=Bryal52
DefaultDirName={autopf}\Flipix
DefaultGroupName=Flipix
DisableProgramGroupPage=yes
OutputDir=..\..\dist
OutputBaseFilename=Flipix-{#AppVersion}-Setup
SetupIconFile=..\Flipix.Windows\Assets\flipix.ico
UninstallDisplayIcon={app}\Flipix.exe
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
CloseApplications=yes

[Languages]
Name: "ru"; MessagesFile: "compiler:Languages\Russian.isl"

[Tasks]
Name: "autostart"; Description: "Запускать Flipix при входе в Windows"
Name: "desktopicon"; Description: "Значок на рабочем столе"; Flags: unchecked

[Files]
Source: "..\..\dist\win\Flipix.exe"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{group}\Flipix"; Filename: "{app}\Flipix.exe"
Name: "{autodesktop}\Flipix"; Filename: "{app}\Flipix.exe"; Tasks: desktopicon

[Registry]
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: string; ValueName: "Flipix"; ValueData: """{app}\Flipix.exe"""; Flags: uninsdeletevalue; Tasks: autostart

[Run]
Filename: "{app}\Flipix.exe"; Description: "Запустить Flipix"; Flags: nowait postinstall skipifsilent

[UninstallRun]
Filename: "taskkill.exe"; Parameters: "/IM Flipix.exe /F"; Flags: runhidden; RunOnceId: "KillFlipix"
; Removes the network block of this exe (needs an administrator, like adding it did)
Filename: "{app}\Flipix.exe"; Parameters: "--open-network"; Verb: "runas"; Flags: shellexec waituntilterminated; RunOnceId: "OpenNetwork"

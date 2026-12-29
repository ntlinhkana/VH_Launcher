; GekkaHima Launcher — Native Windows x64 Inno Setup 6 Script
; Produces: dist\GekkaHimaLauncher_<AppVersion>_x64-setup.exe
; Zero external runtimes (no WebView2, no VC++ Redist, no .NET, no OpenSSL).

#ifndef AppVersion
  #define AppVersion "0.1.6"
#endif

#ifndef BinDir
  #define BinDir "..\zig-out\bin"
#endif

#ifndef OutputDirPath
  #define OutputDirPath "..\dist"
#endif

#define AppName      "GekkaHima Launcher"
#define AppPublisher "GekkaHima Team"
#define AppURL       "https://github.com/ntlinhkana/VH_Launcher"
#define AppExeName   "gekkahima_launcher.exe"

[Setup]
AppId={{B4E73C2A-8C4D-4D3E-9C1B-7F2B3A6E5C11}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
AppPublisher={#AppPublisher}
AppPublisherURL={#AppURL}
AppSupportURL={#AppURL}
AppUpdatesURL={#AppURL}
DefaultDirName={autopf}\{#AppName}
DefaultGroupName={#AppName}
AllowNoIcons=yes
DisableProgramGroupPage=yes
; Per-user install by default (no UAC prompt required); user may choose All Users if desired
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0.17763
OutputDir={#OutputDirPath}
OutputBaseFilename=GekkaHimaLauncher_{#AppVersion}_x64-setup
SetupIconFile=..\assets\icon.ico
UninstallDisplayIcon={app}\{#AppExeName}
UninstallDisplayName={#AppName}
Compression=lzma2/ultra64
SolidCompression=yes
LZMAUseSeparateProcess=yes
WizardStyle=modern
CloseApplications=force
RestartApplications=yes
ChangesEnvironment=no

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"
#ifexist "compiler:Languages\Vietnamese.isl"
Name: "vietnamese"; MessagesFile: "compiler:Languages\Vietnamese.isl"
#endif

[CustomMessages]
english.CreateDesktopIcon=Create a &desktop shortcut (Tạo lối tắt trên màn hình nền)
english.LaunchAfterInstall=Launch GekkaHima Launcher (Khởi chạy GekkaHima Launcher)
#ifexist "compiler:Languages\Vietnamese.isl"
vietnamese.CreateDesktopIcon=Tạo lối tắt trên màn hình nền (&Desktop)
vietnamese.LaunchAfterInstall=Khởi chạy GekkaHima Launcher
#endif

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
Source: "{#BinDir}\gekkahima_launcher.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#BinDir}\gekkahima_core.dll"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#BinDir}\themes\fluent_dark.lua"; DestDir: "{app}\themes"; Flags: ignoreversion
#ifdef ConfigFile
  #ifexist ConfigFile
Source: "{#ConfigFile}"; DestDir: "{app}\config"; DestName: "launcher.config.json"; Flags: ignoreversion
  #endif
#endif

[Icons]
Name: "{autoprograms}\{#AppName}"; Filename: "{app}\{#AppExeName}"; WorkingDir: "{app}"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\{#AppExeName}"; WorkingDir: "{app}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#AppExeName}"; Description: "{cm:LaunchAfterInstall}"; WorkingDir: "{app}"; Flags: nowait postinstall skipifsilent

[UninstallDelete]
; Clean up only files inside the install directory; preserve user SQLite DB & game backups in %APPDATA%\com.gekkahima.launcher\
Type: files; Name: "{app}\themes\fluent_dark.lua"
Type: dirifempty; Name: "{app}\themes"
Type: dirifempty; Name: "{app}\config"
Type: dirifempty; Name: "{app}"

; GekkaHima Launcher — Native Windows x64 Inno Setup 6 Script
; Produces: dist\GekkaHimaLauncher_<AppVersion>_x64-setup.exe
; Modular native x64 layout (Zig + Direct2D/DirectComposition + Lua 5.5.1 + SQLite 3 + Free Pascal 3.2.4).
; Zero external runtimes (no WebView2, no VC++ Redist, no .NET, no OpenSSL, no libstdc++).

#ifndef AppVersion
  #define AppVersion "0.1.6"
#endif

#ifndef BinDir
  #define BinDir "..\zig-out\installed"
#endif

#ifndef OutputDirPath
  #define OutputDirPath "..\dist"
#endif

#define AppName      "GekkaHima Launcher"
#define AppPublisher "GekkaHima Team"
#define AppURL       "https://github.com/ntlinhkana/VH_Launcher"
#define AppExeName   "GekkaHimaLauncher.exe"

[Setup]
AppId={{B4E73C2A-8C4D-4D3E-9C1B-7F2B3A6E5C11}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
AppPublisher={#AppPublisher}
AppPublisherURL={#AppURL}
AppSupportURL={#AppURL}
AppUpdatesURL={#AppURL}
AppMutex=GekkaHimaLauncher_Running
; Per-user install by default ({localappdata}\Programs\GekkaHima Launcher, no UAC prompt);
; supports /ALLUSERS or interactive install-mode choice via commandline/dialog override.
DefaultDirName={autopf}\{#AppName}
DefaultGroupName={#AppName}
AllowNoIcons=yes
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=commandline dialog
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0.17763
OutputDir={#OutputDirPath}
OutputBaseFilename=GekkaHimaLauncher_{#AppVersion}_x64-setup
SetupIconFile=..\assets\icon.ico
UninstallDisplayIcon={app}\{#AppExeName}
UninstallDisplayName={#AppName}
VersionInfoVersion={#AppVersion}.0
VersionInfoCompany={#AppPublisher}
VersionInfoProductName={#AppName}
Compression=lzma2/ultra64
SolidCompression=yes
LZMAUseSeparateProcess=yes
WizardStyle=modern
CloseApplications=yes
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
english.RemoveUserDataPrompt=Do you also want to delete your launcher settings, patch history, and Ren'Py backups in %APPDATA%\com.gekkahima.launcher?%n%nChoose "No" to keep your patch history and game backups safe.
#ifexist "compiler:Languages\Vietnamese.isl"
vietnamese.CreateDesktopIcon=Tạo lối tắt trên màn hình nền (&Desktop)
vietnamese.LaunchAfterInstall=Khởi chạy GekkaHima Launcher
vietnamese.RemoveUserDataPrompt=Bạn có muốn xóa luôn dữ liệu người dùng (cấu hình, lịch sử cài patch và bản sao lưu) tại %APPDATA%\com.gekkahima.launcher không?%n%nChọn "No" để giữ an toàn lịch sử và bản sao lưu game.
#endif

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
; Native x64 executable + 4 modular DLLs beside it (read-only install root)
Source: "{#BinDir}\GekkaHimaLauncher.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#BinDir}\gekkahima_core.dll"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#BinDir}\gekkahima_gfx.dll"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#BinDir}\lua55.dll"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#BinDir}\sqlite3.dll"; DestDir: "{app}"; Flags: ignoreversion

; Read-only runtime theme, default config template, and third-party notices
Source: "{#BinDir}\themes\fluent_dark.lua"; DestDir: "{app}\themes"; Flags: ignoreversion
Source: "{#BinDir}\config\launcher.config.default.json"; DestDir: "{app}\config"; Flags: ignoreversion
Source: "{#BinDir}\licenses\THIRD_PARTY_NOTICES.txt"; DestDir: "{app}\licenses"; Flags: ignoreversion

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
; Remove legacy binary name if upgrading from an older layout, and clean empty install dirs
Type: files; Name: "{app}\gekkahima_launcher.exe"
Type: dirifempty; Name: "{app}\themes"
Type: dirifempty; Name: "{app}\config"
Type: dirifempty; Name: "{app}\licenses"
Type: dirifempty; Name: "{app}"

[Code]
procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
var
  UserDataDir: string;
begin
  if CurUninstallStep = usPostUninstall then
  begin
    // Skip interactive prompt cleanly during silent /VERYSILENT uninstalls (preserve user data)
    if UninstallSilent then
      Exit;

    UserDataDir := ExpandConstant('{userappdata}\com.gekkahima.launcher');
    if DirExists(UserDataDir) then
    begin
      // MB_DEFBUTTON2 defaults to "No" so patch history and backups are not accidentally wiped
      if MsgBox(
        CustomMessage('RemoveUserDataPrompt'),
        mbConfirmation,
        MB_YESNO or MB_DEFBUTTON2
      ) = IDYES then
      begin
        DelTree(UserDataDir, True, True, True);
      end;
    end;
  end;
end;

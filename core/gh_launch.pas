unit gh_launch;

{$mode objfpc}{$H+}

interface

uses
  SysUtils, gh_storage, gh_config;

function GhResolveGameExeToRun(
  Storage: TGhStorage;
  const GameId: UTF8String;
  const Cfg: TLauncherConfig;
  out ExePath: UTF8String;
  out WorkDir: UTF8String;
  out ErrMsg: UTF8String
): Boolean;

function GhRunGame(
  Storage: TGhStorage;
  const GameId: UTF8String;
  const Cfg: TLauncherConfig;
  out ErrMsg: UTF8String
): Boolean;

function GhValidateSteamId(const SteamId: UTF8String): Boolean;
function GhRunSteam(const SteamId: UTF8String; out ErrMsg: UTF8String): Boolean;

implementation

uses
  Classes, ShellAPI, Windows, gh_winfs;

function GhResolveGameExeToRun(
  Storage: TGhStorage;
  const GameId: UTF8String;
  const Cfg: TLauncherConfig;
  out ExePath: UTF8String;
  out WorkDir: UTF8String;
  out ErrMsg: UTF8String
): Boolean;
var
  FoundMeta, FoundDir: Boolean;
  Meta: TCachedGameMeta;
  Dirs, Files: TStringList;
  ExeList: TStringList;
  I: Integer;
  FName, LowerStem, PreferredSlug, IgnErr: UTF8String;
begin
  ExePath := '';
  WorkDir := '';
  ErrMsg := '';

  // 1. Prefer exact saved executable path from cached metadata (fixes legacy multi-exe heuristic bug)
  FoundMeta := Storage.LoadCachedGameMeta(GameId, FoundMeta, Meta, IgnErr) and FoundMeta;
  if FoundMeta and (Meta.GameExePath <> '') and GhFileExists(Meta.GameExePath) then
  begin
    ExePath := Meta.GameExePath;
    WorkDir := GhParentDir(Meta.GameExePath);
    Exit(True);
  end;

  // 2. Fall back to game_dirs discovery
  if not Storage.GetGameDir(GameId, FoundDir, WorkDir, ErrMsg) then Exit(False);
  if (not FoundDir) or (WorkDir = '') then
  begin
    ErrMsg := 'Chưa cài đặt game. Vui lòng cài đặt patch trước.';
    Exit(False);
  end;
  if not GhDirExists(WorkDir) then
  begin
    ErrMsg := 'Thư mục game không tồn tại: ' + WorkDir;
    Exit(False);
  end;

  PreferredSlug := '';
  if FoundMeta and (Meta.Slug <> '') then
    PreferredSlug := LowerCase(Meta.Slug)
  else
  begin
    for I := 0 to High(Cfg.Games) do
      if (IntToStr(Cfg.Games[I].Id) = String(GameId)) or (LowerCase(Cfg.Games[I].Slug) = LowerCase(GameId)) then
      begin
        PreferredSlug := LowerCase(Cfg.Games[I].Slug);
        Break;
      end;
  end;

  Dirs := TStringList.Create;
  Files := TStringList.Create;
  ExeList := TStringList.Create;
  try
    GhListImmediateChildren(WorkDir, Dirs, Files);
    for I := 0 to Files.Count - 1 do
    begin
      FName := LowerCase(GhFileName(UTF8String(Files[I])));
      if (Length(FName) > 4) and (Copy(FName, Length(FName) - 3, 4) = '.exe') then
        ExeList.Add(Files[I]);
    end;
    ExeList.Sort;

    if ExeList.Count = 0 then
    begin
      ErrMsg := 'Không tìm thấy file .exe trong thư mục game: ' + WorkDir;
      Exit(False);
    end;

    // Pass A: matches slug directly
    if PreferredSlug <> '' then
      for I := 0 to ExeList.Count - 1 do
      begin
        LowerStem := LowerCase(GhFileName(UTF8String(ExeList[I])));
        if Pos(PreferredSlug, LowerStem) > 0 then
        begin
          ExePath := UTF8String(ExeList[I]);
          Exit(True);
        end;
      end;

    // Pass B: non-uninstaller / non-setup executable
    for I := 0 to ExeList.Count - 1 do
    begin
      LowerStem := LowerCase(GhFileName(UTF8String(ExeList[I])));
      if (Pos('unins', LowerStem) = 0) and (Pos('setup', LowerStem) = 0) then
      begin
        ExePath := UTF8String(ExeList[I]);
        Exit(True);
      end;
    end;

    ExePath := UTF8String(ExeList[0]);
    Result := True;
  finally
    ExeList.Free;
    Files.Free;
    Dirs.Free;
  end;
end;

function GhRunGame(
  Storage: TGhStorage;
  const GameId: UTF8String;
  const Cfg: TLauncherConfig;
  out ErrMsg: UTF8String
): Boolean;
var
  ExePath, WorkDir: UTF8String;
  SI: TStartupInfoW;
  PI: TProcessInformation;
  ExeW, WorkW: UnicodeString;
begin
  if not GhResolveGameExeToRun(Storage, GameId, Cfg, ExePath, WorkDir, ErrMsg) then
    Exit(False);

  FillChar(SI, SizeOf(SI), 0);
  FillChar(PI, SizeOf(PI), 0);
  SI.cb := SizeOf(SI);
  ExeW := Utf8ToWide(ExePath);
  WorkW := Utf8ToWide(WorkDir);

  if not CreateProcessW(PWideChar(ExeW), nil, nil, nil, False, 0, nil, PWideChar(WorkW), SI, PI) then
  begin
    ErrMsg := 'Không thể khởi động game "' + ExePath + '" (os error ' + IntToStr(GetLastError) + ')';
    Exit(False);
  end;
  CloseHandle(PI.hThread);
  CloseHandle(PI.hProcess);
  Result := True;
end;

function GhValidateSteamId(const SteamId: UTF8String): Boolean;
var
  I: SizeInt;
begin
  if Length(SteamId) = 0 then Exit(False);
  for I := 1 to Length(SteamId) do
    if not (SteamId[I] in ['0'..'9']) then Exit(False);
  Result := True;
end;

function GhRunSteam(const SteamId: UTF8String; out ErrMsg: UTF8String): Boolean;
var
  UrlW: UnicodeString;
  ResCode: PtrUInt;
begin
  ErrMsg := '';
  if not GhValidateSteamId(SteamId) then
  begin
    ErrMsg := 'Steam ID không hợp lệ: ' + SteamId;
    Exit(False);
  end;
  UrlW := Utf8ToWide('steam://run/' + SteamId);
  ResCode := PtrUInt(ShellExecuteW(0, 'open', PWideChar(UrlW), nil, nil, SW_SHOWNORMAL));
  if ResCode <= 32 then
  begin
    ErrMsg := 'Không thể mở liên kết Steam (code ' + IntToStr(ResCode) + ')';
    Exit(False);
  end;
  Result := True;
end;

end.

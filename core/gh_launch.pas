unit gh_launch;

{$mode objfpc}{$H+}

interface

uses
  SysUtils, gh_storage, gh_config;

function GhFindExeInDir(
  const WorkDir: UTF8String;
  const PreferredSlug: UTF8String;
  out ExePath: UTF8String
): Boolean;

function GhResolveSavedGamePath(
  Storage: TGhStorage;
  const GameId: UTF8String;
  const Cfg: TLauncherConfig;
  out Found: Boolean;
  out SavedPath: UTF8String;
  out ErrMsg: UTF8String
): Boolean;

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

function ResolvePreferredSlug(
  const GameId: UTF8String;
  FoundMeta: Boolean;
  const Meta: TCachedGameMeta;
  const Cfg: TLauncherConfig
): UTF8String;
var
  I: Integer;
begin
  if FoundMeta and (Meta.Slug <> '') then
    Exit(LowerCase(Meta.Slug));
  for I := 0 to High(Cfg.Games) do
    if (IntToStr(Cfg.Games[I].Id) = String(GameId)) or (LowerCase(Cfg.Games[I].Slug) = LowerCase(GameId)) then
      Exit(LowerCase(Cfg.Games[I].Slug));
  Result := '';
end;

function GhFindExeInDir(
  const WorkDir: UTF8String;
  const PreferredSlug: UTF8String;
  out ExePath: UTF8String
): Boolean;
var
  Dirs, Files, ExeList: TStringList;
  I: Integer;
  FName, LowerStem: UTF8String;
begin
  ExePath := '';
  if not GhDirExists(WorkDir) then Exit(False);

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

    if ExeList.Count = 0 then Exit(False);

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

function GhResolveSavedGamePath(
  Storage: TGhStorage;
  const GameId: UTF8String;
  const Cfg: TLauncherConfig;
  out Found: Boolean;
  out SavedPath: UTF8String;
  out ErrMsg: UTF8String
): Boolean;
var
  FoundDir, FoundMeta: Boolean;
  DirStr, FoundExe, IgnErr, PreferredSlug: UTF8String;
  Meta: TCachedGameMeta;
begin
  Found := False;
  SavedPath := '';
  ErrMsg := '';

  if not Storage.GetGameDir(GameId, FoundDir, DirStr, ErrMsg) then
    Exit(False);
  DirStr := Trim(DirStr);

  FoundMeta := Storage.LoadCachedGameMeta(GameId, FoundMeta, Meta, IgnErr) and FoundMeta;
  Meta.GameExePath := Trim(Meta.GameExePath);
  PreferredSlug := ResolvePreferredSlug(GameId, FoundMeta, Meta, Cfg);

  if FoundDir and (DirStr <> '') and GhFileExists(DirStr) then
  begin
    Found := True;
    SavedPath := DirStr;
    Exit(True);
  end;

  if FoundMeta and (Meta.GameExePath <> '') and GhFileExists(Meta.GameExePath) then
  begin
    if (not FoundDir) or (DirStr = '') or (not GhDirExists(DirStr)) or
       GhSamePath(GhParentDir(Meta.GameExePath), DirStr) then
    begin
      Found := True;
      SavedPath := Meta.GameExePath;
      Exit(True);
    end;
  end;

  if FoundDir and (DirStr <> '') and GhDirExists(DirStr) then
  begin
    if GhFindExeInDir(DirStr, PreferredSlug, FoundExe) then
    begin
      Found := True;
      SavedPath := FoundExe;
      Exit(True);
    end;
    Found := True;
    SavedPath := DirStr;
    Exit(True);
  end;

  if FoundDir and (DirStr <> '') then
  begin
    Found := True;
    SavedPath := DirStr;
    Exit(True);
  end;

  if FoundMeta and (Meta.GameExePath <> '') then
  begin
    Found := True;
    SavedPath := Meta.GameExePath;
    Exit(True);
  end;

  Result := True;
end;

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
  PreferredSlug, IgnErr: UTF8String;
begin
  ExePath := '';
  WorkDir := '';
  ErrMsg := '';

  FoundMeta := Storage.LoadCachedGameMeta(GameId, FoundMeta, Meta, IgnErr) and FoundMeta;
  if FoundMeta and (Meta.GameExePath <> '') and GhFileExists(Meta.GameExePath) then
  begin
    ExePath := Meta.GameExePath;
    WorkDir := GhParentDir(Meta.GameExePath);
    Exit(True);
  end;

  if not Storage.GetGameDir(GameId, FoundDir, WorkDir, ErrMsg) then Exit(False);
  if (not FoundDir) or (WorkDir = '') then
  begin
    ErrMsg := 'Chưa cài đặt game. Vui lòng cài đặt patch trước.';
    Exit(False);
  end;
  if GhFileExists(WorkDir) then
  begin
    ExePath := WorkDir;
    WorkDir := GhParentDir(WorkDir);
    Exit(True);
  end;
  if not GhDirExists(WorkDir) then
  begin
    ErrMsg := 'Thư mục game không tồn tại: ' + WorkDir;
    Exit(False);
  end;

  PreferredSlug := ResolvePreferredSlug(GameId, FoundMeta, Meta, Cfg);
  if not GhFindExeInDir(WorkDir, PreferredSlug, ExePath) then
  begin
    ErrMsg := 'Không tìm thấy file .exe trong thư mục game: ' + WorkDir;
    Exit(False);
  end;
  Result := True;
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

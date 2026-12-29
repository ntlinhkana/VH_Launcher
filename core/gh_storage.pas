unit gh_storage;

{$mode objfpc}{$H+}

interface

uses
  SysUtils;

type
  TPatchHistoryItem = record
    Id: Int64;
    GameId: UTF8String;
    InstalledVersion: UTF8String;
    InstalledAt: UTF8String;
    BackupDir: UTF8String;
    Status: UTF8String;
    Message: UTF8String;
  end;
  TPatchHistoryArray = array of TPatchHistoryItem;

  TCachedGameMeta = record
    GameId: UTF8String;
    Slug: UTF8String;
    Title: UTF8String;
    EngineProfileId: UTF8String;
    PatchSubpathOverride: UTF8String;
    BackupSubpathOverride: UTF8String;
    GameExePath: UTF8String;
  end;

  TGhStorage = class
  private
    FAppDataDir: UTF8String;
    FUsingSqlite: Boolean;
    FForceJsonFallback: Boolean;
    FDbPath: UTF8String;
    FJsonPath: UTF8String;
    FLibHandle: THandle;
    FDb: Pointer;

    function TryLoadSqlite(out ErrMsg: UTF8String): Boolean;
    function SqlExec(const Sql: UTF8String; out ErrMsg: UTF8String): Boolean;
    function LoadJsonState(out ErrMsg: UTF8String): Pointer; // returns TJSONObject
    function SaveJsonState(RootObj: Pointer; out ErrMsg: UTF8String): Boolean;
  public
    constructor Create(const AppDataDir: UTF8String; ForceJsonFallback: Boolean = False);
    destructor Destroy; override;

    function Open(out ErrMsg: UTF8String): Boolean;
    procedure Close;

    property UsingSqlite: Boolean read FUsingSqlite;
    property DbPath: UTF8String read FDbPath;

    function WritePatchHistory(
      const GameId, Version, BackupDir, Status, Msg: UTF8String;
      out ErrMsg: UTF8String
    ): Boolean;

    function GetPatchHistory(
      const FilterGameId: UTF8String;
      out Items: TPatchHistoryArray;
      out ErrMsg: UTF8String
    ): Boolean;

    function GetLatestSuccessfulInstall(
      const GameId: UTF8String;
      out Found: Boolean;
      out InstalledVersion, BackupDir: UTF8String;
      out ErrMsg: UTF8String
    ): Boolean;

    function SetGameDir(const GameId, GameDir: UTF8String; out ErrMsg: UTF8String): Boolean;
    function GetGameDir(const GameId: UTF8String; out Found: Boolean; out GameDir: UTF8String; out ErrMsg: UTF8String): Boolean;

    function SaveCachedGameMeta(const Meta: TCachedGameMeta; out ErrMsg: UTF8String): Boolean;
    function LoadCachedGameMeta(const GameId: UTF8String; out Found: Boolean; out Meta: TCachedGameMeta; out ErrMsg: UTF8String): Boolean;

    function SetUiState(const Key, Value: UTF8String; out ErrMsg: UTF8String): Boolean;
    function GetUiState(const Key: UTF8String; out Found: Boolean; out Value: UTF8String; out ErrMsg: UTF8String): Boolean;
  end;

implementation

uses
  Windows, fpjson, jsonparser, gh_winfs;

const
  SQLITE_OK = 0;
  SQLITE_ROW = 100;
  SQLITE_DONE = 101;
  SQLITE_TRANSIENT = Pointer(-1);
  GH_LOAD_WITH_ALTERED_SEARCH_PATH = $00000008;
  GH_LOAD_LIBRARY_SEARCH_SYSTEM32  = $00000800;

type
  TSqliteOpen = function(filename: PAnsiChar; out ppDb: Pointer): Integer; cdecl;
  TSqliteClose = function(db: Pointer): Integer; cdecl;
  TSqliteExec = function(db: Pointer; sql: PAnsiChar; cb: Pointer; arg: Pointer; errmsg: PPAnsiChar): Integer; cdecl;
  TSqliteFree = procedure(p: Pointer); cdecl;
  TSqlitePrepareV2 = function(db: Pointer; zSql: PAnsiChar; nByte: Integer; out ppStmt: Pointer; pzTail: PPAnsiChar): Integer; cdecl;
  TSqliteStep = function(stmt: Pointer): Integer; cdecl;
  TSqliteFinalize = function(stmt: Pointer): Integer; cdecl;
  TSqliteBindText = function(stmt: Pointer; idx: Integer; txt: PAnsiChar; n: Integer; dtor: Pointer): Integer; cdecl;
  TSqliteColumnInt64 = function(stmt: Pointer; col: Integer): Int64; cdecl;
  TSqliteColumnText = function(stmt: Pointer; col: Integer): PAnsiChar; cdecl;
  TSqliteErrMsg = function(db: Pointer): PAnsiChar; cdecl;

var
  fn_sqlite3_open: TSqliteOpen = nil;
  fn_sqlite3_close: TSqliteClose = nil;
  fn_sqlite3_exec: TSqliteExec = nil;
  fn_sqlite3_free: TSqliteFree = nil;
  fn_sqlite3_prepare_v2: TSqlitePrepareV2 = nil;
  fn_sqlite3_step: TSqliteStep = nil;
  fn_sqlite3_finalize: TSqliteFinalize = nil;
  fn_sqlite3_bind_text: TSqliteBindText = nil;
  fn_sqlite3_column_int64: TSqliteColumnInt64 = nil;
  fn_sqlite3_column_text: TSqliteColumnText = nil;
  fn_sqlite3_errmsg: TSqliteErrMsg = nil;

{$IFDEF GH_STATIC_SQLITE}
function sqlite3_open(filename: PAnsiChar; out ppDb: Pointer): Integer; cdecl; external;
function sqlite3_close(db: Pointer): Integer; cdecl; external;
function sqlite3_exec(db: Pointer; sql: PAnsiChar; cb: Pointer; arg: Pointer; errmsg: PPAnsiChar): Integer; cdecl; external;
procedure sqlite3_free(p: Pointer); cdecl; external;
function sqlite3_prepare_v2(db: Pointer; zSql: PAnsiChar; nByte: Integer; out ppStmt: Pointer; pzTail: PPAnsiChar): Integer; cdecl; external;
function sqlite3_step(stmt: Pointer): Integer; cdecl; external;
function sqlite3_finalize(stmt: Pointer): Integer; cdecl; external;
function sqlite3_bind_text(stmt: Pointer; idx: Integer; txt: PAnsiChar; n: Integer; dtor: Pointer): Integer; cdecl; external;
function sqlite3_column_int64(stmt: Pointer; col: Integer): Int64; cdecl; external;
function sqlite3_column_text(stmt: Pointer; col: Integer): PAnsiChar; cdecl; external;
function sqlite3_errmsg(db: Pointer): PAnsiChar; cdecl; external;
{$ENDIF}

function ColUtf8(Stmt: Pointer; Col: Integer): UTF8String;
var
  P: PAnsiChar;
begin
  P := fn_sqlite3_column_text(Stmt, Col);
  if P = nil then Result := '' else Result := UTF8String(P);
end;

constructor TGhStorage.Create(const AppDataDir: UTF8String; ForceJsonFallback: Boolean);
begin
  inherited Create;
  FAppDataDir := AppDataDir;
  FForceJsonFallback := ForceJsonFallback;
  FDbPath := GhJoinPath(AppDataDir, 'launcher.db');
  FJsonPath := GhJoinPath(AppDataDir, 'launcher.state.json');
  FUsingSqlite := False;
  FLibHandle := 0;
  FDb := nil;
end;

destructor TGhStorage.Destroy;
begin
  Close;
  inherited Destroy;
end;

function TGhStorage.TryLoadSqlite(out ErrMsg: UTF8String): Boolean;
{$IFNDEF GH_STATIC_SQLITE}
  function TryLoadPath(const FullPathUtf8: UTF8String): THandle;
  var
    PathW: UnicodeString;
  begin
    Result := 0;
    if (FullPathUtf8 = '') or (not GhFileExists(FullPathUtf8)) then Exit;
    PathW := Utf8ToWide(FullPathUtf8);
    if PathW = '' then Exit;
    Result := LoadLibraryExW(PWideChar(PathW), 0, GH_LOAD_WITH_ALTERED_SEARCH_PATH);
  end;
var
  ExeDir, ModDir: UTF8String;
{$ENDIF}
begin
  ErrMsg := '';
  if FForceJsonFallback then
    Exit(False);

{$IFDEF GH_STATIC_SQLITE}
  FLibHandle := 0;
  fn_sqlite3_open := @sqlite3_open;
  fn_sqlite3_close := @sqlite3_close;
  fn_sqlite3_exec := @sqlite3_exec;
  fn_sqlite3_free := @sqlite3_free;
  fn_sqlite3_prepare_v2 := @sqlite3_prepare_v2;
  fn_sqlite3_step := @sqlite3_step;
  fn_sqlite3_finalize := @sqlite3_finalize;
  fn_sqlite3_bind_text := @sqlite3_bind_text;
  fn_sqlite3_column_int64 := @sqlite3_column_int64;
  fn_sqlite3_column_text := @sqlite3_column_text;
  fn_sqlite3_errmsg := @sqlite3_errmsg;
  Result := True;
{$ELSE}
  FLibHandle := 0;
  // 1. Explicitly load bundled sqlite3.dll beside the executable or core DLL only (never CWD or PATH).
  ExeDir := GhParentDir(GhGetExePath);
  if ExeDir <> '' then
    FLibHandle := TryLoadPath(GhJoinPath(ExeDir, 'sqlite3.dll'));

  if FLibHandle = 0 then
  begin
    ModDir := GhGetModuleDir;
    if (ModDir <> '') and (ModDir <> ExeDir) then
      FLibHandle := TryLoadPath(GhJoinPath(ModDir, 'sqlite3.dll'));
  end;

  // 2. Safe fallback strictly from Windows System32 (never untrusted CWD or PATH).
  if FLibHandle = 0 then
    FLibHandle := LoadLibraryExW('winsqlite3.dll', 0, GH_LOAD_LIBRARY_SEARCH_SYSTEM32);

  if FLibHandle = 0 then
    Exit(False);

  Pointer(fn_sqlite3_open) := GetProcAddress(FLibHandle, 'sqlite3_open');
  Pointer(fn_sqlite3_close) := GetProcAddress(FLibHandle, 'sqlite3_close');
  Pointer(fn_sqlite3_exec) := GetProcAddress(FLibHandle, 'sqlite3_exec');
  Pointer(fn_sqlite3_free) := GetProcAddress(FLibHandle, 'sqlite3_free');
  Pointer(fn_sqlite3_prepare_v2) := GetProcAddress(FLibHandle, 'sqlite3_prepare_v2');
  Pointer(fn_sqlite3_step) := GetProcAddress(FLibHandle, 'sqlite3_step');
  Pointer(fn_sqlite3_finalize) := GetProcAddress(FLibHandle, 'sqlite3_finalize');
  Pointer(fn_sqlite3_bind_text) := GetProcAddress(FLibHandle, 'sqlite3_bind_text');
  Pointer(fn_sqlite3_column_int64) := GetProcAddress(FLibHandle, 'sqlite3_column_int64');
  Pointer(fn_sqlite3_column_text) := GetProcAddress(FLibHandle, 'sqlite3_column_text');
  Pointer(fn_sqlite3_errmsg) := GetProcAddress(FLibHandle, 'sqlite3_errmsg');

  if (Pointer(fn_sqlite3_open) = nil) or (Pointer(fn_sqlite3_close) = nil) or
     (Pointer(fn_sqlite3_exec) = nil) or (Pointer(fn_sqlite3_prepare_v2) = nil) or
     (Pointer(fn_sqlite3_step) = nil) or (Pointer(fn_sqlite3_finalize) = nil) or
     (Pointer(fn_sqlite3_bind_text) = nil) or (Pointer(fn_sqlite3_column_int64) = nil) or
     (Pointer(fn_sqlite3_column_text) = nil) or (Pointer(fn_sqlite3_errmsg) = nil) then
  begin
    FreeLibrary(FLibHandle);
    FLibHandle := 0;
    Exit(False);
  end;
  Result := True;
{$ENDIF}
end;

function TGhStorage.SqlExec(const Sql: UTF8String; out ErrMsg: UTF8String): Boolean;
var
  ErrPtr: PAnsiChar;
  RC: Integer;
begin
  ErrMsg := '';
  ErrPtr := nil;
  RC := fn_sqlite3_exec(FDb, PAnsiChar(Sql), nil, nil, @ErrPtr);
  if RC <> SQLITE_OK then
  begin
    if ErrPtr <> nil then
    begin
      ErrMsg := UTF8String(ErrPtr);
      if Assigned(fn_sqlite3_free) then fn_sqlite3_free(ErrPtr);
    end
    else
      ErrMsg := 'SQLite error ' + IntToStr(RC);
    Exit(False);
  end;
  Result := True;
end;

function TGhStorage.Open(out ErrMsg: UTF8String): Boolean;
const
  SCHEMA_SQL =
    'CREATE TABLE IF NOT EXISTS patch_history (' +
    '  id INTEGER PRIMARY KEY AUTOINCREMENT,' +
    '  game_id TEXT NOT NULL,' +
    '  installed_version TEXT NOT NULL,' +
    '  installed_at TEXT NOT NULL,' +
    '  backup_dir TEXT NOT NULL,' +
    '  status TEXT NOT NULL,' +
    '  message TEXT NOT NULL' +
    ');' +
    'CREATE TABLE IF NOT EXISTS game_dirs (' +
    '  game_id TEXT PRIMARY KEY,' +
    '  game_dir TEXT NOT NULL,' +
    '  updated_at TEXT NOT NULL' +
    ');' +
    'CREATE TABLE IF NOT EXISTS game_meta_cache (' +
    '  game_id TEXT PRIMARY KEY,' +
    '  slug TEXT NOT NULL,' +
    '  title TEXT NOT NULL,' +
    '  engine_profile_id TEXT NOT NULL,' +
    '  patch_subpath_override TEXT NOT NULL,' +
    '  backup_subpath_override TEXT NOT NULL,' +
    '  game_exe_path TEXT NOT NULL,' +
    '  updated_at TEXT NOT NULL' +
    ');' +
    'CREATE TABLE IF NOT EXISTS ui_state (' +
    '  key TEXT PRIMARY KEY,' +
    '  value TEXT NOT NULL' +
    ');';
var
  RC: Integer;
  Root: TJSONObject;
begin
  ErrMsg := '';
  if not GhCreateDirTree(FAppDataDir, ErrMsg) then
    Exit(False);

  if TryLoadSqlite(ErrMsg) then
  begin
    RC := fn_sqlite3_open(PAnsiChar(FDbPath), FDb);
    if RC = SQLITE_OK then
    begin
      SqlExec('PRAGMA journal_mode=WAL; PRAGMA synchronous=NORMAL;', ErrMsg);
      ErrMsg := '';
      if SqlExec(SCHEMA_SQL, ErrMsg) then
      begin
        FUsingSqlite := True;
        Exit(True);
      end;
      fn_sqlite3_close(FDb);
      FDb := nil;
    end;
    if FLibHandle <> 0 then
    begin
      FreeLibrary(FLibHandle);
      FLibHandle := 0;
    end;
  end;

  // Transparent JSON fallback when winsqlite3.dll is absent or forced off
  FUsingSqlite := False;
  if not GhFileExists(FJsonPath) then
  begin
    Root := TJSONObject.Create;
    try
      Root.Add('nextHistoryId', Int64(1));
      Root.Add('patchHistory', TJSONArray.Create);
      Root.Add('gameDirs', TJSONObject.Create);
      Root.Add('gameMetaCache', TJSONObject.Create);
      Root.Add('uiState', TJSONObject.Create);
      if not SaveJsonState(Root, ErrMsg) then
        Exit(False);
    finally
      Root.Free;
    end;
  end;
  Result := True;
end;

procedure TGhStorage.Close;
begin
  if (FDb <> nil) and Assigned(fn_sqlite3_close) then
  begin
    fn_sqlite3_close(FDb);
    FDb := nil;
  end;
  if FLibHandle <> 0 then
  begin
    if FLibHandle <> 0 then
    begin
      FreeLibrary(FLibHandle);
      FLibHandle := 0;
    end;
  end;
  FUsingSqlite := False;
end;

function TGhStorage.LoadJsonState(out ErrMsg: UTF8String): Pointer;
var
  Bytes: TBytes;
  Txt: UTF8String;
  Parsed: TJSONData;
  Obj: TJSONObject;
begin
  ErrMsg := '';
  Result := nil;
  if not GhFileExists(FJsonPath) then
  begin
    Obj := TJSONObject.Create;
    Obj.Add('nextHistoryId', Int64(1));
    Obj.Add('patchHistory', TJSONArray.Create);
    Obj.Add('gameDirs', TJSONObject.Create);
    Obj.Add('gameMetaCache', TJSONObject.Create);
    Obj.Add('uiState', TJSONObject.Create);
    Exit(Obj);
  end;

  if not GhReadAllBytes(FJsonPath, Bytes, ErrMsg) then Exit(nil);
  SetLength(Txt, Length(Bytes));
  if Length(Bytes) > 0 then Move(Bytes[0], Txt[1], Length(Bytes));
  try
    Parsed := GetJSON(String(Txt));
    if (Parsed = nil) or (Parsed.JSONType <> jtObject) then
    begin
      Parsed.Free;
      ErrMsg := 'Invalid JSON state store';
      Exit(nil);
    end;
    Result := Parsed;
  except
    on E: Exception do
    begin
      ErrMsg := UTF8String(E.Message);
      Result := nil;
    end;
  end;
end;

function TGhStorage.SaveJsonState(RootObj: Pointer; out ErrMsg: UTF8String): Boolean;
var
  Txt: UTF8String;
  Bytes: TBytes;
  IsLocked: Boolean;
begin
  Txt := UTF8String(TJSONObject(RootObj).FormatJSON([], 2));
  SetLength(Bytes, Length(Txt));
  if Length(Txt) > 0 then Move(Txt[1], Bytes[0], Length(Txt));
  Result := GhWriteAllBytes(FJsonPath, Bytes, ErrMsg, IsLocked);
end;

function TGhStorage.WritePatchHistory(
  const GameId, Version, BackupDir, Status, Msg: UTF8String;
  out ErrMsg: UTF8String
): Boolean;
var
  Stmt: Pointer;
  NowStr: UTF8String;
  Root, ItemObj: TJSONObject;
  Arr: TJSONArray;
  NextId: Int64;
begin
  ErrMsg := '';
  NowStr := GhNowRfc3339;

  if FUsingSqlite then
  begin
    Stmt := nil;
    if fn_sqlite3_prepare_v2(
      FDb,
      'INSERT INTO patch_history (game_id, installed_version, installed_at, backup_dir, status, message) VALUES (?1, ?2, ?3, ?4, ?5, ?6)',
      -1, Stmt, nil
    ) <> SQLITE_OK then
    begin
      ErrMsg := UTF8String(fn_sqlite3_errmsg(FDb));
      Exit(False);
    end;
    try
      fn_sqlite3_bind_text(Stmt, 1, PAnsiChar(GameId), Length(GameId), SQLITE_TRANSIENT);
      fn_sqlite3_bind_text(Stmt, 2, PAnsiChar(Version), Length(Version), SQLITE_TRANSIENT);
      fn_sqlite3_bind_text(Stmt, 3, PAnsiChar(NowStr), Length(NowStr), SQLITE_TRANSIENT);
      fn_sqlite3_bind_text(Stmt, 4, PAnsiChar(BackupDir), Length(BackupDir), SQLITE_TRANSIENT);
      fn_sqlite3_bind_text(Stmt, 5, PAnsiChar(Status), Length(Status), SQLITE_TRANSIENT);
      fn_sqlite3_bind_text(Stmt, 6, PAnsiChar(Msg), Length(Msg), SQLITE_TRANSIENT);
      if fn_sqlite3_step(Stmt) <> SQLITE_DONE then
      begin
        ErrMsg := UTF8String(fn_sqlite3_errmsg(FDb));
        Exit(False);
      end;
      Result := True;
    finally
      fn_sqlite3_finalize(Stmt);
    end;
    Exit;
  end;

  Root := TJSONObject(LoadJsonState(ErrMsg));
  if Root = nil then Exit(False);
  try
    NextId := Root.Get('nextHistoryId', Int64(1));
    Root.Int64s['nextHistoryId'] := NextId + 1;
    Arr := Root.Find('patchHistory') as TJSONArray;
    if Arr = nil then
    begin
      Arr := TJSONArray.Create;
      Root.Add('patchHistory', Arr);
    end;
    ItemObj := TJSONObject.Create;
    ItemObj.Add('id', NextId);
    ItemObj.Add('gameId', String(GameId));
    ItemObj.Add('installedVersion', String(Version));
    ItemObj.Add('installedAt', String(NowStr));
    ItemObj.Add('backupDir', String(BackupDir));
    ItemObj.Add('status', String(Status));
    ItemObj.Add('message', String(Msg));
    Arr.Add(ItemObj);
    Result := SaveJsonState(Root, ErrMsg);
  finally
    Root.Free;
  end;
end;

function TGhStorage.GetPatchHistory(
  const FilterGameId: UTF8String;
  out Items: TPatchHistoryArray;
  out ErrMsg: UTF8String
): Boolean;
var
  Stmt: Pointer;
  Sql: UTF8String;
  N, I: SizeInt;
  Root, Obj: TJSONObject;
  Arr: TJSONArray;
  Gid: UTF8String;
begin
  SetLength(Items, 0);
  ErrMsg := '';

  if FUsingSqlite then
  begin
    if FilterGameId <> '' then
      Sql := 'SELECT id, CAST(game_id AS TEXT), installed_version, installed_at, backup_dir, status, message ' +
             'FROM patch_history WHERE game_id = ?1 ORDER BY installed_at DESC, id DESC'
    else
      Sql := 'SELECT id, CAST(game_id AS TEXT), installed_version, installed_at, backup_dir, status, message ' +
             'FROM patch_history ORDER BY installed_at DESC, id DESC';

    Stmt := nil;
    if fn_sqlite3_prepare_v2(FDb, PAnsiChar(Sql), -1, Stmt, nil) <> SQLITE_OK then
    begin
      ErrMsg := UTF8String(fn_sqlite3_errmsg(FDb));
      Exit(False);
    end;
    try
      if FilterGameId <> '' then
        fn_sqlite3_bind_text(Stmt, 1, PAnsiChar(FilterGameId), Length(FilterGameId), SQLITE_TRANSIENT);
      while fn_sqlite3_step(Stmt) = SQLITE_ROW do
      begin
        N := Length(Items);
        SetLength(Items, N + 1);
        Items[N].Id := fn_sqlite3_column_int64(Stmt, 0);
        Items[N].GameId := ColUtf8(Stmt, 1);
        Items[N].InstalledVersion := ColUtf8(Stmt, 2);
        Items[N].InstalledAt := ColUtf8(Stmt, 3);
        Items[N].BackupDir := ColUtf8(Stmt, 4);
        Items[N].Status := ColUtf8(Stmt, 5);
        Items[N].Message := ColUtf8(Stmt, 6);
      end;
      Result := True;
    finally
      fn_sqlite3_finalize(Stmt);
    end;
    Exit;
  end;

  Root := TJSONObject(LoadJsonState(ErrMsg));
  if Root = nil then Exit(False);
  try
    Arr := Root.Find('patchHistory') as TJSONArray;
    if Arr <> nil then
    begin
      for I := Arr.Count - 1 downto 0 do
      begin
        Obj := Arr.Objects[I];
        Gid := UTF8String(Obj.Get('gameId', ''));
        if (FilterGameId <> '') and (Gid <> FilterGameId) then
          Continue;
        N := Length(Items);
        SetLength(Items, N + 1);
        Items[N].Id := Obj.Get('id', Int64(0));
        Items[N].GameId := Gid;
        Items[N].InstalledVersion := UTF8String(Obj.Get('installedVersion', ''));
        Items[N].InstalledAt := UTF8String(Obj.Get('installedAt', ''));
        Items[N].BackupDir := UTF8String(Obj.Get('backupDir', ''));
        Items[N].Status := UTF8String(Obj.Get('status', ''));
        Items[N].Message := UTF8String(Obj.Get('message', ''));
      end;
    end;
    Result := True;
  finally
    Root.Free;
  end;
end;

function TGhStorage.GetLatestSuccessfulInstall(
  const GameId: UTF8String;
  out Found: Boolean;
  out InstalledVersion, BackupDir: UTF8String;
  out ErrMsg: UTF8String
): Boolean;
var
  Items: TPatchHistoryArray;
  I: SizeInt;
begin
  Found := False;
  InstalledVersion := '';
  BackupDir := '';
  if not GetPatchHistory(GameId, Items, ErrMsg) then
    Exit(False);
  for I := 0 to High(Items) do
  begin
    if LowerCase(Items[I].Status) = 'success' then
    begin
      Found := True;
      InstalledVersion := Items[I].InstalledVersion;
      BackupDir := Items[I].BackupDir;
      Exit(True);
    end;
  end;
  Result := True;
end;

function TGhStorage.SetGameDir(const GameId, GameDir: UTF8String; out ErrMsg: UTF8String): Boolean;
var
  Stmt: Pointer;
  NowStr: UTF8String;
  Root, MapObj: TJSONObject;
begin
  ErrMsg := '';
  NowStr := GhNowRfc3339;

  if FUsingSqlite then
  begin
    Stmt := nil;
    if fn_sqlite3_prepare_v2(
      FDb,
      'INSERT OR REPLACE INTO game_dirs (game_id, game_dir, updated_at) VALUES (?1, ?2, ?3)',
      -1, Stmt, nil
    ) <> SQLITE_OK then
    begin
      ErrMsg := UTF8String(fn_sqlite3_errmsg(FDb));
      Exit(False);
    end;
    try
      fn_sqlite3_bind_text(Stmt, 1, PAnsiChar(GameId), Length(GameId), SQLITE_TRANSIENT);
      fn_sqlite3_bind_text(Stmt, 2, PAnsiChar(GameDir), Length(GameDir), SQLITE_TRANSIENT);
      fn_sqlite3_bind_text(Stmt, 3, PAnsiChar(NowStr), Length(NowStr), SQLITE_TRANSIENT);
      if fn_sqlite3_step(Stmt) <> SQLITE_DONE then
      begin
        ErrMsg := UTF8String(fn_sqlite3_errmsg(FDb));
        Exit(False);
      end;
      Result := True;
    finally
      fn_sqlite3_finalize(Stmt);
    end;
    Exit;
  end;

  Root := TJSONObject(LoadJsonState(ErrMsg));
  if Root = nil then Exit(False);
  try
    MapObj := Root.Find('gameDirs') as TJSONObject;
    if MapObj = nil then
    begin
      MapObj := TJSONObject.Create;
      Root.Add('gameDirs', MapObj);
    end;
    MapObj.Strings[String(GameId)] := String(GameDir);
    Result := SaveJsonState(Root, ErrMsg);
  finally
    Root.Free;
  end;
end;

function TGhStorage.GetGameDir(const GameId: UTF8String; out Found: Boolean; out GameDir: UTF8String; out ErrMsg: UTF8String): Boolean;
var
  Stmt: Pointer;
  Root, MapObj: TJSONObject;
  Item: TJSONData;
begin
  Found := False;
  GameDir := '';
  ErrMsg := '';

  if FUsingSqlite then
  begin
    Stmt := nil;
    if fn_sqlite3_prepare_v2(FDb, 'SELECT game_dir FROM game_dirs WHERE game_id = ?1', -1, Stmt, nil) <> SQLITE_OK then
    begin
      ErrMsg := UTF8String(fn_sqlite3_errmsg(FDb));
      Exit(False);
    end;
    try
      fn_sqlite3_bind_text(Stmt, 1, PAnsiChar(GameId), Length(GameId), SQLITE_TRANSIENT);
      if fn_sqlite3_step(Stmt) = SQLITE_ROW then
      begin
        Found := True;
        GameDir := ColUtf8(Stmt, 0);
      end;
      Result := True;
    finally
      fn_sqlite3_finalize(Stmt);
    end;
    Exit;
  end;

  Root := TJSONObject(LoadJsonState(ErrMsg));
  if Root = nil then Exit(False);
  try
    MapObj := Root.Find('gameDirs') as TJSONObject;
    if MapObj <> nil then
    begin
      Item := MapObj.Find(String(GameId));
      if (Item <> nil) and (Item.JSONType = jtString) then
      begin
        Found := True;
        GameDir := UTF8String(Item.AsString);
      end;
    end;
    Result := True;
  finally
    Root.Free;
  end;
end;

function TGhStorage.SaveCachedGameMeta(const Meta: TCachedGameMeta; out ErrMsg: UTF8String): Boolean;
var
  Stmt: Pointer;
  NowStr: UTF8String;
  Root, MapObj, Entry: TJSONObject;
begin
  ErrMsg := '';
  NowStr := GhNowRfc3339;

  if FUsingSqlite then
  begin
    Stmt := nil;
    if fn_sqlite3_prepare_v2(
      FDb,
      'INSERT OR REPLACE INTO game_meta_cache (game_id, slug, title, engine_profile_id, patch_subpath_override, backup_subpath_override, game_exe_path, updated_at) ' +
      'VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)',
      -1, Stmt, nil
    ) <> SQLITE_OK then
    begin
      ErrMsg := UTF8String(fn_sqlite3_errmsg(FDb));
      Exit(False);
    end;
    try
      fn_sqlite3_bind_text(Stmt, 1, PAnsiChar(Meta.GameId), Length(Meta.GameId), SQLITE_TRANSIENT);
      fn_sqlite3_bind_text(Stmt, 2, PAnsiChar(Meta.Slug), Length(Meta.Slug), SQLITE_TRANSIENT);
      fn_sqlite3_bind_text(Stmt, 3, PAnsiChar(Meta.Title), Length(Meta.Title), SQLITE_TRANSIENT);
      fn_sqlite3_bind_text(Stmt, 4, PAnsiChar(Meta.EngineProfileId), Length(Meta.EngineProfileId), SQLITE_TRANSIENT);
      fn_sqlite3_bind_text(Stmt, 5, PAnsiChar(Meta.PatchSubpathOverride), Length(Meta.PatchSubpathOverride), SQLITE_TRANSIENT);
      fn_sqlite3_bind_text(Stmt, 6, PAnsiChar(Meta.BackupSubpathOverride), Length(Meta.BackupSubpathOverride), SQLITE_TRANSIENT);
      fn_sqlite3_bind_text(Stmt, 7, PAnsiChar(Meta.GameExePath), Length(Meta.GameExePath), SQLITE_TRANSIENT);
      fn_sqlite3_bind_text(Stmt, 8, PAnsiChar(NowStr), Length(NowStr), SQLITE_TRANSIENT);
      if fn_sqlite3_step(Stmt) <> SQLITE_DONE then
      begin
        ErrMsg := UTF8String(fn_sqlite3_errmsg(FDb));
        Exit(False);
      end;
      Result := True;
    finally
      fn_sqlite3_finalize(Stmt);
    end;
    Exit;
  end;

  Root := TJSONObject(LoadJsonState(ErrMsg));
  if Root = nil then Exit(False);
  try
    MapObj := Root.Find('gameMetaCache') as TJSONObject;
    if MapObj = nil then
    begin
      MapObj := TJSONObject.Create;
      Root.Add('gameMetaCache', MapObj);
    end;
    if MapObj.Find(String(Meta.GameId)) <> nil then
      MapObj.Delete(String(Meta.GameId));
    Entry := TJSONObject.Create;
    Entry.Add('slug', String(Meta.Slug));
    Entry.Add('title', String(Meta.Title));
    Entry.Add('engineProfileId', String(Meta.EngineProfileId));
    Entry.Add('patchSubpathOverride', String(Meta.PatchSubpathOverride));
    Entry.Add('backupSubpathOverride', String(Meta.BackupSubpathOverride));
    Entry.Add('gameExePath', String(Meta.GameExePath));
    MapObj.Add(String(Meta.GameId), Entry);
    Result := SaveJsonState(Root, ErrMsg);
  finally
    Root.Free;
  end;
end;

function TGhStorage.LoadCachedGameMeta(const GameId: UTF8String; out Found: Boolean; out Meta: TCachedGameMeta; out ErrMsg: UTF8String): Boolean;
var
  Stmt: Pointer;
  Root, MapObj, Entry: TJSONObject;
begin
  Found := False;
  FillChar(Meta, SizeOf(Meta), 0);
  ErrMsg := '';

  if FUsingSqlite then
  begin
    Stmt := nil;
    if fn_sqlite3_prepare_v2(
      FDb,
      'SELECT game_id, slug, title, engine_profile_id, patch_subpath_override, backup_subpath_override, game_exe_path FROM game_meta_cache WHERE game_id = ?1',
      -1, Stmt, nil
    ) <> SQLITE_OK then
    begin
      ErrMsg := UTF8String(fn_sqlite3_errmsg(FDb));
      Exit(False);
    end;
    try
      fn_sqlite3_bind_text(Stmt, 1, PAnsiChar(GameId), Length(GameId), SQLITE_TRANSIENT);
      if fn_sqlite3_step(Stmt) = SQLITE_ROW then
      begin
        Found := True;
        Meta.GameId := ColUtf8(Stmt, 0);
        Meta.Slug := ColUtf8(Stmt, 1);
        Meta.Title := ColUtf8(Stmt, 2);
        Meta.EngineProfileId := ColUtf8(Stmt, 3);
        Meta.PatchSubpathOverride := ColUtf8(Stmt, 4);
        Meta.BackupSubpathOverride := ColUtf8(Stmt, 5);
        Meta.GameExePath := ColUtf8(Stmt, 6);
      end;
      Result := True;
    finally
      fn_sqlite3_finalize(Stmt);
    end;
    Exit;
  end;

  Root := TJSONObject(LoadJsonState(ErrMsg));
  if Root = nil then Exit(False);
  try
    MapObj := Root.Find('gameMetaCache') as TJSONObject;
    if MapObj <> nil then
    begin
      Entry := MapObj.Find(String(GameId)) as TJSONObject;
      if Entry <> nil then
      begin
        Found := True;
        Meta.GameId := GameId;
        Meta.Slug := UTF8String(Entry.Get('slug', ''));
        Meta.Title := UTF8String(Entry.Get('title', ''));
        Meta.EngineProfileId := UTF8String(Entry.Get('engineProfileId', ''));
        Meta.PatchSubpathOverride := UTF8String(Entry.Get('patchSubpathOverride', ''));
        Meta.BackupSubpathOverride := UTF8String(Entry.Get('backupSubpathOverride', ''));
        Meta.GameExePath := UTF8String(Entry.Get('gameExePath', ''));
      end;
    end;
    Result := True;
  finally
    Root.Free;
  end;
end;

function TGhStorage.SetUiState(const Key, Value: UTF8String; out ErrMsg: UTF8String): Boolean;
var
  Stmt: Pointer;
  Root, MapObj: TJSONObject;
begin
  ErrMsg := '';
  if FUsingSqlite then
  begin
    Stmt := nil;
    if fn_sqlite3_prepare_v2(FDb, 'INSERT OR REPLACE INTO ui_state (key, value) VALUES (?1, ?2)', -1, Stmt, nil) <> SQLITE_OK then
    begin
      ErrMsg := UTF8String(fn_sqlite3_errmsg(FDb));
      Exit(False);
    end;
    try
      fn_sqlite3_bind_text(Stmt, 1, PAnsiChar(Key), Length(Key), SQLITE_TRANSIENT);
      fn_sqlite3_bind_text(Stmt, 2, PAnsiChar(Value), Length(Value), SQLITE_TRANSIENT);
      if fn_sqlite3_step(Stmt) <> SQLITE_DONE then
      begin
        ErrMsg := UTF8String(fn_sqlite3_errmsg(FDb));
        Exit(False);
      end;
      Result := True;
    finally
      fn_sqlite3_finalize(Stmt);
    end;
    Exit;
  end;

  Root := TJSONObject(LoadJsonState(ErrMsg));
  if Root = nil then Exit(False);
  try
    MapObj := Root.Find('uiState') as TJSONObject;
    if MapObj = nil then
    begin
      MapObj := TJSONObject.Create;
      Root.Add('uiState', MapObj);
    end;
    MapObj.Strings[String(Key)] := String(Value);
    Result := SaveJsonState(Root, ErrMsg);
  finally
    Root.Free;
  end;
end;

function TGhStorage.GetUiState(const Key: UTF8String; out Found: Boolean; out Value: UTF8String; out ErrMsg: UTF8String): Boolean;
var
  Stmt: Pointer;
  Root, MapObj: TJSONObject;
  Item: TJSONData;
begin
  Found := False;
  Value := '';
  ErrMsg := '';
  if FUsingSqlite then
  begin
    Stmt := nil;
    if fn_sqlite3_prepare_v2(FDb, 'SELECT value FROM ui_state WHERE key = ?1', -1, Stmt, nil) <> SQLITE_OK then
    begin
      ErrMsg := UTF8String(fn_sqlite3_errmsg(FDb));
      Exit(False);
    end;
    try
      fn_sqlite3_bind_text(Stmt, 1, PAnsiChar(Key), Length(Key), SQLITE_TRANSIENT);
      if fn_sqlite3_step(Stmt) = SQLITE_ROW then
      begin
        Found := True;
        Value := ColUtf8(Stmt, 0);
      end;
      Result := True;
    finally
      fn_sqlite3_finalize(Stmt);
    end;
    Exit;
  end;

  Root := TJSONObject(LoadJsonState(ErrMsg));
  if Root = nil then Exit(False);
  try
    MapObj := Root.Find('uiState') as TJSONObject;
    if MapObj <> nil then
    begin
      Item := MapObj.Find(String(Key));
      if (Item <> nil) and (Item.JSONType = jtString) then
      begin
        Found := True;
        Value := UTF8String(Item.AsString);
      end;
    end;
    Result := True;
  finally
    Root.Free;
  end;
end;

end.

unit gh_core_api;

{$mode objfpc}{$H+}

interface

uses
  gh_zip,
  gh_patch;

function gh_core_abi_version: UInt32; cdecl;
function gh_core_version_string: PAnsiChar; cdecl;
function gh_core_ping(a, b: Int32): Int32; cdecl;
procedure gh_core_free_string(ptr: PAnsiChar); cdecl;

function gh_core_init(
  app_data_override_utf8: PAnsiChar;
  bundled_config_utf8: PAnsiChar;
  force_json_fallback: Int32;
  out_err: PPAnsiChar
): Int32; cdecl;
procedure gh_core_shutdown; cdecl;
procedure gh_core_thread_attach; cdecl;
procedure gh_core_thread_detach; cdecl;
procedure gh_core_set_runtime_mode(is_portable: Int32); cdecl;
procedure gh_core_set_embedded_defaults(
  embedded_config_json_utf8: PAnsiChar;
  api_base_url_utf8: PAnsiChar;
  api_secret_utf8: PAnsiChar
); cdecl;
function gh_core_is_portable: Int32; cdecl;
function gh_core_storage_uses_sqlite: Int32; cdecl;

function gh_core_validate_subpath(
  input_utf8: PAnsiChar;
  out_buf: PAnsiChar;
  out_cap: SizeUInt
): Int32; cdecl;

function gh_core_get_games_json(out_json, out_err: PPAnsiChar): Int32; cdecl;
function gh_core_get_game_versions_json(game_slug_utf8: PAnsiChar; out_json, out_err: PPAnsiChar): Int32; cdecl;
function gh_core_get_patch_history_json(game_id_utf8: PAnsiChar; out_json, out_err: PPAnsiChar): Int32; cdecl;
function gh_core_set_game_dir(game_id_utf8, game_dir_utf8: PAnsiChar; out_err: PPAnsiChar): Int32; cdecl;
function gh_core_get_game_dir(game_id_utf8: PAnsiChar; out_dir, out_err: PPAnsiChar): Int32; cdecl;
function gh_core_set_ui_state(key_utf8, val_utf8: PAnsiChar; out_err: PPAnsiChar): Int32; cdecl;
function gh_core_get_ui_state(key_utf8: PAnsiChar; out_val, out_err: PPAnsiChar): Int32; cdecl;
function gh_core_preview_patch_targets_json(game_id_utf8, game_exe_utf8: PAnsiChar; out_json, out_err: PPAnsiChar): Int32; cdecl;

function gh_core_install_patch_json(
  game_id_utf8, game_exe_utf8: PAnsiChar;
  cancel_flag: TGhCancelFlag;
  progress_cb: TGhProgressCallback;
  user_data: Pointer;
  out_json, out_err: PPAnsiChar
): Int32; cdecl;

function gh_core_uninstall_patch_json(
  game_id_utf8, game_exe_utf8: PAnsiChar;
  cancel_flag: TGhCancelFlag;
  progress_cb: TGhProgressCallback;
  user_data: Pointer;
  out_json, out_err: PPAnsiChar
): Int32; cdecl;

function gh_core_run_game(game_id_utf8: PAnsiChar; out_err: PPAnsiChar): Int32; cdecl;
function gh_core_run_steam(steam_id_utf8: PAnsiChar; out_err: PPAnsiChar): Int32; cdecl;
function gh_core_get_portable_update_info_json(current_ver_utf8: PAnsiChar; out_json, out_err: PPAnsiChar): Int32; cdecl;
function gh_core_install_portable_update_json(
  current_ver_utf8: PAnsiChar;
  cancel_flag: TGhCancelFlag;
  out_json, out_err: PPAnsiChar
): Int32; cdecl;
function gh_core_fetch_cover_file(
  url_utf8: PAnsiChar;
  out_path, out_err: PPAnsiChar
): Int32; cdecl;
function gh_core_get_release_url(
  out_url, out_err: PPAnsiChar
): Int32; cdecl;

implementation

uses
  SysUtils,
  fpjson,
  gh_winfs,
  gh_abi,
  gh_crypto,
  gh_config,
  gh_storage,
  gh_api,
  gh_launch;

const
  CORE_VERSION_STR: PAnsiChar = 'GekkaHimaCore/0.2.0-fpc3.2.4';

var
  GInitialized: Boolean = False;
  GAppDataDir: UTF8String = '';
  GBundledConfigPath: UTF8String = '';
  GStorage: TGhStorage = nil;

function CStrToUtf8(P: PAnsiChar): UTF8String; inline;
begin
  if P = nil then Result := '' else Result := UTF8String(P);
end;

procedure SetOutStr(OutPtr: PPAnsiChar; const Val: UTF8String);
begin
  if OutPtr <> nil then
    OutPtr^ := GhAllocUtf8(Val);
end;

function EnsureCoreReady(out ErrMsg: UTF8String): Boolean;
begin
  ErrMsg := '';
  if GInitialized and (GStorage <> nil) then Exit(True);
  GAppDataDir := GhGetAppDataDir;
  if GBundledConfigPath = '' then
    GBundledConfigPath := GhJoinPath(GhJoinPath(GhParentDir(GhGetExePath), 'config'), 'launcher.config.json');
  GStorage := TGhStorage.Create(GAppDataDir, False);
  if not GStorage.Open(ErrMsg) then
  begin
    FreeAndNil(GStorage);
    Exit(False);
  end;
  GInitialized := True;
  Result := True;
end;

function LoadCurrentConfig(out Cfg: TLauncherConfig; out ErrMsg: UTF8String): Boolean;
begin
  if not EnsureCoreReady(ErrMsg) then Exit(False);
  Result := GhEnsureAndLoadLauncherConfig(GAppDataDir, GBundledConfigPath, Cfg, ErrMsg);
end;

function HistoryToJson(const Items: TPatchHistoryArray): UTF8String;
var
  Arr: TJSONArray;
  Obj: TJSONObject;
  I: SizeInt;
begin
  Arr := TJSONArray.Create;
  try
    for I := 0 to High(Items) do
    begin
      Obj := TJSONObject.Create;
      Obj.Add('id', Items[I].Id);
      Obj.Add('gameId', String(Items[I].GameId));
      Obj.Add('installedVersion', String(Items[I].InstalledVersion));
      Obj.Add('installedAt', String(Items[I].InstalledAt));
      Obj.Add('backupDir', String(Items[I].BackupDir));
      Obj.Add('status', String(Items[I].Status));
      Obj.Add('message', String(Items[I].Message));
      Arr.Add(Obj);
    end;
    Result := UTF8String(Arr.AsJSON);
  finally
    Arr.Free;
  end;
end;

function gh_core_abi_version: UInt32; cdecl; {$IFDEF GH_STATIC_CORE}public name 'gh_core_abi_version';{$ENDIF}
begin
  Result := GH_ABI_VER;
end;

function gh_core_version_string: PAnsiChar; cdecl; {$IFDEF GH_STATIC_CORE}public name 'gh_core_version_string';{$ENDIF}
begin
  Result := CORE_VERSION_STR;
end;

function gh_core_ping(a, b: Int32): Int32; cdecl; {$IFDEF GH_STATIC_CORE}public name 'gh_core_ping';{$ENDIF}
begin
  Result := a + b;
end;

procedure gh_core_free_string(ptr: PAnsiChar); cdecl; {$IFDEF GH_STATIC_CORE}public name 'gh_core_free_string';{$ENDIF}
begin
  if ptr <> nil then
    FreeMem(ptr);
end;

function gh_core_init(
  app_data_override_utf8: PAnsiChar;
  bundled_config_utf8: PAnsiChar;
  force_json_fallback: Int32;
  out_err: PPAnsiChar
): Int32; cdecl; {$IFDEF GH_STATIC_CORE}public name 'gh_core_init';{$ENDIF}
var
  ErrMsg: UTF8String;
  Cfg: TLauncherConfig;
begin
  try
    if out_err <> nil then out_err^ := nil;
    if GStorage <> nil then FreeAndNil(GStorage);
    GInitialized := False;

    GAppDataDir := Trim(CStrToUtf8(app_data_override_utf8));
    if GAppDataDir = '' then GAppDataDir := GhGetAppDataDir;

    GBundledConfigPath := Trim(CStrToUtf8(bundled_config_utf8));
    if GBundledConfigPath = '' then
      GBundledConfigPath := GhJoinPath(GhJoinPath(GhParentDir(GhGetExePath), 'config'), 'launcher.config.json');

    GStorage := TGhStorage.Create(GAppDataDir, force_json_fallback <> 0);
    if not GStorage.Open(ErrMsg) then
    begin
      FreeAndNil(GStorage);
      SetOutStr(out_err, ErrMsg);
      Exit(GH_ERR_IO);
    end;
    GInitialized := True;

    if not GhEnsureAndLoadLauncherConfig(GAppDataDir, GBundledConfigPath, Cfg, ErrMsg) then
    begin
      SetOutStr(out_err, ErrMsg);
      Exit(GH_ERR_JSON);
    end;
    Result := GH_OK;
  except
    on E: Exception do
    begin
      SetOutStr(out_err, UTF8String(E.Message));
      Result := GH_ERR_IO;
    end;
  end;
end;

procedure gh_core_shutdown; cdecl; {$IFDEF GH_STATIC_CORE}public name 'gh_core_shutdown';{$ENDIF}
begin
  try
    if GStorage <> nil then
      FreeAndNil(GStorage);
    GInitialized := False;
  except
  end;
end;

procedure gh_core_thread_attach; cdecl; {$IFDEF GH_STATIC_CORE}public name 'gh_core_thread_attach';{$ENDIF}
begin
  {$IFDEF GH_STATIC_CORE}
  InitThread(1024 * 1024);
  {$ENDIF}
end;

procedure gh_core_thread_detach; cdecl; {$IFDEF GH_STATIC_CORE}public name 'gh_core_thread_detach';{$ENDIF}
begin
  {$IFDEF GH_STATIC_CORE}
  DoneThread;
  {$ENDIF}
end;

procedure gh_core_set_runtime_mode(is_portable: Int32); cdecl; {$IFDEF GH_STATIC_CORE}public name 'gh_core_set_runtime_mode';{$ENDIF}
begin
  GhSetRuntimePortableMode(is_portable <> 0);
end;

procedure gh_core_set_embedded_defaults(
  embedded_config_json_utf8: PAnsiChar;
  api_base_url_utf8: PAnsiChar;
  api_secret_utf8: PAnsiChar
); cdecl; {$IFDEF GH_STATIC_CORE}public name 'gh_core_set_embedded_defaults';{$ENDIF}
begin
  try
    GhSetEmbeddedDefaults(
      CStrToUtf8(embedded_config_json_utf8),
      CStrToUtf8(api_base_url_utf8),
      CStrToUtf8(api_secret_utf8)
    );
  except
  end;
end;

function gh_core_is_portable: Int32; cdecl; {$IFDEF GH_STATIC_CORE}public name 'gh_core_is_portable';{$ENDIF}
begin
  try
    if GhIsPortableRuntime then Result := 1 else Result := 0;
  except
    Result := 0;
  end;
end;

function gh_core_storage_uses_sqlite: Int32; cdecl; {$IFDEF GH_STATIC_CORE}public name 'gh_core_storage_uses_sqlite';{$ENDIF}
begin
  if (GStorage <> nil) and GStorage.UsingSqlite then Result := 1 else Result := 0;
end;

function gh_core_validate_subpath(
  input_utf8: PAnsiChar;
  out_buf: PAnsiChar;
  out_cap: SizeUInt
): Int32; cdecl; {$IFDEF GH_STATIC_CORE}public name 'gh_core_validate_subpath';{$ENDIF}
var
  InputStr, Normalized: UTF8String;
  ErrCode: Int32;
  Needed: SizeUInt;
begin
  if input_utf8 = nil then Exit(GH_ERR_INVALID_ARG);
  InputStr := UTF8String(input_utf8);
  Normalized := GhValidateSubpath(InputStr, ErrCode);
  if ErrCode <> GH_OK then Exit(ErrCode);
  Needed := SizeUInt(Length(Normalized)) + 1;
  if (out_buf = nil) or (out_cap < Needed) then Exit(GH_ERR_BUFFER_TOO_SMALL);
  if Length(Normalized) > 0 then Move(Normalized[1], out_buf^, Length(Normalized));
  out_buf[Length(Normalized)] := #0;
  Result := GH_OK;
end;

function gh_core_get_games_json(out_json, out_err: PPAnsiChar): Int32; cdecl; {$IFDEF GH_STATIC_CORE}public name 'gh_core_get_games_json';{$ENDIF}
var
  Cfg: TLauncherConfig;
  Games: TClientGameArray;
  ErrMsg: UTF8String;
begin
  try
    if out_json <> nil then out_json^ := nil;
    if out_err <> nil then out_err^ := nil;
    if not LoadCurrentConfig(Cfg, ErrMsg) then begin SetOutStr(out_err, ErrMsg); Exit(GH_ERR_IO); end;
    if not GhApiListGames(Cfg, Games, ErrMsg) then begin SetOutStr(out_err, ErrMsg); Exit(GH_ERR_NETWORK); end;
    SetOutStr(out_json, GhClientGamesToJson(Games));
    Result := GH_OK;
  except
    on E: Exception do begin SetOutStr(out_err, UTF8String(E.Message)); Result := GH_ERR_NETWORK; end;
  end;
end;

function gh_core_get_game_versions_json(game_slug_utf8: PAnsiChar; out_json, out_err: PPAnsiChar): Int32; cdecl; {$IFDEF GH_STATIC_CORE}public name 'gh_core_get_game_versions_json';{$ENDIF}
var
  Cfg: TLauncherConfig;
  Versions: TGameVersionArray;
  ErrMsg: UTF8String;
begin
  try
    if out_json <> nil then out_json^ := nil;
    if out_err <> nil then out_err^ := nil;
    if game_slug_utf8 = nil then Exit(GH_ERR_INVALID_ARG);
    if not LoadCurrentConfig(Cfg, ErrMsg) then begin SetOutStr(out_err, ErrMsg); Exit(GH_ERR_IO); end;
    if not GhApiListGameVersions(Cfg, CStrToUtf8(game_slug_utf8), Versions, ErrMsg) then
    begin
      SetOutStr(out_err, ErrMsg);
      Exit(GH_ERR_NETWORK);
    end;
    SetOutStr(out_json, GhGameVersionsToJson(Versions));
    Result := GH_OK;
  except
    on E: Exception do begin SetOutStr(out_err, UTF8String(E.Message)); Result := GH_ERR_NETWORK; end;
  end;
end;

function gh_core_get_patch_history_json(game_id_utf8: PAnsiChar; out_json, out_err: PPAnsiChar): Int32; cdecl; {$IFDEF GH_STATIC_CORE}public name 'gh_core_get_patch_history_json';{$ENDIF}
var
  Items: TPatchHistoryArray;
  ErrMsg: UTF8String;
begin
  try
    if out_json <> nil then out_json^ := nil;
    if out_err <> nil then out_err^ := nil;
    if not EnsureCoreReady(ErrMsg) then begin SetOutStr(out_err, ErrMsg); Exit(GH_ERR_IO); end;
    if not GStorage.GetPatchHistory(CStrToUtf8(game_id_utf8), Items, ErrMsg) then
    begin
      SetOutStr(out_err, ErrMsg);
      Exit(GH_ERR_IO);
    end;
    SetOutStr(out_json, HistoryToJson(Items));
    Result := GH_OK;
  except
    on E: Exception do begin SetOutStr(out_err, UTF8String(E.Message)); Result := GH_ERR_IO; end;
  end;
end;

function gh_core_set_game_dir(game_id_utf8, game_dir_utf8: PAnsiChar; out_err: PPAnsiChar): Int32; cdecl; {$IFDEF GH_STATIC_CORE}public name 'gh_core_set_game_dir';{$ENDIF}
var
  GameId, PathStr, ErrMsg, IgnErr, LowerPath: UTF8String;
  FoundMeta, IsExePath: Boolean;
  Meta: TCachedGameMeta;
begin
  try
    if out_err <> nil then out_err^ := nil;
    if (game_id_utf8 = nil) or (game_dir_utf8 = nil) then Exit(GH_ERR_INVALID_ARG);
    if not EnsureCoreReady(ErrMsg) then begin SetOutStr(out_err, ErrMsg); Exit(GH_ERR_IO); end;
    GameId := CStrToUtf8(game_id_utf8);
    PathStr := Trim(CStrToUtf8(game_dir_utf8));
    if not GStorage.SetGameDir(GameId, PathStr, ErrMsg) then
    begin
      SetOutStr(out_err, ErrMsg);
      Exit(GH_ERR_IO);
    end;

    LowerPath := LowerCase(PathStr);
    IsExePath := GhFileExists(PathStr) or
      ((Length(LowerPath) > 4) and (Copy(LowerPath, Length(LowerPath) - 3, 4) = '.exe'));
    FoundMeta := GStorage.LoadCachedGameMeta(GameId, FoundMeta, Meta, IgnErr) and FoundMeta;
    if IsExePath then
    begin
      if not FoundMeta then FillChar(Meta, SizeOf(Meta), 0);
      Meta.GameId := GameId;
      Meta.GameExePath := PathStr;
      GStorage.SaveCachedGameMeta(Meta, IgnErr);
    end
    else if FoundMeta and (Trim(Meta.GameExePath) <> '') and
            (not GhSamePath(GhParentDir(Meta.GameExePath), PathStr)) then
    begin
      Meta.GameExePath := '';
      GStorage.SaveCachedGameMeta(Meta, IgnErr);
    end;

    Result := GH_OK;
  except
    on E: Exception do begin SetOutStr(out_err, UTF8String(E.Message)); Result := GH_ERR_IO; end;
  end;
end;

function gh_core_get_game_dir(game_id_utf8: PAnsiChar; out_dir, out_err: PPAnsiChar): Int32; cdecl; {$IFDEF GH_STATIC_CORE}public name 'gh_core_get_game_dir';{$ENDIF}
var
  Found: Boolean;
  DirStr, ErrMsg, IgnErr: UTF8String;
  Cfg: TLauncherConfig;
begin
  try
    if out_dir <> nil then out_dir^ := nil;
    if out_err <> nil then out_err^ := nil;
    if game_id_utf8 = nil then Exit(GH_ERR_INVALID_ARG);
    if not EnsureCoreReady(ErrMsg) then begin SetOutStr(out_err, ErrMsg); Exit(GH_ERR_IO); end;
    if not LoadCurrentConfig(Cfg, IgnErr) then
      Cfg := GhDefaultLauncherConfig;
    if not GhResolveSavedGamePath(GStorage, CStrToUtf8(game_id_utf8), Cfg, Found, DirStr, ErrMsg) then
    begin
      SetOutStr(out_err, ErrMsg);
      Exit(GH_ERR_IO);
    end;
    if Found then SetOutStr(out_dir, DirStr);
    Result := GH_OK;
  except
    on E: Exception do begin SetOutStr(out_err, UTF8String(E.Message)); Result := GH_ERR_IO; end;
  end;
end;

function gh_core_set_ui_state(key_utf8, val_utf8: PAnsiChar; out_err: PPAnsiChar): Int32; cdecl; {$IFDEF GH_STATIC_CORE}public name 'gh_core_set_ui_state';{$ENDIF}
var
  ErrMsg: UTF8String;
begin
  try
    if out_err <> nil then out_err^ := nil;
    if (key_utf8 = nil) or (val_utf8 = nil) then Exit(GH_ERR_INVALID_ARG);
    if not EnsureCoreReady(ErrMsg) then begin SetOutStr(out_err, ErrMsg); Exit(GH_ERR_IO); end;
    if not GStorage.SetUiState(CStrToUtf8(key_utf8), CStrToUtf8(val_utf8), ErrMsg) then
    begin
      SetOutStr(out_err, ErrMsg);
      Exit(GH_ERR_IO);
    end;
    Result := GH_OK;
  except
    on E: Exception do begin SetOutStr(out_err, UTF8String(E.Message)); Result := GH_ERR_IO; end;
  end;
end;

function gh_core_get_ui_state(key_utf8: PAnsiChar; out_val, out_err: PPAnsiChar): Int32; cdecl; {$IFDEF GH_STATIC_CORE}public name 'gh_core_get_ui_state';{$ENDIF}
var
  Found: Boolean;
  ValStr, ErrMsg: UTF8String;
begin
  try
    if out_val <> nil then out_val^ := nil;
    if out_err <> nil then out_err^ := nil;
    if key_utf8 = nil then Exit(GH_ERR_INVALID_ARG);
    if not EnsureCoreReady(ErrMsg) then begin SetOutStr(out_err, ErrMsg); Exit(GH_ERR_IO); end;
    if not GStorage.GetUiState(CStrToUtf8(key_utf8), Found, ValStr, ErrMsg) then
    begin
      SetOutStr(out_err, ErrMsg);
      Exit(GH_ERR_IO);
    end;
    if Found then SetOutStr(out_val, ValStr);
    Result := GH_OK;
  except
    on E: Exception do begin SetOutStr(out_err, UTF8String(E.Message)); Result := GH_ERR_IO; end;
  end;
end;

function gh_core_preview_patch_targets_json(game_id_utf8, game_exe_utf8: PAnsiChar; out_json, out_err: PPAnsiChar): Int32; cdecl; {$IFDEF GH_STATIC_CORE}public name 'gh_core_preview_patch_targets_json';{$ENDIF}
var
  Cfg: TLauncherConfig;
  Res: TPreviewPatchResult;
  ErrMsg: UTF8String;
begin
  try
    if out_json <> nil then out_json^ := nil;
    if out_err <> nil then out_err^ := nil;
    if (game_id_utf8 = nil) or (game_exe_utf8 = nil) then Exit(GH_ERR_INVALID_ARG);
    if not LoadCurrentConfig(Cfg, ErrMsg) then begin SetOutStr(out_err, ErrMsg); Exit(GH_ERR_IO); end;
    if not GhPreviewPatchTargetsLive(GAppDataDir, Cfg, CStrToUtf8(game_id_utf8), CStrToUtf8(game_exe_utf8), Res, ErrMsg) then
    begin
      SetOutStr(out_err, ErrMsg);
      Exit(GH_ERR_IO);
    end;
    SetOutStr(out_json, GhPreviewResultToJson(Res));
    Result := GH_OK;
  except
    on E: Exception do begin SetOutStr(out_err, UTF8String(E.Message)); Result := GH_ERR_IO; end;
  end;
end;

function gh_core_install_patch_json(
  game_id_utf8, game_exe_utf8: PAnsiChar;
  cancel_flag: TGhCancelFlag;
  progress_cb: TGhProgressCallback;
  user_data: Pointer;
  out_json, out_err: PPAnsiChar
): Int32; cdecl; {$IFDEF GH_STATIC_CORE}public name 'gh_core_install_patch_json';{$ENDIF}
var
  Cfg: TLauncherConfig;
  Res: TInstallPatchResult;
  ErrMsg: UTF8String;
begin
  try
    if out_json <> nil then out_json^ := nil;
    if out_err <> nil then out_err^ := nil;
    if (game_id_utf8 = nil) or (game_exe_utf8 = nil) then Exit(GH_ERR_INVALID_ARG);
    if not LoadCurrentConfig(Cfg, ErrMsg) then begin SetOutStr(out_err, ErrMsg); Exit(GH_ERR_IO); end;
    if not GhInstallPatchLive(
      GStorage, GAppDataDir, Cfg,
      CStrToUtf8(game_id_utf8), CStrToUtf8(game_exe_utf8),
      cancel_flag, progress_cb, user_data, Res, ErrMsg
    ) then
    begin
      SetOutStr(out_err, ErrMsg);
      Exit(GH_ERR_IO);
    end;
    SetOutStr(out_json, GhInstallResultToJson(Res));
    Result := GH_OK;
  except
    on E: Exception do begin SetOutStr(out_err, UTF8String(E.Message)); Result := GH_ERR_IO; end;
  end;
end;

function gh_core_uninstall_patch_json(
  game_id_utf8, game_exe_utf8: PAnsiChar;
  cancel_flag: TGhCancelFlag;
  progress_cb: TGhProgressCallback;
  user_data: Pointer;
  out_json, out_err: PPAnsiChar
): Int32; cdecl; {$IFDEF GH_STATIC_CORE}public name 'gh_core_uninstall_patch_json';{$ENDIF}
var
  Cfg: TLauncherConfig;
  Res: TUninstallPatchResult;
  ErrMsg: UTF8String;
begin
  try
    if out_json <> nil then out_json^ := nil;
    if out_err <> nil then out_err^ := nil;
    if (game_id_utf8 = nil) or (game_exe_utf8 = nil) then Exit(GH_ERR_INVALID_ARG);
    if not LoadCurrentConfig(Cfg, ErrMsg) then begin SetOutStr(out_err, ErrMsg); Exit(GH_ERR_IO); end;
    if not GhUninstallPatch(
      GStorage, Cfg,
      CStrToUtf8(game_id_utf8), CStrToUtf8(game_exe_utf8),
      True, cancel_flag, progress_cb, user_data, Res, ErrMsg
    ) then
    begin
      SetOutStr(out_err, ErrMsg);
      Exit(GH_ERR_IO);
    end;
    SetOutStr(out_json, GhUninstallResultToJson(Res));
    Result := GH_OK;
  except
    on E: Exception do begin SetOutStr(out_err, UTF8String(E.Message)); Result := GH_ERR_IO; end;
  end;
end;

function gh_core_run_game(game_id_utf8: PAnsiChar; out_err: PPAnsiChar): Int32; cdecl; {$IFDEF GH_STATIC_CORE}public name 'gh_core_run_game';{$ENDIF}
var
  Cfg: TLauncherConfig;
  ErrMsg: UTF8String;
begin
  try
    if out_err <> nil then out_err^ := nil;
    if game_id_utf8 = nil then Exit(GH_ERR_INVALID_ARG);
    if not LoadCurrentConfig(Cfg, ErrMsg) then begin SetOutStr(out_err, ErrMsg); Exit(GH_ERR_IO); end;
    if not GhRunGame(GStorage, CStrToUtf8(game_id_utf8), Cfg, ErrMsg) then
    begin
      SetOutStr(out_err, ErrMsg);
      Exit(GH_ERR_IO);
    end;
    Result := GH_OK;
  except
    on E: Exception do begin SetOutStr(out_err, UTF8String(E.Message)); Result := GH_ERR_IO; end;
  end;
end;

function gh_core_run_steam(steam_id_utf8: PAnsiChar; out_err: PPAnsiChar): Int32; cdecl; {$IFDEF GH_STATIC_CORE}public name 'gh_core_run_steam';{$ENDIF}
var
  ErrMsg: UTF8String;
begin
  try
    if out_err <> nil then out_err^ := nil;
    if steam_id_utf8 = nil then Exit(GH_ERR_INVALID_ARG);
    if not GhRunSteam(CStrToUtf8(steam_id_utf8), ErrMsg) then
    begin
      SetOutStr(out_err, ErrMsg);
      Exit(GH_ERR_INVALID_ARG);
    end;
    Result := GH_OK;
  except
    on E: Exception do begin SetOutStr(out_err, UTF8String(E.Message)); Result := GH_ERR_IO; end;
  end;
end;

function gh_core_get_portable_update_info_json(current_ver_utf8: PAnsiChar; out_json, out_err: PPAnsiChar): Int32; cdecl; {$IFDEF GH_STATIC_CORE}public name 'gh_core_get_portable_update_info_json';{$ENDIF}
var
  Cfg: TLauncherConfig;
  OutJson, ErrMsg: UTF8String;
begin
  try
    if out_json <> nil then out_json^ := nil;
    if out_err <> nil then out_err^ := nil;
    if not LoadCurrentConfig(Cfg, ErrMsg) then
      Cfg := GhDefaultLauncherConfig;
    ErrMsg := '';
    if not GhGetPortableUpdateInfoJson(Cfg, CStrToUtf8(current_ver_utf8), OutJson, ErrMsg) then
    begin
      SetOutStr(out_err, ErrMsg);
      Exit(GH_ERR_NETWORK);
    end;
    SetOutStr(out_json, OutJson);
    Result := GH_OK;
  except
    on E: Exception do begin SetOutStr(out_err, UTF8String(E.Message)); Result := GH_ERR_NETWORK; end;
  end;
end;

function gh_core_install_portable_update_json(
  current_ver_utf8: PAnsiChar;
  cancel_flag: TGhCancelFlag;
  out_json, out_err: PPAnsiChar
): Int32; cdecl; {$IFDEF GH_STATIC_CORE}public name 'gh_core_install_portable_update_json';{$ENDIF}
var
  Cfg: TLauncherConfig;
  OutJson, ErrMsg: UTF8String;
begin
  try
    if out_json <> nil then out_json^ := nil;
    if out_err <> nil then out_err^ := nil;
    if not LoadCurrentConfig(Cfg, ErrMsg) then
      Cfg := GhDefaultLauncherConfig;
    ErrMsg := '';
    if not GhInstallPortableUpdate(Cfg, CStrToUtf8(current_ver_utf8), cancel_flag, OutJson, ErrMsg) then
    begin
      SetOutStr(out_err, ErrMsg);
      Exit(GH_ERR_IO);
    end;
    SetOutStr(out_json, OutJson);
    Result := GH_OK;
  except
    on E: Exception do begin SetOutStr(out_err, UTF8String(E.Message)); Result := GH_ERR_IO; end;
  end;
end;

function gh_core_fetch_cover_file(
  url_utf8: PAnsiChar;
  out_path, out_err: PPAnsiChar
): Int32; cdecl; {$IFDEF GH_STATIC_CORE}public name 'gh_core_fetch_cover_file';{$ENDIF}
var
  Url, CacheDir, HashHex, TargetPath, TmpPath, ErrMsg: UTF8String;
  UrlBytes, EmptyBody, Existing, RespBody: TBytes;
  StatusCode: LongWord;
  IsLocked, WasCancelled: Boolean;
begin
  try
    if out_path <> nil then out_path^ := nil;
    if out_err <> nil then out_err^ := nil;
    Url := Trim(CStrToUtf8(url_utf8));
    if (Url = '') or (not GhIsHttpUrl(Url)) then
    begin
      SetOutStr(out_err, 'Invalid cover image URL');
      Exit(GH_ERR_INVALID_ARG);
    end;
    if GAppDataDir = '' then
      GAppDataDir := GhGetAppDataDir;
    CacheDir := GhJoinPath(GAppDataDir, 'cover-cache');
    if not GhCreateDirTree(CacheDir, ErrMsg) then
    begin
      SetOutStr(out_err, ErrMsg);
      Exit(GH_ERR_IO);
    end;

    SetLength(UrlBytes, Length(Url));
    Move(Url[1], UrlBytes[0], Length(Url));
    if not GhSha256Hex(UrlBytes, HashHex, ErrMsg) then
    begin
      SetOutStr(out_err, ErrMsg);
      Exit(GH_ERR_CRYPTO);
    end;
    TargetPath := GhJoinPath(CacheDir, HashHex + '.img');

    if GhFileExists(TargetPath) then
    begin
      if GhReadAllBytes(TargetPath, Existing, ErrMsg) and (Length(Existing) > 64) then
      begin
        SetOutStr(out_path, TargetPath);
        Exit(GH_OK);
      end;
    end;

    EmptyBody := nil;
    StatusCode := 0;
    WasCancelled := False;
    if not GhHttpRequest('GET', Url, '', '', EmptyBody, nil, nil, nil, StatusCode, RespBody, ErrMsg, WasCancelled) then
    begin
      SetOutStr(out_err, ErrMsg);
      Exit(GH_ERR_NETWORK);
    end;
    if (StatusCode < 200) or (StatusCode >= 300) or (Length(RespBody) < 64) then
    begin
      SetOutStr(out_err, 'Cover download HTTP ' + UTF8String(IntToStr(StatusCode)));
      Exit(GH_ERR_NETWORK);
    end;

    TmpPath := TargetPath + '.tmp';
    if not GhWriteAllBytes(TmpPath, RespBody, ErrMsg, IsLocked) then
    begin
      SetOutStr(out_err, ErrMsg);
      Exit(GH_ERR_IO);
    end;
    GhDeleteFileW(TargetPath);
    if not GhCopyFileW(TmpPath, TargetPath, ErrMsg, IsLocked) then
    begin
      GhDeleteFileW(TmpPath);
      SetOutStr(out_err, ErrMsg);
      Exit(GH_ERR_IO);
    end;
    GhDeleteFileW(TmpPath);
    SetOutStr(out_path, TargetPath);
    Result := GH_OK;
  except
    on E: Exception do begin SetOutStr(out_err, UTF8String(E.Message)); Result := GH_ERR_NETWORK; end;
  end;
end;

function gh_core_get_release_url(
  out_url, out_err: PPAnsiChar
): Int32; cdecl; {$IFDEF GH_STATIC_CORE}public name 'gh_core_get_release_url';{$ENDIF}
var
  Cfg: TLauncherConfig;
  ErrMsg: UTF8String;
begin
  try
    if out_url <> nil then out_url^ := nil;
    if out_err <> nil then out_err^ := nil;
    if not LoadCurrentConfig(Cfg, ErrMsg) then
      Cfg := GhDefaultLauncherConfig;
    SetOutStr(out_url, GhResolveReleasesPageUrl(Cfg));
    Result := GH_OK;
  except
    on E: Exception do begin SetOutStr(out_err, UTF8String(E.Message)); Result := GH_ERR_IO; end;
  end;
end;

end.

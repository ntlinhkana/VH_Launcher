unit gh_config;

{$mode objfpc}{$H+}

interface

uses
  SysUtils, fpjson, jsonparser;

const
  DEFAULT_RELEASE_OWNER = 'ntlinhkana';
  DEFAULT_RELEASE_REPO  = 'VH_Launcher';
  FALLBACK_API_BASE_URL = 'https://api.gekkahima.com';

type
  TAppReleaseConfig = record
    Owner: UTF8String;
    Repo: UTF8String;
  end;

  TDownloadServer = record
    Name: UTF8String;
    BaseUrl: UTF8String;
    Enabled: Boolean;
  end;
  TDownloadServerArray = array of TDownloadServer;

  TEngineProfile = record
    Id: UTF8String;
    Name: UTF8String;
    HasPatchSubpath: Boolean;
    PatchSubpath: UTF8String;
    HasBackupSubpath: Boolean;
    BackupSubpath: UTF8String;
  end;
  TEngineProfileArray = array of TEngineProfile;

  TLocalGame = record
    Id: Int64;
    Slug: UTF8String;
    Title: UTF8String;
    Description: UTF8String;
    Note: UTF8String;
    VietnameseVersion: UTF8String;
    Credits: UTF8String;
    ImageUrl: UTF8String;
    ReleaseState: UTF8String;
    PatchManifestUrl: UTF8String;
    PatchKey: UTF8String;
    UpdatedAt: UTF8String;
    HasEngineProfileId: Boolean;
    EngineProfileId: UTF8String;
    HasPatchSubpathOverride: Boolean;
    PatchSubpathOverride: UTF8String;
    HasBackupSubpathOverride: Boolean;
    BackupSubpathOverride: UTF8String;
    HasSteamId: Boolean;
    SteamId: UTF8String;
  end;
  TLocalGameArray = array of TLocalGame;

  TLauncherConfig = record
    Release: TAppReleaseConfig;
    HasApiBaseUrl: Boolean;
    ApiBaseUrl: UTF8String;
    HasApiSecret: Boolean;
    ApiSecret: UTF8String;
    HasCatalogUrl: Boolean;
    CatalogUrl: UTF8String;
    DownloadServers: TDownloadServerArray;
    Games: TLocalGameArray;
    HasSchemaVersion: Boolean;
    SchemaVersion: UTF8String;
    EngineProfiles: TEngineProfileArray;
  end;

function GhDefaultApiBaseUrl: UTF8String;
function GhDefaultLauncherSecret: UTF8String;
function GhDefaultLauncherConfig: TLauncherConfig;
procedure GhSetEmbeddedDefaults(
  const EmbeddedConfigJson: UTF8String;
  const CompiledApiBaseUrl: UTF8String;
  const CompiledApiSecret: UTF8String
);

function GhParseLauncherConfigJson(const JsonText: UTF8String; out Cfg: TLauncherConfig; out ErrMsg: UTF8String): Boolean;
function GhSerializeLauncherConfigJson(const Cfg: TLauncherConfig): UTF8String;
function GhMergeLauncherConfig(const DefaultCfg, UserCfg: TLauncherConfig): TLauncherConfig;

function GhValidateUniqueGameIds(const Games: TLocalGameArray; out ErrMsg: UTF8String): Boolean;
function GhValidateEngineProfiles(const Profiles: TEngineProfileArray; out ErrMsg: UTF8String): Boolean;
function GhValidateGameProfileRefs(const Games: TLocalGameArray; const Profiles: TEngineProfileArray; out ErrMsg: UTF8String): Boolean;

procedure GhResolveEffectiveProfileValues(
  HasEngineProfileId: Boolean; const EngineProfileId: UTF8String;
  HasPatchOverride: Boolean; const PatchOverride: UTF8String;
  HasBackupOverride: Boolean; const BackupOverride: UTF8String;
  const Profiles: TEngineProfileArray;
  out HasPatchSubpath: Boolean; out PatchSubpath: UTF8String;
  out HasBackupSubpath: Boolean; out BackupSubpath: UTF8String
);

function GhUsesRenpyBackupExternal(
  HasEngineProfileId: Boolean; const EngineProfileId: UTF8String;
  const Profiles: TEngineProfileArray
): Boolean;

function GhEnsureAndLoadLauncherConfig(
  const AppDataDir: UTF8String;
  const BundledConfigPath: UTF8String;
  out Cfg: TLauncherConfig;
  out ErrMsg: UTF8String
): Boolean;

function GhSaveLauncherConfig(const AppDataDir: UTF8String; const Cfg: TLauncherConfig; out ErrMsg: UTF8String): Boolean;
function GhResolveApiBaseUrl(const Cfg: TLauncherConfig): UTF8String;
function GhResolveApiSecret(const Cfg: TLauncherConfig): UTF8String;
procedure GhResolveReleaseRepo(const Cfg: TLauncherConfig; out Owner, Repo: UTF8String);
function GhResolveReleasesPageUrl(const Cfg: TLauncherConfig): UTF8String;

implementation

uses
  gh_winfs;

var
  GEmbeddedConfigJson: UTF8String = '';
  GCompiledApiBaseUrl: UTF8String = '';
  GCompiledApiSecret: UTF8String = '';

function TrimTrailingSlash(const S: UTF8String): UTF8String;
begin
  Result := Trim(S);
  while (Length(Result) > 0) and (Result[Length(Result)] = '/') do
    SetLength(Result, Length(Result) - 1);
end;

function IsPlaceholderCatalogUrl(const S: UTF8String): Boolean;
begin
  Result := Pos('example-bucket.s3.', S) > 0;
end;

function IsDefaultFallbackApiUrl(const S: UTF8String): Boolean;
begin
  Result := (S = FALLBACK_API_BASE_URL) or (Pos('api.gekkahima.com', S) > 0);
end;

function IsLegacyUpstreamReleasePair(const Owner, Repo: UTF8String): Boolean;
var
  O, R: UTF8String;
begin
  O := LowerCase(Trim(Owner));
  R := LowerCase(Trim(Repo));
  Result :=
    ((O = 'hian699') and ((R = 'gekkahimavh_launcher') or (R = 'vh_launcher'))) or
    ((O = 'gekkahima') and (R = 'gekkahima_launcher'));
end;

function NormalizeReleaseConfig(var Rel: TAppReleaseConfig): Boolean;
var
  O, R: UTF8String;
begin
  O := Trim(Rel.Owner);
  R := Trim(Rel.Repo);
  if (O = '') or (R = '') or IsLegacyUpstreamReleasePair(O, R) then
  begin
    Result := (Rel.Owner <> DEFAULT_RELEASE_OWNER) or (Rel.Repo <> DEFAULT_RELEASE_REPO);
    Rel.Owner := DEFAULT_RELEASE_OWNER;
    Rel.Repo := DEFAULT_RELEASE_REPO;
  end
  else
  begin
    Result := (Rel.Owner <> O) or (Rel.Repo <> R);
    Rel.Owner := O;
    Rel.Repo := R;
  end;
end;

procedure GhSetEmbeddedDefaults(
  const EmbeddedConfigJson: UTF8String;
  const CompiledApiBaseUrl: UTF8String;
  const CompiledApiSecret: UTF8String
);
begin
  GEmbeddedConfigJson := Trim(EmbeddedConfigJson);
  GCompiledApiBaseUrl := TrimTrailingSlash(CompiledApiBaseUrl);
  GCompiledApiSecret := Trim(CompiledApiSecret);
end;

function GhDefaultApiBaseUrl: UTF8String;
var
  EnvVal: UTF8String;
begin
  EnvVal := Trim(GhGetEnvUtf8('GEKKAHIMA_API_BASE_URL'));
  if EnvVal <> '' then Exit(TrimTrailingSlash(EnvVal));
  if GCompiledApiBaseUrl <> '' then Exit(GCompiledApiBaseUrl);
  Result := FALLBACK_API_BASE_URL;
end;

function GhDefaultLauncherSecret: UTF8String;
var
  EnvVal: UTF8String;
begin
  EnvVal := Trim(GhGetEnvUtf8('GEKKAHIMA_API_SECRET'));
  if EnvVal <> '' then Exit(EnvVal);
  if GCompiledApiSecret <> '' then Exit(GCompiledApiSecret);
  Result := '';
end;

function GhDefaultLauncherConfig: TLauncherConfig;
begin
  Result := Default(TLauncherConfig);
  Result.Release.Owner := DEFAULT_RELEASE_OWNER;
  Result.Release.Repo := DEFAULT_RELEASE_REPO;
  Result.HasApiBaseUrl := True;
  Result.ApiBaseUrl := GhDefaultApiBaseUrl;
  Result.HasApiSecret := False;
  Result.HasCatalogUrl := False;
  Result.HasSchemaVersion := False;
  SetLength(Result.DownloadServers, 2);
  Result.DownloadServers[0].Name := 'Primary Patch Server';
  Result.DownloadServers[0].BaseUrl := 'https://raw.githubusercontent.com/GekkaHima/patch-manifests/main';
  Result.DownloadServers[0].Enabled := True;
  Result.DownloadServers[1].Name := 'Backup Patch Server';
  Result.DownloadServers[1].BaseUrl := 'https://example-mirror.gekkahima.org/patches';
  Result.DownloadServers[1].Enabled := False;
  SetLength(Result.Games, 0);
  SetLength(Result.EngineProfiles, 0);
end;

function JsonOptStr(Obj: TJSONObject; const Key: string; out HasVal: Boolean; out Val: UTF8String): Boolean;
var
  Item: TJSONData;
begin
  HasVal := False;
  Val := '';
  Item := Obj.Find(Key);
  if (Item <> nil) and (Item.JSONType = jtString) then
  begin
    HasVal := True;
    Val := UTF8String(Item.AsString);
  end;
  Result := True;
end;

function JsonStrDef(Obj: TJSONObject; const Key: string; const Def: UTF8String = ''): UTF8String;
var
  Item: TJSONData;
begin
  Item := Obj.Find(Key);
  if (Item <> nil) and (Item.JSONType = jtString) then
    Result := UTF8String(Item.AsString)
  else
    Result := Def;
end;

function GhParseLauncherConfigJson(const JsonText: UTF8String; out Cfg: TLauncherConfig; out ErrMsg: UTF8String): Boolean;
var
  CleanText: UTF8String;
  RootData: TJSONData;
  RootObj, RelObj, ItemObj: TJSONObject;
  Arr: TJSONArray;
  I: Integer;
begin
  FillChar(Cfg, SizeOf(Cfg), 0);
  ErrMsg := '';
  RootData := nil;
  CleanText := JsonText;
  if (Length(CleanText) >= 3) and (CleanText[1] = #$EF) and (CleanText[2] = #$BB) and (CleanText[3] = #$BF) then
    Delete(CleanText, 1, 3);
  try
    RootData := GetJSON(String(CleanText));
    if (RootData = nil) or (RootData.JSONType <> jtObject) then
    begin
      ErrMsg := 'Launcher config root is not a JSON object';
      Exit(False);
    end;
    RootObj := TJSONObject(RootData);

    RelObj := RootObj.Find('release') as TJSONObject;
    if RelObj <> nil then
    begin
      Cfg.Release.Owner := JsonStrDef(RelObj, 'owner', '');
      Cfg.Release.Repo := JsonStrDef(RelObj, 'repo', '');
    end;

    JsonOptStr(RootObj, 'apiBaseUrl', Cfg.HasApiBaseUrl, Cfg.ApiBaseUrl);
    JsonOptStr(RootObj, 'apiSecret', Cfg.HasApiSecret, Cfg.ApiSecret);
    JsonOptStr(RootObj, 'catalogUrl', Cfg.HasCatalogUrl, Cfg.CatalogUrl);
    JsonOptStr(RootObj, 'schemaVersion', Cfg.HasSchemaVersion, Cfg.SchemaVersion);

    Arr := RootObj.Find('downloadServers') as TJSONArray;
    if Arr <> nil then
    begin
      SetLength(Cfg.DownloadServers, Arr.Count);
      for I := 0 to Arr.Count - 1 do
      begin
        ItemObj := Arr.Objects[I];
        Cfg.DownloadServers[I].Name := JsonStrDef(ItemObj, 'name');
        Cfg.DownloadServers[I].BaseUrl := JsonStrDef(ItemObj, 'baseUrl');
        Cfg.DownloadServers[I].Enabled := ItemObj.Get('enabled', False);
      end;
    end;

    Arr := RootObj.Find('engineProfiles') as TJSONArray;
    if Arr <> nil then
    begin
      SetLength(Cfg.EngineProfiles, Arr.Count);
      for I := 0 to Arr.Count - 1 do
      begin
        ItemObj := Arr.Objects[I];
        Cfg.EngineProfiles[I].Id := JsonStrDef(ItemObj, 'id');
        Cfg.EngineProfiles[I].Name := JsonStrDef(ItemObj, 'name');
        JsonOptStr(ItemObj, 'patchSubpath', Cfg.EngineProfiles[I].HasPatchSubpath, Cfg.EngineProfiles[I].PatchSubpath);
        JsonOptStr(ItemObj, 'backupSubpath', Cfg.EngineProfiles[I].HasBackupSubpath, Cfg.EngineProfiles[I].BackupSubpath);
      end;
    end;

    Arr := RootObj.Find('games') as TJSONArray;
    if Arr <> nil then
    begin
      SetLength(Cfg.Games, Arr.Count);
      for I := 0 to Arr.Count - 1 do
      begin
        ItemObj := Arr.Objects[I];
        Cfg.Games[I].Id := ItemObj.Get('id', Int64(0));
        Cfg.Games[I].Slug := JsonStrDef(ItemObj, 'slug');
        Cfg.Games[I].Title := JsonStrDef(ItemObj, 'title');
        Cfg.Games[I].Description := JsonStrDef(ItemObj, 'description');
        Cfg.Games[I].Note := JsonStrDef(ItemObj, 'note');
        Cfg.Games[I].VietnameseVersion := JsonStrDef(ItemObj, 'vietnameseVersion');
        Cfg.Games[I].Credits := JsonStrDef(ItemObj, 'credits');
        Cfg.Games[I].ImageUrl := JsonStrDef(ItemObj, 'imageUrl');
        Cfg.Games[I].ReleaseState := JsonStrDef(ItemObj, 'releaseState');
        Cfg.Games[I].PatchManifestUrl := JsonStrDef(ItemObj, 'patchManifestUrl');
        Cfg.Games[I].PatchKey := JsonStrDef(ItemObj, 'patchKey');
        Cfg.Games[I].UpdatedAt := JsonStrDef(ItemObj, 'updatedAt');
        JsonOptStr(ItemObj, 'engineProfileId', Cfg.Games[I].HasEngineProfileId, Cfg.Games[I].EngineProfileId);
        JsonOptStr(ItemObj, 'patchSubpathOverride', Cfg.Games[I].HasPatchSubpathOverride, Cfg.Games[I].PatchSubpathOverride);
        JsonOptStr(ItemObj, 'backupSubpathOverride', Cfg.Games[I].HasBackupSubpathOverride, Cfg.Games[I].BackupSubpathOverride);
        JsonOptStr(ItemObj, 'steamId', Cfg.Games[I].HasSteamId, Cfg.Games[I].SteamId);
      end;
    end;

    Result := True;
  except
    on E: Exception do
    begin
      ErrMsg := 'JSON parse error: ' + UTF8String(E.Message);
      Result := False;
    end;
  end;
  RootData.Free;
end;

function GhSerializeLauncherConfigJson(const Cfg: TLauncherConfig): UTF8String;
var
  Root, Rel, Obj: TJSONObject;
  Arr: TJSONArray;
  I: SizeInt;
begin
  Root := TJSONObject.Create;
  try
    if Cfg.HasSchemaVersion then
      Root.Add('schemaVersion', String(Cfg.SchemaVersion));

    Rel := TJSONObject.Create;
    Rel.Add('owner', String(Cfg.Release.Owner));
    Rel.Add('repo', String(Cfg.Release.Repo));
    Root.Add('release', Rel);

    if Cfg.HasApiBaseUrl then
      Root.Add('apiBaseUrl', String(Cfg.ApiBaseUrl));
    if Cfg.HasApiSecret then
      Root.Add('apiSecret', String(Cfg.ApiSecret));
    if Cfg.HasCatalogUrl then
      Root.Add('catalogUrl', String(Cfg.CatalogUrl));

    Arr := TJSONArray.Create;
    for I := 0 to High(Cfg.DownloadServers) do
    begin
      Obj := TJSONObject.Create;
      Obj.Add('name', String(Cfg.DownloadServers[I].Name));
      Obj.Add('baseUrl', String(Cfg.DownloadServers[I].BaseUrl));
      Obj.Add('enabled', Cfg.DownloadServers[I].Enabled);
      Arr.Add(Obj);
    end;
    Root.Add('downloadServers', Arr);

    Arr := TJSONArray.Create;
    for I := 0 to High(Cfg.EngineProfiles) do
    begin
      Obj := TJSONObject.Create;
      Obj.Add('id', String(Cfg.EngineProfiles[I].Id));
      Obj.Add('name', String(Cfg.EngineProfiles[I].Name));
      if Cfg.EngineProfiles[I].HasPatchSubpath then
        Obj.Add('patchSubpath', String(Cfg.EngineProfiles[I].PatchSubpath))
      else
        Obj.Add('patchSubpath', TJSONNull.Create);
      if Cfg.EngineProfiles[I].HasBackupSubpath then
        Obj.Add('backupSubpath', String(Cfg.EngineProfiles[I].BackupSubpath))
      else
        Obj.Add('backupSubpath', TJSONNull.Create);
      Arr.Add(Obj);
    end;
    Root.Add('engineProfiles', Arr);

    Arr := TJSONArray.Create;
    for I := 0 to High(Cfg.Games) do
    begin
      Obj := TJSONObject.Create;
      Obj.Add('id', Cfg.Games[I].Id);
      Obj.Add('slug', String(Cfg.Games[I].Slug));
      Obj.Add('title', String(Cfg.Games[I].Title));
      Obj.Add('description', String(Cfg.Games[I].Description));
      Obj.Add('note', String(Cfg.Games[I].Note));
      Obj.Add('vietnameseVersion', String(Cfg.Games[I].VietnameseVersion));
      Obj.Add('credits', String(Cfg.Games[I].Credits));
      Obj.Add('imageUrl', String(Cfg.Games[I].ImageUrl));
      Obj.Add('releaseState', String(Cfg.Games[I].ReleaseState));
      Obj.Add('patchManifestUrl', String(Cfg.Games[I].PatchManifestUrl));
      Obj.Add('patchKey', String(Cfg.Games[I].PatchKey));
      Obj.Add('updatedAt', String(Cfg.Games[I].UpdatedAt));
      if Cfg.Games[I].HasEngineProfileId then
        Obj.Add('engineProfileId', String(Cfg.Games[I].EngineProfileId));
      if Cfg.Games[I].HasPatchSubpathOverride then
        Obj.Add('patchSubpathOverride', String(Cfg.Games[I].PatchSubpathOverride));
      if Cfg.Games[I].HasBackupSubpathOverride then
        Obj.Add('backupSubpathOverride', String(Cfg.Games[I].BackupSubpathOverride));
      if Cfg.Games[I].HasSteamId then
        Obj.Add('steamId', String(Cfg.Games[I].SteamId));
      Arr.Add(Obj);
    end;
    Root.Add('games', Arr);

    Result := UTF8String(Root.FormatJSON([], 2));
  finally
    Root.Free;
  end;
end;

function GhMergeLauncherConfig(const DefaultCfg, UserCfg: TLauncherConfig): TLauncherConfig;
var
  UsedUser: array of Boolean;
  I, J, OutIdx: SizeInt;
  NormUserApi, NormDefApi: UTF8String;
  HasUserApi, HasDefApi: Boolean;
  MergedGame: TLocalGame;
begin
  Result := Default(TLauncherConfig);

  Result.HasSchemaVersion := DefaultCfg.HasSchemaVersion;
  Result.SchemaVersion := DefaultCfg.SchemaVersion;
  Result.EngineProfiles := Copy(DefaultCfg.EngineProfiles);

  SetLength(UsedUser, Length(UserCfg.Games));
  for I := 0 to High(UsedUser) do UsedUser[I] := False;

  SetLength(Result.Games, Length(DefaultCfg.Games) + Length(UserCfg.Games));
  OutIdx := 0;
  for I := 0 to High(DefaultCfg.Games) do
  begin
    MergedGame := DefaultCfg.Games[I];
    for J := 0 to High(UserCfg.Games) do
    begin
      if (not UsedUser[J]) and (UserCfg.Games[J].Id = DefaultCfg.Games[I].Id) then
      begin
        UsedUser[J] := True;
        MergedGame.Note := UserCfg.Games[J].Note;
        MergedGame.VietnameseVersion := UserCfg.Games[J].VietnameseVersion;
        MergedGame.UpdatedAt := UserCfg.Games[J].UpdatedAt;
        Break;
      end;
    end;
    Result.Games[OutIdx] := MergedGame;
    Inc(OutIdx);
  end;
  for J := 0 to High(UserCfg.Games) do
  begin
    if not UsedUser[J] then
    begin
      Result.Games[OutIdx] := UserCfg.Games[J];
      Inc(OutIdx);
    end;
  end;
  SetLength(Result.Games, OutIdx);

  if (Trim(UserCfg.Release.Owner) = '') or (Trim(UserCfg.Release.Repo) = '') or
     IsLegacyUpstreamReleasePair(UserCfg.Release.Owner, UserCfg.Release.Repo) then
    Result.Release := DefaultCfg.Release
  else
    Result.Release := UserCfg.Release;
  NormalizeReleaseConfig(Result.Release);

  HasUserApi := UserCfg.HasApiBaseUrl and (Trim(UserCfg.ApiBaseUrl) <> '');
  NormUserApi := TrimTrailingSlash(UserCfg.ApiBaseUrl);

  if DefaultCfg.HasApiBaseUrl and (Trim(DefaultCfg.ApiBaseUrl) <> '') then
  begin
    HasDefApi := True;
    NormDefApi := TrimTrailingSlash(DefaultCfg.ApiBaseUrl);
  end
  else
  begin
    HasDefApi := True;
    NormDefApi := GhDefaultApiBaseUrl;
  end;

  Result.HasApiBaseUrl := True;
  if HasUserApi and HasDefApi and (
       IsPlaceholderCatalogUrl(NormUserApi) or
       (IsDefaultFallbackApiUrl(NormUserApi) and (not IsDefaultFallbackApiUrl(NormDefApi)))
     ) then
    Result.ApiBaseUrl := NormDefApi
  else if HasUserApi then
    Result.ApiBaseUrl := NormUserApi
  else
    Result.ApiBaseUrl := NormDefApi;

  if Length(UserCfg.DownloadServers) = 0 then
    Result.DownloadServers := Copy(DefaultCfg.DownloadServers)
  else
    Result.DownloadServers := Copy(UserCfg.DownloadServers);

  if UserCfg.HasApiSecret and (Trim(UserCfg.ApiSecret) <> '') then
  begin
    Result.HasApiSecret := True;
    Result.ApiSecret := UserCfg.ApiSecret;
  end
  else
  begin
    Result.HasApiSecret := DefaultCfg.HasApiSecret;
    Result.ApiSecret := DefaultCfg.ApiSecret;
  end;

  if UserCfg.HasCatalogUrl and (Trim(UserCfg.CatalogUrl) <> '') then
  begin
    Result.HasCatalogUrl := True;
    Result.CatalogUrl := UserCfg.CatalogUrl;
  end
  else
  begin
    Result.HasCatalogUrl := DefaultCfg.HasCatalogUrl;
    Result.CatalogUrl := DefaultCfg.CatalogUrl;
  end;
end;

function GhValidateUniqueGameIds(const Games: TLocalGameArray; out ErrMsg: UTF8String): Boolean;
var
  I, J: SizeInt;
begin
  ErrMsg := '';
  for I := 0 to High(Games) do
    for J := I + 1 to High(Games) do
      if Games[I].Id = Games[J].Id then
      begin
        ErrMsg := 'Duplicate game id "' + IntToStr(Games[I].Id) + '" in launcher config';
        Exit(False);
      end;
  Result := True;
end;

function GhValidateEngineProfiles(const Profiles: TEngineProfileArray; out ErrMsg: UTF8String): Boolean;
var
  I, J: SizeInt;
  ErrCode: Int32;
begin
  ErrMsg := '';
  for I := 0 to High(Profiles) do
  begin
    if Trim(Profiles[I].Id) = '' then
    begin
      ErrMsg := 'Engine profile id must not be empty';
      Exit(False);
    end;
    for J := I + 1 to High(Profiles) do
      if Profiles[I].Id = Profiles[J].Id then
      begin
        ErrMsg := 'Duplicate engine profile id: "' + Profiles[I].Id + '"';
        Exit(False);
      end;
    if Profiles[I].HasPatchSubpath then
    begin
      GhValidateSubpath(Profiles[I].PatchSubpath, ErrCode);
      if ErrCode <> GH_OK then
      begin
        ErrMsg := 'Unsafe patchSubpath in engine profile "' + Profiles[I].Id + '"';
        Exit(False);
      end;
    end;
    if Profiles[I].HasBackupSubpath then
    begin
      GhValidateSubpath(Profiles[I].BackupSubpath, ErrCode);
      if ErrCode <> GH_OK then
      begin
        ErrMsg := 'Unsafe backupSubpath in engine profile "' + Profiles[I].Id + '"';
        Exit(False);
      end;
    end;
  end;
  Result := True;
end;

function GhValidateGameProfileRefs(const Games: TLocalGameArray; const Profiles: TEngineProfileArray; out ErrMsg: UTF8String): Boolean;
var
  I, J: SizeInt;
  Found: Boolean;
  ErrCode: Int32;
begin
  ErrMsg := '';
  for I := 0 to High(Games) do
  begin
    if Games[I].HasEngineProfileId then
    begin
      Found := False;
      for J := 0 to High(Profiles) do
        if Profiles[J].Id = Games[I].EngineProfileId then
        begin
          Found := True;
          Break;
        end;
      if not Found then
      begin
        ErrMsg := 'Game "' + Games[I].Slug + '" references unknown engine profile id: "' + Games[I].EngineProfileId + '"';
        Exit(False);
      end;
    end;
    if Games[I].HasPatchSubpathOverride then
    begin
      GhValidateSubpath(Games[I].PatchSubpathOverride, ErrCode);
      if ErrCode <> GH_OK then
      begin
        ErrMsg := 'Unsafe patchSubpathOverride on game "' + Games[I].Slug + '"';
        Exit(False);
      end;
    end;
    if Games[I].HasBackupSubpathOverride then
    begin
      GhValidateSubpath(Games[I].BackupSubpathOverride, ErrCode);
      if ErrCode <> GH_OK then
      begin
        ErrMsg := 'Unsafe backupSubpathOverride on game "' + Games[I].Slug + '"';
        Exit(False);
      end;
    end;
  end;
  Result := True;
end;

procedure GhResolveEffectiveProfileValues(
  HasEngineProfileId: Boolean; const EngineProfileId: UTF8String;
  HasPatchOverride: Boolean; const PatchOverride: UTF8String;
  HasBackupOverride: Boolean; const BackupOverride: UTF8String;
  const Profiles: TEngineProfileArray;
  out HasPatchSubpath: Boolean; out PatchSubpath: UTF8String;
  out HasBackupSubpath: Boolean; out BackupSubpath: UTF8String
);
var
  I: SizeInt;
begin
  HasPatchSubpath := False;
  PatchSubpath := '';
  HasBackupSubpath := False;
  BackupSubpath := '';

  if HasEngineProfileId then
  begin
    for I := 0 to High(Profiles) do
    begin
      if Profiles[I].Id = EngineProfileId then
      begin
        HasPatchSubpath := Profiles[I].HasPatchSubpath;
        PatchSubpath := Profiles[I].PatchSubpath;
        HasBackupSubpath := Profiles[I].HasBackupSubpath;
        BackupSubpath := Profiles[I].BackupSubpath;
        Break;
      end;
    end;
  end;

  if HasPatchOverride then
  begin
    HasPatchSubpath := True;
    PatchSubpath := PatchOverride;
  end;
  if HasBackupOverride then
  begin
    HasBackupSubpath := True;
    BackupSubpath := BackupOverride;
  end;
end;

function GhUsesRenpyBackupExternal(
  HasEngineProfileId: Boolean; const EngineProfileId: UTF8String;
  const Profiles: TEngineProfileArray
): Boolean;
var
  LowerId, LowerName: UTF8String;
  I: SizeInt;
begin
  if not HasEngineProfileId then Exit(False);
  LowerId := LowerCase(EngineProfileId);
  if Pos('renpy', LowerId) > 0 then Exit(True);
  for I := 0 to High(Profiles) do
  begin
    if Profiles[I].Id = EngineProfileId then
    begin
      LowerName := LowerCase(Profiles[I].Name);
      if (Pos('renpy', LowerName) > 0) or (Pos('ren''py', LowerName) > 0) then
        Exit(True);
    end;
  end;
  Result := False;
end;

function UserConfigPath(const AppDataDir: UTF8String): UTF8String;
begin
  Result := GhJoinPath(GhJoinPath(AppDataDir, 'config'), 'launcher.config.json');
end;

function GhSaveLauncherConfig(const AppDataDir: UTF8String; const Cfg: TLauncherConfig; out ErrMsg: UTF8String): Boolean;
var
  Text: UTF8String;
  Bytes: TBytes;
  IsLocked: Boolean;
begin
  if not GhValidateUniqueGameIds(Cfg.Games, ErrMsg) then Exit(False);
  Text := GhSerializeLauncherConfigJson(Cfg);
  SetLength(Bytes, Length(Text));
  if Length(Text) > 0 then
    Move(Text[1], Bytes[0], Length(Text));
  Result := GhWriteAllBytes(UserConfigPath(AppDataDir), Bytes, ErrMsg, IsLocked);
end;

function GhEnsureAndLoadLauncherConfig(
  const AppDataDir: UTF8String;
  const BundledConfigPath: UTF8String;
  out Cfg: TLauncherConfig;
  out ErrMsg: UTF8String
): Boolean;
var
  TargetPath: UTF8String;
  DefaultBytes, UserBytes: TBytes;
  DefaultText, UserText, EnvOrCompiledUrl, EnvOrCompiledSecret: UTF8String;
  HasBundled, UserUpdated: Boolean;
  DefaultCfg, UserCfg, Merged: TLauncherConfig;
  IsLocked: Boolean;
begin
  FillChar(Cfg, SizeOf(Cfg), 0);
  ErrMsg := '';
  TargetPath := UserConfigPath(AppDataDir);
  EnvOrCompiledUrl := GhDefaultApiBaseUrl;
  EnvOrCompiledSecret := GhDefaultLauncherSecret;
  HasBundled := (BundledConfigPath <> '') and GhFileExists(BundledConfigPath);

  if HasBundled then
  begin
    if not GhReadAllBytes(BundledConfigPath, DefaultBytes, ErrMsg) then
      Exit(False);
    SetLength(DefaultText, Length(DefaultBytes));
    if Length(DefaultBytes) > 0 then Move(DefaultBytes[0], DefaultText[1], Length(DefaultBytes));
    if not GhParseLauncherConfigJson(DefaultText, DefaultCfg, ErrMsg) then
      Exit(False);
  end
  else if GEmbeddedConfigJson <> '' then
  begin
    if not GhParseLauncherConfigJson(GEmbeddedConfigJson, DefaultCfg, ErrMsg) then
      Exit(False);
    HasBundled := True;
  end
  else
  begin
    DefaultCfg := GhDefaultLauncherConfig;
    if not GhFileExists(TargetPath) then
    begin
      if GhFileExists(GhJoinPath(GhJoinPath(GhParentDir(GhGetExePath), 'config'), 'launcher.config.default.json')) and
         GhReadAllBytes(GhJoinPath(GhJoinPath(GhParentDir(GhGetExePath), 'config'), 'launcher.config.default.json'), DefaultBytes, ErrMsg) then
      begin
        SetLength(DefaultText, Length(DefaultBytes));
        if Length(DefaultBytes) > 0 then Move(DefaultBytes[0], DefaultText[1], Length(DefaultBytes));
        if not GhParseLauncherConfigJson(DefaultText, DefaultCfg, ErrMsg) then
          DefaultCfg := GhDefaultLauncherConfig;
        ErrMsg := '';
      end;
    end;
  end;

  NormalizeReleaseConfig(DefaultCfg.Release);

  if (not IsDefaultFallbackApiUrl(EnvOrCompiledUrl)) and
     ((not DefaultCfg.HasApiBaseUrl) or (Trim(DefaultCfg.ApiBaseUrl) = '') or
      IsDefaultFallbackApiUrl(TrimTrailingSlash(DefaultCfg.ApiBaseUrl)) or
      (Trim(GhGetEnvUtf8('GEKKAHIMA_API_BASE_URL')) <> '') or (GCompiledApiBaseUrl <> '')) then
  begin
    DefaultCfg.HasApiBaseUrl := True;
    DefaultCfg.ApiBaseUrl := EnvOrCompiledUrl;
  end;
  if (EnvOrCompiledSecret <> '') and
     ((not DefaultCfg.HasApiSecret) or (Trim(DefaultCfg.ApiSecret) = '') or
      (Trim(GhGetEnvUtf8('GEKKAHIMA_API_SECRET')) <> '') or (GCompiledApiSecret <> '')) then
  begin
    DefaultCfg.HasApiSecret := True;
    DefaultCfg.ApiSecret := EnvOrCompiledSecret;
  end;

  if not GhFileExists(TargetPath) then
  begin
    if not GhSaveLauncherConfig(AppDataDir, DefaultCfg, ErrMsg) then
      Exit(False);
  end;

  if not GhReadAllBytes(TargetPath, UserBytes, ErrMsg) then
    Exit(False);
  SetLength(UserText, Length(UserBytes));
  if Length(UserBytes) > 0 then Move(UserBytes[0], UserText[1], Length(UserBytes));
  if not GhParseLauncherConfigJson(UserText, UserCfg, ErrMsg) then
    Exit(False);

  if HasBundled then
  begin
    Merged := GhMergeLauncherConfig(DefaultCfg, UserCfg);
    if GhSerializeLauncherConfigJson(Merged) <> GhSerializeLauncherConfigJson(UserCfg) then
    begin
      if not GhSaveLauncherConfig(AppDataDir, Merged, ErrMsg) then
        Exit(False);
    end;
    Cfg := Merged;
  end
  else
  begin
    Cfg := UserCfg;
    UserUpdated := False;
    NormalizeReleaseConfig(DefaultCfg.Release);

  if (not IsDefaultFallbackApiUrl(EnvOrCompiledUrl)) and
       ((not Cfg.HasApiBaseUrl) or (Trim(Cfg.ApiBaseUrl) = '') or
        IsPlaceholderCatalogUrl(TrimTrailingSlash(Cfg.ApiBaseUrl)) or
        IsDefaultFallbackApiUrl(TrimTrailingSlash(Cfg.ApiBaseUrl))) then
    begin
      Cfg.HasApiBaseUrl := True;
      Cfg.ApiBaseUrl := EnvOrCompiledUrl;
      UserUpdated := True;
    end;
    if (EnvOrCompiledSecret <> '') and ((not Cfg.HasApiSecret) or (Trim(Cfg.ApiSecret) = '')) then
    begin
      Cfg.HasApiSecret := True;
      Cfg.ApiSecret := EnvOrCompiledSecret;
      UserUpdated := True;
    end;
    if NormalizeReleaseConfig(Cfg.Release) then
      UserUpdated := True;
    if UserUpdated then
    begin
      if not GhSaveLauncherConfig(AppDataDir, Cfg, ErrMsg) then
        Exit(False);
    end;
  end;

  NormalizeReleaseConfig(Cfg.Release);
  if (not Cfg.HasApiBaseUrl) or (Trim(Cfg.ApiBaseUrl) = '') then
  begin
    Cfg.HasApiBaseUrl := True;
    Cfg.ApiBaseUrl := GhDefaultApiBaseUrl;
  end;
  if Length(Cfg.DownloadServers) = 0 then
    Cfg.DownloadServers := GhDefaultLauncherConfig.DownloadServers;

  if not GhValidateUniqueGameIds(Cfg.Games, ErrMsg) then Exit(False);
  if not GhValidateEngineProfiles(Cfg.EngineProfiles, ErrMsg) then Exit(False);
  if not GhValidateGameProfileRefs(Cfg.Games, Cfg.EngineProfiles, ErrMsg) then Exit(False);
  IsLocked := False;
  if IsLocked then ;
  Result := True;
end;

function GhResolveApiBaseUrl(const Cfg: TLauncherConfig): UTF8String;
begin
  if Cfg.HasApiBaseUrl and (Trim(Cfg.ApiBaseUrl) <> '') then
    Result := TrimTrailingSlash(Cfg.ApiBaseUrl)
  else
    Result := GhDefaultApiBaseUrl;
end;

function GhResolveApiSecret(const Cfg: TLauncherConfig): UTF8String;
begin
  if Cfg.HasApiSecret and (Trim(Cfg.ApiSecret) <> '') then
    Result := Trim(Cfg.ApiSecret)
  else
    Result := GhDefaultLauncherSecret;
end;

procedure GhResolveReleaseRepo(const Cfg: TLauncherConfig; out Owner, Repo: UTF8String);
var
  Rel: TAppReleaseConfig;
begin
  Rel := Cfg.Release;
  NormalizeReleaseConfig(Rel);
  Owner := Rel.Owner;
  Repo := Rel.Repo;
end;

function GhResolveReleasesPageUrl(const Cfg: TLauncherConfig): UTF8String;
var
  Owner, Repo: UTF8String;
begin
  GhResolveReleaseRepo(Cfg, Owner, Repo);
  Result := 'https://github.com/' + Owner + '/' + Repo + '/releases';
end;

end.

unit gh_api;

{$mode objfpc}{$H+}

interface

uses
  SysUtils, fpjson, jsonparser, gh_config, gh_zip;

const
  PUBLIC_RELEASES_OWNER    = 'hian699';
  PUBLIC_RELEASES_REPO     = 'GekkaHimaVH_Launcher';
  PORTABLE_ZIP_SUFFIX      = '_x64-portable.zip';
  PORTABLE_EXE_SUFFIX      = '_x64-portable.exe';
  SETUP_EXE_SUFFIX         = '_x64-setup.exe';
  SETUP_EXE_FALLBACK_SUFFIX = '-setup.exe';

type
  TClientGame = record
    Id: UTF8String;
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
    LatestVersion: UTF8String;
    LatestChangelog: UTF8String;
    HasLatestPublishedAt: Boolean;
    LatestPublishedAt: UTF8String;
    HasEngineProfileId: Boolean;
    EngineProfileId: UTF8String;
    HasPatchSubpathOverride: Boolean;
    PatchSubpathOverride: UTF8String;
    HasBackupSubpathOverride: Boolean;
    BackupSubpathOverride: UTF8String;
    HasSteamId: Boolean;
    SteamId: UTF8String;
  end;
  TClientGameArray = array of TClientGame;

  TGameVersion = record
    Version: UTF8String;
    Changelog: UTF8String;
    PatchManifestUrl: UTF8String;
    PatchKey: UTF8String;
    HasPublishedAt: Boolean;
    PublishedAt: UTF8String;
  end;
  TGameVersionArray = array of TGameVersion;

  TPatchFile = record
    RelativePath: UTF8String;
    HasEncryptedUrl: Boolean;
    EncryptedUrl: UTF8String;
    HasEncryptedPath: Boolean;
    EncryptedPath: UTF8String;
    HasEncryptedBase64: Boolean;
    EncryptedBase64: UTF8String;
    HasSha256: Boolean;
    Sha256: UTF8String;
    HasBackup: Boolean;
    Backup: Boolean;
    HasExecutable: Boolean;
    Executable: Boolean;
    HasEncryption: Boolean;
    Encryption: UTF8String;
    HasNonce: Boolean;
    Nonce: UTF8String;
    HasCompression: Boolean;
    Compression: UTF8String;
  end;
  TPatchFileArray = array of TPatchFile;

  TPatchManifest = record
    Version: UTF8String;
    HasPackageUrl: Boolean;
    PackageUrl: UTF8String;
    HasPackagePath: Boolean;
    PackagePath: UTF8String;
    HasPackageSha256: Boolean;
    PackageSha256: UTF8String;
    Files: TPatchFileArray;
  end;

  TGhHttpProgressProc = procedure(BytesDone, BytesTotal: Int64; UserData: Pointer);

function GhIsHttpUrl(const S: UTF8String): Boolean;
function GhReleaseStatePriority(const State: UTF8String): Int32;
procedure GhSortClientGames(var Games: TClientGameArray);

function GhHttpRequest(
  const Method, Url, ContentType, ExtraHeaders: UTF8String;
  const RequestBody: TBytes;
  CancelFlag: TGhCancelFlag;
  ProgressProc: TGhHttpProgressProc;
  ProgressUserData: Pointer;
  out StatusCode: DWORD;
  out ResponseBytes: TBytes;
  out ErrMsg: UTF8String;
  out WasCancelled: Boolean
): Boolean;

function GhFetchBinaryWithServers(
  HasDirect: Boolean; const DirectLocation: UTF8String;
  HasPath: Boolean; const PathLocation: UTF8String;
  const Servers: TDownloadServerArray;
  CancelFlag: TGhCancelFlag;
  ProgressProc: TGhHttpProgressProc;
  ProgressUserData: Pointer;
  out OutBytes: TBytes;
  out ErrMsg: UTF8String;
  out WasCancelled: Boolean
): Boolean;

function GhApiListGames(const Cfg: TLauncherConfig; out Games: TClientGameArray; out ErrMsg: UTF8String): Boolean;
function GhApiGetGame(const Cfg: TLauncherConfig; const Slug: UTF8String; out Game: TClientGame; out ErrMsg: UTF8String): Boolean;
function GhApiListGameVersions(const Cfg: TLauncherConfig; const GameSlug: UTF8String; out Versions: TGameVersionArray; out ErrMsg: UTF8String): Boolean;
function GhApiGetLatestGameVersion(const Cfg: TLauncherConfig; const GameSlug: UTF8String; out Ver: TGameVersion; out ErrMsg: UTF8String): Boolean;
function GhApiGetLatestPatch(
  const Cfg: TLauncherConfig;
  const GameId: UTF8String;
  out Game: TClientGame;
  out Manifest: TPatchManifest;
  out PatchKey: UTF8String;
  out InstallVersion: UTF8String;
  out ErrMsg: UTF8String
): Boolean;

function GhClientGamesToJson(const Games: TClientGameArray): UTF8String;
function GhGameVersionsToJson(const Versions: TGameVersionArray): UTF8String;

// Runtime mode & updater (installed silent Inno Setup OR atomic paired portable swap)
procedure GhSetRuntimePortableMode(IsPortable: Boolean);
function GhIsPortableRuntime: Boolean;
function GhIsPortableExePath(const ExePath: UTF8String): Boolean;
function GhCompareSemver(const A, B: UTF8String): Integer;
function GhBuildAtomicSingleExeSwapScript(
  const CurrentExe, NewExe, BackupExe: UTF8String;
  LauncherPid: DWORD
): UTF8String;
function GhBuildAtomicPortableSwapScript(
  const CurrentExe, CurrentDll, NewExe, NewDll, BackupExe, BackupDll: UTF8String;
  LauncherPid: DWORD;
  const CurrentSqlite: UTF8String = '';
  const NewSqlite: UTF8String = '';
  const BackupSqlite: UTF8String = ''
): UTF8String;
function GhGetPortableUpdateInfoJson(const CurrentVersion: UTF8String; out OutJson: UTF8String; out ErrMsg: UTF8String): Boolean;
function GhInstallPortableUpdate(const CurrentVersion: UTF8String; CancelFlag: TGhCancelFlag; out OutJson: UTF8String; out ErrMsg: UTF8String): Boolean;

implementation

uses
  Windows, gh_winfs, gh_crypto;

type
  HINTERNET = Pointer;
  TURL_COMPONENTS = record
    dwStructSize: DWORD;
    lpszScheme: PWideChar;
    dwSchemeLength: DWORD;
    nScheme: Integer;
    lpszHostName: PWideChar;
    dwHostNameLength: DWORD;
    nPort: Word;
    lpszUserName: PWideChar;
    dwUserNameLength: DWORD;
    lpszPassword: PWideChar;
    dwPasswordLength: DWORD;
    lpszUrlPath: PWideChar;
    dwUrlPathLength: DWORD;
    lpszExtraInfo: PWideChar;
    dwExtraInfoLength: DWORD;
  end;

const
  WINHTTP_ACCESS_TYPE_DEFAULT_PROXY   = 0;
  WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY = 4;
  INTERNET_SCHEME_HTTPS               = 2;
  WINHTTP_FLAG_SECURE                 = $00800000;
  WINHTTP_ADDREQ_FLAG_ADD             = $20000000;
  WINHTTP_ADDREQ_FLAG_REPLACE         = $80000000;
  WINHTTP_QUERY_STATUS_CODE           = 19;
  WINHTTP_QUERY_CONTENT_LENGTH        = 5;
  WINHTTP_QUERY_FLAG_NUMBER           = $20000000;

function WinHttpOpen(
  pszAgentW: PWideChar; dwAccessType: DWORD;
  pszProxyW, pszProxyBypassW: PWideChar; dwFlags: DWORD
): HINTERNET; stdcall; external 'winhttp.dll';

function WinHttpCloseHandle(hInternet: HINTERNET): BOOL; stdcall; external 'winhttp.dll';

function WinHttpCrackUrl(
  pwszUrl: PWideChar; dwUrlLength: DWORD; dwFlags: DWORD;
  var lpUrlComponents: TURL_COMPONENTS
): BOOL; stdcall; external 'winhttp.dll';

function WinHttpConnect(
  hSession: HINTERNET; pswzServerName: PWideChar; nServerPort: Word; dwReserved: DWORD
): HINTERNET; stdcall; external 'winhttp.dll';

function WinHttpOpenRequest(
  hConnect: HINTERNET; pwszVerb, pwszObjectName, pwszVersion, pwszReferrer: PWideChar;
  ppwszAcceptTypes: Pointer; dwFlags: DWORD
): HINTERNET; stdcall; external 'winhttp.dll';

function WinHttpAddRequestHeaders(
  hRequest: HINTERNET; lpszHeaders: PWideChar; dwHeadersLength: DWORD; dwModifiers: DWORD
): BOOL; stdcall; external 'winhttp.dll';

function WinHttpSendRequest(
  hRequest: HINTERNET; lpszHeaders: PWideChar; dwHeadersLength: DWORD;
  lpOptional: Pointer; dwOptionalLength, dwTotalLength: DWORD; dwContext: PtrUInt
): BOOL; stdcall; external 'winhttp.dll';

function WinHttpReceiveResponse(hRequest: HINTERNET; lpReserved: Pointer): BOOL; stdcall; external 'winhttp.dll';

function WinHttpQueryHeaders(
  hRequest: HINTERNET; dwInfoLevel: DWORD; pwszName: PWideChar;
  lpBuffer: Pointer; var lpdwBufferLength: DWORD; lpdwIndex: PDWORD
): BOOL; stdcall; external 'winhttp.dll';

function WinHttpQueryDataAvailable(hRequest: HINTERNET; var lpdwNumberOfBytesAvailable: DWORD): BOOL; stdcall; external 'winhttp.dll';

function WinHttpReadData(
  hRequest: HINTERNET; lpBuffer: Pointer; dwNumberOfBytesToRead: DWORD;
  var lpdwNumberOfBytesRead: DWORD
): BOOL; stdcall; external 'winhttp.dll';

function WinHttpSetTimeouts(
  hInternet: HINTERNET; nResolveTimeout, nConnectTimeout, nSendTimeout, nReceiveTimeout: Integer
): BOOL; stdcall; external 'winhttp.dll';

function GhIsHttpUrl(const S: UTF8String): Boolean;
begin
  Result := (Pos('https://', S) = 1) or (Pos('http://', S) = 1);
end;

function GhReleaseStatePriority(const State: UTF8String): Int32;
begin
  if State = 'Release' then Result := 0
  else if State = 'Beta' then Result := 1
  else if State = 'Coming Soon' then Result := 2
  else Result := 3;
end;

procedure GhSortClientGames(var Games: TClientGameArray);
var
  I, J: SizeInt;
  Tmp: TClientGame;
  PA, PB: Int32;
  Cmp: Integer;
begin
  for I := 0 to High(Games) do
    for J := I + 1 to High(Games) do
    begin
      PA := GhReleaseStatePriority(Games[I].ReleaseState);
      PB := GhReleaseStatePriority(Games[J].ReleaseState);
      if PA <> PB then
        Cmp := PA - PB
      else
        Cmp := CompareStr(LowerCase(Games[I].Title), LowerCase(Games[J].Title));
      if Cmp > 0 then
      begin
        Tmp := Games[I];
        Games[I] := Games[J];
        Games[J] := Tmp;
      end;
    end;
end;

function IsCancelSet(CancelFlag: TGhCancelFlag): Boolean; inline;
begin
  Result := (CancelFlag <> nil) and (InterlockedCompareExchange(CancelFlag^, 0, 0) <> 0);
end;

function GhHttpRequest(
  const Method, Url, ContentType, ExtraHeaders: UTF8String;
  const RequestBody: TBytes;
  CancelFlag: TGhCancelFlag;
  ProgressProc: TGhHttpProgressProc;
  ProgressUserData: Pointer;
  out StatusCode: DWORD;
  out ResponseBytes: TBytes;
  out ErrMsg: UTF8String;
  out WasCancelled: Boolean
): Boolean;
var
  UrlW, HostW, PathW, HeadersW, MethodW: UnicodeString;
  Comps: TURL_COMPONENTS;
  HostBuf: array[0..511] of WideChar;
  PathBuf: array[0..4095] of WideChar;
  ExtraBuf: array[0..2047] of WideChar;
  Session, Connect, Request: HINTERNET;
  ReqFlags, BufLen, ContentLen, Avail, ReadNow: DWORD;
  TotalRead, OldLen: Int64;
  Chunk: array[0..32767] of Byte;
  BodyPtr: Pointer;
begin
  StatusCode := 0;
  SetLength(ResponseBytes, 0);
  ErrMsg := '';
  WasCancelled := False;

  UrlW := Utf8ToWide(Url);
  FillChar(Comps, SizeOf(Comps), 0);
  FillChar(HostBuf, SizeOf(HostBuf), 0);
  FillChar(PathBuf, SizeOf(PathBuf), 0);
  FillChar(ExtraBuf, SizeOf(ExtraBuf), 0);
  Comps.dwStructSize := SizeOf(Comps);
  Comps.lpszHostName := @HostBuf[0];
  Comps.dwHostNameLength := Length(HostBuf);
  Comps.lpszUrlPath := @PathBuf[0];
  Comps.dwUrlPathLength := Length(PathBuf);
  Comps.lpszExtraInfo := @ExtraBuf[0];
  Comps.dwExtraInfoLength := Length(ExtraBuf);

  if not WinHttpCrackUrl(PWideChar(UrlW), DWORD(Length(UrlW)), 0, Comps) then
  begin
    ErrMsg := 'Invalid URL: ' + Url;
    Exit(False);
  end;

  HostW := UnicodeString(PWideChar(@HostBuf[0]));
  PathW := UnicodeString(PWideChar(@PathBuf[0])) + UnicodeString(PWideChar(@ExtraBuf[0]));
  if PathW = '' then PathW := '/';

  Session := WinHttpOpen('GekkaHimaLauncher/1.0', WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY, nil, nil, 0);
  if Session = nil then
    Session := WinHttpOpen('GekkaHimaLauncher/1.0', WINHTTP_ACCESS_TYPE_DEFAULT_PROXY, nil, nil, 0);
  if Session = nil then
  begin
    ErrMsg := 'WinHttpOpen failed (os error ' + IntToStr(GetLastError) + ')';
    Exit(False);
  end;
  try
    WinHttpSetTimeouts(Session, 15000, 15000, 30000, 60000);
    Connect := WinHttpConnect(Session, PWideChar(HostW), Comps.nPort, 0);
    if Connect = nil then
    begin
      ErrMsg := 'WinHttpConnect failed for ' + Url + ' (os error ' + IntToStr(GetLastError) + ')';
      Exit(False);
    end;
    try
      ReqFlags := 0;
      if Comps.nScheme = INTERNET_SCHEME_HTTPS then
        ReqFlags := WINHTTP_FLAG_SECURE;
      MethodW := Utf8ToWide(Method);
      Request := WinHttpOpenRequest(Connect, PWideChar(MethodW), PWideChar(PathW), nil, nil, nil, ReqFlags);
      if Request = nil then
      begin
        ErrMsg := 'WinHttpOpenRequest failed (os error ' + IntToStr(GetLastError) + ')';
        Exit(False);
      end;
      try
        HeadersW := '';
        if ContentType <> '' then
          HeadersW := HeadersW + Utf8ToWide('Content-Type: ' + ContentType + #13#10);
        if ExtraHeaders <> '' then
          HeadersW := HeadersW + Utf8ToWide(ExtraHeaders);
        if HeadersW <> '' then
          WinHttpAddRequestHeaders(Request, PWideChar(HeadersW), DWORD(Length(HeadersW)), WINHTTP_ADDREQ_FLAG_ADD or WINHTTP_ADDREQ_FLAG_REPLACE);

        if Length(RequestBody) > 0 then BodyPtr := @RequestBody[0] else BodyPtr := nil;
        if not WinHttpSendRequest(Request, nil, 0, BodyPtr, DWORD(Length(RequestBody)), DWORD(Length(RequestBody)), 0) then
        begin
          ErrMsg := 'Không thể kết nối đến máy chủ (' + Url + '): WinHTTP error ' + IntToStr(GetLastError);
          Exit(False);
        end;

        if not WinHttpReceiveResponse(Request, nil) then
        begin
          ErrMsg := 'Không nhận được phản hồi từ máy chủ (' + Url + '): WinHTTP error ' + IntToStr(GetLastError);
          Exit(False);
        end;

        BufLen := SizeOf(StatusCode);
        if not WinHttpQueryHeaders(Request, WINHTTP_QUERY_STATUS_CODE or WINHTTP_QUERY_FLAG_NUMBER, nil, @StatusCode, BufLen, nil) then
          StatusCode := 0;

        ContentLen := 0;
        BufLen := SizeOf(ContentLen);
        if not WinHttpQueryHeaders(Request, WINHTTP_QUERY_CONTENT_LENGTH or WINHTTP_QUERY_FLAG_NUMBER, nil, @ContentLen, BufLen, nil) then
          ContentLen := 0;

        TotalRead := 0;
        repeat
          if IsCancelSet(CancelFlag) then
          begin
            WasCancelled := True;
            ErrMsg := 'Đã hủy tải xuống theo yêu cầu người dùng.';
            SetLength(ResponseBytes, 0);
            Exit(False);
          end;

          Avail := 0;
          if not WinHttpQueryDataAvailable(Request, Avail) then
          begin
            ErrMsg := 'WinHttpQueryDataAvailable failed (os error ' + IntToStr(GetLastError) + ')';
            SetLength(ResponseBytes, 0);
            Exit(False);
          end;
          if Avail = 0 then Break;
          if Avail > SizeOf(Chunk) then Avail := SizeOf(Chunk);

          ReadNow := 0;
          if not WinHttpReadData(Request, @Chunk[0], Avail, ReadNow) then
          begin
            ErrMsg := 'WinHttpReadData failed (os error ' + IntToStr(GetLastError) + ')';
            SetLength(ResponseBytes, 0);
            Exit(False);
          end;
          if ReadNow = 0 then Break;

          OldLen := Length(ResponseBytes);
          SetLength(ResponseBytes, OldLen + ReadNow);
          Move(Chunk[0], ResponseBytes[OldLen], ReadNow);
          Inc(TotalRead, ReadNow);

          if Assigned(ProgressProc) then
            ProgressProc(TotalRead, Int64(ContentLen), ProgressUserData);
        until False;

        Result := True;
      finally
        WinHttpCloseHandle(Request);
      end;
    finally
      WinHttpCloseHandle(Connect);
    end;
  finally
    WinHttpCloseHandle(Session);
  end;
end;

function GhFetchBinaryWithServers(
  HasDirect: Boolean; const DirectLocation: UTF8String;
  HasPath: Boolean; const PathLocation: UTF8String;
  const Servers: TDownloadServerArray;
  CancelFlag: TGhCancelFlag;
  ProgressProc: TGhHttpProgressProc;
  ProgressUserData: Pointer;
  out OutBytes: TBytes;
  out ErrMsg: UTF8String;
  out WasCancelled: Boolean
): Boolean;
var
  Candidates: array of UTF8String;
  Reasons: UTF8String;
  I: SizeInt;
  StatusCode: DWORD;
  ReqEmpty: TBytes;
  LocalErr: UTF8String;

  procedure AddCandidate(const U: UTF8String);
  var
    K: SizeInt;
  begin
    if Trim(U) = '' then Exit;
    for K := 0 to High(Candidates) do
      if Candidates[K] = U then Exit;
    K := Length(Candidates);
    SetLength(Candidates, K + 1);
    Candidates[K] := U;
  end;

  procedure AddServerUrls(const Rel: UTF8String);
  var
    SIdx: SizeInt;
    Base, CleanRel: UTF8String;
  begin
    CleanRel := Rel;
    while (Length(CleanRel) > 0) and (CleanRel[1] = '/') do Delete(CleanRel, 1, 1);
    for SIdx := 0 to High(Servers) do
    begin
      if not Servers[SIdx].Enabled then Continue;
      Base := Servers[SIdx].BaseUrl;
      while (Length(Base) > 0) and (Base[Length(Base)] = '/') do SetLength(Base, Length(Base) - 1);
      AddCandidate(Base + '/' + CleanRel);
    end;
  end;

begin
  SetLength(OutBytes, 0);
  ErrMsg := '';
  WasCancelled := False;
  SetLength(Candidates, 0);
  SetLength(ReqEmpty, 0);

  if HasDirect and (Trim(DirectLocation) <> '') then
  begin
    if GhIsHttpUrl(DirectLocation) then AddCandidate(DirectLocation)
    else AddServerUrls(DirectLocation);
  end;
  if HasPath and (Trim(PathLocation) <> '') then
  begin
    if GhIsHttpUrl(PathLocation) then AddCandidate(PathLocation)
    else AddServerUrls(PathLocation);
  end;

  if Length(Candidates) = 0 then
  begin
    ErrMsg := 'No download URL candidates found from config and manifest';
    Exit(False);
  end;

  Reasons := '';
  for I := 0 to High(Candidates) do
  begin
    if GhHttpRequest('GET', Candidates[I], '', '', ReqEmpty, CancelFlag, ProgressProc, ProgressUserData, StatusCode, OutBytes, LocalErr, WasCancelled) then
    begin
      if (StatusCode >= 200) and (StatusCode < 300) then
        Exit(True);
      if Reasons <> '' then Reasons := Reasons + ' | ';
      Reasons := Reasons + Candidates[I] + ': HTTP ' + IntToStr(StatusCode);
    end
    else
    begin
      if WasCancelled then
      begin
        ErrMsg := LocalErr;
        Exit(False);
      end;
      if Reasons <> '' then Reasons := Reasons + ' | ';
      Reasons := Reasons + Candidates[I] + ': ' + LocalErr;
    end;
  end;

  SetLength(OutBytes, 0);
  ErrMsg := 'Failed to download from all configured servers. Tried: ' + Reasons;
  Result := False;
end;

function JStr(Obj: TJSONObject; const Key: string; const Def: UTF8String = ''): UTF8String;
var
  D: TJSONData;
begin
  D := Obj.Find(Key);
  if (D <> nil) and (D.JSONType = jtString) then Result := UTF8String(D.AsString) else Result := Def;
end;

procedure JOptStr(Obj: TJSONObject; const Key: string; out HasVal: Boolean; out Val: UTF8String);
var
  D: TJSONData;
begin
  HasVal := False;
  Val := '';
  D := Obj.Find(Key);
  if (D <> nil) and (D.JSONType = jtString) then
  begin
    HasVal := True;
    Val := UTF8String(D.AsString);
  end;
end;

procedure ParsePatchManifestObj(Obj: TJSONObject; out M: TPatchManifest);
var
  Arr: TJSONArray;
  FObj: TJSONObject;
  D: TJSONData;
  I: Integer;
begin
  FillChar(M, SizeOf(M), 0);
  M.Version := JStr(Obj, 'version');
  JOptStr(Obj, 'packageUrl', M.HasPackageUrl, M.PackageUrl);
  JOptStr(Obj, 'packagePath', M.HasPackagePath, M.PackagePath);
  JOptStr(Obj, 'packageSha256', M.HasPackageSha256, M.PackageSha256);

  Arr := Obj.Find('files') as TJSONArray;
  if Arr <> nil then
  begin
    SetLength(M.Files, Arr.Count);
    for I := 0 to Arr.Count - 1 do
    begin
      FObj := Arr.Objects[I];
      M.Files[I].RelativePath := JStr(FObj, 'relativePath');
      JOptStr(FObj, 'encryptedUrl', M.Files[I].HasEncryptedUrl, M.Files[I].EncryptedUrl);
      JOptStr(FObj, 'encryptedPath', M.Files[I].HasEncryptedPath, M.Files[I].EncryptedPath);
      JOptStr(FObj, 'encryptedBase64', M.Files[I].HasEncryptedBase64, M.Files[I].EncryptedBase64);
      JOptStr(FObj, 'sha256', M.Files[I].HasSha256, M.Files[I].Sha256);
      D := FObj.Find('backup');
      if (D <> nil) and (D.JSONType = jtBoolean) then
      begin
        M.Files[I].HasBackup := True;
        M.Files[I].Backup := D.AsBoolean;
      end;
      D := FObj.Find('executable');
      if (D <> nil) and (D.JSONType = jtBoolean) then
      begin
        M.Files[I].HasExecutable := True;
        M.Files[I].Executable := D.AsBoolean;
      end;
      JOptStr(FObj, 'encryption', M.Files[I].HasEncryption, M.Files[I].Encryption);
      JOptStr(FObj, 'nonce', M.Files[I].HasNonce, M.Files[I].Nonce);
      JOptStr(FObj, 'compression', M.Files[I].HasCompression, M.Files[I].Compression);
    end;
  end;
end;

procedure MapProtoGameObj(Obj: TJSONObject; out G: TClientGame);
var
  VerArr: TJSONArray;
  FirstVer, ManObj: TJSONObject;
  PkgUrl, PkgPath: UTF8String;
  HasPkgUrl, HasPkgPath: Boolean;
begin
  FillChar(G, SizeOf(G), 0);
  G.Id := JStr(Obj, 'id');
  G.Slug := JStr(Obj, 'slug');
  G.Title := JStr(Obj, 'title');
  G.Description := JStr(Obj, 'description');
  G.Note := JStr(Obj, 'note');
  G.Credits := JStr(Obj, 'credits');
  G.ImageUrl := JStr(Obj, 'imageUrl');
  G.ReleaseState := JStr(Obj, 'releaseState');
  if Trim(G.ReleaseState) = '' then G.ReleaseState := 'Unknown';
  G.UpdatedAt := JStr(Obj, 'updatedAt');
  if Trim(G.UpdatedAt) = '' then G.UpdatedAt := GhNowRfc3339;

  JOptStr(Obj, 'engineProfileId', G.HasEngineProfileId, G.EngineProfileId);
  JOptStr(Obj, 'patchSubpathOverride', G.HasPatchSubpathOverride, G.PatchSubpathOverride);
  JOptStr(Obj, 'backupSubpathOverride', G.HasBackupSubpathOverride, G.BackupSubpathOverride);
  JOptStr(Obj, 'steamId', G.HasSteamId, G.SteamId);

  VerArr := Obj.Find('versions') as TJSONArray;
  if (VerArr <> nil) and (VerArr.Count > 0) then
  begin
    FirstVer := VerArr.Objects[0];
    G.LatestVersion := JStr(FirstVer, 'version');
    G.LatestChangelog := JStr(FirstVer, 'changelog');
    G.PatchKey := JStr(FirstVer, 'patchKey');
    JOptStr(FirstVer, 'publishedAt', G.HasLatestPublishedAt, G.LatestPublishedAt);
    if Trim(G.LatestPublishedAt) = '' then G.HasLatestPublishedAt := False;

    ManObj := FirstVer.Find('patchManifest') as TJSONObject;
    if ManObj <> nil then
    begin
      JOptStr(ManObj, 'packageUrl', HasPkgUrl, PkgUrl);
      JOptStr(ManObj, 'packagePath', HasPkgPath, PkgPath);
      if HasPkgUrl and (Trim(PkgUrl) <> '') then
        G.PatchManifestUrl := PkgUrl
      else if HasPkgPath and (Trim(PkgPath) <> '') then
        G.PatchManifestUrl := PkgPath
      else
        G.PatchManifestUrl := 'inline://' + G.Slug + '/' + G.LatestVersion;
    end
    else
      G.PatchManifestUrl := 'inline://' + G.Slug + '/' + G.LatestVersion;
  end
  else
    G.PatchManifestUrl := 'inline://' + G.Slug + '/';

  G.VietnameseVersion := JStr(Obj, 'vietnameseVersion');
  if Trim(G.VietnameseVersion) = '' then
  begin
    if G.LatestVersion <> '' then G.VietnameseVersion := G.LatestVersion
    else G.VietnameseVersion := '1.0.0';
  end;
end;

procedure MapProtoVersionObj(Obj: TJSONObject; const GameSlug: UTF8String; out V: TGameVersion);
var
  ManObj: TJSONObject;
  PkgUrl, PkgPath: UTF8String;
  HasPkgUrl, HasPkgPath: Boolean;
begin
  FillChar(V, SizeOf(V), 0);
  V.Version := JStr(Obj, 'version');
  V.Changelog := JStr(Obj, 'changelog');
  V.PatchKey := JStr(Obj, 'patchKey');
  JOptStr(Obj, 'publishedAt', V.HasPublishedAt, V.PublishedAt);
  if Trim(V.PublishedAt) = '' then V.HasPublishedAt := False;

  ManObj := Obj.Find('patchManifest') as TJSONObject;
  if ManObj <> nil then
  begin
    JOptStr(ManObj, 'packageUrl', HasPkgUrl, PkgUrl);
    JOptStr(ManObj, 'packagePath', HasPkgPath, PkgPath);
    if HasPkgUrl and (Trim(PkgUrl) <> '') then V.PatchManifestUrl := PkgUrl
    else if HasPkgPath and (Trim(PkgPath) <> '') then V.PatchManifestUrl := PkgPath
    else V.PatchManifestUrl := 'inline://' + GameSlug + '/' + V.Version;
  end
  else
    V.PatchManifestUrl := 'inline://' + GameSlug + '/' + V.Version;
end;

function CallRpcJson(
  const Cfg: TLauncherConfig;
  const MethodName, ReqJsonText: UTF8String;
  out ResData: TJSONData;
  out ErrMsg: UTF8String
): Boolean;
var
  Url, Secret, ExtraHdrs, BodyText: UTF8String;
  ReqBytes, ResBytes: TBytes;
  StatusCode: DWORD;
  WasCancelled: Boolean;
  ErrData: TJSONData;
begin
  ResData := nil;
  ErrMsg := '';
  Url := GhResolveApiBaseUrl(Cfg) + '/gekkahima.v1.LauncherPublicService/' + MethodName;
  Secret := GhResolveApiSecret(Cfg);
  ExtraHdrs := '';
  if Secret <> '' then
    ExtraHdrs := 'x-launcher-key: ' + Secret + #13#10;

  SetLength(ReqBytes, Length(ReqJsonText));
  if Length(ReqJsonText) > 0 then Move(ReqJsonText[1], ReqBytes[0], Length(ReqJsonText));

  if not GhHttpRequest('POST', Url, 'application/json', ExtraHdrs, ReqBytes, nil, nil, nil, StatusCode, ResBytes, ErrMsg, WasCancelled) then
    Exit(False);

  SetLength(BodyText, Length(ResBytes));
  if Length(ResBytes) > 0 then Move(ResBytes[0], BodyText[1], Length(ResBytes));

  if (StatusCode >= 200) and (StatusCode < 300) then
  begin
    try
      ResData := GetJSON(String(BodyText));
      Result := ResData <> nil;
      if not Result then
        ErrMsg := 'Phản hồi JSON rỗng từ API (' + MethodName + ')';
    except
      on E: Exception do
      begin
        ErrMsg := 'Phản hồi không hợp lệ từ API (' + MethodName + '): ' + UTF8String(E.Message);
        Result := False;
      end;
    end;
  end
  else
  begin
    ErrData := nil;
    try
      ErrData := GetJSON(String(BodyText));
      if (ErrData <> nil) and (ErrData.JSONType = jtObject) and (TJSONObject(ErrData).Find('error') <> nil) then
        ErrMsg := 'Lỗi từ API (' + MethodName + '): ' + UTF8String(TJSONObject(ErrData).Get('error', ''))
      else
        ErrMsg := 'API trả về lỗi HTTP ' + IntToStr(StatusCode) + ' (' + MethodName + ')';
    except
      ErrMsg := 'API trả về lỗi HTTP ' + IntToStr(StatusCode) + ' (' + MethodName + ')';
    end;
    ErrData.Free;
    Result := False;
  end;
end;

function GhApiListGames(const Cfg: TLauncherConfig; out Games: TClientGameArray; out ErrMsg: UTF8String): Boolean;
var
  Res: TJSONData;
  Arr: TJSONArray;
  I: Integer;
begin
  SetLength(Games, 0);
  if not CallRpcJson(Cfg, 'ListGames', '{}', Res, ErrMsg) then Exit(False);
  try
    if Res.JSONType <> jtObject then begin ErrMsg := 'Invalid ListGames response'; Exit(False); end;
    Arr := TJSONObject(Res).Find('games') as TJSONArray;
    if Arr <> nil then
    begin
      SetLength(Games, Arr.Count);
      for I := 0 to Arr.Count - 1 do
        MapProtoGameObj(Arr.Objects[I], Games[I]);
    end;
    GhSortClientGames(Games);
    Result := True;
  finally
    Res.Free;
  end;
end;

function GhApiGetGame(const Cfg: TLauncherConfig; const Slug: UTF8String; out Game: TClientGame; out ErrMsg: UTF8String): Boolean;
var
  ReqObj: TJSONObject;
  Res: TJSONData;
begin
  FillChar(Game, SizeOf(Game), 0);
  ReqObj := TJSONObject.Create;
  try
    ReqObj.Add('slug', String(Slug));
    if not CallRpcJson(Cfg, 'GetGame', UTF8String(ReqObj.AsJSON), Res, ErrMsg) then Exit(False);
  finally
    ReqObj.Free;
  end;
  try
    if Res.JSONType <> jtObject then begin ErrMsg := 'Invalid GetGame response'; Exit(False); end;
    MapProtoGameObj(TJSONObject(Res), Game);
    Result := True;
  finally
    Res.Free;
  end;
end;

function GhApiListGameVersions(const Cfg: TLauncherConfig; const GameSlug: UTF8String; out Versions: TGameVersionArray; out ErrMsg: UTF8String): Boolean;
var
  ReqObj: TJSONObject;
  Res: TJSONData;
  Arr: TJSONArray;
  I: Integer;
begin
  SetLength(Versions, 0);
  ReqObj := TJSONObject.Create;
  try
    ReqObj.Add('gameSlug', String(GameSlug));
    if not CallRpcJson(Cfg, 'ListGameVersions', UTF8String(ReqObj.AsJSON), Res, ErrMsg) then Exit(False);
  finally
    ReqObj.Free;
  end;
  try
    if Res.JSONType <> jtObject then begin ErrMsg := 'Invalid ListGameVersions response'; Exit(False); end;
    Arr := TJSONObject(Res).Find('versions') as TJSONArray;
    if Arr <> nil then
    begin
      SetLength(Versions, Arr.Count);
      for I := 0 to Arr.Count - 1 do
        MapProtoVersionObj(Arr.Objects[I], GameSlug, Versions[I]);
    end;
    Result := True;
  finally
    Res.Free;
  end;
end;

function GhApiGetLatestGameVersion(const Cfg: TLauncherConfig; const GameSlug: UTF8String; out Ver: TGameVersion; out ErrMsg: UTF8String): Boolean;
var
  ReqObj: TJSONObject;
  Res: TJSONData;
begin
  FillChar(Ver, SizeOf(Ver), 0);
  ReqObj := TJSONObject.Create;
  try
    ReqObj.Add('gameSlug', String(GameSlug));
    if not CallRpcJson(Cfg, 'GetLatestGameVersion', UTF8String(ReqObj.AsJSON), Res, ErrMsg) then Exit(False);
  finally
    ReqObj.Free;
  end;
  try
    if Res.JSONType <> jtObject then begin ErrMsg := 'Invalid GetLatestGameVersion response'; Exit(False); end;
    MapProtoVersionObj(TJSONObject(Res), GameSlug, Ver);
    Result := True;
  finally
    Res.Free;
  end;
end;

function GhApiGetLatestPatch(
  const Cfg: TLauncherConfig;
  const GameId: UTF8String;
  out Game: TClientGame;
  out Manifest: TPatchManifest;
  out PatchKey: UTF8String;
  out InstallVersion: UTF8String;
  out ErrMsg: UTF8String
): Boolean;
var
  ReqObj, RootObj, GameObj, VerObj, ManObj: TJSONObject;
  Res: TJSONData;
begin
  FillChar(Game, SizeOf(Game), 0);
  FillChar(Manifest, SizeOf(Manifest), 0);
  PatchKey := '';
  InstallVersion := '';

  ReqObj := TJSONObject.Create;
  try
    ReqObj.Add('gameId', String(GameId));
    if not CallRpcJson(Cfg, 'GetLatestPatch', UTF8String(ReqObj.AsJSON), Res, ErrMsg) then Exit(False);
  finally
    ReqObj.Free;
  end;
  try
    if Res.JSONType <> jtObject then begin ErrMsg := 'Invalid GetLatestPatch response'; Exit(False); end;
    RootObj := TJSONObject(Res);
    GameObj := RootObj.Find('game') as TJSONObject;
    VerObj := RootObj.Find('version') as TJSONObject;
    if (GameObj = nil) or (VerObj = nil) then
    begin
      ErrMsg := 'GetLatestPatch missing game or version object';
      Exit(False);
    end;
    MapProtoGameObj(GameObj, Game);
    InstallVersion := JStr(VerObj, 'version');
    PatchKey := Trim(JStr(VerObj, 'patchKey'));
    if PatchKey = '' then
    begin
      ErrMsg := 'Game "' + Game.Slug + '" version "' + InstallVersion + '" is missing patchKey';
      Exit(False);
    end;
    ManObj := VerObj.Find('patchManifest') as TJSONObject;
    if ManObj = nil then
    begin
      ErrMsg := 'Game "' + Game.Slug + '" version "' + InstallVersion + '" is missing patchManifest';
      Exit(False);
    end;
    ParsePatchManifestObj(ManObj, Manifest);
    Result := True;
  finally
    Res.Free;
  end;
end;

function GhClientGamesToJson(const Games: TClientGameArray): UTF8String;
var
  Arr: TJSONArray;
  Obj: TJSONObject;
  I: SizeInt;
begin
  Arr := TJSONArray.Create;
  try
    for I := 0 to High(Games) do
    begin
      Obj := TJSONObject.Create;
      Obj.Add('id', String(Games[I].Id));
      Obj.Add('slug', String(Games[I].Slug));
      Obj.Add('title', String(Games[I].Title));
      Obj.Add('description', String(Games[I].Description));
      Obj.Add('note', String(Games[I].Note));
      Obj.Add('vietnameseVersion', String(Games[I].VietnameseVersion));
      Obj.Add('credits', String(Games[I].Credits));
      Obj.Add('imageUrl', String(Games[I].ImageUrl));
      Obj.Add('releaseState', String(Games[I].ReleaseState));
      Obj.Add('patchManifestUrl', String(Games[I].PatchManifestUrl));
      Obj.Add('patchKey', String(Games[I].PatchKey));
      Obj.Add('updatedAt', String(Games[I].UpdatedAt));
      Obj.Add('latestVersion', String(Games[I].LatestVersion));
      Obj.Add('latestChangelog', String(Games[I].LatestChangelog));
      if Games[I].HasLatestPublishedAt then Obj.Add('latestPublishedAt', String(Games[I].LatestPublishedAt));
      if Games[I].HasEngineProfileId then Obj.Add('engineProfileId', String(Games[I].EngineProfileId));
      if Games[I].HasPatchSubpathOverride then Obj.Add('patchSubpathOverride', String(Games[I].PatchSubpathOverride));
      if Games[I].HasBackupSubpathOverride then Obj.Add('backupSubpathOverride', String(Games[I].BackupSubpathOverride));
      if Games[I].HasSteamId then Obj.Add('steamId', String(Games[I].SteamId));
      Arr.Add(Obj);
    end;
    Result := UTF8String(Arr.AsJSON);
  finally
    Arr.Free;
  end;
end;

function GhGameVersionsToJson(const Versions: TGameVersionArray): UTF8String;
var
  Arr: TJSONArray;
  Obj: TJSONObject;
  I: SizeInt;
begin
  Arr := TJSONArray.Create;
  try
    for I := 0 to High(Versions) do
    begin
      Obj := TJSONObject.Create;
      Obj.Add('version', String(Versions[I].Version));
      Obj.Add('changelog', String(Versions[I].Changelog));
      Obj.Add('patchManifestUrl', String(Versions[I].PatchManifestUrl));
      Obj.Add('patchKey', String(Versions[I].PatchKey));
      if Versions[I].HasPublishedAt then Obj.Add('publishedAt', String(Versions[I].PublishedAt));
      Arr.Add(Obj);
    end;
    Result := UTF8String(Arr.AsJSON);
  finally
    Arr.Free;
  end;
end;

var
  GHasExplicitRuntimeMode: Boolean = False;
  GExplicitRuntimeIsPortable: Boolean = False;

procedure GhSetRuntimePortableMode(IsPortable: Boolean);
begin
  GHasExplicitRuntimeMode := True;
  GExplicitRuntimeIsPortable := IsPortable;
end;

function GhIsPortableRuntime: Boolean;
begin
  if GHasExplicitRuntimeMode then
    Exit(GExplicitRuntimeIsPortable);
  Result := GhIsPortableExePath(GhGetExePath);
end;

function GhIsPortableExePath(const ExePath: UTF8String): Boolean;
var
  MarkerPath: UTF8String;
begin
  if GHasExplicitRuntimeMode then
    Exit(GExplicitRuntimeIsPortable);
  if Pos('portable', LowerCase(GhFileName(ExePath))) > 0 then
    Exit(True);
  MarkerPath := GhJoinPath(GhParentDir(ExePath), 'portable.marker');
  Result := GhFileExists(MarkerPath);
end;

function NormalizeVer(const Raw: UTF8String): UTF8String;
begin
  Result := Trim(Raw);
  if (Length(Result) > 0) and ((Result[1] = 'v') or (Result[1] = 'V')) then
    Delete(Result, 1, 1);
end;

procedure ParseSemverParts(const S: UTF8String; out Major, Minor, Patch: Int64);
var
  Clean, Core: UTF8String;
  DashPos, P1, P2: SizeInt;
begin
  Major := 0; Minor := 0; Patch := 0;
  Clean := NormalizeVer(S);
  DashPos := Pos('-', Clean);
  if DashPos > 0 then Core := Copy(Clean, 1, DashPos - 1) else Core := Clean;
  P1 := Pos('.', Core);
  if P1 = 0 then begin Major := StrToInt64Def(String(Core), 0); Exit; end;
  Major := StrToInt64Def(String(Copy(Core, 1, P1 - 1)), 0);
  Delete(Core, 1, P1);
  P2 := Pos('.', Core);
  if P2 = 0 then begin Minor := StrToInt64Def(String(Core), 0); Exit; end;
  Minor := StrToInt64Def(String(Copy(Core, 1, P2 - 1)), 0);
  Patch := StrToInt64Def(String(Copy(Core, P2 + 1, Length(Core))), 0);
end;

function GhCompareSemver(const A, B: UTF8String): Integer;
var
  AMaj, AMin, APat, BMaj, BMin, BPat: Int64;
begin
  ParseSemverParts(A, AMaj, AMin, APat);
  ParseSemverParts(B, BMaj, BMin, BPat);
  if AMaj <> BMaj then begin if AMaj > BMaj then Exit(1) else Exit(-1); end;
  if AMin <> BMin then begin if AMin > BMin then Exit(1) else Exit(-1); end;
  if APat <> BPat then begin if APat > BPat then Exit(1) else Exit(-1); end;
  Result := 0;
end;

function PsQuote(const S: UTF8String): UTF8String;
begin
  Result := StringReplace(String(S), '''', '''''', [rfReplaceAll]);
end;

function GhBuildAtomicSingleExeSwapScript(
  const CurrentExe, NewExe, BackupExe: UTF8String;
  LauncherPid: DWORD
): UTF8String;
begin
  Result :=
    '$ErrorActionPreference = ''Stop''' + LineEnding +
    '$currentExe = ''' + PsQuote(CurrentExe) + '''' + LineEnding +
    '$newExe = ''' + PsQuote(NewExe) + '''' + LineEnding +
    '$backupExe = ''' + PsQuote(BackupExe) + '''' + LineEnding +
    '$launcherPid = ' + IntToStr(LauncherPid) + LineEnding +
    'for ($i = 0; $i -lt 240; $i++) {' + LineEnding +
    '  if (-not (Get-Process -Id $launcherPid -ErrorAction SilentlyContinue)) { break }' + LineEnding +
    '  Start-Sleep -Milliseconds 500' + LineEnding +
    '}' + LineEnding +
    'for ($i = 0; $i -lt 120; $i++) {' + LineEnding +
    '  try {' + LineEnding +
    '    if (Test-Path -LiteralPath $backupExe) { Remove-Item -LiteralPath $backupExe -Force -ErrorAction SilentlyContinue }' + LineEnding +
    '    if (Test-Path -LiteralPath $currentExe) { Move-Item -LiteralPath $currentExe -Destination $backupExe -Force }' + LineEnding +
    '    Move-Item -LiteralPath $newExe -Destination $currentExe -Force' + LineEnding +
    '    Start-Process -FilePath $currentExe -WorkingDirectory ([System.IO.Path]::GetDirectoryName($currentExe))' + LineEnding +
    '    Start-Sleep -Seconds 2' + LineEnding +
    '    if (Test-Path -LiteralPath $backupExe) { Remove-Item -LiteralPath $backupExe -Force -ErrorAction SilentlyContinue }' + LineEnding +
    '    exit 0' + LineEnding +
    '  } catch {' + LineEnding +
    '    if ((-not (Test-Path -LiteralPath $currentExe)) -and (Test-Path -LiteralPath $backupExe)) { Move-Item -LiteralPath $backupExe -Destination $currentExe -Force -ErrorAction SilentlyContinue }' + LineEnding +
    '    Start-Sleep -Milliseconds 500' + LineEnding +
    '  }' + LineEnding +
    '}' + LineEnding +
    'exit 1' + LineEnding;
end;

function GhBuildAtomicPortableSwapScript(
  const CurrentExe, CurrentDll, NewExe, NewDll, BackupExe, BackupDll: UTF8String;
  LauncherPid: DWORD;
  const CurrentSqlite, NewSqlite, BackupSqlite: UTF8String
): UTF8String;
var
  HasSqlite: Boolean;
  SqliteVars, SqliteClean, SqliteBackup, SqliteMove, SqlitePostClean, SqliteRollback: UTF8String;
begin
  HasSqlite := (CurrentSqlite <> '') and (NewSqlite <> '') and (BackupSqlite <> '');
  if HasSqlite then
  begin
    SqliteVars :=
      '$currentSqlite = ''' + PsQuote(CurrentSqlite) + '''' + LineEnding +
      '$newSqlite = ''' + PsQuote(NewSqlite) + '''' + LineEnding +
      '$backupSqlite = ''' + PsQuote(BackupSqlite) + '''' + LineEnding;
    SqliteClean :=
      '    if (Test-Path -LiteralPath $backupSqlite) { Remove-Item -LiteralPath $backupSqlite -Force -ErrorAction SilentlyContinue }' + LineEnding;
    SqliteBackup :=
      '    if (Test-Path -LiteralPath $currentSqlite) { Move-Item -LiteralPath $currentSqlite -Destination $backupSqlite -Force }' + LineEnding;
    SqliteMove :=
      '    Move-Item -LiteralPath $newSqlite -Destination $currentSqlite -Force' + LineEnding;
    SqlitePostClean :=
      '    if (Test-Path -LiteralPath $backupSqlite) { Remove-Item -LiteralPath $backupSqlite -Force -ErrorAction SilentlyContinue }' + LineEnding;
    SqliteRollback :=
      '    if ((-not (Test-Path -LiteralPath $currentSqlite)) -and (Test-Path -LiteralPath $backupSqlite)) { Move-Item -LiteralPath $backupSqlite -Destination $currentSqlite -Force -ErrorAction SilentlyContinue }' + LineEnding;
  end
  else
  begin
    SqliteVars := '';
    SqliteClean := '';
    SqliteBackup := '';
    SqliteMove := '';
    SqlitePostClean := '';
    SqliteRollback := '';
  end;

  Result :=
    '$ErrorActionPreference = ''Stop''' + LineEnding +
    '$currentExe = ''' + PsQuote(CurrentExe) + '''' + LineEnding +
    '$currentDll = ''' + PsQuote(CurrentDll) + '''' + LineEnding +
    '$newExe = ''' + PsQuote(NewExe) + '''' + LineEnding +
    '$newDll = ''' + PsQuote(NewDll) + '''' + LineEnding +
    '$backupExe = ''' + PsQuote(BackupExe) + '''' + LineEnding +
    '$backupDll = ''' + PsQuote(BackupDll) + '''' + LineEnding +
    SqliteVars +
    '$launcherPid = ' + IntToStr(LauncherPid) + LineEnding +
    'for ($i = 0; $i -lt 240; $i++) {' + LineEnding +
    '  if (-not (Get-Process -Id $launcherPid -ErrorAction SilentlyContinue)) { break }' + LineEnding +
    '  Start-Sleep -Milliseconds 500' + LineEnding +
    '}' + LineEnding +
    'for ($i = 0; $i -lt 120; $i++) {' + LineEnding +
    '  try {' + LineEnding +
    '    if (Test-Path -LiteralPath $backupExe) { Remove-Item -LiteralPath $backupExe -Force -ErrorAction SilentlyContinue }' + LineEnding +
    '    if (Test-Path -LiteralPath $backupDll) { Remove-Item -LiteralPath $backupDll -Force -ErrorAction SilentlyContinue }' + LineEnding +
    SqliteClean +
    '    if (Test-Path -LiteralPath $currentExe) { Move-Item -LiteralPath $currentExe -Destination $backupExe -Force }' + LineEnding +
    '    if (Test-Path -LiteralPath $currentDll) { Move-Item -LiteralPath $currentDll -Destination $backupDll -Force }' + LineEnding +
    SqliteBackup +
    '    Move-Item -LiteralPath $newExe -Destination $currentExe -Force' + LineEnding +
    '    Move-Item -LiteralPath $newDll -Destination $currentDll -Force' + LineEnding +
    SqliteMove +
    '    Start-Process -FilePath $currentExe -WorkingDirectory ([System.IO.Path]::GetDirectoryName($currentExe))' + LineEnding +
    '    Start-Sleep -Seconds 2' + LineEnding +
    '    if (Test-Path -LiteralPath $backupExe) { Remove-Item -LiteralPath $backupExe -Force -ErrorAction SilentlyContinue }' + LineEnding +
    '    if (Test-Path -LiteralPath $backupDll) { Remove-Item -LiteralPath $backupDll -Force -ErrorAction SilentlyContinue }' + LineEnding +
    SqlitePostClean +
    '    exit 0' + LineEnding +
    '  } catch {' + LineEnding +
    '    if ((-not (Test-Path -LiteralPath $currentExe)) -and (Test-Path -LiteralPath $backupExe)) { Move-Item -LiteralPath $backupExe -Destination $currentExe -Force -ErrorAction SilentlyContinue }' + LineEnding +
    '    if ((-not (Test-Path -LiteralPath $currentDll)) -and (Test-Path -LiteralPath $backupDll)) { Move-Item -LiteralPath $backupDll -Destination $currentDll -Force -ErrorAction SilentlyContinue }' + LineEnding +
    SqliteRollback +
    '    Start-Sleep -Milliseconds 500' + LineEnding +
    '  }' + LineEnding +
    '}' + LineEnding +
    'exit 1' + LineEnding;
end;

function FetchGithubLatestReleaseJson(out RootObj: TJSONObject; out ErrMsg: UTF8String): Boolean;
var
  Url, Body: UTF8String;
  ReqEmpty, ResBytes: TBytes;
  StatusCode: DWORD;
  WasCancelled: Boolean;
  Parsed: TJSONData;
begin
  RootObj := nil;
  ErrMsg := '';
  SetLength(ReqEmpty, 0);
  Url := 'https://api.github.com/repos/' + PUBLIC_RELEASES_OWNER + '/' + PUBLIC_RELEASES_REPO + '/releases/latest';
  if not GhHttpRequest('GET', Url, '', 'Accept: application/vnd.github+json'#13#10, ReqEmpty, nil, nil, nil, StatusCode, ResBytes, ErrMsg, WasCancelled) then
    Exit(False);
  if (StatusCode < 200) or (StatusCode >= 300) then
  begin
    ErrMsg := 'Không thể lấy thông tin release mới nhất: HTTP ' + IntToStr(StatusCode);
    Exit(False);
  end;
  SetLength(Body, Length(ResBytes));
  if Length(ResBytes) > 0 then Move(ResBytes[0], Body[1], Length(ResBytes));
  try
    Parsed := GetJSON(String(Body));
    if (Parsed = nil) or (Parsed.JSONType <> jtObject) then
    begin
      Parsed.Free;
      ErrMsg := 'Invalid GitHub release JSON';
      Exit(False);
    end;
    RootObj := TJSONObject(Parsed);
    Result := True;
  except
    on E: Exception do
    begin
      ErrMsg := UTF8String(E.Message);
      Result := False;
    end;
  end;
end;

function FindPortableAsset(ReleaseObj: TJSONObject): TJSONObject;
var
  Arr: TJSONArray;
  I: Integer;
  Item: TJSONObject;
  NameLower: UTF8String;
begin
  Result := nil;
  Arr := ReleaseObj.Find('assets') as TJSONArray;
  if Arr = nil then Exit;
  // Prefer true single-file portable executable (*_x64-portable.exe), with legacy *_x64-portable.zip fallback
  for I := 0 to Arr.Count - 1 do
  begin
    Item := Arr.Objects[I];
    NameLower := LowerCase(JStr(Item, 'name'));
    if (Length(NameLower) >= Length(PORTABLE_EXE_SUFFIX)) and
       (Copy(NameLower, Length(NameLower) - Length(PORTABLE_EXE_SUFFIX) + 1, Length(PORTABLE_EXE_SUFFIX)) = PORTABLE_EXE_SUFFIX) then
      Exit(Item);
  end;
  for I := 0 to Arr.Count - 1 do
  begin
    Item := Arr.Objects[I];
    NameLower := LowerCase(JStr(Item, 'name'));
    if (Length(NameLower) >= Length(PORTABLE_ZIP_SUFFIX)) and
       (Copy(NameLower, Length(NameLower) - Length(PORTABLE_ZIP_SUFFIX) + 1, Length(PORTABLE_ZIP_SUFFIX)) = PORTABLE_ZIP_SUFFIX) then
      Exit(Item);
  end;
end;

function FindInstallerAsset(ReleaseObj: TJSONObject): TJSONObject;
var
  Arr: TJSONArray;
  I: Integer;
  Item: TJSONObject;
  NameLower: UTF8String;
begin
  Result := nil;
  Arr := ReleaseObj.Find('assets') as TJSONArray;
  if Arr = nil then Exit;
  for I := 0 to Arr.Count - 1 do
  begin
    Item := Arr.Objects[I];
    NameLower := LowerCase(JStr(Item, 'name'));
    if (Length(NameLower) >= Length(SETUP_EXE_SUFFIX)) and
       (Copy(NameLower, Length(NameLower) - Length(SETUP_EXE_SUFFIX) + 1, Length(SETUP_EXE_SUFFIX)) = SETUP_EXE_SUFFIX) then
      Exit(Item);
  end;
  for I := 0 to Arr.Count - 1 do
  begin
    Item := Arr.Objects[I];
    NameLower := LowerCase(JStr(Item, 'name'));
    if (Length(NameLower) >= Length(SETUP_EXE_FALLBACK_SUFFIX)) and
       (Copy(NameLower, Length(NameLower) - Length(SETUP_EXE_FALLBACK_SUFFIX) + 1, Length(SETUP_EXE_FALLBACK_SUFFIX)) = SETUP_EXE_FALLBACK_SUFFIX) then
      Exit(Item);
  end;
end;

function GhGetPortableUpdateInfoJson(const CurrentVersion: UTF8String; out OutJson: UTF8String; out ErrMsg: UTF8String): Boolean;
var
  RelObj, AssetObj, OutObj, AssetOut: TJSONObject;
  RuntimeMode, TagName, LatestVer, HtmlUrl: UTF8String;
  IsPortable, Avail: Boolean;
begin
  OutJson := '';
  ErrMsg := '';
  IsPortable := GhIsPortableRuntime;
  if IsPortable then RuntimeMode := 'portable' else RuntimeMode := 'installed';

  if not FetchGithubLatestReleaseJson(RelObj, ErrMsg) then Exit(False);
  try
    TagName := JStr(RelObj, 'tag_name');
    LatestVer := NormalizeVer(TagName);
    if IsPortable then
      AssetObj := FindPortableAsset(RelObj)
    else
      AssetObj := FindInstallerAsset(RelObj);
    Avail := (AssetObj <> nil) and (GhCompareSemver(LatestVer, CurrentVersion) > 0);
    HtmlUrl := Trim(JStr(RelObj, 'html_url'));
    if HtmlUrl = '' then
      HtmlUrl := 'https://github.com/' + PUBLIC_RELEASES_OWNER + '/' + PUBLIC_RELEASES_REPO + '/releases/latest';

    OutObj := TJSONObject.Create;
    try
      OutObj.Add('currentVersion', String(NormalizeVer(CurrentVersion)));
      OutObj.Add('updateAvailable', Avail);
      OutObj.Add('latestVersion', String(LatestVer));
      OutObj.Add('releaseNotes', String(JStr(RelObj, 'body')));
      OutObj.Add('releasePageUrl', String(HtmlUrl));
      OutObj.Add('publishedAt', String(JStr(RelObj, 'published_at')));
      OutObj.Add('runtimeMode', String(RuntimeMode));
      if AssetObj <> nil then
      begin
        AssetOut := TJSONObject.Create;
        AssetOut.Add('name', String(JStr(AssetObj, 'name')));
        AssetOut.Add('browserDownloadUrl', String(JStr(AssetObj, 'browser_download_url')));
        AssetOut.Add('size', AssetObj.Get('size', Int64(0)));
        OutObj.Add('asset', AssetOut);
      end
      else
        OutObj.Add('asset', TJSONNull.Create);
      OutJson := UTF8String(OutObj.AsJSON);
      Result := True;
    finally
      OutObj.Free;
    end;
  finally
    RelObj.Free;
  end;
end;

function GhInstallPortableUpdate(const CurrentVersion: UTF8String; CancelFlag: TGhCancelFlag; out OutJson: UTF8String; out ErrMsg: UTF8String): Boolean;
var
  ExePath, ExeDir, CurrentDll, CurrentSqlite, TempRoot, ExtractDir, ContentRoot: UTF8String;
  AssetName, AssetUrl, DigestStr, ExpectedSha, ActualSha: UTF8String;
  NewExe, NewDll, NewSqlite, BackupExe, BackupDll, BackupSqlite, SetupPath, ScriptPath, ScriptContent: UTF8String;
  RelObj, AssetObj, OutObj: TJSONObject;
  ReqEmpty, AssetBytes, ScriptBytes: TBytes;
  StatusCode: DWORD;
  WasCancelled, IsLocked, IsPortable: Boolean;
  SI: TStartupInfoW;
  PI: TProcessInformation;
  CmdLineW: UnicodeString;
begin
  OutJson := '';
  ErrMsg := '';
  ExePath := GhGetExePath;
  IsPortable := GhIsPortableRuntime;

  if not FetchGithubLatestReleaseJson(RelObj, ErrMsg) then Exit(False);
  try
    if GhCompareSemver(JStr(RelObj, 'tag_name'), CurrentVersion) <= 0 then
    begin
      ErrMsg := 'Bạn đang dùng phiên bản mới nhất rồi.';
      Exit(False);
    end;

    if not IsPortable then
    begin
      // Installed mode: download Inno Setup x64 installer and launch silent atomic upgrade
      AssetObj := FindInstallerAsset(RelObj);
      if AssetObj = nil then
      begin
        ErrMsg := 'Không tìm thấy gói cài đặt Inno Setup (*-setup.exe) trong release mới nhất.';
        Exit(False);
      end;
      AssetName := JStr(AssetObj, 'name');
      AssetUrl := JStr(AssetObj, 'browser_download_url');
      DigestStr := JStr(AssetObj, 'digest');

      SetLength(ReqEmpty, 0);
      if not GhHttpRequest('GET', AssetUrl, '', '', ReqEmpty, CancelFlag, nil, nil, StatusCode, AssetBytes, ErrMsg, WasCancelled) then
        Exit(False);
      if (StatusCode < 200) or (StatusCode >= 300) then
      begin
        ErrMsg := 'Không tải được trình cài đặt mới: HTTP ' + IntToStr(StatusCode);
        Exit(False);
      end;

      if Pos('sha256:', DigestStr) = 1 then
      begin
        ExpectedSha := Copy(DigestStr, 8, Length(DigestStr));
        if not GhSha256Hex(AssetBytes, ActualSha, ErrMsg) then Exit(False);
        if LowerCase(ActualSha) <> LowerCase(ExpectedSha) then
        begin
          ErrMsg := 'Checksum trình cài đặt không khớp: expected "' + ExpectedSha + '", got "' + ActualSha + '"';
          Exit(False);
        end;
      end;

      if not GhCreateTempSubdir('gekkahima-setup-update', TempRoot, ErrMsg) then Exit(False);
      SetupPath := GhJoinPath(TempRoot, GhFileName(AssetName));
      if not GhWriteAllBytes(SetupPath, AssetBytes, ErrMsg, IsLocked) then Exit(False);

      FillChar(SI, SizeOf(SI), 0);
      FillChar(PI, SizeOf(PI), 0);
      SI.cb := SizeOf(SI);
      if Pos('program files', LowerCase(ExePath)) > 0 then
        CmdLineW := Utf8ToWide('"' + SetupPath + '" /VERYSILENT /NORESTART /ALLUSERS /CLOSEAPPLICATIONS /RESTARTAPPLICATIONS')
      else
        CmdLineW := Utf8ToWide('"' + SetupPath + '" /VERYSILENT /NORESTART /CURRENTUSER /CLOSEAPPLICATIONS /RESTARTAPPLICATIONS');
      if not CreateProcessW(nil, PWideChar(CmdLineW), nil, nil, False, 0, nil, nil, SI, PI) then
      begin
        ErrMsg := 'Không khởi chạy được trình cài đặt cập nhật (os error ' + IntToStr(GetLastError) + ')';
        Exit(False);
      end;
      CloseHandle(PI.hThread);
      CloseHandle(PI.hProcess);

      OutObj := TJSONObject.Create;
      try
        OutObj.Add('localPath', String(SetupPath));
        OutObj.Add('fileName', String(AssetName));
        OutObj.Add('runtimeMode', 'installed');
        OutJson := UTF8String(OutObj.AsJSON);
        Result := True;
      finally
        OutObj.Free;
      end;
      Exit;
    end;

    // Portable mode: single-file *_x64-portable.exe atomic self-swap (or legacy *_x64-portable.zip fallback)
    AssetObj := FindPortableAsset(RelObj);
    if AssetObj = nil then
    begin
      ErrMsg := 'Không tìm thấy bản portable (*_x64-portable.exe hoặc *_x64-portable.zip) trong release mới nhất.';
      Exit(False);
    end;

    AssetName := JStr(AssetObj, 'name');
    AssetUrl := JStr(AssetObj, 'browser_download_url');
    DigestStr := JStr(AssetObj, 'digest');

    SetLength(ReqEmpty, 0);
    if not GhHttpRequest('GET', AssetUrl, '', '', ReqEmpty, CancelFlag, nil, nil, StatusCode, AssetBytes, ErrMsg, WasCancelled) then
      Exit(False);
    if (StatusCode < 200) or (StatusCode >= 300) then
    begin
      ErrMsg := 'Không tải được bản portable mới: HTTP ' + IntToStr(StatusCode);
      Exit(False);
    end;

    if Pos('sha256:', DigestStr) = 1 then
    begin
      ExpectedSha := Copy(DigestStr, 8, Length(DigestStr));
      if not GhSha256Hex(AssetBytes, ActualSha, ErrMsg) then Exit(False);
      if LowerCase(ActualSha) <> LowerCase(ExpectedSha) then
      begin
        ErrMsg := 'Checksum bản portable không khớp: expected "' + ExpectedSha + '", got "' + ActualSha + '"';
        Exit(False);
      end;
    end;

    if not GhCreateTempSubdir('gekkahima-portable-update', TempRoot, ErrMsg) then Exit(False);
    BackupExe := ExePath + '.old';

    if Copy(LowerCase(AssetName), Length(AssetName) - 3, 4) = '.exe' then
    begin
      NewExe := GhJoinPath(TempRoot, GhFileName(AssetName));
      if not GhWriteAllBytes(NewExe, AssetBytes, ErrMsg, IsLocked) then Exit(False);
      ScriptPath := GhJoinPath(TempRoot, 'swap-portable-exe.ps1');
      ScriptContent := GhBuildAtomicSingleExeSwapScript(ExePath, NewExe, BackupExe, GetCurrentProcessId);
    end
    else if Copy(LowerCase(AssetName), Length(AssetName) - 3, 4) = '.zip' then
    begin
      ExtractDir := GhJoinPath(TempRoot, 'pkg');
      if not GhExtractZipBytesSafe(AssetBytes, ExtractDir, CancelFlag, nil, nil, ErrMsg, WasCancelled) then
        Exit(False);
      if not GhResolvePackageContentRoot(ExtractDir, ContentRoot, ErrMsg) then Exit(False);

      NewExe := GhJoinPath(ContentRoot, GhFileName(ExePath));
      if not GhFileExists(NewExe) then
        NewExe := GhJoinPath(ContentRoot, 'GekkaHimaLauncher.exe');
      if not GhFileExists(NewExe) then
        NewExe := GhJoinPath(ContentRoot, 'gekkahima_launcher.exe');
      NewDll := GhJoinPath(ContentRoot, 'gekkahima_core.dll');

      if (not GhFileExists(NewExe)) or (not GhFileExists(NewDll)) then
      begin
        ErrMsg := 'Gói portable .zip thiếu tệp .exe hoặc gekkahima_core.dll — đã hủy để đảm bảo tính đồng bộ.';
        Exit(False);
      end;

      ExeDir := GhParentDir(ExePath);
      CurrentDll := GhJoinPath(ExeDir, 'gekkahima_core.dll');
      BackupDll := CurrentDll + '.old';

      NewSqlite := GhJoinPath(ContentRoot, 'sqlite3.dll');
      if GhFileExists(NewSqlite) then
      begin
        CurrentSqlite := GhJoinPath(ExeDir, 'sqlite3.dll');
        BackupSqlite := CurrentSqlite + '.old';
      end
      else
      begin
        CurrentSqlite := '';
        NewSqlite := '';
        BackupSqlite := '';
      end;

      ScriptPath := GhJoinPath(TempRoot, 'swap-portable-update.ps1');
      ScriptContent := GhBuildAtomicPortableSwapScript(
        ExePath, CurrentDll, NewExe, NewDll, BackupExe, BackupDll, GetCurrentProcessId,
        CurrentSqlite, NewSqlite, BackupSqlite
      );
    end
    else
    begin
      ErrMsg := 'Định dạng gói cập nhật portable không hợp lệ: ' + AssetName;
      Exit(False);
    end;
    SetLength(ScriptBytes, Length(ScriptContent));
    Move(ScriptContent[1], ScriptBytes[0], Length(ScriptContent));
    if not GhWriteAllBytes(ScriptPath, ScriptBytes, ErrMsg, IsLocked) then Exit(False);

    FillChar(SI, SizeOf(SI), 0);
    FillChar(PI, SizeOf(PI), 0);
    SI.cb := SizeOf(SI);
    CmdLineW := Utf8ToWide('powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + ScriptPath + '"');
    if not CreateProcessW(nil, PWideChar(CmdLineW), nil, nil, False, CREATE_NO_WINDOW, nil, nil, SI, PI) then
    begin
      ErrMsg := 'Không khởi chạy được tiến trình cập nhật portable (os error ' + IntToStr(GetLastError) + ')';
      Exit(False);
    end;
    CloseHandle(PI.hThread);
    CloseHandle(PI.hProcess);

    OutObj := TJSONObject.Create;
    try
      OutObj.Add('localPath', String(NewExe));
      OutObj.Add('fileName', String(AssetName));
      OutObj.Add('runtimeMode', 'portable');
      OutJson := UTF8String(OutObj.AsJSON);
      Result := True;
    finally
      OutObj.Free;
    end;
  finally
    RelObj.Free;
  end;
end;

end.

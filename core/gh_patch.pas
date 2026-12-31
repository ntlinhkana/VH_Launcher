unit gh_patch;

{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, gh_config, gh_storage, gh_api, gh_zip;

const
  GH_STAGE_PREPARE   = 1;
  GH_STAGE_DOWNLOAD  = 2;
  GH_STAGE_VERIFY    = 3;
  GH_STAGE_EXTRACT   = 4;
  GH_STAGE_BACKUP    = 5;
  GH_STAGE_APPLY     = 6;
  GH_STAGE_ROLLBACK  = 7;
  GH_STAGE_RESTORE   = 8;
  GH_STAGE_COMPLETE  = 9;

type
  TGhProgressCallback = procedure(
    Stage: Int32;
    Percent: Int32;
    BytesDone: Int64;
    BytesTotal: Int64;
    FilesDone: Int32;
    FilesTotal: Int32;
    CurrentFileUtf8: PAnsiChar;
    UserData: Pointer
  ); cdecl;

  TPreviewFileTarget = record
    RelativePath: UTF8String;
    ResolvedPatchPath: UTF8String;
    ResolvedBackupPath: UTF8String;
    WouldBackup: Boolean;
  end;
  TPreviewFileTargetArray = array of TPreviewFileTarget;

  TPreviewPatchResult = record
    GameId: UTF8String;
    GameTitle: UTF8String;
    ManifestVersion: UTF8String;
    HasPatchSubpath: Boolean;
    PatchSubpath: UTF8String;
    HasBackupSubpath: Boolean;
    BackupSubpath: UTF8String;
    Targets: TPreviewFileTargetArray;
  end;

  TInstallPatchResult = record
    GameId: UTF8String;
    GameTitle: UTF8String;
    InstalledVersion: UTF8String;
    PatchedFiles: Int32;
    BackupDirectory: UTF8String;
    InstalledAt: UTF8String;
  end;

  TUninstallPatchResult = record
    GameId: UTF8String;
    GameTitle: UTF8String;
    RestoredVersion: UTF8String;
    RestoredFiles: Int32;
    BackupDirectory: UTF8String;
    UninstalledAt: UTF8String;
  end;

function GhResolvePatchTarget(
  const GameRoot: UTF8String;
  HasPatchSubpath: Boolean; const PatchSubpath: UTF8String;
  const RelativePath: UTF8String;
  out TargetPath: UTF8String;
  out ErrMsg: UTF8String
): Boolean;

function GhResolveBackupTarget(
  const BackupRoot: UTF8String;
  HasBackupSubpath: Boolean; const BackupSubpath: UTF8String;
  const RelativePath: UTF8String;
  out TargetPath: UTF8String;
  out ErrMsg: UTF8String
): Boolean;

function GhResolveBackupRootForInstall(
  const AppDataDir, GameSlug, GameRoot: UTF8String;
  UseExternalBackupRoot: Boolean;
  HasBackupSubpath: Boolean; const BackupSubpath: UTF8String;
  out BackupRoot: UTF8String;
  out ErrMsg: UTF8String
): Boolean;

function GhBackupUsesLegacyNestedLayout(
  BackupRelPaths: TStringList;
  HasBackupSubpath: Boolean; const BackupSubpath: UTF8String
): Boolean;

function GhExtractRelativeFromBackupPath(
  const BackupRelPath: UTF8String;
  HasBackupSubpath: Boolean; const BackupSubpath: UTF8String;
  out OutRelPath: UTF8String
): Boolean;

function GhCollectPackagePatchFiles(const PackageRoot: UTF8String; out Files: TPatchFileArray): Boolean;

function GhInstallPatchResolved(
  Storage: TGhStorage;
  const AppDataDir: UTF8String;
  const Cfg: TLauncherConfig;
  const Game: TClientGame;
  const Manifest: TPatchManifest;
  const PatchKey, InstallVersion, GameExePath: UTF8String;
  HasInlinePackageBytes: Boolean;
  const InlinePackageBytes: TBytes;
  CancelFlag: TGhCancelFlag;
  ProgressCb: TGhProgressCallback;
  ProgressUserData: Pointer;
  out Res: TInstallPatchResult;
  out ErrMsg: UTF8String
): Boolean;

function GhInstallPatchLive(
  Storage: TGhStorage;
  const AppDataDir: UTF8String;
  const Cfg: TLauncherConfig;
  const GameId, GameExePath: UTF8String;
  CancelFlag: TGhCancelFlag;
  ProgressCb: TGhProgressCallback;
  ProgressUserData: Pointer;
  out Res: TInstallPatchResult;
  out ErrMsg: UTF8String
): Boolean;

function GhPreviewPatchTargetsResolved(
  const AppDataDir: UTF8String;
  const Cfg: TLauncherConfig;
  const Game: TClientGame;
  const Manifest: TPatchManifest;
  const InstallVersion, GameExePath: UTF8String;
  HasInlinePackageBytes: Boolean;
  const InlinePackageBytes: TBytes;
  out Res: TPreviewPatchResult;
  out ErrMsg: UTF8String
): Boolean;

function GhPreviewPatchTargetsLive(
  const AppDataDir: UTF8String;
  const Cfg: TLauncherConfig;
  const GameId, GameExePath: UTF8String;
  out Res: TPreviewPatchResult;
  out ErrMsg: UTF8String
): Boolean;

function GhUninstallPatch(
  Storage: TGhStorage;
  const Cfg: TLauncherConfig;
  const GameId, GameExePath: UTF8String;
  AllowNetworkLookup: Boolean;
  CancelFlag: TGhCancelFlag;
  ProgressCb: TGhProgressCallback;
  ProgressUserData: Pointer;
  out Res: TUninstallPatchResult;
  out ErrMsg: UTF8String
): Boolean;

function GhInstallResultToJson(const R: TInstallPatchResult): UTF8String;
function GhUninstallResultToJson(const R: TUninstallPatchResult): UTF8String;
function GhPreviewResultToJson(const R: TPreviewPatchResult): UTF8String;

implementation

uses
  Windows, fpjson, gh_winfs, gh_crypto, gh_launch;

type
  TDownloadProgressCtx = record
    Cb: TGhProgressCallback;
    UserData: Pointer;
  end;
  PDownloadProgressCtx = ^TDownloadProgressCtx;

  TZipProgressCtx = record
    Cb: TGhProgressCallback;
    UserData: Pointer;
  end;
  PZipProgressCtx = ^TZipProgressCtx;

  TRollbackEntry = record
    TargetPath: UTF8String;
    ExistedBefore: Boolean;
    RollbackCopyPath: UTF8String;
  end;

procedure EmitProgress(
  Cb: TGhProgressCallback; UserData: Pointer;
  Stage, Percent: Int32; BytesDone, BytesTotal: Int64; FilesDone, FilesTotal: Int32;
  const CurrentFile: UTF8String
);
begin
  if Assigned(Cb) then
    Cb(Stage, Percent, BytesDone, BytesTotal, FilesDone, FilesTotal, PAnsiChar(CurrentFile), UserData);
end;

procedure OnDownloadProgress(BytesDone, BytesTotal: Int64; UserData: Pointer);
var
  Ctx: PDownloadProgressCtx;
  Pct: Int32;
begin
  Ctx := PDownloadProgressCtx(UserData);
  if (Ctx = nil) or (not Assigned(Ctx^.Cb)) then Exit;
  if BytesTotal > 0 then
    Pct := 10 + Int32((BytesDone * 40) div BytesTotal)
  else
    Pct := 25;
  if Pct > 50 then Pct := 50;
  EmitProgress(Ctx^.Cb, Ctx^.UserData, GH_STAGE_DOWNLOAD, Pct, BytesDone, BytesTotal, 0, 0, '');
end;

procedure OnZipProgress(DoneEntries, TotalEntries: Int32; const CurrentFile: UTF8String; UserData: Pointer);
var
  Ctx: PZipProgressCtx;
  Pct: Int32;
begin
  Ctx := PZipProgressCtx(UserData);
  if (Ctx = nil) or (not Assigned(Ctx^.Cb)) then Exit;
  if TotalEntries > 0 then
    Pct := 55 + Int32((Int64(DoneEntries) * 15) div TotalEntries)
  else
    Pct := 60;
  EmitProgress(Ctx^.Cb, Ctx^.UserData, GH_STAGE_EXTRACT, Pct, 0, 0, DoneEntries, TotalEntries, CurrentFile);
end;

function IsCancelFlagged(CancelFlag: TGhCancelFlag): Boolean; inline;
begin
  Result := (CancelFlag <> nil) and (InterlockedCompareExchange(CancelFlag^, 0, 0) <> 0);
end;

function TrimSlashes(const S: UTF8String): UTF8String;
var
  StartI, EndI: SizeInt;
begin
  StartI := 1;
  EndI := Length(S);
  while (StartI <= EndI) and (S[StartI] = '/') do Inc(StartI);
  while (EndI >= StartI) and (S[EndI] = '/') do Dec(EndI);
  if StartI > EndI then Result := '' else Result := Copy(S, StartI, EndI - StartI + 1);
end;

function GhResolvePatchTarget(
  const GameRoot: UTF8String;
  HasPatchSubpath: Boolean; const PatchSubpath: UTF8String;
  const RelativePath: UTF8String;
  out TargetPath: UTF8String;
  out ErrMsg: UTF8String
): Boolean;
var
  SubRoot: UTF8String;
begin
  if HasPatchSubpath and (PatchSubpath <> '') then
  begin
    if not GhSafeJoin(GameRoot, PatchSubpath, SubRoot, ErrMsg) then Exit(False);
    Result := GhSafeJoin(SubRoot, RelativePath, TargetPath, ErrMsg);
  end
  else
    Result := GhSafeJoin(GameRoot, RelativePath, TargetPath, ErrMsg);
end;

function GhResolveBackupTarget(
  const BackupRoot: UTF8String;
  HasBackupSubpath: Boolean; const BackupSubpath: UTF8String;
  const RelativePath: UTF8String;
  out TargetPath: UTF8String;
  out ErrMsg: UTF8String
): Boolean;
var
  SubRoot: UTF8String;
begin
  if HasBackupSubpath and (BackupSubpath <> '') then
  begin
    if not GhSafeJoin(BackupRoot, BackupSubpath, SubRoot, ErrMsg) then Exit(False);
    Result := GhSafeJoin(SubRoot, RelativePath, TargetPath, ErrMsg);
  end
  else
    Result := GhSafeJoin(BackupRoot, RelativePath, TargetPath, ErrMsg);
end;

function GhResolveBackupRootForInstall(
  const AppDataDir, GameSlug, GameRoot: UTF8String;
  UseExternalBackupRoot: Boolean;
  HasBackupSubpath: Boolean; const BackupSubpath: UTF8String;
  out BackupRoot: UTF8String;
  out ErrMsg: UTF8String
): Boolean;
var
  BaseRoot, TrimmedSub: UTF8String;
begin
  ErrMsg := '';
  TrimmedSub := '';
  if HasBackupSubpath then TrimmedSub := Trim(BackupSubpath);

  if UseExternalBackupRoot then
    BaseRoot := GhJoinPath(GhJoinPath(GhJoinPath(AppDataDir, 'backups'), GameSlug), GhTimestampCompact)
  else if TrimmedSub <> '' then
    BaseRoot := GameRoot
  else
    BaseRoot := GhJoinPath(GhJoinPath(GhJoinPath(GameRoot, 'bak'), GameSlug), GhTimestampCompact);

  if TrimmedSub <> '' then
    Result := GhSafeJoin(BaseRoot, TrimmedSub, BackupRoot, ErrMsg)
  else
  begin
    BackupRoot := BaseRoot;
    Result := True;
  end;
end;

function GhBackupUsesLegacyNestedLayout(
  BackupRelPaths: TStringList;
  HasBackupSubpath: Boolean; const BackupSubpath: UTF8String
): Boolean;
var
  Norm, Prefix: UTF8String;
  I: Integer;
  Item: UTF8String;
begin
  Result := False;
  if not HasBackupSubpath then Exit;
  Norm := TrimSlashes(Trim(BackupSubpath));
  if Norm = '' then Exit;
  Prefix := Norm + '/';
  for I := 0 to BackupRelPaths.Count - 1 do
  begin
    Item := UTF8String(BackupRelPaths[I]);
    if (Item = Norm) or (Pos(Prefix, Item) = 1) then
      Exit(True);
  end;
end;

function GhExtractRelativeFromBackupPath(
  const BackupRelPath: UTF8String;
  HasBackupSubpath: Boolean; const BackupSubpath: UTF8String;
  out OutRelPath: UTF8String
): Boolean;
var
  Norm, Prefix: UTF8String;
begin
  OutRelPath := '';
  if (not HasBackupSubpath) or (Trim(BackupSubpath) = '') then
  begin
    OutRelPath := BackupRelPath;
    Exit(True);
  end;
  Norm := TrimSlashes(Trim(BackupSubpath));
  if Norm = '' then
  begin
    OutRelPath := BackupRelPath;
    Exit(True);
  end;
  if BackupRelPath = Norm then
    Exit(False);
  Prefix := Norm + '/';
  if Pos(Prefix, BackupRelPath) = 1 then
  begin
    OutRelPath := Copy(BackupRelPath, Length(Prefix) + 1, Length(BackupRelPath));
    Exit(True);
  end;
  Result := False;
end;

function GhCollectPackagePatchFiles(const PackageRoot: UTF8String; out Files: TPatchFileArray): Boolean;
var
  List: TStringList;
  I: Integer;
begin
  SetLength(Files, 0);
  List := TStringList.Create;
  try
    GhListFilesRecursive(PackageRoot, List);
    SetLength(Files, List.Count);
    for I := 0 to List.Count - 1 do
    begin
      FillChar(Files[I], SizeOf(Files[I]), 0);
      Files[I].RelativePath := UTF8String(List[I]);
      Files[I].HasBackup := True;
      Files[I].Backup := True;
    end;
    Result := True;
  finally
    List.Free;
  end;
end;

function PreparePackageContentRoot(
  const Manifest: TPatchManifest;
  const Servers: TDownloadServerArray;
  HasInlineBytes: Boolean;
  const InlineBytes: TBytes;
  CancelFlag: TGhCancelFlag;
  ProgressCb: TGhProgressCallback;
  ProgressUserData: Pointer;
  out HasPackage: Boolean;
  out TempExtractDir: UTF8String;
  out ContentRoot: UTF8String;
  out ErrMsg: UTF8String;
  out WasCancelled: Boolean
): Boolean;
var
  HasPkgUrl, HasPkgPath: Boolean;
  PkgBytes: TBytes;
  ActualSha: UTF8String;
  DlCtx: TDownloadProgressCtx;
  ZipCtx: TZipProgressCtx;
begin
  HasPackage := False;
  TempExtractDir := '';
  ContentRoot := '';
  ErrMsg := '';
  WasCancelled := False;

  HasPkgUrl := Manifest.HasPackageUrl and (Trim(Manifest.PackageUrl) <> '');
  HasPkgPath := Manifest.HasPackagePath and (Trim(Manifest.PackagePath) <> '');

  if (not HasInlineBytes) and (not HasPkgUrl) and (not HasPkgPath) then
    Exit(True);

  HasPackage := True;
  if HasInlineBytes then
    PkgBytes := InlineBytes
  else
  begin
    DlCtx.Cb := ProgressCb;
    DlCtx.UserData := ProgressUserData;
    EmitProgress(ProgressCb, ProgressUserData, GH_STAGE_DOWNLOAD, 10, 0, 0, 0, 0, '');
    if not GhFetchBinaryWithServers(
      HasPkgUrl, Manifest.PackageUrl,
      HasPkgPath, Manifest.PackagePath,
      Servers, CancelFlag, @OnDownloadProgress, @DlCtx,
      PkgBytes, ErrMsg, WasCancelled
    ) then
      Exit(False);
  end;

  if IsCancelFlagged(CancelFlag) then
  begin
    WasCancelled := True;
    ErrMsg := 'Đã hủy cài đặt theo yêu cầu người dùng.';
    Exit(False);
  end;

  if Manifest.HasPackageSha256 and (Trim(Manifest.PackageSha256) <> '') then
  begin
    EmitProgress(ProgressCb, ProgressUserData, GH_STAGE_VERIFY, 52, 0, 0, 0, 0, '');
    if not GhSha256Hex(PkgBytes, ActualSha, ErrMsg) then Exit(False);
    if LowerCase(ActualSha) <> LowerCase(Trim(Manifest.PackageSha256)) then
    begin
      ErrMsg := 'Patch package checksum mismatch: expected "' + Trim(Manifest.PackageSha256) + '", got "' + ActualSha + '"';
      Exit(False);
    end;
  end;

  if not GhCreateTempSubdir('gekkahima-pkg', TempExtractDir, ErrMsg) then
    Exit(False);

  ZipCtx.Cb := ProgressCb;
  ZipCtx.UserData := ProgressUserData;
  if not GhExtractZipBytesSafe(PkgBytes, TempExtractDir, CancelFlag, @OnZipProgress, @ZipCtx, ErrMsg, WasCancelled) then
  begin
    GhDeleteTree(TempExtractDir);
    TempExtractDir := '';
    Exit(False);
  end;

  if not GhResolvePackageContentRoot(TempExtractDir, ContentRoot, ErrMsg) then
  begin
    GhDeleteTree(TempExtractDir);
    TempExtractDir := '';
    Exit(False);
  end;
  Result := True;
end;

procedure ExecuteRollback(const Entries: array of TRollbackEntry; Count: SizeInt);
var
  I: SizeInt;
  IgnErr: UTF8String;
  IgnLocked: Boolean;
begin
  for I := Count - 1 downto 0 do
  begin
    if Entries[I].ExistedBefore then
    begin
      if GhFileExists(Entries[I].RollbackCopyPath) then
        GhCopyFileW(Entries[I].RollbackCopyPath, Entries[I].TargetPath, IgnErr, IgnLocked);
    end
    else
      GhDeleteFileW(Entries[I].TargetPath);
  end;
end;

function ResolveGameRootAndExe(
  Storage: TGhStorage;
  const GameId, PreferredSlug, InputPath: UTF8String;
  out GameRoot, ResolvedExe, ErrMsg: UTF8String
): Boolean;
var
  Trimmed, IgnErr, FoundExe: UTF8String;
  FoundMeta: Boolean;
  Meta: TCachedGameMeta;
begin
  GameRoot := '';
  ResolvedExe := '';
  ErrMsg := '';
  Trimmed := Trim(InputPath);
  if Trimmed = '' then
  begin
    ErrMsg := 'Game executable path does not exist';
    Exit(False);
  end;

  if GhFileExists(Trimmed) then
  begin
    ResolvedExe := Trimmed;
    GameRoot := GhParentDir(Trimmed);
    if GameRoot = '' then
    begin
      ErrMsg := 'Failed to resolve game folder from executable path';
      Exit(False);
    end;
    Exit(True);
  end;

  if GhDirExists(Trimmed) then
  begin
    GameRoot := GhNormalizeDirPath(Trimmed);
    if Storage <> nil then
    begin
      FoundMeta := Storage.LoadCachedGameMeta(GameId, FoundMeta, Meta, IgnErr) and FoundMeta;
      if FoundMeta and (Trim(Meta.GameExePath) <> '') and GhFileExists(Meta.GameExePath) and
         GhSamePath(GhParentDir(Meta.GameExePath), GameRoot) then
        ResolvedExe := Trim(Meta.GameExePath);
    end;
    if (ResolvedExe = '') and GhFindExeInDir(GameRoot, PreferredSlug, FoundExe) then
      ResolvedExe := FoundExe;
    Exit(True);
  end;

  ErrMsg := 'Game executable path does not exist';
  Result := False;
end;

function GhInstallPatchResolved(
  Storage: TGhStorage;
  const AppDataDir: UTF8String;
  const Cfg: TLauncherConfig;
  const Game: TClientGame;
  const Manifest: TPatchManifest;
  const PatchKey, InstallVersion, GameExePath: UTF8String;
  HasInlinePackageBytes: Boolean;
  const InlinePackageBytes: TBytes;
  CancelFlag: TGhCancelFlag;
  ProgressCb: TGhProgressCallback;
  ProgressUserData: Pointer;
  out Res: TInstallPatchResult;
  out ErrMsg: UTF8String
): Boolean;
var
  GameRoot, ResolvedExe, TempExtractDir, ContentRoot, RollbackTempDir: UTF8String;
  HasPackage, WasCancelled, IsLocked: Boolean;
  FilesToPatch: TPatchFileArray;
  HasPatchSub, HasBackupSub, UseExternalBackup: Boolean;
  PatchSub, BackupSub: UTF8String;
  HasExistingBackup: Boolean;
  ExistingVer, ExistingBackupDir, BackupRoot: UTF8String;
  SkipPermanentBackup: Boolean;
  RollbackLog: array of TRollbackEntry;
  RollbackCount, I, PatchedCount: SizeInt;
  TargetPath, PermBackupPath, SourcePath, RbPath: UTF8String;
  EncryptedBytes, PlainBytes, DecodedBytes: TBytes;
  ActualSha, AlgName, NonceStr, IgnErr: UTF8String;
  WantBackup, TargetExisted, Failed: Boolean;
  CachedMeta: TCachedGameMeta;
  StatusTag: UTF8String;
  Pct: Int32;
begin
  FillChar(Res, SizeOf(Res), 0);
  ErrMsg := '';
  TempExtractDir := '';
  RollbackTempDir := '';

  EmitProgress(ProgressCb, ProgressUserData, GH_STAGE_PREPARE, 5, 0, 0, 0, 0, '');

  if not ResolveGameRootAndExe(Storage, Game.Id, LowerCase(Game.Slug), GameExePath, GameRoot, ResolvedExe, ErrMsg) then
    Exit(False);

  if not Storage.SetGameDir(Game.Id, GameRoot, ErrMsg) then
    Exit(False);

  CachedMeta.GameId := Game.Id;
  CachedMeta.Slug := Game.Slug;
  CachedMeta.Title := Game.Title;
  if Game.HasEngineProfileId then CachedMeta.EngineProfileId := Game.EngineProfileId else CachedMeta.EngineProfileId := '';
  if Game.HasPatchSubpathOverride then CachedMeta.PatchSubpathOverride := Game.PatchSubpathOverride else CachedMeta.PatchSubpathOverride := '';
  if Game.HasBackupSubpathOverride then CachedMeta.BackupSubpathOverride := Game.BackupSubpathOverride else CachedMeta.BackupSubpathOverride := '';
  CachedMeta.GameExePath := ResolvedExe;
  Storage.SaveCachedGameMeta(CachedMeta, IgnErr);

  if not PreparePackageContentRoot(
    Manifest, Cfg.DownloadServers, HasInlinePackageBytes, InlinePackageBytes,
    CancelFlag, ProgressCb, ProgressUserData,
    HasPackage, TempExtractDir, ContentRoot, ErrMsg, WasCancelled
  ) then
    Exit(False);

  try
    FilesToPatch := Copy(Manifest.Files);
    if (Length(FilesToPatch) = 0) and HasPackage then
      GhCollectPackagePatchFiles(ContentRoot, FilesToPatch);

    if Length(FilesToPatch) = 0 then
    begin
      ErrMsg := 'Patch manifest has no files and package mode produced no files';
      Exit(False);
    end;

    GhResolveEffectiveProfileValues(
      Game.HasEngineProfileId, Game.EngineProfileId,
      Game.HasPatchSubpathOverride, Game.PatchSubpathOverride,
      Game.HasBackupSubpathOverride, Game.BackupSubpathOverride,
      Cfg.EngineProfiles,
      HasPatchSub, PatchSub, HasBackupSub, BackupSub
    );
    UseExternalBackup := GhUsesRenpyBackupExternal(Game.HasEngineProfileId, Game.EngineProfileId, Cfg.EngineProfiles);

    HasExistingBackup := False;
    if Storage.GetLatestSuccessfulInstall(Game.Id, HasExistingBackup, ExistingVer, ExistingBackupDir, IgnErr) then
    begin
      if HasExistingBackup and (not GhDirExists(ExistingBackupDir)) then
        HasExistingBackup := False;
    end;

    if HasExistingBackup then
    begin
      BackupRoot := ExistingBackupDir;
      SkipPermanentBackup := True;
    end
    else
    begin
      if not GhResolveBackupRootForInstall(AppDataDir, Game.Slug, GameRoot, UseExternalBackup, HasBackupSub, BackupSub, BackupRoot, ErrMsg) then
        Exit(False);
      if not GhCreateDirTree(BackupRoot, ErrMsg) then
        Exit(False);
      SkipPermanentBackup := False;
    end;

    if not GhCreateTempSubdir('gekkahima-rb', RollbackTempDir, ErrMsg) then
      Exit(False);

    SetLength(RollbackLog, Length(FilesToPatch));
    RollbackCount := 0;
    PatchedCount := 0;
    Failed := False;
    WasCancelled := False;

    for I := 0 to High(FilesToPatch) do
    begin
      if IsCancelFlagged(CancelFlag) then
      begin
        WasCancelled := True;
        Failed := True;
        ErrMsg := 'Đã hủy cài đặt và hoàn tác các tệp đã thay đổi.';
        Break;
      end;

      Pct := 70 + Int32((Int64(I + 1) * 26) div Length(FilesToPatch));
      EmitProgress(ProgressCb, ProgressUserData, GH_STAGE_APPLY, Pct, 0, 0, Int32(I + 1), Int32(Length(FilesToPatch)), FilesToPatch[I].RelativePath);

      if not GhResolvePatchTarget(GameRoot, HasPatchSub, PatchSub, FilesToPatch[I].RelativePath, TargetPath, ErrMsg) then
      begin
        Failed := True;
        Break;
      end;

      if HasPackage then
      begin
        if not GhSafeJoin(ContentRoot, FilesToPatch[I].RelativePath, SourcePath, ErrMsg) then
        begin
          Failed := True;
          Break;
        end;
        if not GhFileExists(SourcePath) then
        begin
          ErrMsg := 'Patch package is missing file "' + FilesToPatch[I].RelativePath + '"';
          Failed := True;
          Break;
        end;
        if not GhReadAllBytes(SourcePath, PlainBytes, ErrMsg) then
        begin
          Failed := True;
          Break;
        end;
      end
      else
      begin
        if FilesToPatch[I].HasEncryptedUrl then
        begin
          if not GhFetchBinaryWithServers(True, FilesToPatch[I].EncryptedUrl, False, '', Cfg.DownloadServers, CancelFlag, nil, nil, EncryptedBytes, ErrMsg, WasCancelled) then
          begin
            Failed := True;
            Break;
          end;
        end
        else if FilesToPatch[I].HasEncryptedPath then
        begin
          if not GhFetchBinaryWithServers(False, '', True, FilesToPatch[I].EncryptedPath, Cfg.DownloadServers, CancelFlag, nil, nil, EncryptedBytes, ErrMsg, WasCancelled) then
          begin
            Failed := True;
            Break;
          end;
        end
        else if FilesToPatch[I].HasEncryptedBase64 then
        begin
          if not GhBase64Decode(FilesToPatch[I].EncryptedBase64, EncryptedBytes, ErrMsg) then
          begin
            Failed := True;
            Break;
          end;
        end
        else
        begin
          ErrMsg := 'Patch file "' + FilesToPatch[I].RelativePath + '" must provide encryptedUrl, encryptedPath or encryptedBase64';
          Failed := True;
          Break;
        end;

        if FilesToPatch[I].HasEncryption then AlgName := FilesToPatch[I].Encryption else AlgName := 'xor';
        if FilesToPatch[I].HasNonce then NonceStr := FilesToPatch[I].Nonce else NonceStr := '';
        if not GhDecryptPayload(EncryptedBytes, PatchKey, AlgName, NonceStr, PlainBytes, ErrMsg) then
        begin
          Failed := True;
          Break;
        end;
      end;

      if FilesToPatch[I].HasCompression and (LowerCase(FilesToPatch[I].Compression) = 'gzip') then
      begin
        if not GhGzipDecode(PlainBytes, DecodedBytes, ErrMsg) then
        begin
          Failed := True;
          Break;
        end;
        PlainBytes := DecodedBytes;
      end;

      if FilesToPatch[I].HasSha256 and (Trim(FilesToPatch[I].Sha256) <> '') then
      begin
        if not GhSha256Hex(PlainBytes, ActualSha, ErrMsg) then
        begin
          Failed := True;
          Break;
        end;
        if LowerCase(ActualSha) <> LowerCase(Trim(FilesToPatch[I].Sha256)) then
        begin
          ErrMsg := 'Checksum mismatch for "' + FilesToPatch[I].RelativePath + '": expected "' + Trim(FilesToPatch[I].Sha256) + '", got "' + ActualSha + '"';
          Failed := True;
          Break;
        end;
      end;

      TargetExisted := GhFileExists(TargetPath);
      RbPath := GhJoinPath(RollbackTempDir, IntToStr(I) + '.bak');
      if TargetExisted then
      begin
        if not GhCopyFileW(TargetPath, RbPath, ErrMsg, IsLocked) then
        begin
          Failed := True;
          Break;
        end;

        WantBackup := (not FilesToPatch[I].HasBackup) or FilesToPatch[I].Backup;
        if (not SkipPermanentBackup) and WantBackup then
        begin
          if not GhResolveBackupTarget(BackupRoot, False, '', FilesToPatch[I].RelativePath, PermBackupPath, ErrMsg) then
          begin
            Failed := True;
            Break;
          end;
          if not GhCopyFileW(TargetPath, PermBackupPath, ErrMsg, IsLocked) then
          begin
            Failed := True;
            Break;
          end;
        end;
      end;

      if not GhWriteAllBytes(TargetPath, PlainBytes, ErrMsg, IsLocked) then
      begin
        Failed := True;
        Break;
      end;

      RollbackLog[RollbackCount].TargetPath := TargetPath;
      RollbackLog[RollbackCount].ExistedBefore := TargetExisted;
      RollbackLog[RollbackCount].RollbackCopyPath := RbPath;
      Inc(RollbackCount);
      Inc(PatchedCount);
    end;

    if Failed then
    begin
      EmitProgress(ProgressCb, ProgressUserData, GH_STAGE_ROLLBACK, 98, 0, 0, Int32(RollbackCount), Int32(Length(FilesToPatch)), '');
      ExecuteRollback(RollbackLog, RollbackCount);
      if WasCancelled then StatusTag := 'cancelled' else StatusTag := 'failed';
      Storage.WritePatchHistory(Game.Id, InstallVersion, BackupRoot, StatusTag, ErrMsg, IgnErr);
      Exit(False);
    end;

    Storage.WritePatchHistory(Game.Id, InstallVersion, BackupRoot, 'success', 'Đã cài đặt bản Việt hóa thành công.', IgnErr);
    EmitProgress(ProgressCb, ProgressUserData, GH_STAGE_COMPLETE, 100, 0, 0, Int32(PatchedCount), Int32(Length(FilesToPatch)), '');

    Res.GameId := Game.Id;
    Res.GameTitle := Game.Title;
    Res.InstalledVersion := InstallVersion;
    Res.PatchedFiles := Int32(PatchedCount);
    Res.BackupDirectory := BackupRoot;
    Res.InstalledAt := GhNowRfc3339;
    Result := True;
  finally
    if TempExtractDir <> '' then GhDeleteTree(TempExtractDir);
    if RollbackTempDir <> '' then GhDeleteTree(RollbackTempDir);
  end;
end;

function GhInstallPatchLive(
  Storage: TGhStorage;
  const AppDataDir: UTF8String;
  const Cfg: TLauncherConfig;
  const GameId, GameExePath: UTF8String;
  CancelFlag: TGhCancelFlag;
  ProgressCb: TGhProgressCallback;
  ProgressUserData: Pointer;
  out Res: TInstallPatchResult;
  out ErrMsg: UTF8String
): Boolean;
var
  Game: TClientGame;
  Manifest: TPatchManifest;
  PatchKey, InstallVersion: UTF8String;
  EmptyBytes: TBytes;
begin
  SetLength(EmptyBytes, 0);
  if not GhApiGetLatestPatch(Cfg, GameId, Game, Manifest, PatchKey, InstallVersion, ErrMsg) then
    Exit(False);
  Result := GhInstallPatchResolved(
    Storage, AppDataDir, Cfg, Game, Manifest, PatchKey, InstallVersion, GameExePath,
    False, EmptyBytes, CancelFlag, ProgressCb, ProgressUserData, Res, ErrMsg
  );
end;

function GhPreviewPatchTargetsResolved(
  const AppDataDir: UTF8String;
  const Cfg: TLauncherConfig;
  const Game: TClientGame;
  const Manifest: TPatchManifest;
  const InstallVersion, GameExePath: UTF8String;
  HasInlinePackageBytes: Boolean;
  const InlinePackageBytes: TBytes;
  out Res: TPreviewPatchResult;
  out ErrMsg: UTF8String
): Boolean;
var
  GameRoot, TempExtractDir, ContentRoot, BackupRoot: UTF8String;
  HasPackage, WasCancelled, UseExternalBackup: Boolean;
  FilesToPreview: TPatchFileArray;
  HasPatchSub, HasBackupSub: Boolean;
  PatchSub, BackupSub: UTF8String;
  I: SizeInt;
begin
  FillChar(Res, SizeOf(Res), 0);
  ErrMsg := '';
  TempExtractDir := '';

  if GhDirExists(GameExePath) then
    GameRoot := GhNormalizeDirPath(GameExePath)
  else
    GameRoot := GhParentDir(GameExePath);
  if GameRoot = '' then
  begin
    ErrMsg := 'Failed to resolve game folder from executable path';
    Exit(False);
  end;

  if not PreparePackageContentRoot(
    Manifest, Cfg.DownloadServers, HasInlinePackageBytes, InlinePackageBytes,
    nil, nil, nil, HasPackage, TempExtractDir, ContentRoot, ErrMsg, WasCancelled
  ) then
    Exit(False);

  try
    FilesToPreview := Copy(Manifest.Files);
    if (Length(FilesToPreview) = 0) and HasPackage then
      GhCollectPackagePatchFiles(ContentRoot, FilesToPreview);

    if Length(FilesToPreview) = 0 then
    begin
      ErrMsg := 'Patch manifest has no files and package mode produced no files';
      Exit(False);
    end;

    GhResolveEffectiveProfileValues(
      Game.HasEngineProfileId, Game.EngineProfileId,
      Game.HasPatchSubpathOverride, Game.PatchSubpathOverride,
      Game.HasBackupSubpathOverride, Game.BackupSubpathOverride,
      Cfg.EngineProfiles,
      HasPatchSub, PatchSub, HasBackupSub, BackupSub
    );
    UseExternalBackup := GhUsesRenpyBackupExternal(Game.HasEngineProfileId, Game.EngineProfileId, Cfg.EngineProfiles);
    if not GhResolveBackupRootForInstall(AppDataDir, Game.Slug, GameRoot, UseExternalBackup, HasBackupSub, BackupSub, BackupRoot, ErrMsg) then
      Exit(False);

    Res.GameId := Game.Id;
    Res.GameTitle := Game.Title;
    Res.ManifestVersion := InstallVersion;
    Res.HasPatchSubpath := HasPatchSub;
    Res.PatchSubpath := PatchSub;
    Res.HasBackupSubpath := HasBackupSub;
    Res.BackupSubpath := BackupSub;
    SetLength(Res.Targets, Length(FilesToPreview));

    for I := 0 to High(FilesToPreview) do
    begin
      Res.Targets[I].RelativePath := FilesToPreview[I].RelativePath;
      if not GhResolvePatchTarget(GameRoot, HasPatchSub, PatchSub, FilesToPreview[I].RelativePath, Res.Targets[I].ResolvedPatchPath, ErrMsg) then
        Exit(False);
      if not GhResolveBackupTarget(BackupRoot, False, '', FilesToPreview[I].RelativePath, Res.Targets[I].ResolvedBackupPath, ErrMsg) then
        Exit(False);
      Res.Targets[I].WouldBackup := (not FilesToPreview[I].HasBackup) or FilesToPreview[I].Backup;
    end;
    Result := True;
  finally
    if TempExtractDir <> '' then GhDeleteTree(TempExtractDir);
  end;
end;

function GhPreviewPatchTargetsLive(
  const AppDataDir: UTF8String;
  const Cfg: TLauncherConfig;
  const GameId, GameExePath: UTF8String;
  out Res: TPreviewPatchResult;
  out ErrMsg: UTF8String
): Boolean;
var
  Game: TClientGame;
  Manifest: TPatchManifest;
  PatchKey, InstallVersion: UTF8String;
  EmptyBytes: TBytes;
begin
  SetLength(EmptyBytes, 0);
  if not GhApiGetLatestPatch(Cfg, GameId, Game, Manifest, PatchKey, InstallVersion, ErrMsg) then
    Exit(False);
  Result := GhPreviewPatchTargetsResolved(AppDataDir, Cfg, Game, Manifest, InstallVersion, GameExePath, False, EmptyBytes, Res, ErrMsg);
end;

function GhUninstallPatch(
  Storage: TGhStorage;
  const Cfg: TLauncherConfig;
  const GameId, GameExePath: UTF8String;
  AllowNetworkLookup: Boolean;
  CancelFlag: TGhCancelFlag;
  ProgressCb: TGhProgressCallback;
  ProgressUserData: Pointer;
  out Res: TUninstallPatchResult;
  out ErrMsg: UTF8String
): Boolean;
var
  FoundInstall, FoundMeta, GotApi, UseLegacyNested, IsLocked: Boolean;
  InstalledVer, BackupDir, GameRoot, ResolvedExe, GameTitle: UTF8String;
  HasEngId, HasPatchOvr, HasBackupOvr: Boolean;
  EngId, PatchOvr, BackupOvr: UTF8String;
  HasPatchSub, HasBackupSub: Boolean;
  PatchSub, BackupSub: UTF8String;
  ApiGame: TClientGame;
  ApiManifest: TPatchManifest;
  IgnKey, IgnVer, IgnErr: UTF8String;
  CachedMeta: TCachedGameMeta;
  BackupFiles: TStringList;
  I, RestoredCount: Integer;
  BackupRel, RelPath, BackupSrc, GameTarget, Msg: UTF8String;
begin
  FillChar(Res, SizeOf(Res), 0);
  ErrMsg := '';
  EmitProgress(ProgressCb, ProgressUserData, GH_STAGE_PREPARE, 10, 0, 0, 0, 0, '');

  if not ResolveGameRootAndExe(Storage, GameId, '', GameExePath, GameRoot, ResolvedExe, ErrMsg) then
    Exit(False);

  if not Storage.GetLatestSuccessfulInstall(GameId, FoundInstall, InstalledVer, BackupDir, ErrMsg) then
    Exit(False);
  if not FoundInstall then
  begin
    ErrMsg := 'Chưa có bản cài thành công để gỡ cài đặt.';
    Exit(False);
  end;
  if not GhDirExists(BackupDir) then
  begin
    ErrMsg := 'Không tìm thấy thư mục sao lưu để gỡ cài đặt: ' + BackupDir;
    Exit(False);
  end;

  GotApi := False;
  if AllowNetworkLookup then
    GotApi := GhApiGetLatestPatch(Cfg, GameId, ApiGame, ApiManifest, IgnKey, IgnVer, IgnErr);

  if GotApi then
  begin
    GameTitle := ApiGame.Title;
    HasEngId := ApiGame.HasEngineProfileId; EngId := ApiGame.EngineProfileId;
    HasPatchOvr := ApiGame.HasPatchSubpathOverride; PatchOvr := ApiGame.PatchSubpathOverride;
    HasBackupOvr := ApiGame.HasBackupSubpathOverride; BackupOvr := ApiGame.BackupSubpathOverride;
  end
  else if Storage.LoadCachedGameMeta(GameId, FoundMeta, CachedMeta, IgnErr) and FoundMeta then
  begin
    GameTitle := CachedMeta.Title;
    HasEngId := CachedMeta.EngineProfileId <> ''; EngId := CachedMeta.EngineProfileId;
    HasPatchOvr := CachedMeta.PatchSubpathOverride <> ''; PatchOvr := CachedMeta.PatchSubpathOverride;
    HasBackupOvr := CachedMeta.BackupSubpathOverride <> ''; BackupOvr := CachedMeta.BackupSubpathOverride;
  end
  else
  begin
    GameTitle := GameId;
    HasEngId := False; EngId := '';
    HasPatchOvr := False; PatchOvr := '';
    HasBackupOvr := False; BackupOvr := '';
  end;

  GhResolveEffectiveProfileValues(
    HasEngId, EngId, HasPatchOvr, PatchOvr, HasBackupOvr, BackupOvr,
    Cfg.EngineProfiles,
    HasPatchSub, PatchSub, HasBackupSub, BackupSub
  );

  BackupFiles := TStringList.Create;
  try
    GhListFilesRecursive(BackupDir, BackupFiles);
    if BackupFiles.Count = 0 then
    begin
      ErrMsg := 'Thư mục sao lưu trống, không có dữ liệu để khôi phục.';
      Exit(False);
    end;

    UseLegacyNested := GhBackupUsesLegacyNestedLayout(BackupFiles, HasBackupSub, BackupSub);
    RestoredCount := 0;

    for I := 0 to BackupFiles.Count - 1 do
    begin
      if IsCancelFlagged(CancelFlag) then
      begin
        ErrMsg := 'Đã hủy quá trình gỡ cài đặt.';
        Exit(False);
      end;

      BackupRel := UTF8String(BackupFiles[I]);
      if UseLegacyNested then
      begin
        if not GhExtractRelativeFromBackupPath(BackupRel, HasBackupSub, BackupSub, RelPath) then
          Continue;
      end
      else
        RelPath := BackupRel;

      if RelPath = '' then Continue;

      if UseLegacyNested then
      begin
        if not GhResolveBackupTarget(BackupDir, HasBackupSub, BackupSub, RelPath, BackupSrc, ErrMsg) then
          Exit(False);
      end
      else
      begin
        if not GhSafeJoin(BackupDir, RelPath, BackupSrc, ErrMsg) then
          Exit(False);
      end;

      if not GhResolvePatchTarget(GameRoot, HasPatchSub, PatchSub, RelPath, GameTarget, ErrMsg) then
        Exit(False);

      if not GhFileExists(BackupSrc) then Continue;

      EmitProgress(
        ProgressCb, ProgressUserData, GH_STAGE_RESTORE,
        20 + Int32((Int64(I + 1) * 75) div BackupFiles.Count),
        0, 0, Int32(I + 1), Int32(BackupFiles.Count), RelPath
      );

      if not GhCopyFileW(BackupSrc, GameTarget, ErrMsg, IsLocked) then
        Exit(False);
      Inc(RestoredCount);
    end;

    if RestoredCount = 0 then
    begin
      ErrMsg := 'Không tìm thấy tệp khôi phục hợp lệ trong bản sao lưu cho cấu hình game hiện tại.';
      Exit(False);
    end;

    Msg := 'Đã gỡ bản Việt hóa và khôi phục ' + IntToStr(RestoredCount) + ' tệp từ bản sao lưu.';
    Storage.WritePatchHistory(GameId, InstalledVer, BackupDir, 'restored', Msg, IgnErr);
    EmitProgress(ProgressCb, ProgressUserData, GH_STAGE_COMPLETE, 100, 0, 0, Int32(RestoredCount), Int32(RestoredCount), '');

    Res.GameId := GameId;
    Res.GameTitle := GameTitle;
    Res.RestoredVersion := InstalledVer;
    Res.RestoredFiles := RestoredCount;
    Res.BackupDirectory := BackupDir;
    Res.UninstalledAt := GhNowRfc3339;
    Result := True;
  finally
    BackupFiles.Free;
  end;
end;

function GhInstallResultToJson(const R: TInstallPatchResult): UTF8String;
var
  Obj: TJSONObject;
begin
  Obj := TJSONObject.Create;
  try
    Obj.Add('gameId', String(R.GameId));
    Obj.Add('gameTitle', String(R.GameTitle));
    Obj.Add('installedVersion', String(R.InstalledVersion));
    Obj.Add('patchedFiles', R.PatchedFiles);
    Obj.Add('backupDirectory', String(R.BackupDirectory));
    Obj.Add('installedAt', String(R.InstalledAt));
    Result := UTF8String(Obj.AsJSON);
  finally
    Obj.Free;
  end;
end;

function GhUninstallResultToJson(const R: TUninstallPatchResult): UTF8String;
var
  Obj: TJSONObject;
begin
  Obj := TJSONObject.Create;
  try
    Obj.Add('gameId', String(R.GameId));
    Obj.Add('gameTitle', String(R.GameTitle));
    Obj.Add('restoredVersion', String(R.RestoredVersion));
    Obj.Add('restoredFiles', R.RestoredFiles);
    Obj.Add('backupDirectory', String(R.BackupDirectory));
    Obj.Add('uninstalledAt', String(R.UninstalledAt));
    Result := UTF8String(Obj.AsJSON);
  finally
    Obj.Free;
  end;
end;

function GhPreviewResultToJson(const R: TPreviewPatchResult): UTF8String;
var
  Obj, Item: TJSONObject;
  Arr: TJSONArray;
  I: SizeInt;
begin
  Obj := TJSONObject.Create;
  try
    Obj.Add('gameId', String(R.GameId));
    Obj.Add('gameTitle', String(R.GameTitle));
    Obj.Add('manifestVersion', String(R.ManifestVersion));
    if R.HasPatchSubpath then Obj.Add('patchSubpath', String(R.PatchSubpath)) else Obj.Add('patchSubpath', TJSONNull.Create);
    if R.HasBackupSubpath then Obj.Add('backupSubpath', String(R.BackupSubpath)) else Obj.Add('backupSubpath', TJSONNull.Create);
    Arr := TJSONArray.Create;
    for I := 0 to High(R.Targets) do
    begin
      Item := TJSONObject.Create;
      Item.Add('relativePath', String(R.Targets[I].RelativePath));
      Item.Add('resolvedPatchPath', String(R.Targets[I].ResolvedPatchPath));
      Item.Add('resolvedBackupPath', String(R.Targets[I].ResolvedBackupPath));
      Item.Add('wouldBackup', R.Targets[I].WouldBackup);
      Arr.Add(Item);
    end;
    Obj.Add('targets', Arr);
    Result := UTF8String(Obj.AsJSON);
  finally
    Obj.Free;
  end;
end;

end.

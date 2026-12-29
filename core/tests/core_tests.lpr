program core_tests;

{$mode objfpc}{$H+}

uses
  SysUtils,
  Classes,
  Windows,
  fpcunit,
  testregistry,
  consoletestrunner,
  gh_winfs,
  gh_abi,
  gh_crypto,
  gh_zip,
  gh_config,
  gh_storage,
  gh_api,
  gh_patch,
  gh_launch;

function StrToBytes(const S: UTF8String): TBytes;
begin
  Result := nil;
  SetLength(Result, Length(S));
  if Length(S) > 0 then Move(S[1], Result[0], Length(S));
end;

function BytesToStr(const B: TBytes): UTF8String;
begin
  SetLength(Result, Length(B));
  if Length(B) > 0 then Move(B[0], Result[1], Length(B));
end;

function MakeTempDir(const Prefix: UTF8String): UTF8String;
var
  Err: UTF8String;
begin
  if not GhCreateTempSubdir(Prefix, Result, Err) then
    raise Exception.Create('Failed to make temp dir: ' + String(Err));
end;

type
  TConfigAndMergeTests = class(TTestCase)
  published
    procedure TestLegacyConfigNoEngineFields;
    procedure TestModernConfigWithSchemaAndProfiles;
    procedure TestMergePreservesBundledSchemaAndProfiles;
    procedure TestMergePreservesUserNoteVersionUpdatedAt;
    procedure TestMergeReplacesPlaceholderAndFallbackApiUrl;
    procedure TestProfileResolutionPrecedence;
  end;

  TPathAndSecurityTests = class(TTestCase)
  published
    procedure TestValidateSubpathValidAndUnsafe;
    procedure TestSafeJoinAndTargetsParity;
    procedure TestResolvePackageContentRoot;
    procedure TestZipSlipRejectedBeforeWrite;
  end;

  TCryptoTests = class(TTestCase)
  published
    procedure TestSha256KnownVector;
    procedure TestXorAndGzipRoundtrip;
    procedure TestAes256GcmRoundtripAndTamperRejection;
    procedure TestDecryptPayloadDispatch;
  end;

  TStorageAndLaunchTests = class(TTestCase)
  published
    procedure TestWinSqlitePersistence;
    procedure TestJsonFallbackPersistence;
    procedure TestRunGameExeResolutionAndSteamValidation;
    procedure TestAtomicPortableSwapScriptCoversExeAndDll;
  end;

  TPatchWorkflowTests = class(TTestCase)
  published
    procedure TestUnicodePackageInstallReinstallAndOfflineUninstall;
    procedure TestLockedFileTriggersFullRollback;
    procedure TestCancellationTriggersFullRollback;
    procedure TestPerFileAesGcmGzipInstallAndPreviewParity;
  end;

// ── TConfigAndMergeTests ────────────────────────────────────────────────

procedure TConfigAndMergeTests.TestLegacyConfigNoEngineFields;
const
  JSON_TXT =
    '{"release":{"owner":"TestOwner","repo":"TestRepo"},"downloadServers":[],' +
    '"games":[{"id":1,"slug":"test-game","title":"Test Game","description":"Test",' +
    '"note":"User note","vietnameseVersion":"1.0.0","credits":"Test","imageUrl":"http://test",' +
    '"releaseState":"Release","patchManifestUrl":"test.json","patchKey":"key","updatedAt":"2026-03-08T00:00:00Z"}]}';
var
  Cfg: TLauncherConfig;
  Err: UTF8String;
begin
  AssertTrue(String(Err), GhParseLauncherConfigJson(JSON_TXT, Cfg, Err));
  AssertFalse(Cfg.HasSchemaVersion);
  AssertEquals(0, Length(Cfg.EngineProfiles));
  AssertEquals(1, Length(Cfg.Games));
  AssertFalse(Cfg.Games[0].HasEngineProfileId);
  AssertFalse(Cfg.Games[0].HasPatchSubpathOverride);
end;

procedure TConfigAndMergeTests.TestModernConfigWithSchemaAndProfiles;
const
  JSON_TXT =
    '{"release":{"owner":"TestOwner","repo":"TestRepo"},"downloadServers":[],' +
    '"schemaVersion":"1.0","engineProfiles":[{"id":"unreal-4","name":"Unreal Engine 4","patchSubpath":"Engine/Binaries","backupSubpath":"_backup/engine"}],' +
    '"games":[{"id":1,"slug":"test-game","title":"Test Game","description":"Test",' +
    '"note":"User note","vietnameseVersion":"1.0.0","credits":"Test","imageUrl":"http://test",' +
    '"releaseState":"Release","patchManifestUrl":"test.json","patchKey":"key","updatedAt":"2026-03-08T00:00:00Z","engineProfileId":"unreal-4"}]}';
var
  Cfg: TLauncherConfig;
  Err: UTF8String;
begin
  AssertTrue(String(Err), GhParseLauncherConfigJson(JSON_TXT, Cfg, Err));
  AssertTrue(Cfg.HasSchemaVersion);
  AssertEquals('1.0', String(Cfg.SchemaVersion));
  AssertEquals(1, Length(Cfg.EngineProfiles));
  AssertEquals('unreal-4', String(Cfg.EngineProfiles[0].Id));
  AssertEquals('Engine/Binaries', String(Cfg.EngineProfiles[0].PatchSubpath));
  AssertTrue(Cfg.Games[0].HasEngineProfileId);
  AssertEquals('unreal-4', String(Cfg.Games[0].EngineProfileId));
end;

procedure TConfigAndMergeTests.TestMergePreservesBundledSchemaAndProfiles;
var
  DefCfg, UsrCfg, Merged: TLauncherConfig;
begin
  DefCfg := GhDefaultLauncherConfig;
  DefCfg.HasSchemaVersion := True;
  DefCfg.SchemaVersion := '1.0';
  SetLength(DefCfg.EngineProfiles, 1);
  DefCfg.EngineProfiles[0].Id := 'unity-2022';
  DefCfg.EngineProfiles[0].Name := 'Unity 2022 LTS';
  DefCfg.EngineProfiles[0].HasPatchSubpath := True;
  DefCfg.EngineProfiles[0].PatchSubpath := 'Assets';

  UsrCfg := GhDefaultLauncherConfig;
  UsrCfg.HasSchemaVersion := False;
  SetLength(UsrCfg.EngineProfiles, 0);

  Merged := GhMergeLauncherConfig(DefCfg, UsrCfg);
  AssertTrue(Merged.HasSchemaVersion);
  AssertEquals('1.0', String(Merged.SchemaVersion));
  AssertEquals(1, Length(Merged.EngineProfiles));
  AssertEquals('unity-2022', String(Merged.EngineProfiles[0].Id));
end;

procedure TConfigAndMergeTests.TestMergePreservesUserNoteVersionUpdatedAt;
var
  DefCfg, UsrCfg, Merged: TLauncherConfig;
begin
  DefCfg := GhDefaultLauncherConfig;
  SetLength(DefCfg.Games, 1);
  DefCfg.Games[0].Id := 2;
  DefCfg.Games[0].Slug := 'game2';
  DefCfg.Games[0].Title := 'Game Two';
  DefCfg.Games[0].Note := 'Default note';
  DefCfg.Games[0].VietnameseVersion := '0.5.0';
  DefCfg.Games[0].UpdatedAt := '2026-03-01T00:00:00Z';
  DefCfg.Games[0].HasEngineProfileId := True;
  DefCfg.Games[0].EngineProfileId := 'unity-2022';

  UsrCfg := GhDefaultLauncherConfig;
  SetLength(UsrCfg.Games, 1);
  UsrCfg.Games[0].Id := 2;
  UsrCfg.Games[0].Slug := 'game2-modified';
  UsrCfg.Games[0].Title := 'Game Two Modified';
  UsrCfg.Games[0].Note := 'User custom note';
  UsrCfg.Games[0].VietnameseVersion := '1.5.0';
  UsrCfg.Games[0].UpdatedAt := '2026-03-08T12:34:56Z';
  UsrCfg.Games[0].HasEngineProfileId := True;
  UsrCfg.Games[0].EngineProfileId := 'unreal-5';

  Merged := GhMergeLauncherConfig(DefCfg, UsrCfg);
  AssertEquals('User custom note', String(Merged.Games[0].Note));
  AssertEquals('1.5.0', String(Merged.Games[0].VietnameseVersion));
  AssertEquals('2026-03-08T12:34:56Z', String(Merged.Games[0].UpdatedAt));
  AssertEquals('game2', String(Merged.Games[0].Slug));
  AssertEquals('Game Two', String(Merged.Games[0].Title));
  AssertEquals('unity-2022', String(Merged.Games[0].EngineProfileId));
end;

procedure TConfigAndMergeTests.TestMergeReplacesPlaceholderAndFallbackApiUrl;
var
  DefCfg, UsrCfg, Merged: TLauncherConfig;
begin
  DefCfg := GhDefaultLauncherConfig;
  DefCfg.ApiBaseUrl := 'https://vh-api.hian.tech';

  UsrCfg := GhDefaultLauncherConfig;
  UsrCfg.ApiBaseUrl := 'https://example-bucket.s3.ap-southeast-1.amazonaws.com/catalog.json';
  Merged := GhMergeLauncherConfig(DefCfg, UsrCfg);
  AssertEquals('https://vh-api.hian.tech', String(Merged.ApiBaseUrl));

  UsrCfg.ApiBaseUrl := 'https://api.gekkahima.com';
  Merged := GhMergeLauncherConfig(DefCfg, UsrCfg);
  AssertEquals('https://vh-api.hian.tech', String(Merged.ApiBaseUrl));
end;

procedure TConfigAndMergeTests.TestProfileResolutionPrecedence;
var
  Profiles: TEngineProfileArray;
  HasP, HasB: Boolean;
  PSub, BSub: UTF8String;
begin
  SetLength(Profiles, 1);
  Profiles[0].Id := 'unity-2022';
  Profiles[0].Name := 'Unity 2022 LTS';
  Profiles[0].HasPatchSubpath := True;
  Profiles[0].PatchSubpath := 'Assets';
  Profiles[0].HasBackupSubpath := True;
  Profiles[0].BackupSubpath := '_backup/assets';

  // Profile default
  GhResolveEffectiveProfileValues(True, 'unity-2022', False, '', False, '', Profiles, HasP, PSub, HasB, BSub);
  AssertTrue(HasP and (PSub = 'Assets'));
  AssertTrue(HasB and (BSub = '_backup/assets'));

  // Partial override
  GhResolveEffectiveProfileValues(True, 'unity-2022', True, 'OverriddenPatch', False, '', Profiles, HasP, PSub, HasB, BSub);
  AssertTrue(HasP and (PSub = 'OverriddenPatch'));
  AssertTrue(HasB and (BSub = '_backup/assets'));

  // Full override
  GhResolveEffectiveProfileValues(True, 'unity-2022', True, 'CustomPatch', True, 'CustomBackup', Profiles, HasP, PSub, HasB, BSub);
  AssertTrue(HasP and (PSub = 'CustomPatch'));
  AssertTrue(HasB and (BSub = 'CustomBackup'));
end;

// ── TPathAndSecurityTests ───────────────────────────────────────────────

procedure TPathAndSecurityTests.TestValidateSubpathValidAndUnsafe;
var
  Err: Int32;
begin
  GhValidateSubpath('', Err); AssertEquals(GH_OK, Err);
  GhValidateSubpath('game', Err); AssertEquals(GH_OK, Err);
  GhValidateSubpath('game/data/scripts', Err); AssertEquals(GH_OK, Err);

  GhValidateSubpath('../game', Err); AssertEquals(GH_ERR_UNSAFE_PATH, Err);
  GhValidateSubpath('/etc/passwd', Err); AssertEquals(GH_ERR_UNSAFE_PATH, Err);
  GhValidateSubpath('game\data', Err); AssertEquals(GH_ERR_UNSAFE_PATH, Err);
  GhValidateSubpath('C:game', Err); AssertEquals(GH_ERR_UNSAFE_PATH, Err);
  GhValidateSubpath('./game', Err); AssertEquals(GH_ERR_UNSAFE_PATH, Err);
end;

procedure TPathAndSecurityTests.TestSafeJoinAndTargetsParity;
var
  OutPath, BasePath, Err: UTF8String;
begin
  AssertTrue(GhSafeJoin('C:\Games\MyGame', 'data/script.pak', OutPath, Err));
  AssertEquals('C:\Games\MyGame\data\script.pak', String(OutPath));
  AssertFalse(GhSafeJoin('C:\Games\MyGame', '/etc/passwd', OutPath, Err));
  AssertFalse(GhSafeJoin('C:\Games\MyGame', '../../../etc/passwd', OutPath, Err));

  AssertTrue(GhResolvePatchTarget('C:\Games\LegacyVN', False, '', 'game/data/script.pak', OutPath, Err));
  AssertTrue(GhSafeJoin('C:\Games\LegacyVN', 'game/data/script.pak', BasePath, Err));
  AssertEquals(String(BasePath), String(OutPath));

  AssertTrue(GhResolvePatchTarget('C:\Games\MyGame', True, 'patch_root', 'script.pak', OutPath, Err));
  AssertEquals('C:\Games\MyGame\patch_root\script.pak', String(OutPath));

  AssertFalse(GhResolvePatchTarget('C:\Games\MyGame', True, '../evil', 'script.pak', OutPath, Err));
  AssertFalse(GhResolvePatchTarget('C:\Games\MyGame', True, 'patch_root', '../../../etc/passwd', OutPath, Err));
end;

procedure TPathAndSecurityTests.TestResolvePackageContentRoot;
var
  Tmp1, Tmp2, Wrapper, Resolved, Err: UTF8String;
  IsLocked: Boolean;
begin
  Tmp1 := MakeTempDir('gh-root-keep');
  Tmp2 := MakeTempDir('gh-root-strip');
  try
    AssertTrue(GhWriteAllBytes(GhJoinPath(Tmp1, 'root-file.txt'), StrToBytes('x'), Err, IsLocked));
    AssertTrue(GhCreateDirTree(GhJoinPath(Tmp1, 'game'), Err));
    AssertTrue(GhResolvePackageContentRoot(Tmp1, Resolved, Err));
    AssertEquals(String(Tmp1), String(Resolved));

    Wrapper := GhJoinPath(Tmp2, 'dreaminher-v1');
    AssertTrue(GhWriteAllBytes(GhJoinPath(GhJoinPath(Wrapper, 'game'), 'script.rpy'), StrToBytes('label start'), Err, IsLocked));
    AssertTrue(GhResolvePackageContentRoot(Tmp2, Resolved, Err));
    AssertEquals(String(Wrapper), String(Resolved));
  finally
    GhDeleteTree(Tmp1);
    GhDeleteTree(Tmp2);
  end;
end;

procedure TPathAndSecurityTests.TestZipSlipRejectedBeforeWrite;
var
  Entries: TZipInputEntryArray;
  ZipBytes: TBytes;
  TmpDir, ExtractDir, Err: UTF8String;
  Cancelled: Boolean;
begin
  SetLength(Entries, 1);
  Entries[0].RelativePath := '../../pwned.txt';
  Entries[0].Data := StrToBytes('evil');
  Entries[0].Compress := True;
  AssertTrue(String(Err), GhBuildZipBytes(Entries, ZipBytes, Err));

  TmpDir := MakeTempDir('gh-zipslip');
  try
    ExtractDir := GhJoinPath(TmpDir, 'out');
    AssertFalse('Zip-slip path must fail extraction',
      GhExtractZipBytesSafe(ZipBytes, ExtractDir, nil, nil, nil, Err, Cancelled));
    AssertFalse('Escaped file must never be created', GhFileExists(GhJoinPath(GhParentDir(TmpDir), 'pwned.txt')));
  finally
    GhDeleteTree(TmpDir);
  end;
end;

// ── TCryptoTests ────────────────────────────────────────────────────────

procedure TCryptoTests.TestSha256KnownVector;
var
  Hex, Err: UTF8String;
begin
  AssertTrue(String(Err), GhSha256Hex(StrToBytes('abc'), Hex, Err));
  AssertEquals('ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad', String(Hex));
end;

procedure TCryptoTests.TestXorAndGzipRoundtrip;
var
  Plain, Xored, Unxored, Gz, Ungz: TBytes;
  Err: UTF8String;
begin
  Plain := StrToBytes('Xin chào Tiếng Việt và 日本語 — GekkaHima Launcher 1.0!');
  Xored := GhXorCrypt(Plain, 'test-xor-key');
  Unxored := GhXorCrypt(Xored, 'test-xor-key');
  AssertEquals(String(BytesToStr(Plain)), String(BytesToStr(Unxored)));

  AssertTrue(String(Err), GhGzipEncode(Plain, Gz, Err));
  AssertTrue(String(Err), GhGzipDecode(Gz, Ungz, Err));
  AssertEquals(String(BytesToStr(Plain)), String(BytesToStr(Ungz)));
end;

procedure TCryptoTests.TestAes256GcmRoundtripAndTamperRejection;
var
  Key32, Nonce12, Plain, Cipher, Decrypted: TBytes;
  Err: UTF8String;
begin
  AssertTrue(String(Err), GhSha256Raw(StrToBytes('gekkahima-unit-test-key'), Key32, Err));
  Nonce12 := StrToBytes('123456789012');
  Plain := StrToBytes('Nội dung bản dịch Tiếng Việt · 夢を見る');

  AssertTrue(String(Err), GhAes256GcmEncrypt(Plain, Key32, Nonce12, Cipher, Err));
  AssertEquals(Length(Plain) + 16, Length(Cipher));

  AssertTrue(String(Err), GhAes256GcmDecrypt(Cipher, Key32, Nonce12, Decrypted, Err));
  AssertEquals(String(BytesToStr(Plain)), String(BytesToStr(Decrypted)));

  // Flip a bit in ciphertext -> auth tag MUST reject!
  Cipher[0] := Cipher[0] xor $01;
  AssertFalse('Tampered AES-GCM payload must be rejected', GhAes256GcmDecrypt(Cipher, Key32, Nonce12, Decrypted, Err));
end;

procedure TCryptoTests.TestDecryptPayloadDispatch;
var
  Key32, Nonce12, Plain, Cipher, OutPlain: TBytes;
  NonceB64, Err: UTF8String;
begin
  Plain := StrToBytes('Hello Visual Novel');
  AssertTrue(String(Err), GhSha256Raw(StrToBytes('my-patch-key'), Key32, Err));
  Nonce12 := StrToBytes('ABCDEFGHIJKL');
  NonceB64 := GhBase64Encode(Nonce12);
  AssertTrue(String(Err), GhAes256GcmEncrypt(Plain, Key32, Nonce12, Cipher, Err));

  AssertTrue(String(Err), GhDecryptPayload(Cipher, 'my-patch-key', 'aes-gcm', NonceB64, OutPlain, Err));
  AssertEquals('Hello Visual Novel', String(BytesToStr(OutPlain)));
  AssertFalse(GhDecryptPayload(Cipher, 'my-patch-key', 'aes-gcm', '', OutPlain, Err));
end;

// ── TStorageAndLaunchTests ──────────────────────────────────────────────

procedure RunStorageContractAssertions(ForceJson: Boolean);
var
  TmpDir, Err, GotDir, GotUi, GotVer, GotBk: UTF8String;
  Store: TGhStorage;
  Found: Boolean;
  History: TPatchHistoryArray;
  Meta, GotMeta: TCachedGameMeta;
begin
  TmpDir := MakeTempDir('gh-store');
  try
    Store := TGhStorage.Create(TmpDir, ForceJson);
    try
      if not Store.Open(Err) then
        raise Exception.Create('Storage.Open failed: ' + String(Err));
      if ForceJson then
      begin
        if Store.UsingSqlite then raise Exception.Create('Expected JSON fallback mode');
      end
      else
      begin
        if not Store.UsingSqlite then raise Exception.Create('Expected winsqlite3.dll mode on Windows host');
      end;

      if not Store.SetGameDir('dreaminher', 'D:\Trò chơi\夢を見る\DreaminHer', Err) then
        raise Exception.Create(String(Err));
      if (not Store.GetGameDir('dreaminher', Found, GotDir, Err)) or (not Found) then
        raise Exception.Create('GetGameDir failed');
      if GotDir <> 'D:\Trò chơi\夢を見る\DreaminHer' then
        raise Exception.Create('Unicode GameDir mismatch: ' + String(GotDir));

      if not Store.WritePatchHistory('dreaminher', '1.0.2', 'C:\bak\dreaminher', 'success', 'OK', Err) then
        raise Exception.Create(String(Err));
      if not Store.GetPatchHistory('dreaminher', History, Err) then
        raise Exception.Create(String(Err));
      if (Length(History) <> 1) or (History[0].InstalledVersion <> '1.0.2') then
        raise Exception.Create('PatchHistory mismatch');

      if (not Store.GetLatestSuccessfulInstall('dreaminher', Found, GotVer, GotBk, Err)) or (not Found) then
        raise Exception.Create('GetLatestSuccessfulInstall failed');
      if (GotVer <> '1.0.2') or (GotBk <> 'C:\bak\dreaminher') then
        raise Exception.Create('LatestSuccessfulInstall values wrong');

      Meta.GameId := 'dreaminher';
      Meta.Slug := 'dreaminher';
      Meta.Title := 'Dreamin'' Her';
      Meta.EngineProfileId := 'renpy';
      Meta.PatchSubpathOverride := '';
      Meta.BackupSubpathOverride := '';
      Meta.GameExePath := 'D:\Trò chơi\夢を見る\DreaminHer\DreaminHer.exe';
      if not Store.SaveCachedGameMeta(Meta, Err) then raise Exception.Create(String(Err));
      if (not Store.LoadCachedGameMeta('dreaminher', Found, GotMeta, Err)) or (not Found) then
        raise Exception.Create('LoadCachedGameMeta failed');
      if GotMeta.GameExePath <> Meta.GameExePath then
        raise Exception.Create('Cached GameExePath mismatch');

      if not Store.SetUiState('last-view-mode', 'settings', Err) then raise Exception.Create(String(Err));
      if (not Store.GetUiState('last-view-mode', Found, GotUi, Err)) or (not Found) or (GotUi <> 'settings') then
        raise Exception.Create('UiState mismatch');
    finally
      Store.Free;
    end;
  finally
    GhDeleteTree(TmpDir);
  end;
end;

procedure TStorageAndLaunchTests.TestWinSqlitePersistence;
begin
  RunStorageContractAssertions(False);
end;

procedure TStorageAndLaunchTests.TestJsonFallbackPersistence;
begin
  RunStorageContractAssertions(True);
end;

procedure TStorageAndLaunchTests.TestRunGameExeResolutionAndSteamValidation;
var
  TmpDir, GameDir, Err, ResolvedExe, WorkDir: UTF8String;
  Store: TGhStorage;
  Cfg: TLauncherConfig;
  IsLocked: Boolean;
begin
  AssertTrue(GhValidateSteamId('1853460'));
  AssertFalse(GhValidateSteamId(''));
  AssertFalse(GhValidateSteamId('1853460 & calc.exe'));
  AssertFalse(GhValidateSteamId('abc123'));

  TmpDir := MakeTempDir('gh-launch');
  try
    GameDir := GhJoinPath(TmpDir, 'VN Tiếng Việt 夢');
    AssertTrue(GhWriteAllBytes(GhJoinPath(GameDir, 'unins000.exe'), StrToBytes('MZ'), Err, IsLocked));
    AssertTrue(GhWriteAllBytes(GhJoinPath(GameDir, 'DreaminHer.exe'), StrToBytes('MZ'), Err, IsLocked));

    Store := TGhStorage.Create(GhJoinPath(TmpDir, 'appdata'), False);
    try
      AssertTrue(String(Err), Store.Open(Err));
      AssertTrue(String(Err), Store.SetGameDir('dreaminher', GameDir, Err));
      Cfg := GhDefaultLauncherConfig;

      AssertTrue(String(Err), GhResolveGameExeToRun(Store, 'dreaminher', Cfg, ResolvedExe, WorkDir, Err));
      AssertEquals('DreaminHer.exe', String(GhFileName(ResolvedExe)));
    finally
      Store.Free;
    end;
  finally
    GhDeleteTree(TmpDir);
  end;
end;

procedure TStorageAndLaunchTests.TestAtomicPortableSwapScriptCoversExeAndDll;
var
  Script: UTF8String;
begin
  Script := GhBuildAtomicPortableSwapScript(
    'C:\Tools\GekkaHima_portable.exe',
    'C:\Tools\gekkahima_core.dll',
    'C:\Temp\new.exe',
    'C:\Temp\new.dll',
    'C:\Tools\GekkaHima_portable.exe.old',
    'C:\Tools\gekkahima_core.dll.old',
    1234
  );
  AssertTrue('Script must move newExe', Pos('Move-Item -LiteralPath $newExe -Destination $currentExe', String(Script)) > 0);
  AssertTrue('Script must move newDll', Pos('Move-Item -LiteralPath $newDll -Destination $currentDll', String(Script)) > 0);
  AssertTrue('Script must rollback backupExe', Pos('Move-Item -LiteralPath $backupExe -Destination $currentExe', String(Script)) > 0);
  AssertTrue('Script must rollback backupDll', Pos('Move-Item -LiteralPath $backupDll -Destination $currentDll', String(Script)) > 0);
end;

// ── TPatchWorkflowTests ─────────────────────────────────────────────────

procedure TPatchWorkflowTests.TestUnicodePackageInstallReinstallAndOfflineUninstall;
var
  TmpDir, AppData, GameDir, ExePath, OrigScript, Err: UTF8String;
  Store: TGhStorage;
  Cfg: TLauncherConfig;
  Game: TClientGame;
  Manifest: TPatchManifest;
  ZipEntries: TZipInputEntryArray;
  ZipBytes, ZipBytesV2, ReadData: TBytes;
  PkgSha, PkgShaV2: UTF8String;
  Inst1, Inst2: TInstallPatchResult;
  Uninst: TUninstallPatchResult;
  IsLocked: Boolean;
begin
  TmpDir := MakeTempDir('gh-e2e-unicode');
  try
    AppData := GhJoinPath(TmpDir, 'appdata');
    GameDir := GhJoinPath(TmpDir, 'Thư mục Trò chơi\僕は彼女の夢を見る');
    ExePath := GhJoinPath(GameDir, 'DreaminHer.exe');
    OrigScript := GhJoinPath(GhJoinPath(GameDir, 'game'), 'script.rpy');

    AssertTrue(GhWriteAllBytes(ExePath, StrToBytes('MZ'), Err, IsLocked));
    AssertTrue(GhWriteAllBytes(OrigScript, StrToBytes('ORIGINAL_JP_SCRIPT'), Err, IsLocked));

    Cfg := GhDefaultLauncherConfig;
    SetLength(Cfg.EngineProfiles, 1);
    Cfg.EngineProfiles[0].Id := 'renpy';
    Cfg.EngineProfiles[0].Name := 'Ren''Py Engine';
    Cfg.EngineProfiles[0].HasPatchSubpath := True;
    Cfg.EngineProfiles[0].PatchSubpath := 'game';

    FillChar(Game, SizeOf(Game), 0);
    Game.Id := 'dreaminher';
    Game.Slug := 'dreaminher';
    Game.Title := 'Dreamin'' Her — 僕は、彼女の夢を見る。';
    Game.HasEngineProfileId := True;
    Game.EngineProfileId := 'renpy';

    // Package v1 (with single wrapper folder + Unicode file)
    SetLength(ZipEntries, 2);
    ZipEntries[0].RelativePath := 'dreaminher-v1/script.rpy';
    ZipEntries[0].Data := StrToBytes('VIETNAMESE_V1_TIẾNG_VIỆT');
    ZipEntries[0].Compress := True;
    ZipEntries[1].RelativePath := 'dreaminher-v1/tl/việt/notes.txt';
    ZipEntries[1].Data := StrToBytes('Ghi chú bản dịch 1.0');
    ZipEntries[1].Compress := True;
    AssertTrue(String(Err), GhBuildZipBytes(ZipEntries, ZipBytes, Err));
    AssertTrue(String(Err), GhSha256Hex(ZipBytes, PkgSha, Err));

    FillChar(Manifest, SizeOf(Manifest), 0);
    Manifest.Version := '1.0.0';
    Manifest.HasPackageSha256 := True;
    Manifest.PackageSha256 := PkgSha;

    Store := TGhStorage.Create(AppData, False);
    try
      AssertTrue(String(Err), Store.Open(Err));

      // 1st install
      AssertTrue(String(Err), GhInstallPatchResolved(
        Store, AppData, Cfg, Game, Manifest, 'key', '1.0.0', ExePath,
        True, ZipBytes, nil, nil, nil, Inst1, Err
      ));
      AssertEquals(2, Inst1.PatchedFiles);
      AssertTrue('RenPy backup must be under AppData', Pos(String(AppData), String(Inst1.BackupDirectory)) = 1);
      AssertTrue(GhReadAllBytes(OrigScript, ReadData, Err));
      AssertEquals('VIETNAMESE_V1_TIẾNG_VIỆT', String(BytesToStr(ReadData)));

      // 2nd install (v2) — must preserve original backup!
      ZipEntries[0].Data := StrToBytes('VIETNAMESE_V2_UPDATED');
      AssertTrue(String(Err), GhBuildZipBytes(ZipEntries, ZipBytesV2, Err));
      AssertTrue(String(Err), GhSha256Hex(ZipBytesV2, PkgShaV2, Err));
      Manifest.Version := '1.0.2';
      Manifest.PackageSha256 := PkgShaV2;

      AssertTrue(String(Err), GhInstallPatchResolved(
        Store, AppData, Cfg, Game, Manifest, 'key', '1.0.2', ExePath,
        True, ZipBytesV2, nil, nil, nil, Inst2, Err
      ));
      AssertEquals(String(Inst1.BackupDirectory), String(Inst2.BackupDirectory));
      AssertTrue(GhReadAllBytes(OrigScript, ReadData, Err));
      AssertEquals('VIETNAMESE_V2_UPDATED', String(BytesToStr(ReadData)));

      // Offline uninstall (AllowNetworkLookup = False!) — must restore ORIGINAL_JP_SCRIPT!
      AssertTrue(String(Err), GhUninstallPatch(
        Store, Cfg, 'dreaminher', ExePath, False, nil, nil, nil, Uninst, Err
      ));
      AssertEquals(1, Uninst.RestoredFiles);
      AssertTrue(GhReadAllBytes(OrigScript, ReadData, Err));
      AssertEquals('ORIGINAL_JP_SCRIPT', String(BytesToStr(ReadData)));
    finally
      Store.Free;
    end;
  finally
    GhDeleteTree(TmpDir);
  end;
end;

procedure TPatchWorkflowTests.TestLockedFileTriggersFullRollback;
var
  TmpDir, AppData, GameDir, ExePath, File1, File2, NewFile, Err: UTF8String;
  LockHandle: THandle;
  Store: TGhStorage;
  Cfg: TLauncherConfig;
  Game: TClientGame;
  Manifest: TPatchManifest;
  ZipEntries: TZipInputEntryArray;
  ZipBytes, ReadData: TBytes;
  Inst: TInstallPatchResult;
  IsLocked: Boolean;
begin
  TmpDir := MakeTempDir('gh-rollback-lock');
  LockHandle := INVALID_HANDLE_VALUE;
  try
    AppData := GhJoinPath(TmpDir, 'appdata');
    GameDir := GhJoinPath(TmpDir, 'game');
    ExePath := GhJoinPath(GameDir, 'game.exe');
    File1 := GhJoinPath(GameDir, '01_first.dat');
    NewFile := GhJoinPath(GameDir, '02_added.dat');
    File2 := GhJoinPath(GameDir, '03_locked.dat');

    AssertTrue(GhWriteAllBytes(ExePath, StrToBytes('MZ'), Err, IsLocked));
    AssertTrue(GhWriteAllBytes(File1, StrToBytes('BEFORE_PATCH_01'), Err, IsLocked));
    AssertTrue(GhWriteAllBytes(File2, StrToBytes('BEFORE_PATCH_03'), Err, IsLocked));

    // Hold exclusive Windows lock on File2 (dwShareMode = 0)
    LockHandle := CreateFileW(PWideChar(ToLongWinPathW(File2)), GENERIC_READ or GENERIC_WRITE, 0, nil, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, 0);
    AssertTrue('Could not acquire test lock on 03_locked.dat', LockHandle <> INVALID_HANDLE_VALUE);

    SetLength(ZipEntries, 3);
    ZipEntries[0].RelativePath := '01_first.dat'; ZipEntries[0].Data := StrToBytes('MODIFIED_01'); ZipEntries[0].Compress := False;
    ZipEntries[1].RelativePath := '02_added.dat'; ZipEntries[1].Data := StrToBytes('NEW_FILE_02'); ZipEntries[1].Compress := False;
    ZipEntries[2].RelativePath := '03_locked.dat'; ZipEntries[2].Data := StrToBytes('MODIFIED_03'); ZipEntries[2].Compress := False;
    AssertTrue(String(Err), GhBuildZipBytes(ZipEntries, ZipBytes, Err));

    Cfg := GhDefaultLauncherConfig;
    FillChar(Game, SizeOf(Game), 0);
    Game.Id := 'locktest'; Game.Slug := 'locktest'; Game.Title := 'Lock Test';
    FillChar(Manifest, SizeOf(Manifest), 0);
    Manifest.Version := '1.0';

    Store := TGhStorage.Create(AppData, False);
    try
      AssertTrue(String(Err), Store.Open(Err));
      AssertFalse('Install must fail when 03_locked.dat is locked', GhInstallPatchResolved(
        Store, AppData, Cfg, Game, Manifest, 'k', '1.0', ExePath,
        True, ZipBytes, nil, nil, nil, Inst, Err
      ));

      // Verify File1 was ROLLED BACK to original and NewFile was DELETED!
      AssertTrue(GhReadAllBytes(File1, ReadData, Err));
      AssertEquals('BEFORE_PATCH_01', String(BytesToStr(ReadData)));
      AssertFalse('Newly added file must be cleaned up on rollback', GhFileExists(NewFile));
    finally
      Store.Free;
    end;
  finally
    if LockHandle <> INVALID_HANDLE_VALUE then CloseHandle(LockHandle);
    GhDeleteTree(TmpDir);
  end;
end;

procedure CancelOnSecondFileCb(
  Stage, Percent: Int32; BytesDone, BytesTotal: Int64; FilesDone, FilesTotal: Int32;
  CurrentFileUtf8: PAnsiChar; UserData: Pointer
); cdecl;
begin
  if (Stage = GH_STAGE_APPLY) and (FilesDone >= 1) and (UserData <> nil) then
    InterlockedExchange(PInt32(UserData)^, 1);
  if (Percent = 0) and (BytesDone = 0) and (BytesTotal = 0) and (FilesTotal = 0) and (CurrentFileUtf8 = nil) then ;
end;

procedure TPatchWorkflowTests.TestCancellationTriggersFullRollback;
var
  TmpDir, AppData, GameDir, ExePath, File1, File2, Err: UTF8String;
  Store: TGhStorage;
  Cfg: TLauncherConfig;
  Game: TClientGame;
  Manifest: TPatchManifest;
  ZipEntries: TZipInputEntryArray;
  ZipBytes, ReadData: TBytes;
  CancelFlag: Int32;
  Inst: TInstallPatchResult;
  IsLocked: Boolean;
begin
  TmpDir := MakeTempDir('gh-cancel-rb');
  try
    AppData := GhJoinPath(TmpDir, 'appdata');
    GameDir := GhJoinPath(TmpDir, 'game');
    ExePath := GhJoinPath(GameDir, 'game.exe');
    File1 := GhJoinPath(GameDir, '01.dat');
    File2 := GhJoinPath(GameDir, '02.dat');
    AssertTrue(GhWriteAllBytes(ExePath, StrToBytes('MZ'), Err, IsLocked));
    AssertTrue(GhWriteAllBytes(File1, StrToBytes('ORIG_01'), Err, IsLocked));
    AssertTrue(GhWriteAllBytes(File2, StrToBytes('ORIG_02'), Err, IsLocked));

    SetLength(ZipEntries, 2);
    ZipEntries[0].RelativePath := '01.dat'; ZipEntries[0].Data := StrToBytes('NEW_01'); ZipEntries[0].Compress := False;
    ZipEntries[1].RelativePath := '02.dat'; ZipEntries[1].Data := StrToBytes('NEW_02'); ZipEntries[1].Compress := False;
    AssertTrue(String(Err), GhBuildZipBytes(ZipEntries, ZipBytes, Err));

    Cfg := GhDefaultLauncherConfig;
    FillChar(Game, SizeOf(Game), 0);
    Game.Id := 'canceltest'; Game.Slug := 'canceltest'; Game.Title := 'Cancel Test';
    FillChar(Manifest, SizeOf(Manifest), 0);
    Manifest.Version := '1.0';
    CancelFlag := 0;

    Store := TGhStorage.Create(AppData, False);
    try
      AssertTrue(String(Err), Store.Open(Err));
      AssertFalse('Cancelled install must return False', GhInstallPatchResolved(
        Store, AppData, Cfg, Game, Manifest, 'k', '1.0', ExePath,
        True, ZipBytes, @CancelFlag, @CancelOnSecondFileCb, @CancelFlag, Inst, Err
      ));
      AssertTrue(GhReadAllBytes(File1, ReadData, Err));
      AssertEquals('ORIG_01', String(BytesToStr(ReadData)));
      AssertTrue(GhReadAllBytes(File2, ReadData, Err));
      AssertEquals('ORIG_02', String(BytesToStr(ReadData)));
    finally
      Store.Free;
    end;
  finally
    GhDeleteTree(TmpDir);
  end;
end;

procedure TPatchWorkflowTests.TestPerFileAesGcmGzipInstallAndPreviewParity;
var
  TmpDir, AppData, GameDir, ExePath, TargetFile, Err, PlainSha: UTF8String;
  Plain, Gz, Key32, Nonce12, Cipher, EmptyBytes, ReadData: TBytes;
  Store: TGhStorage;
  Cfg: TLauncherConfig;
  Game: TClientGame;
  Manifest: TPatchManifest;
  Preview: TPreviewPatchResult;
  Inst: TInstallPatchResult;
  IsLocked: Boolean;
begin
  TmpDir := MakeTempDir('gh-perfile-aes');
  try
    AppData := GhJoinPath(TmpDir, 'appdata');
    GameDir := GhJoinPath(TmpDir, 'game');
    ExePath := GhJoinPath(GameDir, 'vn.exe');
    AssertTrue(GhWriteAllBytes(ExePath, StrToBytes('MZ'), Err, IsLocked));

    Plain := StrToBytes('Per-file AES-256-GCM + Gzip Việt hóa!');
    AssertTrue(String(Err), GhSha256Hex(Plain, PlainSha, Err));
    AssertTrue(String(Err), GhGzipEncode(Plain, Gz, Err));
    AssertTrue(String(Err), GhSha256Raw(StrToBytes('secret-patch-key'), Key32, Err));
    Nonce12 := StrToBytes('0123456789ab');
    AssertTrue(String(Err), GhAes256GcmEncrypt(Gz, Key32, Nonce12, Cipher, Err));

    Cfg := GhDefaultLauncherConfig;
    FillChar(Game, SizeOf(Game), 0);
    Game.Id := 'perfile'; Game.Slug := 'perfile'; Game.Title := 'PerFile VN';
    Game.HasPatchSubpathOverride := True; Game.PatchSubpathOverride := 'custom/patch';

    FillChar(Manifest, SizeOf(Manifest), 0);
    Manifest.Version := '2.0';
    SetLength(Manifest.Files, 1);
    Manifest.Files[0].RelativePath := 'script.rpy';
    Manifest.Files[0].HasEncryptedBase64 := True;
    Manifest.Files[0].EncryptedBase64 := GhBase64Encode(Cipher);
    Manifest.Files[0].HasEncryption := True;
    Manifest.Files[0].Encryption := 'aes-gcm';
    Manifest.Files[0].HasNonce := True;
    Manifest.Files[0].Nonce := GhBase64Encode(Nonce12);
    Manifest.Files[0].HasCompression := True;
    Manifest.Files[0].Compression := 'gzip';
    Manifest.Files[0].HasSha256 := True;
    Manifest.Files[0].Sha256 := PlainSha;

    SetLength(EmptyBytes, 0);
    AssertTrue(String(Err), GhPreviewPatchTargetsResolved(AppData, Cfg, Game, Manifest, '2.0', ExePath, False, EmptyBytes, Preview, Err));
    AssertEquals(1, Length(Preview.Targets));

    Store := TGhStorage.Create(AppData, False);
    try
      AssertTrue(String(Err), Store.Open(Err));
      AssertTrue(String(Err), GhInstallPatchResolved(
        Store, AppData, Cfg, Game, Manifest, 'secret-patch-key', '2.0', ExePath,
        False, EmptyBytes, nil, nil, nil, Inst, Err
      ));
      TargetFile := Preview.Targets[0].ResolvedPatchPath;
      AssertTrue('Install target must match preview target exactly', GhFileExists(TargetFile));
      AssertTrue(GhReadAllBytes(TargetFile, ReadData, Err));
      AssertEquals(String(BytesToStr(Plain)), String(BytesToStr(ReadData)));
    finally
      Store.Free;
    end;
  finally
    GhDeleteTree(TmpDir);
  end;
end;

var
  App: TTestRunner;
begin
  RegisterTest(TConfigAndMergeTests);
  RegisterTest(TPathAndSecurityTests);
  RegisterTest(TCryptoTests);
  RegisterTest(TStorageAndLaunchTests);
  RegisterTest(TPatchWorkflowTests);

  App := TTestRunner.Create(nil);
  try
    App.Initialize;
    App.Title := 'GekkaHima Core FPC Parity & Safety Test Suite';
    App.Run;
  finally
    App.Free;
  end;
end.

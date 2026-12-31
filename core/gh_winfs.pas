unit gh_winfs;

{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, Windows;

const
  GH_OK = 0;
  GH_ERR_INVALID_ARG = -1;
  GH_ERR_BUFFER_TOO_SMALL = -2;
  GH_ERR_UNSAFE_PATH = -3;
  GH_ERR_IO = -4;
  GH_ERR_CRYPTO = -5;
  GH_ERR_CHECKSUM = -6;
  GH_ERR_NETWORK = -7;
  GH_ERR_NOT_FOUND = -8;
  GH_ERR_CANCELLED = -9;
  GH_ERR_JSON = -10;
  GH_ERR_LOCKED = -11;

function Utf8ToWide(const S: UTF8String): UnicodeString;
function WideToUtf8(const W: UnicodeString): UTF8String;
function NormalizeWinSlashes(const P: UTF8String): UTF8String;
function NormalizeForwardSlashes(const P: UTF8String): UTF8String;
function GhNormalizeDirPath(const P: UTF8String): UTF8String;
function GhSamePath(const A, B: UTF8String): Boolean;
function ToLongWinPathW(const P: UTF8String): UnicodeString;

function GhValidateSubpath(const Subpath: UTF8String; out ErrorCode: Int32): UTF8String;
function GhSafeJoin(const Root, Relative: UTF8String; out Joined: UTF8String; out ErrMsg: UTF8String): Boolean;

function GhPathExists(const P: UTF8String): Boolean;
function GhFileExists(const P: UTF8String): Boolean;
function GhDirExists(const P: UTF8String): Boolean;
function GhParentDir(const P: UTF8String): UTF8String;
function GhJoinPath(const A, B: UTF8String): UTF8String;
function GhFileName(const P: UTF8String): UTF8String;

function GhCreateDirTree(const DirPath: UTF8String; out ErrMsg: UTF8String): Boolean;
function GhReadAllBytes(const FilePath: UTF8String; out Data: TBytes; out ErrMsg: UTF8String): Boolean;
function GhWriteAllBytes(const FilePath: UTF8String; const Data: TBytes; out ErrMsg: UTF8String; out IsLocked: Boolean): Boolean;
function GhCopyFileW(const SrcPath, DstPath: UTF8String; out ErrMsg: UTF8String; out IsLocked: Boolean): Boolean;
function GhDeleteFileW(const FilePath: UTF8String): Boolean;
function GhDeleteTree(const DirPath: UTF8String): Boolean;
procedure GhListFilesRecursive(const RootDir: UTF8String; OutRelPaths: TStringList);
procedure GhListImmediateChildren(const DirPath: UTF8String; OutDirs, OutFiles: TStringList);

function GhGetAppDataDir: UTF8String;
function GhGetTempDir: UTF8String;
function GhGetExePath: UTF8String;
function GhGetModuleDir: UTF8String;
function GhCreateTempSubdir(const Prefix: UTF8String; out OutDir: UTF8String; out ErrMsg: UTF8String): Boolean;

function GhNowRfc3339: UTF8String;
function GhTimestampCompact: UTF8String;
function GhGetEnvUtf8(const Name: UTF8String): UTF8String;

implementation

uses
  ShlObj;

function Utf8ToWide(const S: UTF8String): UnicodeString;
var
  Len: Integer;
begin
  if Length(S) = 0 then
    Exit('');
  Len := MultiByteToWideChar(CP_UTF8, 0, PAnsiChar(S), Length(S), nil, 0);
  if Len <= 0 then
    Exit('');
  SetLength(Result, Len);
  MultiByteToWideChar(CP_UTF8, 0, PAnsiChar(S), Length(S), PWideChar(Result), Len);
end;

function WideToUtf8(const W: UnicodeString): UTF8String;
var
  Len: Integer;
begin
  if Length(W) = 0 then
    Exit('');
  Len := WideCharToMultiByte(CP_UTF8, 0, PWideChar(W), Length(W), nil, 0, nil, nil);
  if Len <= 0 then
    Exit('');
  SetLength(Result, Len);
  WideCharToMultiByte(CP_UTF8, 0, PWideChar(W), Length(W), PAnsiChar(Result), Len, nil, nil);
end;

function NormalizeWinSlashes(const P: UTF8String): UTF8String;
var
  I: SizeInt;
begin
  Result := P;
  for I := 1 to Length(Result) do
    if Result[I] = '/' then
      Result[I] := '\';
end;

function NormalizeForwardSlashes(const P: UTF8String): UTF8String;
var
  I: SizeInt;
begin
  Result := P;
  for I := 1 to Length(Result) do
    if Result[I] = '\' then
      Result[I] := '/';
end;

function StripTrailingSeps(const P: UTF8String): UTF8String;
var
  L: SizeInt;
begin
  Result := P;
  L := Length(Result);
  while (L > 1) and ((Result[L] = '\') or (Result[L] = '/')) do
  begin
    if (L = 3) and (Result[2] = ':') then
      Break;
    Dec(L);
  end;
  if L <> Length(Result) then
    SetLength(Result, L);
end;

function GhNormalizeDirPath(const P: UTF8String): UTF8String;
begin
  Result := StripTrailingSeps(NormalizeWinSlashes(Trim(P)));
end;

function GhSamePath(const A, B: UTF8String): Boolean;
begin
  Result := WideSameText(Utf8ToWide(GhNormalizeDirPath(A)), Utf8ToWide(GhNormalizeDirPath(B)));
end;

function ToLongWinPathW(const P: UTF8String): UnicodeString;
var
  Norm: UTF8String;
  W: UnicodeString;
begin
  Norm := NormalizeWinSlashes(P);
  W := Utf8ToWide(Norm);
  if (Length(W) >= 240) and (Pos(UnicodeString('\\?\'), W) <> 1) then
  begin
    if (Length(W) >= 2) and (W[1] = '\') and (W[2] = '\') then
      Result := '\\?\UNC\' + Copy(W, 3, Length(W) - 2)
    else if (Length(W) >= 2) and (W[2] = ':') then
      Result := '\\?\' + W
    else
      Result := W;
  end
  else
    Result := W;
end;

function GhValidateSubpath(const Subpath: UTF8String; out ErrorCode: Int32): UTF8String;
var
  Trimmed, Part, Clean: UTF8String;
  I, StartIdx, EndLen: SizeInt;
begin
  ErrorCode := GH_OK;
  if Length(Subpath) = 0 then
    Exit('');

  if (Subpath[1] = '/') or (Subpath[1] = '\') then
  begin
    ErrorCode := GH_ERR_UNSAFE_PATH;
    Exit('');
  end;

  for I := 1 to Length(Subpath) do
  begin
    if (Subpath[I] = ':') or (Subpath[I] = '\') then
    begin
      ErrorCode := GH_ERR_UNSAFE_PATH;
      Exit('');
    end;
  end;

  EndLen := Length(Subpath);
  while (EndLen > 0) and (Subpath[EndLen] = '/') do
    Dec(EndLen);
  if EndLen = 0 then
  begin
    ErrorCode := GH_ERR_UNSAFE_PATH;
    Exit('');
  end;
  Trimmed := Copy(Subpath, 1, EndLen);

  Clean := '';
  StartIdx := 1;
  for I := 1 to Length(Trimmed) + 1 do
  begin
    if (I > Length(Trimmed)) or (Trimmed[I] = '/') then
    begin
      Part := Copy(Trimmed, StartIdx, I - StartIdx);
      if (Part = '') or (Part = '.') or (Part = '..') then
      begin
        ErrorCode := GH_ERR_UNSAFE_PATH;
        Exit('');
      end;
      if Clean <> '' then Clean := Clean + '/';
      Clean := Clean + Part;
      StartIdx := I + 1;
    end;
  end;

  Result := Clean;
end;

function GhSafeJoin(const Root, Relative: UTF8String; out Joined: UTF8String; out ErrMsg: UTF8String): Boolean;
var
  NormRel: UTF8String;
  I, StartIdx: SizeInt;
  Part, Clean: UTF8String;
begin
  Joined := '';
  ErrMsg := '';
  if Length(Relative) = 0 then
  begin
    ErrMsg := 'Unsafe relative path in patch manifest: empty path';
    Exit(False);
  end;

  if (Relative[1] = '/') or (Relative[1] = '\') then
  begin
    ErrMsg := 'Absolute paths are not allowed: ' + Relative;
    Exit(False);
  end;
  if Pos(':', Relative) > 0 then
  begin
    ErrMsg := 'Unsafe relative path in patch manifest: ' + Relative;
    Exit(False);
  end;

  NormRel := NormalizeForwardSlashes(Relative);
  Clean := '';
  StartIdx := 1;
  for I := 1 to Length(NormRel) + 1 do
  begin
    if (I > Length(NormRel)) or (NormRel[I] = '/') then
    begin
      Part := Copy(NormRel, StartIdx, I - StartIdx);
      StartIdx := I + 1;
      if (Part = '') and (I > Length(NormRel)) then
        Continue;
      if (Part = '') or (Part = '.') or (Part = '..') then
      begin
        ErrMsg := 'Unsafe relative path in patch manifest: ' + Relative;
        Exit(False);
      end;
      if Clean <> '' then
        Clean := Clean + '\' + Part
      else
        Clean := Part;
    end;
  end;

  if Clean = '' then
  begin
    ErrMsg := 'Unsafe relative path in patch manifest: ' + Relative;
    Exit(False);
  end;

  Joined := GhJoinPath(Root, Clean);
  Result := True;
end;

function GhPathExists(const P: UTF8String): Boolean;
var
  Attr: DWORD;
begin
  if P = '' then Exit(False);
  Attr := GetFileAttributesW(PWideChar(ToLongWinPathW(P)));
  Result := Attr <> INVALID_FILE_ATTRIBUTES;
end;

function GhFileExists(const P: UTF8String): Boolean;
var
  Attr: DWORD;
begin
  if P = '' then Exit(False);
  Attr := GetFileAttributesW(PWideChar(ToLongWinPathW(P)));
  Result := (Attr <> INVALID_FILE_ATTRIBUTES) and ((Attr and FILE_ATTRIBUTE_DIRECTORY) = 0);
end;

function GhDirExists(const P: UTF8String): Boolean;
var
  Attr: DWORD;
begin
  if P = '' then Exit(False);
  Attr := GetFileAttributesW(PWideChar(ToLongWinPathW(P)));
  Result := (Attr <> INVALID_FILE_ATTRIBUTES) and ((Attr and FILE_ATTRIBUTE_DIRECTORY) <> 0);
end;

function GhParentDir(const P: UTF8String): UTF8String;
var
  S: UTF8String;
  I: SizeInt;
begin
  S := StripTrailingSeps(NormalizeWinSlashes(P));
  for I := Length(S) downto 1 do
  begin
    if S[I] = '\' then
    begin
      if (I = 3) and (S[2] = ':') then
        Exit(Copy(S, 1, 3))
      else
        Exit(Copy(S, 1, I - 1));
    end;
  end;
  Result := '';
end;

function GhJoinPath(const A, B: UTF8String): UTF8String;
var
  Left, Right: UTF8String;
begin
  Left := StripTrailingSeps(NormalizeWinSlashes(A));
  Right := NormalizeWinSlashes(B);
  while (Length(Right) > 0) and (Right[1] = '\') do
    Delete(Right, 1, 1);
  if Left = '' then Exit(Right);
  if Right = '' then Exit(Left);
  if Left[Length(Left)] = '\' then
    Result := Left + Right
  else
    Result := Left + '\' + Right;
end;

function GhFileName(const P: UTF8String): UTF8String;
var
  S: UTF8String;
  I: SizeInt;
begin
  S := StripTrailingSeps(NormalizeWinSlashes(P));
  for I := Length(S) downto 1 do
    if S[I] = '\' then
      Exit(Copy(S, I + 1, Length(S) - I));
  Result := S;
end;

function GhCreateDirTree(const DirPath: UTF8String; out ErrMsg: UTF8String): Boolean;
var
  Norm, Parent: UTF8String;
  Err: DWORD;
begin
  ErrMsg := '';
  Norm := StripTrailingSeps(NormalizeWinSlashes(DirPath));
  if Norm = '' then Exit(True);
  if GhDirExists(Norm) then Exit(True);

  Parent := GhParentDir(Norm);
  if (Parent <> '') and (Parent <> Norm) and (not GhDirExists(Parent)) then
  begin
    if not GhCreateDirTree(Parent, ErrMsg) then
      Exit(False);
  end;

  if not CreateDirectoryW(PWideChar(ToLongWinPathW(Norm)), nil) then
  begin
    Err := GetLastError;
    if (Err <> ERROR_ALREADY_EXISTS) and (not GhDirExists(Norm)) then
    begin
      ErrMsg := 'Failed to create directory "' + Norm + '" (os error ' + IntToStr(Err) + ')';
      Exit(False);
    end;
  end;
  Result := True;
end;

function IsWinLockedError(Err: DWORD): Boolean;
begin
  Result := (Err = ERROR_SHARING_VIOLATION) or
            (Err = ERROR_LOCK_VIOLATION) or
            (Err = ERROR_ACCESS_DENIED);
end;

function GhReadAllBytes(const FilePath: UTF8String; out Data: TBytes; out ErrMsg: UTF8String): Boolean;
var
  H: THandle;
  SizeLo, SizeHi, ReadNow, TotalRead: DWORD;
  FileSize: Int64;
begin
  SetLength(Data, 0);
  ErrMsg := '';
  H := CreateFileW(
    PWideChar(ToLongWinPathW(FilePath)),
    GENERIC_READ,
    FILE_SHARE_READ or FILE_SHARE_WRITE,
    nil,
    OPEN_EXISTING,
    FILE_ATTRIBUTE_NORMAL,
    0
  );
  if H = INVALID_HANDLE_VALUE then
  begin
    ErrMsg := 'Failed to open file "' + FilePath + '" (os error ' + IntToStr(GetLastError) + ')';
    Exit(False);
  end;
  try
    SizeHi := 0;
    SizeLo := GetFileSize(H, @SizeHi);
    if (SizeLo = INVALID_FILE_SIZE) and (GetLastError <> NO_ERROR) then
    begin
      ErrMsg := 'Failed to query file size "' + FilePath + '"';
      Exit(False);
    end;
    FileSize := Int64(SizeLo) or (Int64(SizeHi) shl 32);
    SetLength(Data, FileSize);
    TotalRead := 0;
    while TotalRead < FileSize do
    begin
      ReadNow := 0;
      if not ReadFile(H, Data[TotalRead], DWORD(FileSize - TotalRead), ReadNow, nil) then
      begin
        ErrMsg := 'Failed to read file "' + FilePath + '" (os error ' + IntToStr(GetLastError) + ')';
        SetLength(Data, 0);
        Exit(False);
      end;
      if ReadNow = 0 then Break;
      Inc(TotalRead, ReadNow);
    end;
    if TotalRead <> FileSize then
      SetLength(Data, TotalRead);
    Result := True;
  finally
    CloseHandle(H);
  end;
end;

function GhWriteAllBytes(const FilePath: UTF8String; const Data: TBytes; out ErrMsg: UTF8String; out IsLocked: Boolean): Boolean;
var
  Parent: UTF8String;
  H: THandle;
  WrittenNow, TotalWritten, ToWrite, Err: DWORD;
begin
  ErrMsg := '';
  IsLocked := False;
  Parent := GhParentDir(FilePath);
  if (Parent <> '') and (not GhCreateDirTree(Parent, ErrMsg)) then
    Exit(False);

  H := CreateFileW(
    PWideChar(ToLongWinPathW(FilePath)),
    GENERIC_WRITE,
    0,
    nil,
    CREATE_ALWAYS,
    FILE_ATTRIBUTE_NORMAL,
    0
  );
  if H = INVALID_HANDLE_VALUE then
  begin
    Err := GetLastError;
    IsLocked := IsWinLockedError(Err);
    if IsLocked then
      ErrMsg := 'File is locked or access denied: "' + FilePath + '" (os error ' + IntToStr(Err) + ')'
    else
      ErrMsg := 'Failed to write file "' + FilePath + '" (os error ' + IntToStr(Err) + ')';
    Exit(False);
  end;
  try
    TotalWritten := 0;
    while TotalWritten < DWORD(Length(Data)) do
    begin
      ToWrite := DWORD(Length(Data)) - TotalWritten;
      WrittenNow := 0;
      if not WriteFile(H, Data[TotalWritten], ToWrite, WrittenNow, nil) then
      begin
        Err := GetLastError;
        IsLocked := IsWinLockedError(Err);
        ErrMsg := 'Failed while writing "' + FilePath + '" (os error ' + IntToStr(Err) + ')';
        Exit(False);
      end;
      Inc(TotalWritten, WrittenNow);
    end;
    Result := True;
  finally
    CloseHandle(H);
  end;
end;

function GhCopyFileW(const SrcPath, DstPath: UTF8String; out ErrMsg: UTF8String; out IsLocked: Boolean): Boolean;
var
  Parent: UTF8String;
  Err: DWORD;
begin
  ErrMsg := '';
  IsLocked := False;
  Parent := GhParentDir(DstPath);
  if (Parent <> '') and (not GhCreateDirTree(Parent, ErrMsg)) then
    Exit(False);

  if not CopyFileW(PWideChar(ToLongWinPathW(SrcPath)), PWideChar(ToLongWinPathW(DstPath)), False) then
  begin
    Err := GetLastError;
    IsLocked := IsWinLockedError(Err);
    if IsLocked then
      ErrMsg := 'Target file is locked or in use: "' + DstPath + '" (os error ' + IntToStr(Err) + ')'
    else
      ErrMsg := 'Failed to copy "' + SrcPath + '" -> "' + DstPath + '" (os error ' + IntToStr(Err) + ')';
    Exit(False);
  end;
  Result := True;
end;

function GhDeleteFileW(const FilePath: UTF8String): Boolean;
begin
  if not GhFileExists(FilePath) then Exit(True);
  Result := DeleteFileW(PWideChar(ToLongWinPathW(FilePath)));
end;

function GhDeleteTree(const DirPath: UTF8String): Boolean;
var
  FindHandle: THandle;
  FD: TWin32FindDataW;
  PatternW: UnicodeString;
  EntryName, ChildPath: UTF8String;
begin
  if not GhDirExists(DirPath) then Exit(True);
  PatternW := ToLongWinPathW(GhJoinPath(DirPath, '*'));
  FindHandle := FindFirstFileW(PWideChar(PatternW), FD);
  if FindHandle <> INVALID_HANDLE_VALUE then
  begin
    try
      repeat
        EntryName := WideToUtf8(UnicodeString(PWideChar(@FD.cFileName[0])));
        if (EntryName = '.') or (EntryName = '..') then
          Continue;
        ChildPath := GhJoinPath(DirPath, EntryName);
        if (FD.dwFileAttributes and FILE_ATTRIBUTE_DIRECTORY) <> 0 then
          GhDeleteTree(ChildPath)
        else
          DeleteFileW(PWideChar(ToLongWinPathW(ChildPath)));
      until not FindNextFileW(FindHandle, FD);
    finally
      Windows.FindClose(FindHandle);
    end;
  end;
  Result := RemoveDirectoryW(PWideChar(ToLongWinPathW(DirPath)));
end;

procedure WalkFiles(const RootDir, RelPrefix: UTF8String; OutRelPaths: TStringList);
var
  CurrentDir: UTF8String;
  FindHandle: THandle;
  FD: TWin32FindDataW;
  EntryName, NextRel: UTF8String;
begin
  if RelPrefix = '' then
    CurrentDir := RootDir
  else
    CurrentDir := GhJoinPath(RootDir, RelPrefix);

  FindHandle := FindFirstFileW(PWideChar(ToLongWinPathW(GhJoinPath(CurrentDir, '*'))), FD);
  if FindHandle = INVALID_HANDLE_VALUE then
    Exit;
  try
    repeat
      EntryName := WideToUtf8(UnicodeString(PWideChar(@FD.cFileName[0])));
      if (EntryName = '.') or (EntryName = '..') then
        Continue;
      if RelPrefix = '' then
        NextRel := EntryName
      else
        NextRel := RelPrefix + '/' + EntryName;

      if (FD.dwFileAttributes and FILE_ATTRIBUTE_DIRECTORY) <> 0 then
        WalkFiles(RootDir, NextRel, OutRelPaths)
      else
        OutRelPaths.Add(NextRel);
    until not FindNextFileW(FindHandle, FD);
  finally
    Windows.FindClose(FindHandle);
  end;
end;

procedure GhListFilesRecursive(const RootDir: UTF8String; OutRelPaths: TStringList);
begin
  OutRelPaths.Clear;
  if not GhDirExists(RootDir) then Exit;
  WalkFiles(RootDir, '', OutRelPaths);
  OutRelPaths.Sort;
end;

procedure GhListImmediateChildren(const DirPath: UTF8String; OutDirs, OutFiles: TStringList);
var
  FindHandle: THandle;
  FD: TWin32FindDataW;
  EntryName, FullPath: UTF8String;
begin
  OutDirs.Clear;
  OutFiles.Clear;
  if not GhDirExists(DirPath) then Exit;

  FindHandle := FindFirstFileW(PWideChar(ToLongWinPathW(GhJoinPath(DirPath, '*'))), FD);
  if FindHandle = INVALID_HANDLE_VALUE then Exit;
  try
    repeat
      EntryName := WideToUtf8(UnicodeString(PWideChar(@FD.cFileName[0])));
      if (EntryName = '.') or (EntryName = '..') then
        Continue;
      FullPath := GhJoinPath(DirPath, EntryName);
      if (FD.dwFileAttributes and FILE_ATTRIBUTE_DIRECTORY) <> 0 then
        OutDirs.Add(FullPath)
      else
        OutFiles.Add(FullPath);
    until not FindNextFileW(FindHandle, FD);
  finally
    Windows.FindClose(FindHandle);
  end;
end;

function GhGetAppDataDir: UTF8String;
var
  Buf: array[0..MAX_PATH] of WideChar;
  EnvOverride: UTF8String;
begin
  EnvOverride := Trim(GhGetEnvUtf8('GEKKAHIMA_APPDATA_DIR'));
  if EnvOverride <> '' then Exit(StripTrailingSeps(EnvOverride));
  FillChar(Buf, SizeOf(Buf), 0);
  if SHGetFolderPathW(0, CSIDL_APPDATA or CSIDL_FLAG_CREATE, 0, 0, @Buf[0]) = S_OK then
    Result := GhJoinPath(WideToUtf8(UnicodeString(PWideChar(@Buf[0]))), 'com.gekkahima.launcher')
  else
    Result := GhJoinPath(GhGetTempDir, 'com.gekkahima.launcher');
end;

function GhGetTempDir: UTF8String;
var
  Buf: array[0..1024] of WideChar;
  Len: DWORD;
begin
  Len := GetTempPathW(Length(Buf), @Buf[0]);
  if Len > 0 then
    Result := StripTrailingSeps(WideToUtf8(UnicodeString(PWideChar(@Buf[0]))))
  else
    Result := 'C:\Windows\Temp';
end;

function GhGetExePath: UTF8String;
var
  Buf: array[0..1024] of WideChar;
  Len: DWORD;
begin
  Len := GetModuleFileNameW(0, @Buf[0], Length(Buf));
  if Len > 0 then
    Result := WideToUtf8(Copy(UnicodeString(PWideChar(@Buf[0])), 1, Len))
  else
    Result := '';
end;

function GhGetModuleDir: UTF8String;
var
  Buf: array[0..1024] of WideChar;
  Len: DWORD;
begin
  Len := GetModuleFileNameW(HInstance, @Buf[0], Length(Buf));
  if Len > 0 then
    Result := GhParentDir(WideToUtf8(Copy(UnicodeString(PWideChar(@Buf[0])), 1, Len)))
  else
    Result := GhParentDir(GhGetExePath);
end;

function GhCreateTempSubdir(const Prefix: UTF8String; out OutDir: UTF8String; out ErrMsg: UTF8String): Boolean;
var
  Attempt: Integer;
  Candidate: UTF8String;
begin
  OutDir := '';
  ErrMsg := '';
  for Attempt := 0 to 63 do
  begin
    Candidate := GhJoinPath(
      GhGetTempDir,
      Prefix + '-' + GhTimestampCompact + '-' + IntToStr(GetCurrentProcessId) + '-' + IntToStr(GetTickCount64 + QWord(Attempt))
    );
    if not GhPathExists(Candidate) then
    begin
      if GhCreateDirTree(Candidate, ErrMsg) then
      begin
        OutDir := Candidate;
        Exit(True);
      end
      else
        Exit(False);
    end;
  end;
  ErrMsg := 'Could not allocate unique temp directory';
  Result := False;
end;

function GhNowRfc3339: UTF8String;
var
  ST: TSystemTime;
begin
  GetSystemTime(ST);
  Result := Format('%.4d-%.2d-%.2dT%.2d:%.2d:%.2dZ', [
    ST.wYear, ST.wMonth, ST.wDay, ST.wHour, ST.wMinute, ST.wSecond
  ]);
end;

function GhTimestampCompact: UTF8String;
var
  ST: TSystemTime;
begin
  GetSystemTime(ST);
  Result := Format('%.4d%.2d%.2d_%.2d%.2d%.2d', [
    ST.wYear, ST.wMonth, ST.wDay, ST.wHour, ST.wMinute, ST.wSecond
  ]);
end;

function GhGetEnvUtf8(const Name: UTF8String): UTF8String;
var
  NameW: UnicodeString;
  Len: DWORD;
  Buf: UnicodeString;
begin
  Result := '';
  NameW := Utf8ToWide(Name);
  Len := GetEnvironmentVariableW(PWideChar(NameW), nil, 0);
  if Len = 0 then Exit;
  SetLength(Buf, Len);
  Len := GetEnvironmentVariableW(PWideChar(NameW), PWideChar(Buf), Len);
  if Len > 0 then
  begin
    SetLength(Buf, Len);
    Result := WideToUtf8(Buf);
  end;
end;

initialization
  SetMultiByteConversionCodePage(CP_UTF8);
  SetMultiByteRTLFileSystemCodePage(CP_UTF8);

end.

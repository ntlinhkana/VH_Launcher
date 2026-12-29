unit gh_zip;

{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes;

type
  TZipInputEntry = record
    RelativePath: UTF8String;
    Data: TBytes;
    Compress: Boolean;
  end;
  TZipInputEntryArray = array of TZipInputEntry;

  TGhCancelFlag = ^Int32;
  TGhZipProgressProc = procedure(DoneEntries, TotalEntries: Int32; const CurrentFile: UTF8String; UserData: Pointer);

function GhExtractZipBytesSafe(
  const ZipBytes: TBytes;
  const DestDir: UTF8String;
  CancelFlag: TGhCancelFlag;
  ProgressProc: TGhZipProgressProc;
  ProgressUserData: Pointer;
  out ErrMsg: UTF8String;
  out WasCancelled: Boolean
): Boolean;

function GhResolvePackageContentRoot(const PackageRoot: UTF8String; out ResolvedRoot: UTF8String; out ErrMsg: UTF8String): Boolean;
function GhBuildZipBytes(const Entries: TZipInputEntryArray; out ZipBytes: TBytes; out ErrMsg: UTF8String): Boolean;

implementation

uses
  gh_winfs, gh_crypto;

function ReadU16LE(const B: TBytes; Off: SizeInt): UInt16; inline;
begin
  Result := UInt16(B[Off]) or (UInt16(B[Off + 1]) shl 8);
end;

function ReadU32LE(const B: TBytes; Off: SizeInt): UInt32; inline;
begin
  Result := UInt32(B[Off]) or
            (UInt32(B[Off + 1]) shl 8) or
            (UInt32(B[Off + 2]) shl 16) or
            (UInt32(B[Off + 3]) shl 24);
end;

procedure AppendU16LE(var Buf: TBytes; V: UInt16);
var
  N: SizeInt;
begin
  N := Length(Buf);
  SetLength(Buf, N + 2);
  Buf[N] := Byte(V and $FF);
  Buf[N + 1] := Byte((V shr 8) and $FF);
end;

procedure AppendU32LE(var Buf: TBytes; V: UInt32);
var
  N: SizeInt;
begin
  N := Length(Buf);
  SetLength(Buf, N + 4);
  Buf[N] := Byte(V and $FF);
  Buf[N + 1] := Byte((V shr 8) and $FF);
  Buf[N + 2] := Byte((V shr 16) and $FF);
  Buf[N + 3] := Byte((V shr 24) and $FF);
end;

procedure AppendBytes(var Buf: TBytes; const Src: TBytes);
var
  N: SizeInt;
begin
  if Length(Src) = 0 then Exit;
  N := Length(Buf);
  SetLength(Buf, N + Length(Src));
  Move(Src[0], Buf[N], Length(Src));
end;

procedure AppendRawStr(var Buf: TBytes; const S: UTF8String);
var
  N: SizeInt;
begin
  if Length(S) = 0 then Exit;
  N := Length(Buf);
  SetLength(Buf, N + Length(S));
  Move(S[1], Buf[N], Length(S));
end;

function Crc32(const Data: TBytes): UInt32;
var
  I, J: SizeInt;
  C: UInt32;
begin
  C := $FFFFFFFF;
  for I := 0 to High(Data) do
  begin
    C := C xor Data[I];
    for J := 0 to 7 do
      if (C and 1) <> 0 then
        C := (C shr 1) xor $EDB88320
      else
        C := C shr 1;
  end;
  Result := not C;
end;

function IsCancelled(CancelFlag: TGhCancelFlag): Boolean; inline;
begin
  Result := (CancelFlag <> nil) and (InterlockedCompareExchange(CancelFlag^, 0, 0) <> 0);
end;

function GhExtractZipBytesSafe(
  const ZipBytes: TBytes;
  const DestDir: UTF8String;
  CancelFlag: TGhCancelFlag;
  ProgressProc: TGhZipProgressProc;
  ProgressUserData: Pointer;
  out ErrMsg: UTF8String;
  out WasCancelled: Boolean
): Boolean;
var
  Len, EocdPos, SearchMin, Pos, Idx: SizeInt;
  TotalEntries, Method, NameLen, ExtraLen, CommentLen: UInt16;
  CdSize, CdOffset, CompSize, UncompSize, LocalOff, LocalNameLen, LocalExtraLen: UInt32;
  DataStart: SizeInt;
  EntryName, OutPath: UTF8String;
  CompSlice, PlainBytes: TBytes;
  IsDir, IsLocked: Boolean;
begin
  ErrMsg := '';
  WasCancelled := False;
  Len := Length(ZipBytes);
  if Len < 22 then
  begin
    ErrMsg := 'Invalid ZIP archive (too small)';
    Exit(False);
  end;

  if not GhCreateDirTree(DestDir, ErrMsg) then
    Exit(False);

  // Locate End of Central Directory (PK\x05\x06)
  SearchMin := Len - 65557;
  if SearchMin < 0 then SearchMin := 0;
  EocdPos := -1;
  Pos := Len - 22;
  while Pos >= SearchMin do
  begin
    if (ZipBytes[Pos] = $50) and (ZipBytes[Pos + 1] = $4B) and
       (ZipBytes[Pos + 2] = $05) and (ZipBytes[Pos + 3] = $06) then
    begin
      EocdPos := Pos;
      Break;
    end;
    Dec(Pos);
  end;

  if EocdPos < 0 then
  begin
    ErrMsg := 'Invalid ZIP archive (EOCD not found)';
    Exit(False);
  end;

  TotalEntries := ReadU16LE(ZipBytes, EocdPos + 10);
  CdSize := ReadU32LE(ZipBytes, EocdPos + 12);
  CdOffset := ReadU32LE(ZipBytes, EocdPos + 16);

  if Int64(CdOffset) + Int64(CdSize) > Int64(Len) then
  begin
    ErrMsg := 'Corrupt ZIP central directory bounds';
    Exit(False);
  end;

  Pos := SizeInt(CdOffset);
  for Idx := 0 to Integer(TotalEntries) - 1 do
  begin
    if IsCancelled(CancelFlag) then
    begin
      WasCancelled := True;
      ErrMsg := 'Operation cancelled';
      Exit(False);
    end;

    if Pos + 46 > Len then
    begin
      ErrMsg := 'Truncated ZIP central directory entry';
      Exit(False);
    end;
    if ReadU32LE(ZipBytes, Pos) <> $02014B50 then
    begin
      ErrMsg := 'Invalid ZIP central directory signature';
      Exit(False);
    end;

    Method := ReadU16LE(ZipBytes, Pos + 10);
    CompSize := ReadU32LE(ZipBytes, Pos + 20);
    UncompSize := ReadU32LE(ZipBytes, Pos + 24);
    NameLen := ReadU16LE(ZipBytes, Pos + 28);
    ExtraLen := ReadU16LE(ZipBytes, Pos + 30);
    CommentLen := ReadU16LE(ZipBytes, Pos + 32);
    LocalOff := ReadU32LE(ZipBytes, Pos + 42);

    if Pos + 46 + NameLen + ExtraLen + CommentLen > Len then
    begin
      ErrMsg := 'Truncated ZIP entry metadata';
      Exit(False);
    end;

    SetLength(EntryName, NameLen);
    if NameLen > 0 then
      Move(ZipBytes[Pos + 46], EntryName[1], NameLen);

    Inc(Pos, 46 + NameLen + ExtraLen + CommentLen);

    if EntryName = '' then
      Continue;

    IsDir := (EntryName[Length(EntryName)] = '/') or (EntryName[Length(EntryName)] = '\');

    // Enforce Zip-Slip path traversal validation BEFORE touching disk.
    if not GhSafeJoin(DestDir, EntryName, OutPath, ErrMsg) then
      Exit(False);

    if Assigned(ProgressProc) then
      ProgressProc(Idx + 1, Integer(TotalEntries), EntryName, ProgressUserData);

    if IsDir then
    begin
      if not GhCreateDirTree(OutPath, ErrMsg) then
        Exit(False);
      Continue;
    end;

    if Int64(LocalOff) + 30 > Int64(Len) then
    begin
      ErrMsg := 'Corrupt ZIP local file header offset';
      Exit(False);
    end;
    if ReadU32LE(ZipBytes, SizeInt(LocalOff)) <> $04034B50 then
    begin
      ErrMsg := 'Invalid ZIP local file header signature';
      Exit(False);
    end;

    LocalNameLen := ReadU16LE(ZipBytes, SizeInt(LocalOff) + 26);
    LocalExtraLen := ReadU16LE(ZipBytes, SizeInt(LocalOff) + 28);
    DataStart := SizeInt(LocalOff) + 30 + SizeInt(LocalNameLen) + SizeInt(LocalExtraLen);
    if Int64(DataStart) + Int64(CompSize) > Int64(Len) then
    begin
      ErrMsg := 'Truncated ZIP entry payload for ' + EntryName;
      Exit(False);
    end;

    SetLength(CompSlice, CompSize);
    if CompSize > 0 then
      Move(ZipBytes[DataStart], CompSlice[0], CompSize);

    case Method of
      0: PlainBytes := CompSlice;
      8: begin
        if not GhInflateRaw(CompSlice, PlainBytes, ErrMsg) then
          Exit(False);
      end;
    else
      ErrMsg := 'Unsupported ZIP compression method ' + IntToStr(Method) + ' for ' + EntryName;
      Exit(False);
    end;

    if (UncompSize > 0) and (UInt32(Length(PlainBytes)) <> UncompSize) then
    begin
      ErrMsg := 'ZIP uncompressed size mismatch for ' + EntryName;
      Exit(False);
    end;

    if not GhWriteAllBytes(OutPath, PlainBytes, ErrMsg, IsLocked) then
      Exit(False);
  end;

  Result := True;
end;

function GhResolvePackageContentRoot(const PackageRoot: UTF8String; out ResolvedRoot: UTF8String; out ErrMsg: UTF8String): Boolean;
var
  Dirs, Files: TStringList;
begin
  ErrMsg := '';
  ResolvedRoot := PackageRoot;
  if not GhDirExists(PackageRoot) then
  begin
    ErrMsg := 'Package root does not exist: ' + PackageRoot;
    Exit(False);
  end;

  Dirs := TStringList.Create;
  Files := TStringList.Create;
  try
    GhListImmediateChildren(PackageRoot, Dirs, Files);
    if (Files.Count = 0) and (Dirs.Count = 1) then
      ResolvedRoot := UTF8String(Dirs[0])
    else
      ResolvedRoot := PackageRoot;
    Result := True;
  finally
    Dirs.Free;
    Files.Free;
  end;
end;

function GhBuildZipBytes(const Entries: TZipInputEntryArray; out ZipBytes: TBytes; out ErrMsg: UTF8String): Boolean;
var
  CD: TBytes;
  I: SizeInt;
  LocalOff, EntryCrc, CdStart: UInt32;
  Method: UInt16;
  Payload: TBytes;
  NameUtf8: UTF8String;
begin
  SetLength(ZipBytes, 0);
  SetLength(CD, 0);
  ErrMsg := '';

  for I := 0 to High(Entries) do
  begin
    NameUtf8 := Entries[I].RelativePath;
    EntryCrc := Crc32(Entries[I].Data);
    if Entries[I].Compress then
    begin
      Method := 8;
      if not GhDeflateRaw(Entries[I].Data, Payload, ErrMsg) then
        Exit(False);
    end
    else
    begin
      Method := 0;
      Payload := Entries[I].Data;
    end;

    LocalOff := UInt32(Length(ZipBytes));

    // Local file header (UTF-8 flag bit 11 = $0800)
    AppendU32LE(ZipBytes, $04034B50);
    AppendU16LE(ZipBytes, 20);
    AppendU16LE(ZipBytes, $0800);
    AppendU16LE(ZipBytes, Method);
    AppendU16LE(ZipBytes, 0);
    AppendU16LE(ZipBytes, 0);
    AppendU32LE(ZipBytes, EntryCrc);
    AppendU32LE(ZipBytes, UInt32(Length(Payload)));
    AppendU32LE(ZipBytes, UInt32(Length(Entries[I].Data)));
    AppendU16LE(ZipBytes, UInt16(Length(NameUtf8)));
    AppendU16LE(ZipBytes, 0);
    AppendRawStr(ZipBytes, NameUtf8);
    AppendBytes(ZipBytes, Payload);

    // Central directory header
    AppendU32LE(CD, $02014B50);
    AppendU16LE(CD, 20);
    AppendU16LE(CD, 20);
    AppendU16LE(CD, $0800);
    AppendU16LE(CD, Method);
    AppendU16LE(CD, 0);
    AppendU16LE(CD, 0);
    AppendU32LE(CD, EntryCrc);
    AppendU32LE(CD, UInt32(Length(Payload)));
    AppendU32LE(CD, UInt32(Length(Entries[I].Data)));
    AppendU16LE(CD, UInt16(Length(NameUtf8)));
    AppendU16LE(CD, 0);
    AppendU16LE(CD, 0);
    AppendU16LE(CD, 0);
    AppendU16LE(CD, 0);
    AppendU32LE(CD, 0);
    AppendU32LE(CD, LocalOff);
    AppendRawStr(CD, NameUtf8);
  end;

  CdStart := UInt32(Length(ZipBytes));
  AppendBytes(ZipBytes, CD);

  // EOCD
  AppendU32LE(ZipBytes, $06054B50);
  AppendU16LE(ZipBytes, 0);
  AppendU16LE(ZipBytes, 0);
  AppendU16LE(ZipBytes, UInt16(Length(Entries)));
  AppendU16LE(ZipBytes, UInt16(Length(Entries)));
  AppendU32LE(ZipBytes, UInt32(Length(CD)));
  AppendU32LE(ZipBytes, CdStart);
  AppendU16LE(ZipBytes, 0);

  Result := True;
end;

end.

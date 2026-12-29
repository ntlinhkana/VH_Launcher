unit gh_crypto;

{$mode objfpc}{$H+}

interface

uses
  SysUtils;

function GhSha256Raw(const Data: TBytes; out Hash32: TBytes; out ErrMsg: UTF8String): Boolean;
function GhSha256Hex(const Data: TBytes; out HexOut: UTF8String; out ErrMsg: UTF8String): Boolean;

function GhXorCrypt(const Data: TBytes; const KeyUtf8: UTF8String): TBytes;
function GhBase64Decode(const Input: UTF8String; out Output: TBytes; out ErrMsg: UTF8String): Boolean;
function GhBase64Encode(const Data: TBytes): UTF8String;

function GhAes256GcmEncrypt(
  const Plain, Key32, Nonce12: TBytes;
  out CipherWithTag: TBytes;
  out ErrMsg: UTF8String
): Boolean;

function GhAes256GcmDecrypt(
  const CipherWithTag, Key32, Nonce12: TBytes;
  out Plain: TBytes;
  out ErrMsg: UTF8String
): Boolean;

function GhDecryptPayload(
  const Encrypted: TBytes;
  const PatchKey, Algorithm, NonceBase64: UTF8String;
  out Plain: TBytes;
  out ErrMsg: UTF8String
): Boolean;

function GhInflateRaw(const Compressed: TBytes; out OutData: TBytes; out ErrMsg: UTF8String): Boolean;
function GhDeflateRaw(const Plain: TBytes; out OutData: TBytes; out ErrMsg: UTF8String): Boolean;
function GhGzipDecode(const Compressed: TBytes; out OutData: TBytes; out ErrMsg: UTF8String): Boolean;
function GhGzipEncode(const Plain: TBytes; out OutData: TBytes; out ErrMsg: UTF8String): Boolean;

implementation

uses
  Windows, zbase, zinflate, zdeflate;

type
  NTSTATUS = LongInt;
  BCRYPT_ALG_HANDLE = Pointer;
  BCRYPT_HASH_HANDLE = Pointer;
  BCRYPT_KEY_HANDLE = Pointer;

  TBCRYPT_AUTHENTICATED_CIPHER_MODE_INFO = record
    cbSize: ULONG;
    dwInfoVersion: ULONG;
    pbNonce: PByte;
    cbNonce: ULONG;
    pbAuthData: PByte;
    cbAuthData: ULONG;
    pbTag: PByte;
    cbTag: ULONG;
    pbMacContext: PByte;
    cbMacContext: ULONG;
    cbAAD: ULONG;
    cbData: UInt64;
    dwFlags: ULONG;
  end;
  PBCRYPT_AUTHENTICATED_CIPHER_MODE_INFO = ^TBCRYPT_AUTHENTICATED_CIPHER_MODE_INFO;

const
  STATUS_SUCCESS = NTSTATUS(0);
  BCRYPT_AUTHENTICATED_CIPHER_MODE_INFO_VERSION = 1;
  BCRYPT_SHA256_ALGORITHM: UnicodeString = 'SHA256';
  BCRYPT_AES_ALGORITHM: UnicodeString = 'AES';
  BCRYPT_CHAINING_MODE: UnicodeString = 'ChainingMode';
  BCRYPT_CHAIN_MODE_GCM: UnicodeString = 'ChainingModeGCM';
  BCRYPT_OBJECT_LENGTH: UnicodeString = 'ObjectLength';
  BCRYPT_HASH_LENGTH: UnicodeString = 'HashDigestLength';

function BCryptOpenAlgorithmProvider(
  out phAlgorithm: BCRYPT_ALG_HANDLE;
  pszAlgId: PWideChar;
  pszImplementation: PWideChar;
  dwFlags: ULONG
): NTSTATUS; stdcall; external 'bcrypt.dll';

function BCryptCloseAlgorithmProvider(
  hAlgorithm: BCRYPT_ALG_HANDLE;
  dwFlags: ULONG
): NTSTATUS; stdcall; external 'bcrypt.dll';

function BCryptGetProperty(
  hObject: Pointer;
  pszProperty: PWideChar;
  pbOutput: PByte;
  cbOutput: ULONG;
  out pcbResult: ULONG;
  dwFlags: ULONG
): NTSTATUS; stdcall; external 'bcrypt.dll';

function BCryptSetProperty(
  hObject: Pointer;
  pszProperty: PWideChar;
  pbInput: PByte;
  cbInput: ULONG;
  dwFlags: ULONG
): NTSTATUS; stdcall; external 'bcrypt.dll';

function BCryptCreateHash(
  hAlgorithm: BCRYPT_ALG_HANDLE;
  out phHash: BCRYPT_HASH_HANDLE;
  pbHashObject: PByte;
  cbHashObject: ULONG;
  pbSecret: PByte;
  cbSecret: ULONG;
  dwFlags: ULONG
): NTSTATUS; stdcall; external 'bcrypt.dll';

function BCryptHashData(
  hHash: BCRYPT_HASH_HANDLE;
  pbInput: PByte;
  cbInput: ULONG;
  dwFlags: ULONG
): NTSTATUS; stdcall; external 'bcrypt.dll';

function BCryptFinishHash(
  hHash: BCRYPT_HASH_HANDLE;
  pbOutput: PByte;
  cbOutput: ULONG;
  dwFlags: ULONG
): NTSTATUS; stdcall; external 'bcrypt.dll';

function BCryptDestroyHash(hHash: BCRYPT_HASH_HANDLE): NTSTATUS; stdcall; external 'bcrypt.dll';

function BCryptGenerateSymmetricKey(
  hAlgorithm: BCRYPT_ALG_HANDLE;
  out phKey: BCRYPT_KEY_HANDLE;
  pbKeyObject: PByte;
  cbKeyObject: ULONG;
  pbSecret: PByte;
  cbSecret: ULONG;
  dwFlags: ULONG
): NTSTATUS; stdcall; external 'bcrypt.dll';

function BCryptDestroyKey(hKey: BCRYPT_KEY_HANDLE): NTSTATUS; stdcall; external 'bcrypt.dll';

function BCryptEncrypt(
  hKey: BCRYPT_KEY_HANDLE;
  pbInput: PByte;
  cbInput: ULONG;
  pPaddingInfo: Pointer;
  pbIV: PByte;
  cbIV: ULONG;
  pbOutput: PByte;
  cbOutput: ULONG;
  out pcbResult: ULONG;
  dwFlags: ULONG
): NTSTATUS; stdcall; external 'bcrypt.dll';

function BCryptDecrypt(
  hKey: BCRYPT_KEY_HANDLE;
  pbInput: PByte;
  cbInput: ULONG;
  pPaddingInfo: Pointer;
  pbIV: PByte;
  cbIV: ULONG;
  pbOutput: PByte;
  cbOutput: ULONG;
  out pcbResult: ULONG;
  dwFlags: ULONG
): NTSTATUS; stdcall; external 'bcrypt.dll';

function GhSha256Raw(const Data: TBytes; out Hash32: TBytes; out ErrMsg: UTF8String): Boolean;
var
  Alg: BCRYPT_ALG_HANDLE;
  HashHandle: BCRYPT_HASH_HANDLE;
  ObjLen, HashLen, GotLen: ULONG;
  ObjBuf: TBytes;
  Status: NTSTATUS;
  Dummy: Byte;
begin
  SetLength(Hash32, 0);
  ErrMsg := '';
  Alg := nil;
  HashHandle := nil;

  Status := BCryptOpenAlgorithmProvider(Alg, PWideChar(BCRYPT_SHA256_ALGORITHM), nil, 0);
  if Status <> STATUS_SUCCESS then
  begin
    ErrMsg := 'BCryptOpenAlgorithmProvider(SHA256) failed: 0x' + IntToHex(Cardinal(Status), 8);
    Exit(False);
  end;
  try
    ObjLen := 0;
    HashLen := 0;
    GotLen := 0;
    if BCryptGetProperty(Alg, PWideChar(BCRYPT_OBJECT_LENGTH), @ObjLen, SizeOf(ObjLen), GotLen, 0) <> STATUS_SUCCESS then
    begin
      ErrMsg := 'BCryptGetProperty(ObjectLength) failed';
      Exit(False);
    end;
    if BCryptGetProperty(Alg, PWideChar(BCRYPT_HASH_LENGTH), @HashLen, SizeOf(HashLen), GotLen, 0) <> STATUS_SUCCESS then
    begin
      ErrMsg := 'BCryptGetProperty(HashDigestLength) failed';
      Exit(False);
    end;

    SetLength(ObjBuf, ObjLen);
    Status := BCryptCreateHash(Alg, HashHandle, @ObjBuf[0], ObjLen, nil, 0, 0);
    if Status <> STATUS_SUCCESS then
    begin
      ErrMsg := 'BCryptCreateHash failed: 0x' + IntToHex(Cardinal(Status), 8);
      Exit(False);
    end;
    try
      Dummy := 0;
      if Length(Data) > 0 then
        Status := BCryptHashData(HashHandle, @Data[0], ULONG(Length(Data)), 0)
      else
        Status := BCryptHashData(HashHandle, @Dummy, 0, 0);
      if Status <> STATUS_SUCCESS then
      begin
        ErrMsg := 'BCryptHashData failed';
        Exit(False);
      end;

      SetLength(Hash32, HashLen);
      Status := BCryptFinishHash(HashHandle, @Hash32[0], HashLen, 0);
      if Status <> STATUS_SUCCESS then
      begin
        SetLength(Hash32, 0);
        ErrMsg := 'BCryptFinishHash failed';
        Exit(False);
      end;
      Result := True;
    finally
      BCryptDestroyHash(HashHandle);
    end;
  finally
    BCryptCloseAlgorithmProvider(Alg, 0);
  end;
end;

function GhSha256Hex(const Data: TBytes; out HexOut: UTF8String; out ErrMsg: UTF8String): Boolean;
const
  HEX_CHARS: array[0..15] of AnsiChar = '0123456789abcdef';
var
  Raw: TBytes;
  I: SizeInt;
begin
  HexOut := '';
  if not GhSha256Raw(Data, Raw, ErrMsg) then
    Exit(False);
  SetLength(HexOut, Length(Raw) * 2);
  for I := 0 to High(Raw) do
  begin
    HexOut[I * 2 + 1] := HEX_CHARS[Raw[I] shr 4];
    HexOut[I * 2 + 2] := HEX_CHARS[Raw[I] and $0F];
  end;
  Result := True;
end;

function GhXorCrypt(const Data: TBytes; const KeyUtf8: UTF8String): TBytes;
var
  I, KeyLen: SizeInt;
begin
  Result := nil;
  SetLength(Result, Length(Data));
  KeyLen := Length(KeyUtf8);
  if KeyLen = 0 then
  begin
    if Length(Data) > 0 then
      Move(Data[0], Result[0], Length(Data));
    Exit;
  end;
  for I := 0 to High(Data) do
    Result[I] := Data[I] xor Byte(KeyUtf8[(I mod KeyLen) + 1]);
end;

function GhBase64Decode(const Input: UTF8String; out Output: TBytes; out ErrMsg: UTF8String): Boolean;
var
  Clean: AnsiString;
  I, N, OutIdx: SizeInt;
  C: AnsiChar;
  V0, V1, V2, V3: Integer;

  function DecChar(Ch: AnsiChar): Integer;
  begin
    case Ch of
      'A'..'Z': Result := Ord(Ch) - Ord('A');
      'a'..'z': Result := Ord(Ch) - Ord('a') + 26;
      '0'..'9': Result := Ord(Ch) - Ord('0') + 52;
      '+': Result := 62;
      '/': Result := 63;
      '=': Result := -2;
    else
      Result := -1;
    end;
  end;

begin
  SetLength(Output, 0);
  ErrMsg := '';
  Clean := '';
  for I := 1 to Length(Input) do
  begin
    C := Input[I];
    if not (C in [' ', #9, #10, #13]) then
      Clean := Clean + C;
  end;

  N := Length(Clean);
  if N = 0 then Exit(True);
  if (N mod 4) <> 0 then
  begin
    ErrMsg := 'Invalid base64 length';
    Exit(False);
  end;

  SetLength(Output, (N div 4) * 3);
  OutIdx := 0;
  I := 1;
  while I <= N do
  begin
    V0 := DecChar(Clean[I]);
    V1 := DecChar(Clean[I + 1]);
    V2 := DecChar(Clean[I + 2]);
    V3 := DecChar(Clean[I + 3]);
    if (V0 < 0) or (V1 < 0) or (V2 = -1) or (V3 = -1) then
    begin
      SetLength(Output, 0);
      ErrMsg := 'Invalid base64 character';
      Exit(False);
    end;

    Output[OutIdx] := Byte((V0 shl 2) or (V1 shr 4));
    Inc(OutIdx);
    if V2 <> -2 then
    begin
      Output[OutIdx] := Byte(((V1 and $0F) shl 4) or (V2 shr 2));
      Inc(OutIdx);
      if V3 <> -2 then
      begin
        Output[OutIdx] := Byte(((V2 and $03) shl 6) or V3);
        Inc(OutIdx);
      end;
    end;
    Inc(I, 4);
  end;
  SetLength(Output, OutIdx);
  Result := True;
end;

function GhBase64Encode(const Data: TBytes): UTF8String;
const
  B64: array[0..63] of AnsiChar = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
var
  I, Len, OutLen, PosOut: SizeInt;
  B0, B1, B2: Byte;
begin
  Len := Length(Data);
  if Len = 0 then Exit('');
  OutLen := ((Len + 2) div 3) * 4;
  SetLength(Result, OutLen);
  I := 0;
  PosOut := 1;
  while I < Len do
  begin
    B0 := Data[I];
    if I + 1 < Len then B1 := Data[I + 1] else B1 := 0;
    if I + 2 < Len then B2 := Data[I + 2] else B2 := 0;

    Result[PosOut]     := B64[B0 shr 2];
    Result[PosOut + 1] := B64[((B0 and $03) shl 4) or (B1 shr 4)];
    if I + 1 < Len then
      Result[PosOut + 2] := B64[((B1 and $0F) shl 2) or (B2 shr 6)]
    else
      Result[PosOut + 2] := '=';
    if I + 2 < Len then
      Result[PosOut + 3] := B64[B2 and $3F]
    else
      Result[PosOut + 3] := '=';

    Inc(I, 3);
    Inc(PosOut, 4);
  end;
end;

function GhAes256GcmEncrypt(
  const Plain, Key32, Nonce12: TBytes;
  out CipherWithTag: TBytes;
  out ErrMsg: UTF8String
): Boolean;
var
  Alg: BCRYPT_ALG_HANDLE;
  KeyHandle: BCRYPT_KEY_HANDLE;
  ObjLen, GotLen, OutLen: ULONG;
  ObjBuf: TBytes;
  TagBuf: array[0..15] of Byte;
  AuthInfo: TBCRYPT_AUTHENTICATED_CIPHER_MODE_INFO;
  Status: NTSTATUS;
  Dummy: Byte;
  PlainPtr, OutPtr: PByte;
begin
  SetLength(CipherWithTag, 0);
  ErrMsg := '';
  if Length(Key32) <> 32 then begin ErrMsg := 'AES-256 key must be 32 bytes'; Exit(False); end;
  if Length(Nonce12) <> 12 then begin ErrMsg := 'AES-GCM nonce must be 12 bytes'; Exit(False); end;

  Alg := nil;
  KeyHandle := nil;
  Status := BCryptOpenAlgorithmProvider(Alg, PWideChar(BCRYPT_AES_ALGORITHM), nil, 0);
  if Status <> STATUS_SUCCESS then begin ErrMsg := 'BCryptOpenAlgorithmProvider(AES) failed'; Exit(False); end;
  try
    Status := BCryptSetProperty(
      Alg,
      PWideChar(BCRYPT_CHAINING_MODE),
      PByte(PWideChar(BCRYPT_CHAIN_MODE_GCM)),
      ULONG((Length(BCRYPT_CHAIN_MODE_GCM) + 1) * SizeOf(WideChar)),
      0
    );
    if Status <> STATUS_SUCCESS then begin ErrMsg := 'BCryptSetProperty(GCM) failed'; Exit(False); end;

    ObjLen := 0;
    GotLen := 0;
    if BCryptGetProperty(Alg, PWideChar(BCRYPT_OBJECT_LENGTH), @ObjLen, SizeOf(ObjLen), GotLen, 0) <> STATUS_SUCCESS then
    begin
      ErrMsg := 'BCryptGetProperty(AES ObjectLength) failed';
      Exit(False);
    end;
    SetLength(ObjBuf, ObjLen);
    Status := BCryptGenerateSymmetricKey(Alg, KeyHandle, @ObjBuf[0], ObjLen, @Key32[0], 32, 0);
    if Status <> STATUS_SUCCESS then begin ErrMsg := 'BCryptGenerateSymmetricKey failed'; Exit(False); end;
    try
      FillChar(AuthInfo, SizeOf(AuthInfo), 0);
      FillChar(TagBuf, SizeOf(TagBuf), 0);
      AuthInfo.cbSize := SizeOf(AuthInfo);
      AuthInfo.dwInfoVersion := BCRYPT_AUTHENTICATED_CIPHER_MODE_INFO_VERSION;
      AuthInfo.pbNonce := @Nonce12[0];
      AuthInfo.cbNonce := 12;
      AuthInfo.pbTag := @TagBuf[0];
      AuthInfo.cbTag := 16;

      SetLength(CipherWithTag, Length(Plain) + 16);
      Dummy := 0;
      if Length(Plain) > 0 then begin PlainPtr := @Plain[0]; OutPtr := @CipherWithTag[0]; end
      else begin PlainPtr := @Dummy; OutPtr := @Dummy; end;

      OutLen := 0;
      Status := BCryptEncrypt(
        KeyHandle, PlainPtr, ULONG(Length(Plain)), @AuthInfo,
        nil, 0, OutPtr, ULONG(Length(Plain)), OutLen, 0
      );
      if Status <> STATUS_SUCCESS then
      begin
        SetLength(CipherWithTag, 0);
        ErrMsg := 'AES-GCM encrypt failed: 0x' + IntToHex(Cardinal(Status), 8);
        Exit(False);
      end;
      Move(TagBuf[0], CipherWithTag[Length(Plain)], 16);
      Result := True;
    finally
      BCryptDestroyKey(KeyHandle);
    end;
  finally
    BCryptCloseAlgorithmProvider(Alg, 0);
  end;
end;

function GhAes256GcmDecrypt(
  const CipherWithTag, Key32, Nonce12: TBytes;
  out Plain: TBytes;
  out ErrMsg: UTF8String
): Boolean;
var
  Alg: BCRYPT_ALG_HANDLE;
  KeyHandle: BCRYPT_KEY_HANDLE;
  ObjLen, GotLen, OutLen, CipherLen: ULONG;
  ObjBuf: TBytes;
  TagBuf: array[0..15] of Byte;
  AuthInfo: TBCRYPT_AUTHENTICATED_CIPHER_MODE_INFO;
  Status: NTSTATUS;
  Dummy: Byte;
  InPtr, OutPtr: PByte;
begin
  SetLength(Plain, 0);
  ErrMsg := '';
  if Length(Key32) <> 32 then begin ErrMsg := 'AES-256 key must be 32 bytes'; Exit(False); end;
  if Length(Nonce12) <> 12 then begin ErrMsg := 'AES-GCM nonce must be 12 bytes'; Exit(False); end;
  if Length(CipherWithTag) < 16 then begin ErrMsg := 'AES-GCM ciphertext too short (missing 16-byte tag)'; Exit(False); end;

  CipherLen := ULONG(Length(CipherWithTag) - 16);
  Move(CipherWithTag[CipherLen], TagBuf[0], 16);

  Alg := nil;
  KeyHandle := nil;
  Status := BCryptOpenAlgorithmProvider(Alg, PWideChar(BCRYPT_AES_ALGORITHM), nil, 0);
  if Status <> STATUS_SUCCESS then begin ErrMsg := 'BCryptOpenAlgorithmProvider(AES) failed'; Exit(False); end;
  try
    Status := BCryptSetProperty(
      Alg,
      PWideChar(BCRYPT_CHAINING_MODE),
      PByte(PWideChar(BCRYPT_CHAIN_MODE_GCM)),
      ULONG((Length(BCRYPT_CHAIN_MODE_GCM) + 1) * SizeOf(WideChar)),
      0
    );
    if Status <> STATUS_SUCCESS then begin ErrMsg := 'BCryptSetProperty(GCM) failed'; Exit(False); end;

    ObjLen := 0;
    GotLen := 0;
    if BCryptGetProperty(Alg, PWideChar(BCRYPT_OBJECT_LENGTH), @ObjLen, SizeOf(ObjLen), GotLen, 0) <> STATUS_SUCCESS then
    begin
      ErrMsg := 'BCryptGetProperty(AES ObjectLength) failed';
      Exit(False);
    end;
    SetLength(ObjBuf, ObjLen);
    Status := BCryptGenerateSymmetricKey(Alg, KeyHandle, @ObjBuf[0], ObjLen, @Key32[0], 32, 0);
    if Status <> STATUS_SUCCESS then begin ErrMsg := 'BCryptGenerateSymmetricKey failed'; Exit(False); end;
    try
      FillChar(AuthInfo, SizeOf(AuthInfo), 0);
      AuthInfo.cbSize := SizeOf(AuthInfo);
      AuthInfo.dwInfoVersion := BCRYPT_AUTHENTICATED_CIPHER_MODE_INFO_VERSION;
      AuthInfo.pbNonce := @Nonce12[0];
      AuthInfo.cbNonce := 12;
      AuthInfo.pbTag := @TagBuf[0];
      AuthInfo.cbTag := 16;

      SetLength(Plain, CipherLen);
      Dummy := 0;
      if CipherLen > 0 then begin InPtr := @CipherWithTag[0]; OutPtr := @Plain[0]; end
      else begin InPtr := @Dummy; OutPtr := @Dummy; end;

      OutLen := 0;
      Status := BCryptDecrypt(
        KeyHandle, InPtr, CipherLen, @AuthInfo,
        nil, 0, OutPtr, CipherLen, OutLen, 0
      );
      if Status <> STATUS_SUCCESS then
      begin
        SetLength(Plain, 0);
        ErrMsg := 'AES-GCM decrypt failed: 0x' + IntToHex(Cardinal(Status), 8);
        Exit(False);
      end;
      SetLength(Plain, OutLen);
      Result := True;
    finally
      BCryptDestroyKey(KeyHandle);
    end;
  finally
    BCryptCloseAlgorithmProvider(Alg, 0);
  end;
end;

function GhDecryptPayload(
  const Encrypted: TBytes;
  const PatchKey, Algorithm, NonceBase64: UTF8String;
  out Plain: TBytes;
  out ErrMsg: UTF8String
): Boolean;
var
  AlgLower: UTF8String;
  KeyBytes, KeyHash, NonceBytes: TBytes;
begin
  SetLength(Plain, 0);
  ErrMsg := '';
  if PatchKey = '' then
  begin
    ErrMsg := 'Patch key cannot be empty';
    Exit(False);
  end;

  AlgLower := LowerCase(Trim(Algorithm));
  if AlgLower = 'aes-gcm' then
  begin
    if NonceBase64 = '' then
    begin
      ErrMsg := 'AES-GCM decryption requires nonce';
      Exit(False);
    end;
    if not GhBase64Decode(NonceBase64, NonceBytes, ErrMsg) then
      Exit(False);
    if Length(NonceBytes) <> 12 then
    begin
      ErrMsg := 'AES-GCM nonce must be 12 bytes';
      Exit(False);
    end;

    SetLength(KeyBytes, Length(PatchKey));
    Move(PatchKey[1], KeyBytes[0], Length(PatchKey));
    if not GhSha256Raw(KeyBytes, KeyHash, ErrMsg) then
      Exit(False);

    Result := GhAes256GcmDecrypt(Encrypted, KeyHash, NonceBytes, Plain, ErrMsg);
  end
  else
  begin
    Plain := GhXorCrypt(Encrypted, PatchKey);
    Result := True;
  end;
end;

function InflateWithWindowBits(const Input: TBytes; WindowBits: Integer; out OutData: TBytes; out ErrMsg: UTF8String): Boolean;
var
  Stream: z_stream;
  Ret: Integer;
  Chunk: array[0..32767] of Byte;
  Produced, OldLen: SizeInt;
begin
  SetLength(OutData, 0);
  ErrMsg := '';
  FillChar(Stream, SizeOf(Stream), 0);

  Ret := inflateInit2(Stream, WindowBits);
  if Ret <> Z_OK then
  begin
    ErrMsg := 'zlib inflateInit2 failed: ' + IntToStr(Ret);
    Exit(False);
  end;
  try
    if Length(Input) > 0 then
    begin
      Stream.next_in := @Input[0];
      Stream.avail_in := Length(Input);
    end;
    repeat
      Stream.next_out := @Chunk[0];
      Stream.avail_out := SizeOf(Chunk);
      Ret := inflate(Stream, Z_NO_FLUSH);
      if (Ret <> Z_OK) and (Ret <> Z_STREAM_END) then
      begin
        SetLength(OutData, 0);
        ErrMsg := 'zlib inflate failed: ' + IntToStr(Ret);
        Exit(False);
      end;
      Produced := SizeOf(Chunk) - Stream.avail_out;
      if Produced > 0 then
      begin
        OldLen := Length(OutData);
        SetLength(OutData, OldLen + Produced);
        Move(Chunk[0], OutData[OldLen], Produced);
      end;
    until Ret = Z_STREAM_END;
    Result := True;
  finally
    inflateEnd(Stream);
  end;
end;

function DeflateWithWindowBits(const Plain: TBytes; WindowBits: Integer; out OutData: TBytes; out ErrMsg: UTF8String): Boolean;
var
  Stream: z_stream;
  Ret: Integer;
  Chunk: array[0..32767] of Byte;
  Produced, OldLen: SizeInt;
begin
  SetLength(OutData, 0);
  ErrMsg := '';
  FillChar(Stream, SizeOf(Stream), 0);

  Ret := deflateInit2(Stream, Z_DEFAULT_COMPRESSION, Z_DEFLATED, WindowBits, 8, Z_DEFAULT_STRATEGY);
  if Ret <> Z_OK then
  begin
    ErrMsg := 'zlib deflateInit2 failed: ' + IntToStr(Ret);
    Exit(False);
  end;
  try
    if Length(Plain) > 0 then
    begin
      Stream.next_in := @Plain[0];
      Stream.avail_in := Length(Plain);
    end;
    repeat
      Stream.next_out := @Chunk[0];
      Stream.avail_out := SizeOf(Chunk);
      Ret := deflate(Stream, Z_FINISH);
      if (Ret <> Z_OK) and (Ret <> Z_STREAM_END) then
      begin
        SetLength(OutData, 0);
        ErrMsg := 'zlib deflate failed: ' + IntToStr(Ret);
        Exit(False);
      end;
      Produced := SizeOf(Chunk) - Stream.avail_out;
      if Produced > 0 then
      begin
        OldLen := Length(OutData);
        SetLength(OutData, OldLen + Produced);
        Move(Chunk[0], OutData[OldLen], Produced);
      end;
    until Ret = Z_STREAM_END;
    Result := True;
  finally
    deflateEnd(Stream);
  end;
end;

function GhInflateRaw(const Compressed: TBytes; out OutData: TBytes; out ErrMsg: UTF8String): Boolean;
begin
  Result := InflateWithWindowBits(Compressed, -MAX_WBITS, OutData, ErrMsg);
end;

function GhDeflateRaw(const Plain: TBytes; out OutData: TBytes; out ErrMsg: UTF8String): Boolean;
begin
  Result := DeflateWithWindowBits(Plain, -MAX_WBITS, OutData, ErrMsg);
end;

function GhGzipDecode(const Compressed: TBytes; out OutData: TBytes; out ErrMsg: UTF8String): Boolean;
var
  Pos, Len, XLen: SizeInt;
  Flags: Byte;
  RawSlice: TBytes;
begin
  SetLength(OutData, 0);
  ErrMsg := '';
  Len := Length(Compressed);
  // RFC 1952 gzip header (minimum 10 bytes + 8 byte trailer)
  if (Len < 18) or (Compressed[0] <> $1F) or (Compressed[1] <> $8B) or (Compressed[2] <> 8) then
  begin
    ErrMsg := 'Invalid gzip header';
    Exit(False);
  end;
  Flags := Compressed[3];
  Pos := 10;
  // FEXTRA
  if (Flags and $04) <> 0 then
  begin
    if Pos + 2 > Len - 8 then begin ErrMsg := 'Truncated gzip FEXTRA'; Exit(False); end;
    XLen := Compressed[Pos] or (Compressed[Pos + 1] shl 8);
    Inc(Pos, 2 + XLen);
  end;
  // FNAME
  if (Flags and $08) <> 0 then
  begin
    while (Pos < Len - 8) and (Compressed[Pos] <> 0) do Inc(Pos);
    Inc(Pos);
  end;
  // FCOMMENT
  if (Flags and $10) <> 0 then
  begin
    while (Pos < Len - 8) and (Compressed[Pos] <> 0) do Inc(Pos);
    Inc(Pos);
  end;
  // FHCRC
  if (Flags and $02) <> 0 then
    Inc(Pos, 2);

  if Pos > Len - 8 then
  begin
    ErrMsg := 'Truncated gzip stream';
    Exit(False);
  end;

  SetLength(RawSlice, (Len - 8) - Pos);
  if Length(RawSlice) > 0 then
    Move(Compressed[Pos], RawSlice[0], Length(RawSlice));
  Result := GhInflateRaw(RawSlice, OutData, ErrMsg);
end;

function Crc32Compute(const Data: TBytes): UInt32;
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

function GhGzipEncode(const Plain: TBytes; out OutData: TBytes; out ErrMsg: UTF8String): Boolean;
var
  Deflated: TBytes;
  Crc, ISize: UInt32;
  Base: SizeInt;
begin
  SetLength(OutData, 0);
  if not GhDeflateRaw(Plain, Deflated, ErrMsg) then
    Exit(False);
  Crc := Crc32Compute(Plain);
  ISize := UInt32(Length(Plain));
  SetLength(OutData, 10 + Length(Deflated) + 8);
  OutData[0] := $1F;
  OutData[1] := $8B;
  OutData[2] := 8;
  OutData[3] := 0;
  OutData[4] := 0; OutData[5] := 0; OutData[6] := 0; OutData[7] := 0;
  OutData[8] := 0;
  OutData[9] := 255;
  if Length(Deflated) > 0 then
    Move(Deflated[0], OutData[10], Length(Deflated));
  Base := 10 + Length(Deflated);
  OutData[Base + 0] := Byte(Crc and $FF);
  OutData[Base + 1] := Byte((Crc shr 8) and $FF);
  OutData[Base + 2] := Byte((Crc shr 16) and $FF);
  OutData[Base + 3] := Byte((Crc shr 24) and $FF);
  OutData[Base + 4] := Byte(ISize and $FF);
  OutData[Base + 5] := Byte((ISize shr 8) and $FF);
  OutData[Base + 6] := Byte((ISize shr 16) and $FF);
  OutData[Base + 7] := Byte((ISize shr 24) and $FF);
  Result := True;
end;

end.

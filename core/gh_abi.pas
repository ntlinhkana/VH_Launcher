unit gh_abi;

{$mode objfpc}{$H+}

interface

uses
  gh_winfs;

const
  GH_ABI_VER = 3;
  GH_OK = gh_winfs.GH_OK;
  GH_ERR_INVALID_ARG = gh_winfs.GH_ERR_INVALID_ARG;
  GH_ERR_BUFFER_TOO_SMALL = gh_winfs.GH_ERR_BUFFER_TOO_SMALL;
  GH_ERR_UNSAFE_PATH = gh_winfs.GH_ERR_UNSAFE_PATH;
  GH_ERR_IO = gh_winfs.GH_ERR_IO;
  GH_ERR_CRYPTO = gh_winfs.GH_ERR_CRYPTO;
  GH_ERR_CHECKSUM = gh_winfs.GH_ERR_CHECKSUM;
  GH_ERR_NETWORK = gh_winfs.GH_ERR_NETWORK;
  GH_ERR_NOT_FOUND = gh_winfs.GH_ERR_NOT_FOUND;
  GH_ERR_CANCELLED = gh_winfs.GH_ERR_CANCELLED;
  GH_ERR_JSON = gh_winfs.GH_ERR_JSON;
  GH_ERR_LOCKED = gh_winfs.GH_ERR_LOCKED;

function GhAllocUtf8(const S: UTF8String): PAnsiChar;
function GhValidateSubpath(const Subpath: UTF8String; out ErrorCode: Int32): UTF8String;

implementation

function GhAllocUtf8(const S: UTF8String): PAnsiChar;
var
  N: SizeInt;
begin
  N := Length(S);
  GetMem(Result, N + 1);
  if N > 0 then
    Move(S[1], Result^, N);
  Result[N] := #0;
end;

function GhValidateSubpath(const Subpath: UTF8String; out ErrorCode: Int32): UTF8String;
begin
  Result := gh_winfs.GhValidateSubpath(Subpath, ErrorCode);
end;

end.

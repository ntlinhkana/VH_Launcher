library gekkahima_core;

{$mode objfpc}{$H+}

uses
  SysUtils,
  gh_abi;

const
  CORE_VERSION_STR: PAnsiChar = 'GekkaHimaCore/0.1.0-fpc3.2.4';

function gh_core_abi_version: UInt32; cdecl;
begin
  Result := GH_ABI_VER;
end;

function gh_core_version_string: PAnsiChar; cdecl;
begin
  Result := CORE_VERSION_STR;
end;

function gh_core_ping(a, b: Int32): Int32; cdecl;
begin
  Result := a + b;
end;

function gh_core_validate_subpath(
  input_utf8: PAnsiChar;
  out_buf: PAnsiChar;
  out_cap: SizeUInt
): Int32; cdecl;
var
  InputStr: UTF8String;
  Normalized: UTF8String;
  ErrCode: Int32;
  Needed: SizeUInt;
begin
  if input_utf8 = nil then
    Exit(GH_ERR_INVALID_ARG);

  InputStr := UTF8String(input_utf8);
  Normalized := GhValidateSubpath(InputStr, ErrCode);
  if ErrCode <> GH_OK then
    Exit(ErrCode);

  Needed := SizeUInt(Length(Normalized)) + 1;
  if (out_buf = nil) or (out_cap < Needed) then
    Exit(GH_ERR_BUFFER_TOO_SMALL);

  if Length(Normalized) > 0 then
    Move(Normalized[1], out_buf^, Length(Normalized));
  out_buf[Length(Normalized)] := #0;
  Result := GH_OK;
end;

procedure gh_core_free_string(ptr: PAnsiChar); cdecl;
begin
  if ptr <> nil then
    FreeMem(ptr);
end;

exports
  gh_core_abi_version,
  gh_core_version_string,
  gh_core_ping,
  gh_core_validate_subpath,
  gh_core_free_string;

begin
end.

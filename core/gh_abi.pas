unit gh_abi;

{$mode objfpc}{$H+}

interface

const
  GH_ABI_VER = 1;
  GH_OK = 0;
  GH_ERR_INVALID_ARG = -1;
  GH_ERR_BUFFER_TOO_SMALL = -2;
  GH_ERR_UNSAFE_PATH = -3;

function GhValidateSubpath(const Subpath: UTF8String; out ErrorCode: Int32): UTF8String;

implementation

uses
  SysUtils;

function GhValidateSubpath(const Subpath: UTF8String; out ErrorCode: Int32): UTF8String;
var
  I: SizeInt;
  StartIdx: SizeInt;
  Part: UTF8String;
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

  StartIdx := 1;
  for I := 1 to Length(Subpath) + 1 do
  begin
    if (I > Length(Subpath)) or (Subpath[I] = '/') then
    begin
      Part := Copy(Subpath, StartIdx, I - StartIdx);
      if (Part = '') or (Part = '.') or (Part = '..') then
      begin
        ErrorCode := GH_ERR_UNSAFE_PATH;
        Exit('');
      end;
      StartIdx := I + 1;
    end;
  end;

  Result := Subpath;
end;

end.

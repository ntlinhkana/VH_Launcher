program core_tests;

{$mode objfpc}{$H+}

uses
  SysUtils,
  fpcunit,
  testregistry,
  consoletestrunner,
  gh_abi;

type
  TAbiSmokeTests = class(TTestCase)
  published
    procedure TestValidSubpaths;
    procedure TestUnsafeSubpathsRejected;
  end;

procedure TAbiSmokeTests.TestValidSubpaths;
var
  Err: Int32;
begin
  AssertEquals('', GhValidateSubpath('', Err));
  AssertEquals(GH_OK, Err);

  AssertEquals('game', GhValidateSubpath('game', Err));
  AssertEquals(GH_OK, Err);

  AssertEquals('game/data/scripts', GhValidateSubpath('game/data/scripts', Err));
  AssertEquals(GH_OK, Err);
end;

procedure TAbiSmokeTests.TestUnsafeSubpathsRejected;
var
  Err: Int32;
begin
  GhValidateSubpath('../evil', Err);
  AssertEquals(GH_ERR_UNSAFE_PATH, Err);

  GhValidateSubpath('/etc/passwd', Err);
  AssertEquals(GH_ERR_UNSAFE_PATH, Err);

  GhValidateSubpath('game\data', Err);
  AssertEquals(GH_ERR_UNSAFE_PATH, Err);

  GhValidateSubpath('C:game', Err);
  AssertEquals(GH_ERR_UNSAFE_PATH, Err);

  GhValidateSubpath('./game', Err);
  AssertEquals(GH_ERR_UNSAFE_PATH, Err);
end;

var
  App: TTestRunner;
begin
  RegisterTest(TAbiSmokeTests);
  App := TTestRunner.Create(nil);
  try
    App.Initialize;
    App.Title := 'GekkaHima Core FPC Tests';
    App.Run;
  finally
    App.Free;
  end;
end.

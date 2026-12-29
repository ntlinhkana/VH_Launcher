program GekkaHimaLauncher_x64_portable;

{$mode objfpc}{$H+}
{$APPTYPE GUI}

uses
  Math,
  gh_api,
  gh_core_api;

{$LINKLIB gekkahima_portable_ui, static}

function gh_app_main: Int32; cdecl; external;

begin
  // Restore standard Windows x64 C / Direct2D / Direct3D / Lua / SQLite IEEE-754 masked FPU/MXCSR state
  SetExceptionMask([exInvalidOp, exDenormalized, exZeroDivide, exOverflow, exUnderflow, exPrecision]);
  GhSetRuntimePortableMode(True);
  ExitCode := gh_app_main();
end.

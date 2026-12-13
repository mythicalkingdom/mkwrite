{ SPDX-License-Identifier: GPL-3.0-or-later }
Unit MKSignal;
{ MKSignal - what ends or nudges a long-running program (mklisten): what differs between Linux and Windows.

  sigHandle says what to do when the program is asked to stop and when it is asked to read its configuration again.
  Linux (primary): SIGTERM and SIGINT stop it, SIGHUP reloads, SIGCHLD only wakes a sleeping poll, SIGPIPE is ignored (the code is what mklisten had before).
  Windows: Ctrl-C, Ctrl-Break, closing the console window, logging off and shutting down stop it; there is no signal for a reload (restart the program). }

{$MODE OBJFPC}
{$H+}

Interface

Type
  TSigProc = Procedure;

Procedure sigHandle(OnStop, OnReload: TSigProc);
  { the procedures are called from the signal (Linux) or from another thread (Windows): they only set a flag }

Implementation

{$IFDEF UNIX}
Uses BaseUnix, ctypes;
{$ELSE}
Uses Windows;
{$ENDIF}

Var
  StopProc, ReloadProc: TSigProc;

{$IFDEF UNIX}


Procedure HandleStop(Sig: cInt); cdecl;
  Begin
  If Assigned(StopProc) Then
    StopProc();
  End;


Procedure HandleHup(Sig: cInt); cdecl;
  Begin
  If Assigned(ReloadProc) Then
    ReloadProc();
  End;


Procedure HandleChild(Sig: cInt); cdecl;
  Begin
  End;


Procedure sigHandle(OnStop, OnReload: TSigProc);
  Begin
  StopProc := OnStop;
  ReloadProc := OnReload;
  fpSignal(SIGTERM, @HandleStop);
  fpSignal(SIGINT, @HandleStop);
  fpSignal(SIGHUP, @HandleHup);
  fpSignal(SIGPIPE, SignalHandler(SIG_IGN));
  fpSignal(SIGCHLD, @HandleChild);
  End;

{$ELSE}


Function CtrlHandler(CtrlType: DWORD): LongBool; stdcall;
  Begin
  Result := False;
  If CtrlType In [0, 1, 2, 5, 6] Then          { Ctrl-C, Ctrl-Break, close, logoff, shutdown }
    Begin
    If Assigned(StopProc) Then
      StopProc();
    Result := True;
    End;
  End;


Procedure sigHandle(OnStop, OnReload: TSigProc);
  Begin
  StopProc := OnStop;
  ReloadProc := OnReload;                     { no signal for it on Windows }
  SetConsoleCtrlHandler(@CtrlHandler, True);
  End;

{$ENDIF}

End.

{ SPDX-License-Identifier: GPL-3.0-or-later }
Unit MKFdIO;
{ MKFdIO - reading, writing and waiting on a descriptor, and the terminal modes: what the comm sessions (MKComFd, MKComStd) need that differs
  between Linux and Windows.

  A descriptor is a LongInt.  On Linux it is a file descriptor (a socket, a pipe, a pty, standard input or output).  On Windows it is the handle of a
  socket, a pipe or the console; which of them it is, is found out (and remembered), so the sessions need not know.  -1 is "no descriptor".
  Linux is the primary platform: its bodies are the calls MKComFd and MKComStd made before, unchanged.

  Results of fdRead and fdWrite: > 0 the number of bytes, 0 end of file (read), -1 failed (the other end is gone), -2 try again (nothing now, or interrupted). }

{$MODE OBJFPC}
{$H-}

Interface

Type
  TFdTty = Record                       { the saved terminal state (opaque) }
    Data: Array[0..255] Of Byte;
    End;

Function  fdRead(Fd: LongInt; Buf: Pointer; Len: LongInt): LongInt;
Function  fdWrite(Fd: LongInt; Buf: Pointer; Len: LongInt): LongInt;
Function  fdWait(Fd: LongInt; TimeoutMs: LongInt): Boolean;
  { True when there is something to read, or the other end has gone (a read will say); False on time-out }
Function  fdWaitAny(Const Fds: Array Of LongInt; Var Ready: Array Of Boolean; TimeoutMs: LongInt): LongInt;
  { fdWait for several descriptors (the keyboard and a socket): Ready[i] says which can be read; the number ready, 0 on time-out (Windows: looks at each in turn, in slices of a few ms) }
Procedure fdClose(Fd: LongInt);
Procedure fdShutdown(Fd: LongInt);
  { a socket: tell the other end that this one is done; anything else: nothing }

Function  fdSeek(Fd: LongInt; Pos: Int64; Whence: LongInt): Int64;
  { Whence: 0 from the start, 1 from here, 2 from the end; the new position, or -1 }
Function  fdSetSize(Fd: LongInt; Size: Int64): Boolean;
  { cuts (or extends) the file to Size bytes; the position is not moved }
Function  fdLock(Fd: LongInt; NoWait: Boolean): Boolean;
  { the lock of a whole file for this descriptor, exclusive; other processes that take the same lock wait (or, with NoWait, fail); it does not stop others from
    reading or writing (advisory: on Windows a byte far beyond the end is locked, not the file); False when taken by another }
Procedure fdUnlock(Fd: LongInt);
Function  fdTtySize(Fd: LongInt; Var Cols, Rows: Word): Boolean;
  { the size of the terminal window }

Procedure fdIgnoreBrokenPipe;
  { a write to a connection that is gone must be an error result, not a signal that ends the program (Linux); Windows has no such signal }

Function  fdIsSocket(Fd: LongInt): Boolean;
Function  fdIsTerminal(Fd: LongInt): Boolean;
Function  fdTtyRaw(Fd: LongInt; Var Saved: TFdTty): Boolean;
  { the terminal as a BBS needs it: no echo, no line editing, no conversion, a read gives what is there (Windows: also the keys as ANSI sequences, and ANSI
    sequences on output are understood, and the output code page is 437); Saved gets the state to give back }
Procedure fdTtyRestore(Fd: LongInt; Var Saved: TFdTty);

Implementation

{$IFDEF UNIX}

Uses BaseUnix, Unix, Termio, Sockets;


Function fdRead(Fd: LongInt; Buf: Pointer; Len: LongInt): LongInt;
  Var
    N: LongInt;

  Begin
  N := fpRead(Fd, Buf^, Len);
  If N < 0 Then
    Begin
    If (fpGetErrno = ESysEINTR) Or (fpGetErrno = ESysEAGAIN) Then
      N := -2;
    End;
  fdRead := N;
  End;


Function fdWrite(Fd: LongInt; Buf: Pointer; Len: LongInt): LongInt;
  Var
    N: LongInt;

  Begin
  N := fpWrite(Fd, Buf^, Len);
  If N < 0 Then
    Begin
    If (fpGetErrno = ESysEINTR) Or (fpGetErrno = ESysEAGAIN) Then
      N := -2;
    End;
  fdWrite := N;
  End;


Function fdWait(Fd: LongInt; TimeoutMs: LongInt): Boolean;
  Var
    P: TPollFd;
    R: cInt;

  Begin
  fdWait := False;
  P.fd := Fd;
  P.events := POLLIN;
  P.revents := 0;
  R := fpPoll(@P, 1, TimeoutMs);
  If R <= 0 Then
    Exit;
  fdWait := (P.revents And (POLLIN Or POLLHUP Or POLLERR)) <> 0;
  End;


Function fdWaitAny(Const Fds: Array Of LongInt; Var Ready: Array Of Boolean; TimeoutMs: LongInt): LongInt;
  Var
    P: Array Of TPollFd;
    i, N: Integer;

  Begin
  N := Length(Fds);
  SetLength(P, N + 1);
  For i := 0 To N - 1 Do
    Begin
    P[i].fd := Fds[i];
    P[i].events := POLLIN;
    P[i].revents := 0;
    End;
  fdWaitAny := 0;
  If fpPoll(@P[0], N, TimeoutMs) <= 0 Then
    Begin
    For i := 0 To N - 1 Do
      Ready[i] := False;
    Exit;
    End;
  For i := 0 To N - 1 Do
    Begin
    Ready[i] := (P[i].revents And (POLLIN Or POLLHUP Or POLLERR)) <> 0;
    If Ready[i] Then
      Inc(fdWaitAny);
    End;
  End;


Procedure fdClose(Fd: LongInt);
  Begin
  fpClose(Fd);
  End;


Procedure fdShutdown(Fd: LongInt);
  Begin
  fpShutdown(Fd, 2);                     {sockets: tell the peer; harmless otherwise}
  End;


Function fdSeek(Fd: LongInt; Pos: Int64; Whence: LongInt): Int64;
  Begin
  fdSeek := fpLSeek(Fd, Pos, Whence);
  End;


Function fdSetSize(Fd: LongInt; Size: Int64): Boolean;
  Begin
  fdSetSize := fpFTruncate(Fd, Size) = 0;
  End;


Function fdLock(Fd: LongInt; NoWait: Boolean): Boolean;
  Begin
  If NoWait Then
    fdLock := fpFlock(Fd, LOCK_EX Or LOCK_NB) = 0
  Else
    fdLock := fpFlock(Fd, LOCK_EX) = 0;
  End;


Procedure fdUnlock(Fd: LongInt);
  Begin
  fpFlock(Fd, LOCK_UN);
  End;


Function fdTtySize(Fd: LongInt; Var Cols, Rows: Word): Boolean;
  Var
    W: TWinSize;

  Begin
  fdTtySize := False;
  If fpIoctl(Fd, TIOCGWINSZ, @W) = 0 Then
    If (W.ws_col > 0) And (W.ws_row > 0) Then
      Begin
      Cols := W.ws_col;
      Rows := W.ws_row;
      fdTtySize := True;
      End;
  End;


Procedure fdIgnoreBrokenPipe;
  Begin
  fpSignal(SIGPIPE, SignalHandler(SIG_IGN));
  End;


Function fdIsSocket(Fd: LongInt): Boolean;
  Var
    St: Stat;

  Begin
  fdIsSocket := (fpFStat(Fd, St) = 0) And fpS_ISSOCK(St.st_mode);
  End;


Function fdIsTerminal(Fd: LongInt): Boolean;
  Var
    Tio: Termios;

  Begin
  fdIsTerminal := (TCGetAttr(Fd, Tio) = 0);
  End;


Function fdTtyRaw(Fd: LongInt; Var Saved: TFdTty): Boolean;
  Var
    Tio: Termios;

  Begin
  fdTtyRaw := False;
  If TCGetAttr(Fd, Tio) <> 0 Then
    Exit;
  Move(Tio, Saved.Data, SizeOf(Tio));
  CFMakeRaw(Tio);
  Tio.c_cc[VMIN] := 0;
  Tio.c_cc[VTIME] := 0;
  fdTtyRaw := (TCSetAttr(Fd, TCSANOW, Tio) = 0);
  End;


Procedure fdTtyRestore(Fd: LongInt; Var Saved: TFdTty);
  Var
    Tio: Termios;

  Begin
  Move(Saved.Data, Tio, SizeOf(Tio));
  TCSetAttr(Fd, TCSANOW, Tio);
  End;

{$ELSE}  { Windows }

Uses Windows, WinSock2;

Const
  KindUnknown = 0;
  KindSocket  = 1;
  KindPipe    = 2;
  KindConsole = 3;
  KindFile    = 4;
  KindOpaque  = 5;                      { a connection handed down that is no socket here (a Winsock layer, wine): only ReadFile / WriteFile work on it }
  OpqSize     = 65536;
  MaxOpq      = 8;
  CacheSize   = 16;

Type
  TTtySave = Record
    InMode, OutMode: DWORD;
    OutCP: UINT;
    Valid: Boolean;
    End;

Var
  CacheFd: Array[0..CacheSize - 1] Of LongInt;
  CacheKind: Array[0..CacheSize - 1] Of Byte;

Type
  POpq = ^TOpq;
  TOpq = Record                         { an opaque handle: a thread reads ahead, so that waiting with a time-out can be done }
    Fd: LongInt;
    H: THandle;
    Count, Head: LongInt;
    Eof: Boolean;
    Lock: TRTLCriticalSection;
    Ev: THandle;                        { set while there is data or the end of file }
    Thr: TThreadID;
    Buf: Array[0..OpqSize - 1] Of Byte;
    End;

Var
  Opq: Array[0..MaxOpq - 1] Of POpq;
  CacheNext: Integer = 0;


Function HandleOf(Fd: LongInt): THandle;
  { 0, 1 and 2 are standard input, output and error (as on Linux; real handles are never that small); anything else is the handle }
  Begin
  Case Fd Of
    0: HandleOf := GetStdHandle(STD_INPUT_HANDLE);
    1: HandleOf := GetStdHandle(STD_OUTPUT_HANDLE);
    2: HandleOf := GetStdHandle(STD_ERROR_HANDLE);
    Else HandleOf := THandle(PtrInt(Fd));
    End;
  End;


Function KindOf(Fd: LongInt): Byte;
  Var
    i: Integer;
    T: LongInt;
    L: LongInt;
    M: DWORD;
    K: Byte;
    Avail: DWORD;

  Begin
  For i := 0 To CacheSize - 1 Do
    If (CacheFd[i] = Fd) And (CacheKind[i] <> KindUnknown) Then
      Begin
      KindOf := CacheKind[i];
      Exit;
      End;
  L := SizeOf(T);
  If getsockopt(TSocket(HandleOf(Fd)), SOL_SOCKET, SO_TYPE, @T, L) = 0 Then
    K := KindSocket
  Else If GetFileType(HandleOf(Fd)) = FILE_TYPE_PIPE Then
    Begin
    Avail := 0;
    If PeekNamedPipe(HandleOf(Fd), Nil, 0, Nil, @Avail, Nil) Then
      K := KindPipe
    Else
      Case GetLastError Of
        ERROR_BROKEN_PIPE, ERROR_NO_DATA, ERROR_PIPE_NOT_CONNECTED, ERROR_ACCESS_DENIED: K := KindPipe;   { a pipe (the write end gives "access denied") }
        Else K := KindOpaque;
        End;
    End
  Else If (GetFileType(HandleOf(Fd)) = FILE_TYPE_CHAR) And GetConsoleMode(HandleOf(Fd), M) Then
    K := KindConsole
  Else
    K := KindFile;
  CacheFd[CacheNext] := Fd;
  CacheKind[CacheNext] := K;
  CacheNext := (CacheNext + 1) Mod CacheSize;
  KindOf := K;
  End;


Procedure Forget(Fd: LongInt);
  Var
    i: Integer;

  Begin
  For i := 0 To CacheSize - 1 Do
    If CacheFd[i] = Fd Then
      CacheKind[i] := KindUnknown;
  End;


Function OvIO(H: THandle; Buf: Pointer; Len: DWORD; Write: Boolean; Var N: DWORD): Boolean;
  { one read or write on a handle that may have been opened for overlapped I/O (a socket handed down is): the call waits for it to be done }
  Var
    Ov: TOverlapped;

  Begin
  FillChar(Ov, SizeOf(Ov), 0);
  Ov.hEvent := CreateEvent(Nil, True, False, Nil);
  N := 0;
  If Write Then
    OvIO := WriteFile(H, Buf^, Len, N, @Ov)
  Else
    OvIO := ReadFile(H, Buf^, Len, N, @Ov);
  If (Not OvIO) And (GetLastError = ERROR_IO_PENDING) Then
    OvIO := GetOverlappedResult(H, Ov, N, True);
  CloseHandle(Ov.hEvent);
  End;


Function OpqReader(P: Pointer): PtrInt;
  Var
    O: POpq;
    Tmp: Array[0..4095] Of Byte;
    N: DWORD;
    K, Room, i: LongInt;

  Begin
  O := POpq(P);
  While True Do
    Begin
    N := 0;
    If (Not OvIO(O^.H, @Tmp, SizeOf(Tmp), False, N)) Or (N = 0) Then
      Begin
      EnterCriticalSection(O^.Lock);
      O^.Eof := True;
      SetEvent(O^.Ev);
      LeaveCriticalSection(O^.Lock);
      Break;
      End;
    K := 0;
    While K < LongInt(N) Do
      Begin
      EnterCriticalSection(O^.Lock);
      Room := OpqSize - O^.Count;
      If Room > LongInt(N) - K Then
        Room := LongInt(N) - K;
      For i := 0 To Room - 1 Do
        O^.Buf[(O^.Head + O^.Count + i) Mod OpqSize] := Tmp[K + i];
      Inc(O^.Count, Room);
      Inc(K, Room);
      If Room > 0 Then
        SetEvent(O^.Ev);
      LeaveCriticalSection(O^.Lock);
      If Room = 0 Then
        Sleep(5);                                { the buffer is full: the reader has to catch up }
      End;
    End;
  Result := 0;
  End;


Function OpqFor(Fd: LongInt): POpq;
  Var
    i: Integer;

  Begin
  For i := 0 To MaxOpq - 1 Do
    If (Opq[i] <> Nil) And (Opq[i]^.Fd = Fd) Then
      Begin
      OpqFor := Opq[i];
      Exit;
      End;
  OpqFor := Nil;
  For i := 0 To MaxOpq - 1 Do
    If Opq[i] = Nil Then
      Begin
      New(Opq[i]);
      FillChar(Opq[i]^, SizeOf(TOpq), 0);
      Opq[i]^.Fd := Fd;
      Opq[i]^.H := HandleOf(Fd);
      InitializeCriticalSection(Opq[i]^.Lock);
      Opq[i]^.Ev := CreateEvent(Nil, True, False, Nil);
      BeginThread(@OpqReader, Opq[i], Opq[i]^.Thr);
      OpqFor := Opq[i];
      Exit;
      End;
  End;


Function OpqRead(Fd: LongInt; Buf: Pointer; Len: LongInt): LongInt;
  Var
    O: POpq;
    N, i: LongInt;

  Begin
  O := OpqFor(Fd);
  If O = Nil Then
    Begin
    OpqRead := -1;                               { too many of them }
    Exit;
    End;
  While True Do
    Begin
    EnterCriticalSection(O^.Lock);
    If O^.Count > 0 Then
      Begin
      N := O^.Count;
      If N > Len Then
        N := Len;
      For i := 0 To N - 1 Do
        PByte(Buf)[i] := O^.Buf[(O^.Head + i) Mod OpqSize];
      O^.Head := (O^.Head + N) Mod OpqSize;
      Dec(O^.Count, N);
      If (O^.Count = 0) And (Not O^.Eof) Then
        ResetEvent(O^.Ev);
      LeaveCriticalSection(O^.Lock);
      OpqRead := N;
      Exit;
      End;
    If O^.Eof Then
      Begin
      LeaveCriticalSection(O^.Lock);
      OpqRead := 0;
      Exit;
      End;
    LeaveCriticalSection(O^.Lock);
    WaitForSingleObject(O^.Ev, INFINITE);
    End;
  End;


Function OpqWait(Fd: LongInt; TimeoutMs: LongInt): Boolean;
  Var
    O: POpq;
    T: DWORD;

  Begin
  O := OpqFor(Fd);
  If O = Nil Then
    Begin
    OpqWait := True;
    Exit;
    End;
  If TimeoutMs < 0 Then
    T := INFINITE
  Else
    T := TimeoutMs;
  OpqWait := WaitForSingleObject(O^.Ev, T) = WAIT_OBJECT_0;
  End;


Procedure OpqForget(Fd: LongInt);
  Var
    i: Integer;

  Begin
  For i := 0 To MaxOpq - 1 Do
    If (Opq[i] <> Nil) And (Opq[i]^.Fd = Fd) Then
      Opq[i] := Nil;                             { the record stays (its thread may still be in ReadFile until the handle is closed) }
  End;


Function fdRead(Fd: LongInt; Buf: Pointer; Len: LongInt): LongInt;
  Var
    N: DWORD;
    R: LongInt;

  Begin
  Case KindOf(Fd) Of
    KindSocket:
      Begin
      R := recv(TSocket(HandleOf(Fd)), Buf^, Len, 0);
      If R < 0 Then
        Begin
        If WSAGetLastError = WSAEWOULDBLOCK Then
          R := -2
        Else
          R := -1;
        End;
      fdRead := R;
      End;
    KindOpaque: fdRead := OpqRead(Fd, Buf, Len);
    Else
      Begin
      N := 0;
      If ReadFile(HandleOf(Fd), Buf^, Len, N, Nil) Then
        fdRead := N                       { 0: end of file }
      Else If GetLastError = ERROR_BROKEN_PIPE Then
        fdRead := 0
      Else
        fdRead := -1;
      End;
    End;
  End;


Function fdWrite(Fd: LongInt; Buf: Pointer; Len: LongInt): LongInt;
  Var
    N: DWORD;
    R: LongInt;

  Begin
  Case KindOf(Fd) Of
    KindSocket:
      Begin
      R := send(TSocket(HandleOf(Fd)), Buf^, Len, 0);
      If R < 0 Then
        Begin
        If WSAGetLastError = WSAEWOULDBLOCK Then
          R := -2
        Else
          R := -1;
        End;
      fdWrite := R;
      End;
    KindOpaque:
      Begin
      If OvIO(HandleOf(Fd), Buf, Len, True, N) Then
        fdWrite := N
      Else
        fdWrite := -1;
      End;
    Else
      Begin
      N := 0;
      If WriteFile(HandleOf(Fd), Buf^, Len, N, Nil) Then
        fdWrite := N
      Else
        fdWrite := -1;
      End;
    End;
  End;


Function ConsoleReady(H: THandle): Boolean;
  { a key press with a character is waiting (other input events are thrown away) }
  Var
    N, Got, i: DWORD;
    Rec: Array[0..31] Of TInputRecord;

  Begin
  ConsoleReady := False;
  While True Do
    Begin
    N := 0;
    If (Not GetNumberOfConsoleInputEvents(H, N)) Or (N = 0) Then
      Exit;
    Got := 0;
    If Not PeekConsoleInputW(H, Rec[0], 32, Got) Then
      Exit;
    For i := 0 To Got - 1 Do
      If (Rec[i].EventType = KEY_EVENT) And Rec[i].Event.KeyEvent.bKeyDown And (Rec[i].Event.KeyEvent.UnicodeChar <> #0) Then
        Begin
        ConsoleReady := True;
        Exit;
        End;
    ReadConsoleInputW(H, Rec[0], Got, Got);       { nothing usable in the first events: drop them and look further }
    End;
  End;


Function fdWait(Fd: LongInt; TimeoutMs: LongInt): Boolean;
  Var
    Rd, Ex: TFDSet;
    TV: TTimeVal;
    P: PTimeVal;
    Avail: DWORD;
    T0: QWord;
    H: THandle;

  Begin
  fdWait := False;
  Case KindOf(Fd) Of
    KindSocket:
      Begin
      FD_ZERO(Rd);
      FD_ZERO(Ex);
      FD_SET(TSocket(HandleOf(Fd)), Rd);
      FD_SET(TSocket(HandleOf(Fd)), Ex);
      If TimeoutMs < 0 Then
        P := Nil
      Else
        Begin
        TV.tv_sec := TimeoutMs Div 1000;
        TV.tv_usec := (TimeoutMs Mod 1000) * 1000;
        P := @TV;
        End;
      fdWait := select(0, @Rd, Nil, @Ex, P) > 0;
      End;
    KindOpaque: fdWait := OpqWait(Fd, TimeoutMs);
    KindPipe:
      Begin
      H := HandleOf(Fd);
      T0 := GetTickCount64;
      Repeat
        Avail := 0;
        If Not PeekNamedPipe(H, Nil, 0, Nil, @Avail, Nil) Then
          Begin
          fdWait := True;                { broken: the read says it }
          Exit;
          End;
        If Avail > 0 Then
          Begin
          fdWait := True;
          Exit;
          End;
        If TimeoutMs = 0 Then
          Exit;
        Sleep(5);
      Until (TimeoutMs >= 0) And (GetTickCount64 - T0 >= QWord(TimeoutMs));
      End;
    KindConsole:
      Begin
      H := HandleOf(Fd);
      T0 := GetTickCount64;
      Repeat
        If ConsoleReady(H) Then
          Begin
          fdWait := True;
          Exit;
          End;
        If TimeoutMs = 0 Then
          Exit;
        WaitForSingleObject(H, 20);
      Until (TimeoutMs >= 0) And (GetTickCount64 - T0 >= QWord(TimeoutMs));
      End;
    Else
      fdWait := True;                    { a file: a read does not wait }
    End;
  End;


Function fdWaitAny(Const Fds: Array Of LongInt; Var Ready: Array Of Boolean; TimeoutMs: LongInt): LongInt;
  Var
    i: Integer;
    T0: QWord;

  Begin
  T0 := GetTickCount64;
  Repeat
    fdWaitAny := 0;
    For i := 0 To High(Fds) Do
      Begin
      Ready[i] := fdWait(Fds[i], 0);
      If Ready[i] Then
        Inc(fdWaitAny);
      End;
    If (fdWaitAny > 0) Or ((TimeoutMs >= 0) And (GetTickCount64 - T0 >= QWord(TimeoutMs))) Then
      Exit;
    Sleep(5);
  Until False;
  End;


Procedure fdClose(Fd: LongInt);
  Begin
  If KindOf(Fd) = KindSocket Then
    closesocket(TSocket(HandleOf(Fd)))
  Else
    Begin
    If KindOf(Fd) = KindOpaque Then
      OpqForget(Fd);
    CloseHandle(HandleOf(Fd));
    End;
  Forget(Fd);
  End;


Procedure fdShutdown(Fd: LongInt);
  Begin
  If KindOf(Fd) = KindSocket Then
    shutdown(TSocket(HandleOf(Fd)), 2);
  End;


Function fdSeek(Fd: LongInt; Pos: Int64; Whence: LongInt): Int64;
  Var
    NewPos: Int64;

  Begin
  NewPos := 0;
  If SetFilePointerEx(HandleOf(Fd), Pos, @NewPos, Whence) Then
    fdSeek := NewPos
  Else
    fdSeek := -1;
  End;


Function fdSetSize(Fd: LongInt; Size: Int64): Boolean;
  Var
    Cur: Int64;

  Begin
  fdSetSize := False;
  Cur := 0;
  If Not SetFilePointerEx(HandleOf(Fd), 0, @Cur, 1) Then
    Exit;
  If Not SetFilePointerEx(HandleOf(Fd), Size, Nil, 0) Then
    Exit;
  fdSetSize := SetEndOfFile(HandleOf(Fd));
  SetFilePointerEx(HandleOf(Fd), Cur, Nil, 0);
  End;


Function fdLock(Fd: LongInt; NoWait: Boolean): Boolean;
  Var
    O: TOverlapped;
    Fl: DWORD;

  Begin
  FillChar(O, SizeOf(O), 0);
  O.Offset := $FFFFFFFF;                 { one byte far beyond any end of file: the lock is a flag between the programs, readers are not stopped }
  O.OffsetHigh := $7FFFFFFF;
  Fl := LOCKFILE_EXCLUSIVE_LOCK;
  If NoWait Then
    Fl := Fl Or LOCKFILE_FAIL_IMMEDIATELY;
  fdLock := LockFileEx(HandleOf(Fd), Fl, 0, 1, 0, @O);
  End;


Procedure fdUnlock(Fd: LongInt);
  Var
    O: TOverlapped;

  Begin
  FillChar(O, SizeOf(O), 0);
  O.Offset := $FFFFFFFF;
  O.OffsetHigh := $7FFFFFFF;
  UnlockFileEx(HandleOf(Fd), 0, 1, 0, @O);
  End;


Function fdTtySize(Fd: LongInt; Var Cols, Rows: Word): Boolean;
  Var
    Info: TConsoleScreenBufferInfo;

  Begin
  fdTtySize := False;
  If GetConsoleScreenBufferInfo(GetStdHandle(STD_OUTPUT_HANDLE), Info) Then
    Begin
    Cols := Info.srWindow.Right - Info.srWindow.Left + 1;
    Rows := Info.srWindow.Bottom - Info.srWindow.Top + 1;
    If (Cols > 0) And (Rows > 0) Then
      fdTtySize := True;
    End;
  End;


Procedure fdIgnoreBrokenPipe;
  Begin
  End;


Function fdIsSocket(Fd: LongInt): Boolean;
  Begin
  fdIsSocket := (KindOf(Fd) = KindSocket) Or (KindOf(Fd) = KindOpaque);      { (an opaque handle is a connection handed down)}
  End;


Function fdIsTerminal(Fd: LongInt): Boolean;
  Var
    M: DWORD;

  Begin
  fdIsTerminal := (KindOf(Fd) = KindConsole) And GetConsoleMode(HandleOf(Fd), M);
  End;


Function fdTtyRaw(Fd: LongInt; Var Saved: TFdTty): Boolean;
  Const
    ENABLE_VIRTUAL_TERMINAL_INPUT = $0200;
    ENABLE_VIRTUAL_TERMINAL_PROCESSING = $0004;
    DISABLE_NEWLINE_AUTO_RETURN = $0008;
  Var
    S: TTtySave;
    HIn, HOut: THandle;

  Begin
  fdTtyRaw := False;
  FillChar(S, SizeOf(S), 0);
  HIn := GetStdHandle(STD_INPUT_HANDLE);
  HOut := GetStdHandle(STD_OUTPUT_HANDLE);
  If Not GetConsoleMode(HIn, S.InMode) Then
    Exit;
  GetConsoleMode(HOut, S.OutMode);
  S.OutCP := GetConsoleOutputCP;
  S.Valid := True;
  Move(S, Saved.Data, SizeOf(S));
  { keys come as the ANSI sequences a terminal sends; no echo, no line editing, no Ctrl-C handling }
  If Not SetConsoleMode(HIn, ENABLE_VIRTUAL_TERMINAL_INPUT) Then
    Exit;
  SetConsoleMode(HOut, ENABLE_PROCESSED_OUTPUT Or ENABLE_VIRTUAL_TERMINAL_PROCESSING Or DISABLE_NEWLINE_AUTO_RETURN);
  SetConsoleOutputCP(437);
  fdTtyRaw := True;
  End;


Procedure fdTtyRestore(Fd: LongInt; Var Saved: TFdTty);
  Var
    S: TTtySave;

  Begin
  Move(Saved.Data, S, SizeOf(S));
  If Not S.Valid Then
    Exit;
  SetConsoleMode(GetStdHandle(STD_INPUT_HANDLE), S.InMode);
  SetConsoleMode(GetStdHandle(STD_OUTPUT_HANDLE), S.OutMode);
  SetConsoleOutputCP(S.OutCP);
  End;

Var
  WSD: TWSAData;

Initialization
  WSAStartup($202, WSD);                 { the sockets must be known to Winsock before KindOf asks }
  FillChar(CacheFd, SizeOf(CacheFd), $FF);
  FillChar(CacheKind, SizeOf(CacheKind), 0);

{$ENDIF}

End.

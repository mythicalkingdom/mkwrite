{ SPDX-License-Identifier: GPL-3.0-or-later }
Unit MKSock;
{ MKSock - the socket calls of MK that differ between Linux and Windows, in one place.

  The units that talk over a socket (MKNet, MKTls, MKHttp, MKFtp, MKSnoop, MKHostW, MKApiData) call these routines for the parts that are not the
  same on both: closing, waiting, non-blocking mode, time-outs, sending without a SIGPIPE, errors, the Unix-domain sockets of the node and mailer
  controls, and the name resolver.  The rest (fpSocket, fpBind, fpConnect, fpListen, fpGetPeerName, ...) the Sockets unit has on both.

  A socket is a LongInt, as a file descriptor is on Linux; a Windows socket handle is a small number that fits in it.  -1 is "no socket".
  Linux is the primary platform: its bodies are the calls the units made before, unchanged. }

{$MODE OBJFPC}
{$H-}

Interface

Uses ctypes;

Const
  { values that differ }
  {$IFDEF UNIX}
  skAF_INET6       = 10;
  skIPV6_V6ONLY    = 26;
  skEInProgress    = 115;         { ESysEINPROGRESS }
  skEConnRefused   = 111;
  skEAfNoSupport   = 97;
  skEProtoNoSupp   = 93;
  {$ELSE}
  skAF_INET6       = 23;
  skIPV6_V6ONLY    = 27;
  skEInProgress    = 10035;       { WSAEWOULDBLOCK: what a non-blocking connect reports }
  skEConnRefused   = 10061;
  skEAfNoSupport   = 10047;
  skEProtoNoSupp   = 10043;
  {$ENDIF}
  skIPPROTO_IPV6   = 41;
  skAI_NUMERICHOST = 4;

Type
  PSkAddrInfo = ^TSkAddrInfo;
  TSkAddrInfo = Record
    ai_flags, ai_family, ai_socktype, ai_protocol: cint;
    {$IFDEF UNIX}
    ai_addrlen: cuint;                 { glibc and musl order }
    ai_addr: Pointer;
    ai_canonname: PChar;
    {$ELSE}
    ai_addrlen: PtrUInt;               { Windows: size_t, the name before the address }
    ai_canonname: PChar;
    ai_addr: Pointer;
    {$ENDIF}
    ai_next: PSkAddrInfo;
    End;

Function  skLastError: LongInt;
  { the error of the last socket call that failed (errno on Linux, WSAGetLastError on Windows) }

Function  skWouldBlock: Boolean;
  { the last failed call only had nothing to give yet (a non-blocking socket): EAGAIN / WSAEWOULDBLOCK }

Procedure skClose(Fd: LongInt);
Procedure skSetNonBlock(Fd: LongInt; NonBlocking: Boolean);
Procedure skSetTimeouts(Fd: LongInt; RecvMs, SendMs: LongInt);
  { a read or a write that waits longer fails; 0 takes the time-out away }

Function  skWait(Fd: LongInt; ForWrite: Boolean; TimeoutMs: LongInt): Boolean;
  { True when the socket can be read (or written) without waiting, or has an error or has been closed by the other end; False on time-out }

Function  skSend(Fd: LongInt; Buf: Pointer; Len: LongInt): LongInt;
  { send, and a closed connection is an error result, not a signal; the number of bytes sent, or < 0 }

Function  skRecv(Fd: LongInt; Buf: Pointer; Len: LongInt): LongInt;
  { the number of bytes, 0 when the other end closed, < 0 on error }
Function  skPeek(Fd: LongInt; Buf: Pointer; Len: LongInt): LongInt;
  { like skRecv, but the bytes stay to be read }
Function  skWaitAny(Const Fds: Array Of LongInt; Var Ready: Array Of Boolean; TimeoutMs: LongInt): LongInt;
  { waits until one of the sockets has something to read (a listening socket: a connection to accept); Ready[i] says which; the number ready, 0 on time-out, -1 on an error }

{ Unix-domain sockets (the control sockets of the nodes and of the mailer) }
Function  skUnixConnect(Const Path: String): LongInt;
  { connected, or -1 }

Function  skUnixListen(Const Path: String; Backlog: LongInt): LongInt;
  { removes a file left behind, binds (readable by the owner only on Linux), non-blocking, listening; or -1 }

Function  skAccept(ListenFd: LongInt): LongInt;
  { the next waiting connection, made non-blocking; -1 when there is none }

{ the name resolver and the text forms of the addresses }
Function  skGetAddrInfo(Const Host, Service: String; Hints: PSkAddrInfo; Var Res: PSkAddrInfo): LongInt;
Procedure skFreeAddrInfo(Res: PSkAddrInfo);
Function  skInetPton(Family: LongInt; Const Src: String; Dst: Pointer): LongInt;
Function  skInetNtop(Family: LongInt; Src: Pointer; Dst: PChar; Size: LongInt): PChar;

Implementation

Uses SysUtils, Sockets, MKFile
  {$IFDEF UNIX}, BaseUnix{$ELSE}, WinSock2{$ENDIF};

Type
  TSkUnixAddr = Packed Record
    family: Word;
    path: Array[0..107] Of Char;
    End;

{$IFDEF UNIX}

Function skLastError: LongInt;
  Begin
  skLastError := fpGetErrno;
  End;


Function skWouldBlock: Boolean;
  Begin
  skWouldBlock := (fpGetErrno = ESysEAGAIN) Or (fpGetErrno = ESysEINTR);
  End;


Procedure skClose(Fd: LongInt);
  Begin
  fpClose(Fd);
  End;


Procedure skSetNonBlock(Fd: LongInt; NonBlocking: Boolean);
  Var
    Flags: cint;

  Begin
  Flags := fpFcntl(Fd, F_GETFL);
  If NonBlocking Then
    fpFcntl(Fd, F_SETFL, Flags Or O_NONBLOCK)
  Else
    fpFcntl(Fd, F_SETFL, Flags And Not O_NONBLOCK);
  End;


Procedure skSetTimeouts(Fd: LongInt; RecvMs, SendMs: LongInt);
  Var
    TV: TTimeVal;

  Begin
  TV.tv_sec := RecvMs Div 1000;
  TV.tv_usec := (RecvMs Mod 1000) * 1000;
  fpSetSockOpt(Fd, SOL_SOCKET, SO_RCVTIMEO, @TV, SizeOf(TV));
  TV.tv_sec := SendMs Div 1000;
  TV.tv_usec := (SendMs Mod 1000) * 1000;
  fpSetSockOpt(Fd, SOL_SOCKET, SO_SNDTIMEO, @TV, SizeOf(TV));
  End;


Function skWait(Fd: LongInt; ForWrite: Boolean; TimeoutMs: LongInt): Boolean;
  Var
    P: TPollFd;

  Begin
  P.fd := Fd;
  If ForWrite Then
    P.events := POLLOUT
  Else
    P.events := POLLIN;
  P.revents := 0;
  skWait := fpPoll(@P, 1, TimeoutMs) > 0;
  End;


Function skSend(Fd: LongInt; Buf: Pointer; Len: LongInt): LongInt;
  Begin
  skSend := fpSend(Fd, Buf, Len, MSG_NOSIGNAL);
  End;


Function skRecv(Fd: LongInt; Buf: Pointer; Len: LongInt): LongInt;
  Begin
  skRecv := fpRecv(Fd, Buf, Len, 0);
  End;


Function skPeek(Fd: LongInt; Buf: Pointer; Len: LongInt): LongInt;
  Begin
  skPeek := fpRecv(Fd, Buf, Len, MSG_PEEK);
  End;


Function skWaitAny(Const Fds: Array Of LongInt; Var Ready: Array Of Boolean; TimeoutMs: LongInt): LongInt;
  Var
    P: Array Of TPollFd;
    i: Integer;

  Begin
  SetLength(P, Length(Fds));
  For i := 0 To High(Fds) Do
    Begin
    P[i].fd := Fds[i];
    P[i].events := POLLIN;
    P[i].revents := 0;
    End;
  skWaitAny := fpPoll(@P[0], Length(P), TimeoutMs);
  For i := 0 To High(Fds) Do
    Ready[i] := (skWaitAny > 0) And ((P[i].revents And POLLIN) <> 0);
  End;


Function skUnixConnect(Const Path: String): LongInt;
  Var
    S: LongInt;
    A: TSkUnixAddr;

  Begin
  skUnixConnect := -1;
  If (Path = '') Or (Length(Path) > 100) Then
    Exit;
  S := fpSocket(AF_UNIX, SOCK_STREAM, 0);
  If S < 0 Then
    Exit;
  FillChar(A, SizeOf(A), 0);
  A.family := AF_UNIX;
  Move(Path[1], A.path, Length(Path));
  If fpConnect(S, @A, SizeOf(A)) <> 0 Then
    Begin
    fpClose(S);
    Exit;
    End;
  skUnixConnect := S;
  End;


Function skUnixListen(Const Path: String; Backlog: LongInt): LongInt;
  Var
    S: LongInt;
    A: TSkUnixAddr;
    OldMask: TMode;

  Begin
  skUnixListen := -1;
  If (Path = '') Or (Length(Path) > 100) Then
    Exit;
  S := fpSocket(AF_UNIX, SOCK_STREAM, 0);
  If S < 0 Then
    Exit;
  FillChar(A, SizeOf(A), 0);
  A.family := AF_UNIX;
  Move(Path[1], A.path, Length(Path));
  mfFpUnlink(Path);                      {left behind by a node that died}
  OldMask := fpUmask($7F);
  If fpBind(S, @A, SizeOf(A)) <> 0 Then
    Begin
    fpUmask(OldMask);
    fpClose(S);
    Exit;
    End;
  fpUmask(OldMask);
  mfFpChmod(Path, $180);
  fpFcntl(S, F_SetFl, fpFcntl(S, F_GetFl) Or O_NONBLOCK);
  If fpListen(S, Backlog) <> 0 Then
    Begin
    fpClose(S);
    mfFpUnlink(Path);
    Exit;
    End;
  skUnixListen := S;
  End;


Function skAccept(ListenFd: LongInt): LongInt;
  Var
    C: LongInt;

  Begin
  C := fpAccept(ListenFd, Nil, Nil);
  If C >= 0 Then
    fpFcntl(C, F_SetFl, fpFcntl(C, F_GetFl) Or O_NONBLOCK);
  skAccept := C;
  End;


Function getaddrinfo(node, service: PChar; hints: PSkAddrInfo; Var res: PSkAddrInfo): cint; cdecl; external 'c' name 'getaddrinfo';
Procedure freeaddrinfo(res: PSkAddrInfo); cdecl; external 'c' name 'freeaddrinfo';
Function inet_pton(af: cint; src: PChar; dst: Pointer): cint; cdecl; external 'c' name 'inet_pton';
Function inet_ntop(af: cint; src: Pointer; dst: PChar; size: cuint): PChar; cdecl; external 'c' name 'inet_ntop';

{$ELSE}  { Windows }

Function getaddrinfo(node, service: PChar; hints: PSkAddrInfo; Var res: PSkAddrInfo): cint; stdcall; external 'ws2_32' name 'getaddrinfo';
Procedure freeaddrinfo(res: PSkAddrInfo); stdcall; external 'ws2_32' name 'freeaddrinfo';
Function inet_pton(af: cint; src: PChar; dst: Pointer): cint; stdcall; external 'ws2_32' name 'inet_pton';
Function inet_ntop(af: cint; src: Pointer; dst: PChar; size: PtrUInt): PChar; stdcall; external 'ws2_32' name 'inet_ntop';


Function skLastError: LongInt;
  Begin
  skLastError := WSAGetLastError;
  End;


Function skWouldBlock: Boolean;
  Begin
  skWouldBlock := WSAGetLastError = WSAEWOULDBLOCK;
  End;


Procedure skClose(Fd: LongInt);
  Begin
  closesocket(TSocket(Fd));
  End;


Procedure skSetNonBlock(Fd: LongInt; NonBlocking: Boolean);
  Var
    Mode: u_long;

  Begin
  If NonBlocking Then
    Mode := 1
  Else
    Mode := 0;
  ioctlsocket(TSocket(Fd), LongInt(Cardinal(FIONBIO)), Mode);
  End;


Procedure skSetTimeouts(Fd: LongInt; RecvMs, SendMs: LongInt);
  Var
    T: DWORD;

  Begin
  T := RecvMs;                           { Windows takes milliseconds, as a DWORD }
  setsockopt(TSocket(Fd), SOL_SOCKET, SO_RCVTIMEO, @T, SizeOf(T));
  T := SendMs;
  setsockopt(TSocket(Fd), SOL_SOCKET, SO_SNDTIMEO, @T, SizeOf(T));
  End;


Function skWait(Fd: LongInt; ForWrite: Boolean; TimeoutMs: LongInt): Boolean;
  Var
    Rd, Wr, Ex: TFDSet;
    TV: TTimeVal;
    P: PTimeVal;
    R: LongInt;

  Begin
  FD_ZERO(Rd);
  FD_ZERO(Wr);
  FD_ZERO(Ex);
  If ForWrite Then
    Begin
    FD_SET(TSocket(Fd), Wr);
    FD_SET(TSocket(Fd), Ex);             { a connect that failed shows here }
    End
  Else
    FD_SET(TSocket(Fd), Rd);
  If TimeoutMs < 0 Then
    P := Nil
  Else
    Begin
    TV.tv_sec := TimeoutMs Div 1000;
    TV.tv_usec := (TimeoutMs Mod 1000) * 1000;
    P := @TV;
    End;
  R := select(0, @Rd, @Wr, @Ex, P);
  skWait := R > 0;
  End;


Function skSend(Fd: LongInt; Buf: Pointer; Len: LongInt): LongInt;
  Begin
  skSend := send(TSocket(Fd), Buf^, Len, 0);
  End;


Function skRecv(Fd: LongInt; Buf: Pointer; Len: LongInt): LongInt;
  Begin
  skRecv := recv(TSocket(Fd), Buf^, Len, 0);
  End;


Function skPeek(Fd: LongInt; Buf: Pointer; Len: LongInt): LongInt;
  Begin
  skPeek := recv(TSocket(Fd), Buf^, Len, MSG_PEEK);
  End;


Function skWaitAny(Const Fds: Array Of LongInt; Var Ready: Array Of Boolean; TimeoutMs: LongInt): LongInt;
  Var
    Rd: TFDSet;
    TV: TTimeVal;
    P: PTimeVal;
    i: Integer;

  Begin
  FD_ZERO(Rd);
  For i := 0 To High(Fds) Do
    If Fds[i] >= 0 Then
      FD_SET(TSocket(Fds[i]), Rd);          { select takes at most 64 sockets: a BBS has a handful of ports }
  If TimeoutMs < 0 Then
    P := Nil
  Else
    Begin
    TV.tv_sec := TimeoutMs Div 1000;
    TV.tv_usec := (TimeoutMs Mod 1000) * 1000;
    P := @TV;
    End;
  skWaitAny := select(0, @Rd, Nil, Nil, P);
  For i := 0 To High(Fds) Do
    Ready[i] := (skWaitAny > 0) And (Fds[i] >= 0) And (FD_ISSET(TSocket(Fds[i]), Rd));
  End;


Function skUnixConnect(Const Path: String): LongInt;
  Var
    S: TSocket;
    A: TSkUnixAddr;

  Begin
  skUnixConnect := -1;
  If (Path = '') Or (Length(Path) > 100) Then
    Exit;
  S := socket(1, SOCK_STREAM, 0);        { AF_UNIX: Windows 10 and later }
  If S = INVALID_SOCKET Then
    Exit;
  FillChar(A, SizeOf(A), 0);
  A.family := 1;
  Move(Path[1], A.path, Length(Path));
  If connect(S, PSockAddr(@A), SizeOf(A)) <> 0 Then
    Begin
    closesocket(S);
    Exit;
    End;
  skUnixConnect := LongInt(S);
  End;


Function skUnixListen(Const Path: String; Backlog: LongInt): LongInt;
  Var
    S: TSocket;
    A: TSkUnixAddr;

  Begin
  skUnixListen := -1;
  If (Path = '') Or (Length(Path) > 100) Then
    Exit;
  S := socket(1, SOCK_STREAM, 0);
  If S = INVALID_SOCKET Then
    Exit;
  FillChar(A, SizeOf(A), 0);
  A.family := 1;
  Move(Path[1], A.path, Length(Path));
  mfFpUnlink(Path);
  If bind(S, PSockAddr(@A), SizeOf(A)) <> 0 Then
    Begin
    closesocket(S);
    Exit;
    End;
  skSetNonBlock(LongInt(S), True);
  If listen(S, Backlog) <> 0 Then
    Begin
    closesocket(S);
    mfFpUnlink(Path);
    Exit;
    End;
  skUnixListen := LongInt(S);
  End;


Function skAccept(ListenFd: LongInt): LongInt;
  Var
    C: TSocket;

  Begin
  skAccept := -1;
  C := accept(TSocket(ListenFd), Nil, Nil);
  If C = INVALID_SOCKET Then
    Exit;
  skSetNonBlock(LongInt(C), True);
  skAccept := LongInt(C);
  End;

{$ENDIF}


Function skGetAddrInfo(Const Host, Service: String; Hints: PSkAddrInfo; Var Res: PSkAddrInfo): LongInt;
  Begin
  skGetAddrInfo := getaddrinfo(PChar(AnsiString(Host)), PChar(AnsiString(Service)), Hints, Res);
  End;


Procedure skFreeAddrInfo(Res: PSkAddrInfo);
  Begin
  freeaddrinfo(Res);
  End;


Function skInetPton(Family: LongInt; Const Src: String; Dst: Pointer): LongInt;
  Begin
  skInetPton := inet_pton(Family, PChar(AnsiString(Src)), Dst);
  End;


Function skInetNtop(Family: LongInt; Src: Pointer; Dst: PChar; Size: LongInt): PChar;
  Begin
  skInetNtop := inet_ntop(Family, Src, Dst, Size);
  End;


End.

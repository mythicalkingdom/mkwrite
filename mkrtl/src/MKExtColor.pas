{ SPDX-License-Identifier: GPL-3.0-or-later }
Unit MKExtColor;   {256 colour and truecolour ANSI (ESC[38;5;nm, ESC[38;2;r;g;bm) for callers whose terminal may not have them; iCE (ESC[?33h)}

{$I MKB.Def}

{
     Art for a modern terminal can use 256 colours (SGR 38;5;n and 48;5;n) or 24 bit colours (38;2;r;g;b and 48;2;r;g;b, also written with colons).
     What a caller's terminal can show is TermColors(terminal type): 0 = 16 colours, 1 = 256, 2 = 24 bit.  ExtSgrFilter watches the text that goes out and
     writes the colour sequences for what the caller has: a colour the terminal has not is the nearest of those it has (16 colours as SGR 30-37, 90-97, 40-47, 100-107).
     It also notes ESC[?33h / ESC[?33l (iCE colours: the blink bit is a bright background) so that the BBS can switch it off again at the end of a screen,
     and for a SyncTERM caller it puts ESC[=2M before ANSI music (ESC[M with no parameter), which SyncTERM otherwise takes for Delete Line.  (The page cterm.html of SyncTERM
     says 24 bit and 256 colour are there: SGR 38 / 48 with 5;n or 2;r;g;b.)
}

Interface

Function TermColors(Term: String): Byte;                       {0 = 16 colours (also: unknown), 1 = 256 colours, 2 = 24 bit colours}
Function Nearest16(R, G, B: Byte): Byte;                       {0..15 (ANSI order: 0 black, 1 red, 2 green, 3 brown, 4 blue, 5 magenta, 6 cyan, 7 light gray, 8..15 bright)}
Procedure Index256Rgb(N: Byte; Var R, G, B: Byte);
Function RgbTo256(R, G, B: Byte): Byte;

Type
  ExtSgrFilter = Object
    Depth: Byte;                       {what the caller has (TermColors)}
    Ice: Boolean;                      {ESC[?33h was the last of the two}
    Syncterm: Boolean;                 {the caller's terminal is SyncTERM: ANSI music (ESC[M) needs ESC[=2M first}
    Music: Boolean;                    {ESC[=2M was sent: EndScreen sends ESC[=0M}
    State: Byte;                       {0 text, 1 after ESC, 2 inside ESC [ ...}
    Buf: String;                       {the sequence so far}
    Procedure Init(ADepth: Byte);
    Function  Idle(Ch: Char): Boolean; {Ch is a plain character, with nothing held: it can be sent as it is (do not Feed it)}
    Function  Feed(Ch: Char): String;  {what to send now for Ch: '' while a sequence is held}
    Function  Flush: String;           {what is held, as it is}
    End;


Implementation

Uses MKString;

Const
  Vga: Array[0..15, 0..2] Of Byte = (
    {the bright colours are the pure ones: 255,0,0 is a bright red, 170,0,0 a red}
    (0, 0, 0), (170, 0, 0), (0, 170, 0), (170, 85, 0), (0, 0, 170), (170, 0, 170), (0, 170, 170), (170, 170, 170),
    (85, 85, 85), (255, 0, 0), (0, 255, 0), (255, 255, 0), (0, 0, 255), (255, 0, 255), (0, 255, 255), (255, 255, 255));
  Levels: Array[0..5] Of Byte = (0, 95, 135, 175, 215, 255);


Function Starts(Const S, P: String): Boolean;
  Begin
  Starts := Copy(S, 1, Length(P)) = P;
  End;


Function TermColors(Term: String): Byte;
  Var
    T: String;

  Begin
  T := Upper(Term);
  TermColors := 0;
  If (Pos('DIRECT', T) > 0) Or (Pos('TRUECOLOR', T) > 0) Or (Pos('24BIT', T) > 0) Or Starts(T, 'WEBSOCKET') Or Starts(T, 'KITTY') Or Starts(T, 'ALACRITTY') Or
     Starts(T, 'WEZTERM') Or Starts(T, 'FOOT') Or Starts(T, 'SYNCTERM') Then
    TermColors := 2
  Else If (Pos('256', T) > 0) Or Starts(T, 'XTERM.JS') Then
    TermColors := 1;
  End;


Function Dist(R, G, B, R2, G2, B2: Integer): LongInt;
  Begin
  Dist := LongInt(R - R2) * (R - R2) + LongInt(G - G2) * (G - G2) + LongInt(B - B2) * (B - B2);
  End;


Function Nearest16(R, G, B: Byte): Byte;
  Var
    i, Best: Byte;
    D, BestD: LongInt;

  Begin
  Best := 0;
  BestD := High(LongInt);
  For i := 0 To 15 Do
    Begin
    D := Dist(R, G, B, Vga[i, 0], Vga[i, 1], Vga[i, 2]);
    If D <= BestD Then
      Begin
      BestD := D;
      Best := i;
      End;
    End;
  Nearest16 := Best;
  End;


Procedure Index256Rgb(N: Byte; Var R, G, B: Byte);
  Begin
  If N < 16 Then
    Begin
    R := Vga[N, 0]; G := Vga[N, 1]; B := Vga[N, 2];
    End
  Else If N < 232 Then
    Begin
    R := Levels[(N - 16) Div 36];
    G := Levels[((N - 16) Div 6) Mod 6];
    B := Levels[(N - 16) Mod 6];
    End
  Else
    Begin
    R := 8 + 10 * (N - 232);
    G := R;
    B := R;
    End;
  End;


Function Level(V: Byte): Byte;           {the nearest of the six levels of the colour cube}
  Var
    i, Best: Byte;

  Begin
  Best := 0;
  For i := 1 To 5 Do
    If Abs(Integer(V) - Levels[i]) < Abs(Integer(V) - Levels[Best]) Then
      Best := i;
  Level := Best;
  End;


Function RgbTo256(R, G, B: Byte): Byte;
  Var
    Cube, Gray: Byte;
    GV: Integer;
    GrayIdx: Integer;
    R2, G2, B2, R3, G3, B3: Byte;

  Begin
  Cube := 16 + 36 * Level(R) + 6 * Level(G) + Level(B);
  GV := (Integer(R) + G + B) Div 3;
  GrayIdx := (GV - 8 + 5) Div 10;
  If GrayIdx < 0 Then GrayIdx := 0;
  If GrayIdx > 23 Then GrayIdx := 23;
  Gray := 232 + GrayIdx;
  Index256Rgb(Cube, R2, G2, B2);
  Index256Rgb(Gray, R3, G3, B3);
  If Dist(R, G, B, R3, G3, B3) < Dist(R, G, B, R2, G2, B2) Then
    RgbTo256 := Gray
  Else
    RgbTo256 := Cube;
  End;


Procedure ExtSgrFilter.Init(ADepth: Byte);
  Begin
  Depth := ADepth;
  Ice := False;
  Syncterm := False;
  Music := False;
  State := 0;
  Buf := '';
  End;


Function ExtSgrFilter.Idle(Ch: Char): Boolean;
  Begin
  Idle := (State = 0) And (Ch <> #27);
  End;


Function ExtSgrFilter.Flush: String;
  Begin
  Flush := Buf;
  Buf := '';
  State := 0;
  End;


Function Sgr16(Bg: Boolean; N: Byte): String;
  Begin
  If Bg Then
    If N < 8 Then Sgr16 := Long2Str(40 + N) Else Sgr16 := Long2Str(100 + N - 8)
  Else
    If N < 8 Then Sgr16 := Long2Str(30 + N) Else Sgr16 := Long2Str(90 + N - 8);
  End;


Function RewriteSgr(Const S: String; Depth: Byte): String;
  {S = ESC [ parameters m.  Depth 2: as it is.  Else every 38 / 48 colour (also written with colons) becomes what the caller has.}
  Var
    Val: Array[1..40] Of Integer;      {-1 = empty}
    Sep: Array[1..40] Of Char;         {the character before the parameter}
    N, i, P, K: Integer;
    Cur: Integer;
    Ch: Char;
    Bg: Boolean;
    R, G, B: Byte;
    Out: String;

  Function Get(j: Integer): Integer;
    Begin
    If (j >= 1) And (j <= N) And (Val[j] >= 0) Then Get := Val[j] Else Get := 0;
    End;

  Procedure Put(Const T: String);
    Begin
    If Out <> '' Then Out := Out + ';';
    Out := Out + T;
    End;

  Begin
  RewriteSgr := S;
  If Depth >= 2 Then
    Exit;
  N := 0;
  Cur := -1;
  Sep[1] := ';';
  For P := 3 To Length(S) - 1 Do
    Begin
    Ch := S[P];
    If Ch In ['0'..'9'] Then
      Begin
      If Cur < 0 Then Cur := 0;
      If Cur < 10000 Then Cur := Cur * 10 + Ord(Ch) - 48;
      End
    Else If Ch In [';', ':'] Then
      Begin
      If N >= 39 Then Exit;
      Inc(N);
      Val[N] := Cur;
      Cur := -1;
      Sep[N + 1] := Ch;
      End
    Else
      Exit;                            {a private or odd sequence: left alone}
    End;
  If N >= 39 Then Exit;
  Inc(N);
  Val[N] := Cur;
  Out := '';
  i := 1;
  While i <= N Do
    Begin
    If ((Val[i] = 38) Or (Val[i] = 48)) And (i < N) Then
      Begin
      Bg := Val[i] = 48;
      K := Get(i + 1);
      If (K = 5) And (i + 2 <= N) Then
        Begin
        Index256Rgb(Get(i + 2), R, G, B);
        If Depth = 0 Then
          Put(Sgr16(Bg, Nearest16(R, G, B)))
        Else
          Put(Long2Str(Val[i]) + ';5;' + Long2Str(Get(i + 2)));
        Inc(i, 3);
        End
      Else If K = 2 Then
        Begin
        P := i + 2;
        If (Sep[i + 2] = ':') And (N >= i + 5) Then
          Inc(P);                      {38:2:<colour space>:r:g:b}
        If P + 2 > N Then
          Exit;
        R := Get(P); G := Get(P + 1); B := Get(P + 2);
        If Depth = 0 Then
          Put(Sgr16(Bg, Nearest16(R, G, B)))
        Else
          Put(Long2Str(Val[i]) + ';5;' + Long2Str(RgbTo256(R, G, B)));
        i := P + 3;
        End
      Else
        Begin
        Put(Long2Str(Val[i]));
        Inc(i);
        End;
      End
    Else
      Begin
      If Val[i] < 0 Then Put('') Else Put(Long2Str(Val[i]));
      Inc(i);
      End;
    End;
  RewriteSgr := #27'[' + Out + 'm';
  End;


Function ExtSgrFilter.Feed(Ch: Char): String;
  Var
    S: String;

  Begin
  Feed := '';
  Case State Of
    0: If Ch = #27 Then
         Begin
         Buf := #27;
         State := 1;
         End
       Else
         Feed := Ch;
    1: If Ch = '[' Then
         Begin
         Buf := Buf + Ch;
         State := 2;
         End
       Else
         Begin
         Feed := Buf + Ch;
         Buf := '';
         State := 0;
         End;
    Else
      If (Ch In [#32..#63]) And (Length(Buf) < 70) Then
        Buf := Buf + Ch                {parameters and intermediate bytes}
      Else If (Ch >= #64) And (Ch <= #126) And (Length(Buf) < 70) Then
        Begin
        S := Buf + Ch;
        If (Ch = 'M') And (S = #27'[M') And Syncterm Then
          Begin                        {SyncTERM plays ESC[M music in mode 2 only (ESC[=2M); in the other modes ESC[M is Delete Line}
          S := #27'[=2M' + S;
          Music := True;
          End
        Else If Ch = 'm' Then
          S := RewriteSgr(S, Depth)
        Else If (Ch = 'h') Or (Ch = 'l') Then
          If Copy(S, 1, 5) = #27'[?33' Then
            If Length(S) = 6 Then
              Ice := Ch = 'h';
        Buf := '';
        State := 0;
        Feed := S;
        End
      Else
        Begin                          {not a sequence}
        Feed := Buf + Ch;
        Buf := '';
        State := 0;
        End;
    End;
  End;


End.

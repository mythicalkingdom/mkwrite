{ SPDX-License-Identifier: GPL-3.0-or-later }
Unit MKSha256;       {SHA-256, HMAC-SHA-256 and PBKDF2-HMAC-SHA-256 (no other units: no files, no system calls)}

{$I MKB.Def}

{ Moved from MKPwd (which keeps the password hash block of the ExtUsers.Bbs record) so that the base units (the HTTP client) can use it. }

Interface

Type
  Sha256Digest = Array[0..31] Of Byte;

Type
  Sha256Ctx = Record
    H: Array[0..7] Of LongWord;
    Buf: Array[0..63] Of Byte;
    BufLen: LongInt;
    Total: LongInt;                      {bytes so far: the length is right up to 512 MB}
    End;

Procedure Sha256Init(Var C: Sha256Ctx);
Procedure Sha256Update(Var C: Sha256Ctx; Data: Pointer; N: LongInt);
Procedure Sha256Final(Var C: Sha256Ctx; Var Dig: Sha256Digest);
Procedure Sha256Buf(Data: Pointer; N: LongInt; Var Dig: Sha256Digest);
Procedure HmacSha256(Key: Pointer; KeyLen: LongInt; Msg: Pointer; MsgLen: LongInt; Var Dig: Sha256Digest);
Procedure Pbkdf2Sha256(Pwd: Pointer; PwdLen: LongInt; Salt: Pointer; SaltLen: LongInt; Iter: LongInt; Var Dig: Sha256Digest);

Implementation

Const
  K256: Array[0..63] Of LongWord = (
    $428a2f98, $71374491, $b5c0fbcf, $e9b5dba5, $3956c25b, $59f111f1, $923f82a4, $ab1c5ed5,
    $d807aa98, $12835b01, $243185be, $550c7dc3, $72be5d74, $80deb1fe, $9bdc06a7, $c19bf174,
    $e49b69c1, $efbe4786, $0fc19dc6, $240ca1cc, $2de92c6f, $4a7484aa, $5cb0a9dc, $76f988da,
    $983e5152, $a831c66d, $b00327c8, $bf597fc7, $c6e00bf3, $d5a79147, $06ca6351, $14292967,
    $27b70a85, $2e1b2138, $4d2c6dfc, $53380d13, $650a7354, $766a0abb, $81c2c92e, $92722c85,
    $a2bfe8a1, $a81a664b, $c24b8b70, $c76c51a3, $d192e819, $d6990624, $f40e3585, $106aa070,
    $19a4c116, $1e376c08, $2748774c, $34b0bcb5, $391c0cb3, $4ed8aa4a, $5b9cca4f, $682e6ff3,
    $748f82ee, $78a5636f, $84c87814, $8cc70208, $90befffa, $a4506ceb, $bef9a3f7, $c67178f2);

Type
  ByteArr = Array[0..65534] Of Byte;
  ByteArrPtr = ^ByteArr;


Function Ror(X: LongWord; N: Byte): LongWord;
  Begin
  Ror := (X Shr N) Or (X Shl (32 - N));
  End;


Procedure Sha256Init(Var C: Sha256Ctx);
  Begin
  C.H[0] := $6a09e667; C.H[1] := $bb67ae85; C.H[2] := $3c6ef372; C.H[3] := $a54ff53a;
  C.H[4] := $510e527f; C.H[5] := $9b05688c; C.H[6] := $1f83d9ab; C.H[7] := $5be0cd19;
  C.BufLen := 0;
  C.Total := 0;
  End;


Procedure Sha256Block(Var C: Sha256Ctx; Var Blk: Array Of Byte);
  Var
    W: Array[0..63] Of LongWord;
    A, B, Cc, D, E, F, G, H, T1, T2, S0, S1: LongWord;
    i: Word;

  Begin
  For i := 0 To 15 Do
    W[i] := (LongWord(Blk[i * 4]) Shl 24) Or (LongWord(Blk[i * 4 + 1]) Shl 16) Or
            (LongWord(Blk[i * 4 + 2]) Shl 8) Or LongWord(Blk[i * 4 + 3]);
  For i := 16 To 63 Do
    Begin
    S0 := Ror(W[i - 15], 7) Xor Ror(W[i - 15], 18) Xor (W[i - 15] Shr 3);
    S1 := Ror(W[i - 2], 17) Xor Ror(W[i - 2], 19) Xor (W[i - 2] Shr 10);
    W[i] := W[i - 16] + S0 + W[i - 7] + S1;
    End;
  A := C.H[0]; B := C.H[1]; Cc := C.H[2]; D := C.H[3];
  E := C.H[4]; F := C.H[5]; G := C.H[6]; H := C.H[7];
  For i := 0 To 63 Do
    Begin
    S1 := Ror(E, 6) Xor Ror(E, 11) Xor Ror(E, 25);
    T1 := H + S1 + ((E And F) Xor ((Not E) And G)) + K256[i] + W[i];
    S0 := Ror(A, 2) Xor Ror(A, 13) Xor Ror(A, 22);
    T2 := S0 + ((A And B) Xor (A And Cc) Xor (B And Cc));
    H := G; G := F; F := E; E := D + T1;
    D := Cc; Cc := B; B := A; A := T1 + T2;
    End;
  C.H[0] := C.H[0] + A; C.H[1] := C.H[1] + B; C.H[2] := C.H[2] + Cc; C.H[3] := C.H[3] + D;
  C.H[4] := C.H[4] + E; C.H[5] := C.H[5] + F; C.H[6] := C.H[6] + G; C.H[7] := C.H[7] + H;
  End;


Procedure Sha256Update(Var C: Sha256Ctx; Data: Pointer; N: LongInt);
  Var
    P: ByteArrPtr;
    i: LongInt;

  Begin
  P := ByteArrPtr(Data);
  Inc(C.Total, N);
  For i := 0 To N - 1 Do
    Begin
    C.Buf[C.BufLen] := P^[i];
    Inc(C.BufLen);
    If C.BufLen = 64 Then
      Begin
      Sha256Block(C, C.Buf);
      C.BufLen := 0;
      End;
    End;
  End;


Procedure Sha256Final(Var C: Sha256Ctx; Var Dig: Sha256Digest);
  Var
    Bits: LongInt;
    Pad: Byte;
    Len: Array[0..7] Of Byte;
    i: Word;

  Begin
  Bits := C.Total;
  Pad := $80;
  Sha256Update(C, @Pad, 1);
  Pad := 0;
  While C.BufLen <> 56 Do
    Sha256Update(C, @Pad, 1);
  FillChar(Len, 8, 0);
  {the bit count: 64 bits, big endian (the length is far below 2^29 bytes)}
  Len[4] := Byte((Bits Shr 21) And $FF);
  Len[5] := Byte((Bits Shr 13) And $FF);
  Len[6] := Byte((Bits Shr 5) And $FF);
  Len[7] := Byte((Bits Shl 3) And $FF);
  Len[3] := Byte((Bits Shr 29) And $FF);
  Sha256Update(C, @Len, 8);
  For i := 0 To 7 Do
    Begin
    Dig[i * 4] := Byte(C.H[i] Shr 24);
    Dig[i * 4 + 1] := Byte(C.H[i] Shr 16);
    Dig[i * 4 + 2] := Byte(C.H[i] Shr 8);
    Dig[i * 4 + 3] := Byte(C.H[i]);
    End;
  End;


Procedure Sha256Buf(Data: Pointer; N: LongInt; Var Dig: Sha256Digest);
  Var
    C: Sha256Ctx;

  Begin
  Sha256Init(C);
  Sha256Update(C, Data, N);
  Sha256Final(C, Dig);
  End;


Type
  HmacCtx = Record                       {the states after the key blocks: each HMAC starts from copies}
    Inner, Outer: Sha256Ctx;
    End;


Procedure HmacInit(Var M: HmacCtx; Key: Pointer; KeyLen: LongInt);
  Var
    K: Array[0..63] Of Byte;
    Pad: Array[0..63] Of Byte;
    D: Sha256Digest;
    i: Word;

  Begin
  FillChar(K, 64, 0);
  If KeyLen > 64 Then
    Begin
    Sha256Buf(Key, KeyLen, D);
    Move(D, K, 32);
    End
  Else If KeyLen > 0 Then
    Move(Key^, K, KeyLen);
  For i := 0 To 63 Do
    Pad[i] := K[i] Xor $36;
  Sha256Init(M.Inner);
  Sha256Update(M.Inner, @Pad, 64);
  For i := 0 To 63 Do
    Pad[i] := K[i] Xor $5c;
  Sha256Init(M.Outer);
  Sha256Update(M.Outer, @Pad, 64);
  FillChar(K, 64, 0);
  FillChar(Pad, 64, 0);
  End;


Procedure HmacRun(Var M: HmacCtx; Msg: Pointer; MsgLen: LongInt; Var Dig: Sha256Digest);
  Var
    I, O: Sha256Ctx;
    D: Sha256Digest;

  Begin
  I := M.Inner;
  Sha256Update(I, Msg, MsgLen);
  Sha256Final(I, D);
  O := M.Outer;
  Sha256Update(O, @D, 32);
  Sha256Final(O, Dig);
  End;


Procedure HmacSha256(Key: Pointer; KeyLen: LongInt; Msg: Pointer; MsgLen: LongInt; Var Dig: Sha256Digest);
  Var
    M: HmacCtx;

  Begin
  HmacInit(M, Key, KeyLen);
  HmacRun(M, Msg, MsgLen, Dig);
  End;


Procedure Pbkdf2Sha256(Pwd: Pointer; PwdLen: LongInt; Salt: Pointer; SaltLen: LongInt; Iter: LongInt; Var Dig: Sha256Digest);
  Var
    M: HmacCtx;
    S: Array[0..63] Of Byte;
    U, T: Sha256Digest;
    i: LongInt;
    j: Word;

  Begin
  FillChar(Dig, 32, 0);
  If (SaltLen < 0) Or (SaltLen > 60) Or (Iter < 1) Then
    Exit;
  HmacInit(M, Pwd, PwdLen);
  If SaltLen > 0 Then
    Move(Salt^, S, SaltLen);
  S[SaltLen] := 0; S[SaltLen + 1] := 0; S[SaltLen + 2] := 0; S[SaltLen + 3] := 1;   {INT(1): one block of 32 bytes}
  HmacRun(M, @S, SaltLen + 4, U);
  T := U;
  For i := 2 To Iter Do
    Begin
    HmacRun(M, @U, 32, U);
    For j := 0 To 31 Do
      T[j] := T[j] Xor U[j];
    End;
  Dig := T;
  FillChar(U, 32, 0);
  End;
End.

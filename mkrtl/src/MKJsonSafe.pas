{ SPDX-License-Identifier: GPL-3.0-or-later }
Unit MKJsonSafe;   {JSON text with every character outside ASCII written in a form that the JSON library of these programs keeps}

{$mode objfpc}{$H+}

{
     The JSON library (fpjson) turns text outside ASCII into ? in these programs, whether it came as a \uXXXX escape or as UTF-8, and mangles the UTF-8 after it.  JsonSafe writes each such character as \u0001 and the six hex digits
     of its code point (an escape of the control character 1 and plain digits, which are ASCII and survive); what the library gives back is then #1 and six digits, and CodePoints turns them back into UTF-8 or ToCp437 (MKApiAct)
     into the DOS character set.
}

Interface

Function JsonSafe(Const S: String): String;
  {the text of a JSON document (or any part of it) with the non-ASCII characters made safe}

Function CodePoints(Const S: String): String;
  {a string that came out of JsonSafe and the library (#1 and six hex digits for a character) as UTF-8}

Implementation

Uses SysUtils;


Function JsonSafe(Const S: String): String;
  Var
    i, k, n: Integer;
    U, Lo: Cardinal;
    C: Byte;
    Extra: Integer;

  Function Hex4At(p: Integer): Integer;
    Var
      j: Integer;
      V: Integer;

    Begin
    Result := -1;
    If p + 3 > Length(S) Then
      Exit;
    V := 0;
    For j := 0 To 3 Do
      Begin
      If Not (S[p + j] In ['0'..'9', 'a'..'f', 'A'..'F']) Then
        Exit;
      V := V * 16 + StrToInt('$' + S[p + j]);
      End;
    Result := V;
    End;

  Begin
  Result := '';
  i := 1;
  While i <= Length(S) Do
    Begin
    C := Ord(S[i]);
    If (S[i] = '\') And (i < Length(S)) Then
      Begin
      If (S[i + 1] = 'u') And (Hex4At(i + 2) >= 0) Then
        Begin
        U := Hex4At(i + 2);
        k := i + 6;
        If (U >= $D800) And (U <= $DBFF) And (k + 5 <= Length(S)) And (S[k] = '\') And (S[k + 1] = 'u') And (Hex4At(k + 2) >= $DC00) And (Hex4At(k + 2) <= $DFFF) Then
          Begin
          Lo := Hex4At(k + 2);
          U := $10000 + ((U - $D800) Shl 10) + (Lo - $DC00);
          k := k + 6;
          End;
        Result := Result + '\u0001' + IntToHex(U, 6);
        i := k;
        End
      Else
        Begin
        Result := Result + S[i] + S[i + 1];
        Inc(i, 2);
        End;
      Continue;
      End;
    If C < $80 Then
      Begin
      Result := Result + S[i];
      Inc(i);
      Continue;
      End;
    Extra := 0;
    U := $FFFD;
    If (C And $E0) = $C0 Then
      Begin U := C And $1F; Extra := 1; End
    Else If (C And $F0) = $E0 Then
      Begin U := C And $0F; Extra := 2; End
    Else If (C And $F8) = $F0 Then
      Begin U := C And $07; Extra := 3; End;
    If Extra = 0 Then
      Inc(i)
    Else
      Begin
      For n := 1 To Extra Do
        If (i + n <= Length(S)) And ((Ord(S[i + n]) And $C0) = $80) Then
          U := (U Shl 6) Or (Ord(S[i + n]) And $3F)
        Else
          U := $FFFD;
      Inc(i, Extra + 1);
      End;
    Result := Result + '\u0001' + IntToHex(U, 6);
    End;
  End;



Function CodePoints(Const S: String): String;
  Var
    i: Integer;
    U: Cardinal;

  Begin
  Result := '';
  i := 1;
  While i <= Length(S) Do
    Begin
    If (S[i] = #1) And (i + 6 <= Length(S)) Then
      Begin
      U := StrToIntDef('$' + Copy(S, i + 1, 6), $FFFD);
      Inc(i, 7);
      If U < $80 Then
        Result := Result + Chr(U)
      Else If U < $800 Then
        Result := Result + Chr($C0 Or (U Shr 6)) + Chr($80 Or (U And $3F))
      Else If U < $10000 Then
        Result := Result + Chr($E0 Or (U Shr 12)) + Chr($80 Or ((U Shr 6) And $3F)) + Chr($80 Or (U And $3F))
      Else
        Result := Result + Chr($F0 Or (U Shr 18)) + Chr($80 Or ((U Shr 12) And $3F)) + Chr($80 Or ((U Shr 6) And $3F)) + Chr($80 Or (U And $3F));
      End
    Else
      Begin
      Result := Result + S[i];
      Inc(i);
      End;
    End;
  End;


End.

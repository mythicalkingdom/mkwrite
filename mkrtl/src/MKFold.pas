{ SPDX-License-Identifier: GPL-3.0-or-later }
Unit MKFold;   {A UTF-8 screen for a caller whose terminal shows CP437: each character becomes the nearest CP437 character}

{$I MKB.Def}

{
     A character CP437 has is sent as it is.  For the others (MKFoldTab.Inc, made by tools/gen-fold-table.py): box drawing by its arms (heavy and rounded
     lines become light ones), blocks, sextants, octants and Braille by how much of the cell they fill (a space, a shade, a half block, the full block), a letter
     with an accent as the letter, typographic punctuation as ASCII.  An accent that stands alone (U+0300..U+036F), a zero width character and a variation
     selector are left out; a wide character (CJK, emoji) is shown as two ? (it takes two columns); any other character is a ?.
}

Interface

Function FoldChar(U: LongInt): String;           {the CP437 bytes for the Unicode character U: 0, 1 or 2 characters}

Type
  Utf8Fold = Object                              {the bytes of a UTF-8 text, one at a time}
    Need: Byte;                                  {continuation bytes still to come}
    Cp: LongInt;
    Procedure Init;
    Function  Feed(Ch: Char): String;            {what the byte completes: '' while a character is not complete (or has no CP437 equivalent that is shown)}
    End;


Implementation

Uses MKCp437;

{$I MKFoldTab.Inc}


Function Wide(U: LongInt): Boolean;
  Begin
  Wide := ((U >= $1100) And (U <= $115F)) Or ((U >= $2E80) And (U <= $A4CF)) Or ((U >= $AC00) And (U <= $D7A3)) Or ((U >= $F900) And (U <= $FAFF)) Or
          ((U >= $FE30) And (U <= $FE6F)) Or ((U >= $FF00) And (U <= $FF60)) Or ((U >= $FFE0) And (U <= $FFE6)) Or ((U >= $1F300) And (U <= $1F64F)) Or
          ((U >= $1F900) And (U <= $1F9FF)) Or ((U >= $20000) And (U <= $3FFFD));
  End;


Function FoldChar(U: LongInt): String;
  Var
    Lo, Hi, Mid: Integer;
    B: Byte;

  Begin
  If U < 128 Then
    Begin
    FoldChar := Chr(U);
    Exit;
    End;
  If U < 65536 Then
    Begin
    B := Utf8ToCp437(U);
    If B <> 0 Then
      Begin
      FoldChar := Chr(B);
      Exit;
      End;
    End;
  If ((U >= $0300) And (U <= $036F)) Or ((U >= $200B) And (U <= $200F)) Or ((U >= $FE00) And (U <= $FE0F)) Or (U = $FEFF) Or (U = $2060) Or (U = $00AD) Then
    Begin
    FoldChar := '';                              {no width}
    Exit;
    End;
  Lo := 0;
  Hi := FoldCount - 1;
  While Lo <= Hi Do
    Begin
    Mid := (Lo + Hi) Div 2;
    If FoldCp[Mid] = U Then
      Begin
      FoldChar := Chr(FoldCh[Mid]);
      Exit;
      End
    Else If FoldCp[Mid] < U Then
      Lo := Mid + 1
    Else
      Hi := Mid - 1;
    End;
  If Wide(U) Then
    FoldChar := '??'
  Else
    FoldChar := '?';
  End;


Procedure Utf8Fold.Init;
  Begin
  Need := 0;
  Cp := 0;
  End;


Function Utf8Fold.Feed(Ch: Char): String;
  Begin
  Feed := '';
  If Ch < #$80 Then
    Begin
    Need := 0;
    Feed := Ch;
    End
  Else If Ch >= #$C0 Then
    Begin                                        {a lead byte (one that was not finished is dropped)}
    If Ch >= #$F8 Then
      Need := 0
    Else If Ch >= #$F0 Then
      Need := 3
    Else If Ch >= #$E0 Then
      Need := 2
    Else
      Need := 1;
    Cp := Ord(Ch) And ($3F Shr Need);
    End
  Else If Need > 0 Then
    Begin
    Cp := (Cp Shl 6) Or (Ord(Ch) And $3F);
    Dec(Need);
    If Need = 0 Then
      Feed := FoldChar(Cp);
    End;
  End;


End.

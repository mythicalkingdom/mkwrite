unit uMarkdown;
{$mode objfpc}{$H+}
{ Markdown import (one way: mkwrite does not write Markdown). The text is mapped onto styles, not onto formatting:

    # .. ######, Setext headings   Heading 1 .. Heading 6
    paragraphs                      Normal            (lines are joined; a blank line ends the paragraph)
    > quote                         Quote
    ``` fenced ```, indented code   Preformatted      (one paragraph per line)
    - * + and 1. lists              List Bullet / List Number, nested by indentation (real lists; a numbered list
                                    always starts at 1)
    **bold** __bold__               character style Strong
    *italic* _italic_               character style Emphasis (both: Strong plus direct italic)
    `code`                          character style Code
    ~~strike~~                      direct strike-through
    [text](url), <url>              a hyperlink (character style Hyperlink)
    ![alt](file)                    a picture, when it is a PNG or JPEG file that can be found; else the alt text
    tables                          real tables: the first row is the header row
    horizontal rules                dropped

  Code and Preformatted are defined (with roles 'code' and 'preformatted') if the document does not have them. Warnings lists what could not be kept. }

interface

uses SysUtils, Classes, uRich;

{ BaseDir: where a picture given by a relative path is looked for; pictures that are not files there (web addresses,
  missing files, other kinds than PNG and JPEG) are replaced by their description }
procedure ImportMarkdown(Doc: TRichDoc; const Text: UnicodeString; Warnings: TStrings = nil; const BaseDir: string = '');

implementation

type
  TSpan = record
    Text: UnicodeString;
    Strong, Emph, Strike, Code: Boolean;
    Link: string;                { UTF-8 }
    Image: string;               { a picture: the path or address it came from (UTF-8); Text is its description }
  end;
  TSpanArray = array of TSpan;

  TMdPara = record
    Style: string;
    Level: Integer;              { list nesting level, -1 = not a list item }
    Spans: TSpanArray;
    Start: Integer;              { a numbered item that starts a list at a number other than 1: that number }
    TblRows, TblCols, TblHead: Integer;   { on the first cell of a table: its size, else 0 }
  end;

  TLines = array of UnicodeString;

  TImporter = class
  private
    FParas: array of TMdPara;
    FTables, FRules, FImages: Boolean;
    FBase: string;
    procedure Inline(const s: UnicodeString; Strong, Emph, Strike: Boolean; const Link: string; var Spans: TSpanArray);
    procedure Emit(const AStyle: string; ALevel: Integer; const AText: UnicodeString; Raw: Boolean);
    procedure Blocks(const L: TLines; Quote: Boolean);
    function LoadPicture(Doc: TRichDoc; const Path: string; const Alt: UnicodeString): Integer;
  public
    procedure Run(const Text: UnicodeString; Doc: TRichDoc; Warnings: TStrings; const BaseDir: string);
  end;

function IsAlnum(c: WideChar): Boolean;
begin
  Result := ((c >= '0') and (c <= '9')) or ((c >= 'a') and (c <= 'z')) or ((c >= 'A') and (c <= 'Z')) or (c > #127);
end;

function IsSpace(c: WideChar): Boolean;
begin
  Result := (c = ' ') or (c = #9) or (c = #10) or (c = #13);
end;

function Indent(const s: UnicodeString): Integer;
var
  i: Integer;
begin
  Result := 0;
  for i := 1 to Length(s) do
    if s[i] = ' ' then Inc(Result)
    else if s[i] = #9 then Result := (Result div 4 + 1) * 4
    else Break;
end;

function StripIndent(const s: UnicodeString; n: Integer): UnicodeString;
var
  i, w: Integer;
begin
  w := 0;
  i := 1;
  while (i <= Length(s)) and (w < n) do
  begin
    if s[i] = ' ' then Inc(w)
    else if s[i] = #9 then w := (w div 4 + 1) * 4
    else Break;
    Inc(i);
  end;
  Result := Copy(s, i, MaxInt);
end;

{ a run of one character c at the start of s (after up to 3 spaces): how long, 0 if the line does not start so }
function FenceOf(const line: UnicodeString; out c: WideChar): Integer;
var
  t: UnicodeString;
  n: Integer;
begin
  Result := 0;
  if Indent(line) > 3 then Exit;
  t := TrimLeft(line);
  if (t = '') or not ((t[1] = '`') or (t[1] = '~')) then Exit;
  c := t[1];
  n := 0;
  while (n < Length(t)) and (t[n + 1] = c) do Inc(n);
  if n >= 3 then Result := n;
end;

function IsRule(const line: UnicodeString): Boolean;
var
  t: UnicodeString;
  i, n: Integer;
  c: WideChar;
begin
  Result := False;
  if Indent(line) > 3 then Exit;
  t := Trim(line);
  if t = '' then Exit;
  c := t[1];
  if not ((c = '-') or (c = '*') or (c = '_')) then Exit;
  n := 0;
  for i := 1 to Length(t) do
    if t[i] = c then Inc(n)
    else if (t[i] <> ' ') and (t[i] <> #9) then Exit;
  Result := n >= 3;
end;

{ '===' or '---' under a paragraph: 1 or 2, else 0 }
function SetextLevel(const line: UnicodeString): Integer;
var
  t: UnicodeString;
  i: Integer;
begin
  Result := 0;
  if Indent(line) > 3 then Exit;
  t := Trim(line);
  if t = '' then Exit;
  for i := 1 to Length(t) do
    if t[i] <> t[1] then Exit;
  if t[1] = '=' then Result := 1 else if t[1] = '-' then Result := 2;
end;

function AtxLevel(const line: UnicodeString; out text: UnicodeString): Integer;
var
  t: UnicodeString;
  n: Integer;
begin
  Result := 0;
  if Indent(line) > 3 then Exit;
  t := Trim(line);
  n := 0;
  while (n < Length(t)) and (t[n + 1] = '#') do Inc(n);
  if (n < 1) or (n > 6) then Exit;
  if (n < Length(t)) and (t[n + 1] <> ' ') and (t[n + 1] <> #9) then Exit;
  t := Trim(Copy(t, n + 1, MaxInt));
  { an optional closing run of # }
  while (t <> '') and (t[Length(t)] = '#') do Delete(t, Length(t), 1);
  text := TrimRight(t);
  Result := n;
end;

function QuoteInner(const line: UnicodeString; out inner: UnicodeString): Boolean;
var
  t: UnicodeString;
begin
  Result := False;
  if Indent(line) > 3 then Exit;
  t := TrimLeft(line);
  if (t = '') or (t[1] <> '>') then Exit;
  Delete(t, 1, 1);
  if (t <> '') and (t[1] = ' ') then Delete(t, 1, 1);
  inner := t;
  Result := True;
end;

function ListMarker(const line: UnicodeString; out ind: Integer; out marker, text: UnicodeString): Boolean;
var
  t: UnicodeString;
  n: Integer;
begin
  Result := False;
  ind := Indent(line);
  t := TrimLeft(line);
  if t = '' then Exit;
  if (t[1] = '-') or (t[1] = '*') or (t[1] = '+') then
  begin
    if (Length(t) < 2) or (t[2] <> ' ') then Exit;
    marker := #$2022;
    text := Trim(Copy(t, 2, MaxInt));
    Exit(True);
  end;
  n := 0;
  while (n < Length(t)) and (n < 9) and (t[n + 1] >= '0') and (t[n + 1] <= '9') do Inc(n);
  if (n = 0) or (n + 1 >= Length(t) + 1) then Exit;
  if ((t[n + 1] = '.') or (t[n + 1] = ')')) and (n + 2 <= Length(t)) and (t[n + 2] = ' ') then
  begin
    marker := Copy(t, 1, n) + '.';
    text := Trim(Copy(t, n + 2, MaxInt));
    Result := True;
  end;
end;

function IsTableSep(const line: UnicodeString): Boolean;
var
  i: Integer;
  dash: Boolean;
begin
  Result := False;
  dash := False;
  if Trim(line) = '' then Exit;
  for i := 1 to Length(line) do
    case line[i] of
      '-': dash := True;
      '|', ':', ' ', #9: ;
    else
      Exit;
    end;
  Result := dash and (Pos('|', line) > 0);
end;

{ ---- inline ---- }

procedure AddSpan(var Spans: TSpanArray; const AText: UnicodeString; AStrong, AEmph, AStrike, ACode: Boolean; const ALink: string);
begin
  if AText = '' then Exit;
  SetLength(Spans, Length(Spans) + 1);
  with Spans[High(Spans)] do
  begin
    Text := AText;
    Strong := AStrong;
    Emph := AEmph;
    Strike := AStrike;
    Code := ACode;
    Link := ALink;
  end;
end;

procedure TImporter.Inline(const s: UnicodeString; Strong, Emph, Strike: Boolean; const Link: string; var Spans: TSpanArray);
var
  buf: UnicodeString;
  i, n, j, r, depth: Integer;
  c: WideChar;
  inner, url: UnicodeString;
  found: Boolean;

  procedure Flush;
  begin
    if buf <> '' then AddSpan(Spans, buf, Strong, Emph, Strike, False, Link);
    buf := '';
  end;

  function RunAt(p: Integer): Integer;
  begin
    Result := 0;
    while (p + Result <= Length(s)) and (s[p + Result] = s[p]) do Inc(Result);
  end;

  { start of the closing run of c for an opening run of n; 0 if none }
  function FindClose(from: Integer; ch: WideChar; cnt: Integer): Integer;
  var
    q, len: Integer;
  begin
    Result := 0;
    q := from;
    while q <= Length(s) do
    begin
      if s[q] = '\' then begin Inc(q, 2); Continue; end;
      if s[q] = '`' then
      begin
        { skip a code span: its content is not emphasis }
        len := RunAt(q);
        j := q + len;
        while (j <= Length(s)) and not ((s[j] = '`') and (RunAt(j) = len)) do
          if s[j] = '`' then Inc(j, RunAt(j)) else Inc(j);
        if j <= Length(s) then q := j + len else q := q + len;
        Continue;
      end;
      if s[q] = ch then
      begin
        len := RunAt(q);
        if (q > from) and not IsSpace(s[q - 1]) and
           ((len = cnt) or ((cnt = 2) and (len = 3))) and
           ((ch = '*') or (q + len > Length(s)) or not IsAlnum(s[q + len])) then
          Exit(q + len - cnt);
        Inc(q, len);
        Continue;
      end;
      Inc(q);
    end;
  end;

begin
  buf := '';
  i := 1;
  while i <= Length(s) do
  begin
    c := s[i];
    if (c = '\') and (i < Length(s)) and not IsAlnum(s[i + 1]) and not IsSpace(s[i + 1]) then
    begin
      buf := buf + s[i + 1];
      Inc(i, 2);
    end
    else if c = '`' then
    begin
      n := RunAt(i);
      j := i + n;
      while (j <= Length(s)) and not ((s[j] = '`') and (RunAt(j) = n)) do
        if s[j] = '`' then Inc(j, RunAt(j)) else Inc(j);
      if j <= Length(s) then
      begin
        Flush;
        inner := Copy(s, i + n, j - i - n);
        if (Length(inner) > 1) and (inner[1] = ' ') and (inner[Length(inner)] = ' ') then
          inner := Copy(inner, 2, Length(inner) - 2);
        AddSpan(Spans, inner, Strong, Emph, Strike, True, Link);
        i := j + n;
      end
      else
      begin
        buf := buf + Copy(s, i, n);
        Inc(i, n);
      end;
    end
    else if (c = '*') or (c = '_') then
    begin
      n := RunAt(i);
      found := False;
      if (n <= 3) and (i + n <= Length(s)) and not IsSpace(s[i + n]) and
         ((c = '*') or (i = 1) or not IsAlnum(s[i - 1])) then
      begin
        j := FindClose(i + n, c, n);
        if j > 0 then
        begin
          Flush;
          Inline(Copy(s, i + n, j - i - n), Strong or (n >= 2), Emph or (n = 1) or (n = 3), Strike, Link, Spans);
          i := j + n;
          found := True;
        end;
      end;
      if not found then
      begin
        buf := buf + Copy(s, i, n);
        Inc(i, n);
      end;
    end
    else if (c = '~') and (RunAt(i) = 2) and (i + 2 <= Length(s)) and not IsSpace(s[i + 2]) and (FindClose(i + 2, '~', 2) > 0) then
    begin
      j := FindClose(i + 2, '~', 2);
      Flush;
      Inline(Copy(s, i + 2, j - i - 2), Strong, Emph, True, Link, Spans);
      i := j + 2;
    end
    else if (c = '[') or ((c = '!') and (i < Length(s)) and (s[i + 1] = '[')) then
    begin
      n := i;
      if c = '!' then Inc(n);
      { the matching ] }
      depth := 0;
      j := n;
      while j <= Length(s) do
      begin
        if s[j] = '\' then Inc(j)
        else if s[j] = '[' then Inc(depth)
        else if s[j] = ']' then begin Dec(depth); if depth = 0 then Break; end;
        Inc(j);
      end;
      found := False;
      if (j < Length(s)) and (s[j + 1] = '(') then
      begin
        depth := 0;
        r := j + 1;
        while r <= Length(s) do
        begin
          if s[r] = '(' then Inc(depth)
          else if s[r] = ')' then begin Dec(depth); if depth = 0 then Break; end;
          Inc(r);
        end;
        if r <= Length(s) then
        begin
          Flush;
          inner := Copy(s, n + 1, j - n - 1);
          url := Copy(s, j + 2, r - j - 2);
          if c = '!' then
          begin
            url := Trim(url);
            if Pos(' ', url) > 0 then url := Copy(url, 1, Pos(' ', url) - 1);
            if (Length(url) > 1) and (url[1] = '<') and (url[Length(url)] = '>') then url := Copy(url, 2, Length(url) - 2);
            AddSpan(Spans, inner, False, False, False, False, '');
            Spans[High(Spans)].Image := UTF8Encode(url);
          end
          else
          begin
            { the address, without an optional title after a space and without <> }
            url := Trim(url);
            if Pos(' ', url) > 0 then url := Copy(url, 1, Pos(' ', url) - 1);
            if (Length(url) > 1) and (url[1] = '<') and (url[Length(url)] = '>') then url := Copy(url, 2, Length(url) - 2);
            if url = '' then Inline(inner, Strong, Emph, Strike, Link, Spans)
            else Inline(inner, Strong, Emph, Strike, UTF8Encode(url), Spans);
          end;
          i := r + 1;
          found := True;
        end;
      end;
      if not found then
      begin
        buf := buf + c;
        Inc(i);
      end;
    end
    else if c = '<' then
    begin
      j := i + 1;
      while (j <= Length(s)) and (s[j] <> '>') and not IsSpace(s[j]) do Inc(j);
      if (j <= Length(s)) and (s[j] = '>') and ((Pos('://', Copy(s, i, j - i)) > 0) or (Pos('@', Copy(s, i, j - i)) > 0)) then
      begin
        Flush;
        AddSpan(Spans, Copy(s, i + 1, j - i - 1), Strong, Emph, Strike, False, UTF8Encode(Copy(s, i + 1, j - i - 1)));
        i := j + 1;
      end
      else
      begin
        buf := buf + c;
        Inc(i);
      end;
    end
    else
    begin
      buf := buf + c;
      Inc(i);
    end;
  end;
  Flush;
end;

procedure TImporter.Emit(const AStyle: string; ALevel: Integer; const AText: UnicodeString; Raw: Boolean);
var
  P: TMdPara;
begin
  P := Default(TMdPara);
  P.Style := AStyle;
  P.Level := ALevel;
  P.Spans := nil;
  if Raw then AddSpan(P.Spans, AText, False, False, False, False, '')
  else Inline(AText, False, False, False, '', P.Spans);
  SetLength(FParas, Length(FParas) + 1);
  FParas[High(FParas)] := P;
end;

procedure TImporter.Blocks(const L: TLines; Quote: Boolean);
var
  i, n, j, ind, lvl, k: Integer;
  newList: Boolean;
  para: TLines;
  stack: array of Integer;
  line, text, marker, inner: UnicodeString;
  fc, fc2: WideChar;
  fl: Integer;
  qlines, code: TLines;
  body: string;
  cells: TLines;
  ncols, first, nr: Integer;

  function Joined: UnicodeString;
  var
    q: Integer;
  begin
    Result := '';
    for q := 0 to High(para) do
    begin
      if q > 0 then Result := Result + ' ';
      Result := Result + para[q];
    end;
  end;

  procedure Flush;
  begin
    if Length(para) > 0 then Emit(body, -1, Joined, False);
    para := nil;
  end;

  function StartsBlock(const s: UnicodeString): Boolean;
  var
    a: UnicodeString;
    b: Integer;
    m1, m2: UnicodeString;
    ch: WideChar;
  begin
    Result := (Trim(s) = '') or (FenceOf(s, ch) > 0) or (AtxLevel(s, a) > 0) or IsRule(s) or
      QuoteInner(s, a) or ListMarker(s, b, m1, m2);
  end;

  function SplitRow(const row: UnicodeString): TLines;
  var
    q: Integer;
    c1, t: UnicodeString;
  begin
    Result := nil;
    t := Trim(row);
    if (t <> '') and (t[1] = '|') then Delete(t, 1, 1);
    if (t <> '') and (t[Length(t)] = '|') and ((Length(t) < 2) or (t[Length(t) - 1] <> '\')) then Delete(t, Length(t), 1);
    c1 := '';
    for q := 1 to Length(t) do
      if t[q] = '|' then
      begin
        SetLength(Result, Length(Result) + 1);
        Result[High(Result)] := Trim(c1);
        c1 := '';
      end
      else c1 := c1 + t[q];
    SetLength(Result, Length(Result) + 1);
    Result[High(Result)] := Trim(c1);
  end;

  function RowText(const row: UnicodeString): UnicodeString;
  var
    q: Integer;
    c1: UnicodeString;
    t: UnicodeString;
  begin
    t := Trim(row);
    if (t <> '') and (t[1] = '|') then Delete(t, 1, 1);
    if (t <> '') and (t[Length(t)] = '|') then Delete(t, Length(t), 1);
    Result := '';
    c1 := '';
    for q := 1 to Length(t) do
      if t[q] = '|' then
      begin
        if Result <> '' then Result := Result + ' | ';
        Result := Result + Trim(c1);
        c1 := '';
      end
      else c1 := c1 + t[q];
    if Result <> '' then Result := Result + ' | ';
    Result := Result + Trim(c1);
  end;

begin
  if Quote then body := 'Quote' else body := 'Normal';
  n := Length(L);
  i := 0;
  para := nil;
  stack := nil;
  while i < n do
  begin
    line := L[i];
    if Trim(line) = '' then
    begin
      Flush;
      Inc(i);
      Continue;
    end;
    { fenced code }
    fl := FenceOf(line, fc);
    if fl > 0 then
    begin
      Flush;
      stack := nil;
      Inc(i);
      while i < n do
      begin
        if (FenceOf(L[i], fc2) >= fl) and (fc2 = fc) and (Trim(L[i]) = UnicodeString(StringOfChar(Char(fc), Length(Trim(L[i]))))) then Break;
        Emit('Preformatted', -1, L[i], True);
        Inc(i);
      end;
      Inc(i);
      Continue;
    end;
    k := AtxLevel(line, text);
    if k > 0 then
    begin
      Flush;
      stack := nil;
      Emit('Heading ' + IntToStr(k), -1, text, False);
      Inc(i);
      Continue;
    end;
    k := SetextLevel(line);
    if (k > 0) and (Length(para) > 0) then
    begin
      Emit('Heading ' + IntToStr(k), -1, Joined, False);
      para := nil;
      Inc(i);
      Continue;
    end;
    if IsRule(line) then
    begin
      Flush;
      stack := nil;
      FRules := True;
      Inc(i);
      Continue;
    end;
    if QuoteInner(line, inner) then
    begin
      Flush;
      stack := nil;
      qlines := nil;
      while (i < n) and QuoteInner(L[i], inner) do
      begin
        SetLength(qlines, Length(qlines) + 1);
        qlines[High(qlines)] := inner;
        Inc(i);
      end;
      Blocks(qlines, True);
      Continue;
    end;
    if ListMarker(line, ind, marker, text) then
    begin
      Flush;
      while (Length(stack) > 0) and (stack[High(stack)] > ind) do SetLength(stack, Length(stack) - 1);
      if (Length(stack) = 0) or (stack[High(stack)] < ind) then
      begin
        SetLength(stack, Length(stack) + 1);
        stack[High(stack)] := ind;
      end;
      lvl := High(stack);
      j := i + 1;
      while (j < n) and not StartsBlock(L[j]) do
      begin
        text := text + ' ' + Trim(L[j]);
        Inc(j);
      end;
      if marker = #$2022 then Emit('List Bullet', lvl, text, False)
      else
      begin
        { a list that starts at another number than 1 keeps it }
        newList := (Length(FParas) = 0) or (FParas[High(FParas)].Style <> 'List Number') or (FParas[High(FParas)].Level < lvl);
        Emit('List Number', lvl, text, False);
        if newList then FParas[High(FParas)].Start := StrToIntDef(Copy(marker, 1, Length(marker) - 1), 1);
      end;
      i := j;
      Continue;
    end;
    if (Length(para) = 0) and (Length(stack) = 0) and (Indent(line) >= 4) then
    begin
      code := nil;
      while (i < n) and ((Indent(L[i]) >= 4) or ((Trim(L[i]) = '') and (i + 1 < n) and (Indent(L[i + 1]) >= 4))) do
      begin
        SetLength(code, Length(code) + 1);
        code[High(code)] := StripIndent(L[i], 4);
        Inc(i);
      end;
      for j := 0 to High(code) do Emit('Preformatted', -1, code[j], True);
      Continue;
    end;
    if (Pos('|', line) > 0) and (Length(para) = 0) and (i + 1 < n) and IsTableSep(L[i + 1]) then
    begin
      stack := nil;
      if Quote then
      begin
        { inside a quote a table stays plain rows }
        FTables := True;
        Emit(body, -1, RowText(line), False);
        Inc(i, 2);
        while (i < n) and (Trim(L[i]) <> '') and (Pos('|', L[i]) > 0) do
        begin
          Emit(body, -1, RowText(L[i]), False);
          Inc(i);
        end;
        Continue;
      end;
      cells := SplitRow(line);
      ncols := Length(cells);
      first := Length(FParas);
      nr := 0;
      repeat
        for k := 0 to ncols - 1 do
          if k < Length(cells) then Emit(body, -1, cells[k], False) else Emit(body, -1, '', False);
        Inc(nr);
        if nr = 1 then Inc(i, 2) else Inc(i);
        if (i < n) and (Trim(L[i]) <> '') and (Pos('|', L[i]) > 0) then cells := SplitRow(L[i]) else Break;
      until False;
      FParas[first].TblRows := nr;
      FParas[first].TblCols := ncols;
      FParas[first].TblHead := 1;
      Continue;
    end;
    if Length(para) = 0 then stack := nil;
    SetLength(para, Length(para) + 1);
    text := Trim(line);
    { a hard break at the end of a line is just a space here }
    if (Length(text) > 0) and (text[Length(text)] = '\') then Delete(text, Length(text), 1);
    para[High(para)] := text;
    Inc(i);
  end;
  Flush;
end;

procedure EnsureStyles(Doc: TRichDoc);
var
  s: TStyleDef;
  i: Integer;
begin
  if not Doc.FindStyle('Code', i) then
  begin
    s := Default(TStyleDef);
    s.Name := 'Code'; s.Kind := skCharacter; s.Role := 'code';
    s.Char.Has := [cfName];
    s.Char.FontName := 'Liberation Mono';
    Doc.DefineStyle(s);
  end;
  if not Doc.FindStyle('Preformatted', i) then
  begin
    s := Default(TStyleDef);
    s.Name := 'Preformatted'; s.BasedOn := 'Normal'; s.Role := 'preformatted';
    s.Char.Has := [cfName, cfSize];
    s.Char.FontName := 'Liberation Mono';
    s.Char.SizeHalfPt := 20;
    s.Para.Has := [pfLeft];
    s.Para.V.LeftIndent := 360;
    Doc.DefineStyle(s);
  end;
end;

{ the number of the picture a Markdown image points to, 0 if there is none: it must be a local PNG or JPEG file }
function TImporter.LoadPicture(Doc: TRichDoc; const Path: string; const Alt: UnicodeString): Integer;
var
  fn: string;
  fs: TFileStream;
  data: RawByteString;
begin
  Result := 0;
  fn := StringReplace(Path, '%20', ' ', [rfReplaceAll]);
  if (fn = '') or (Pos('://', fn) > 0) or (Copy(fn, 1, 5) = 'data:') then Exit;
  if (fn[1] <> '/') and (FBase <> '') then fn := IncludeTrailingPathDelimiter(FBase) + fn;
  if not FileExists(fn) then Exit;
  try
    fs := TFileStream.Create(fn, fmOpenRead or fmShareDenyWrite);
    try
      if fs.Size > 40 * 1024 * 1024 then Exit;
      SetLength(data, fs.Size);
      if fs.Size > 0 then fs.ReadBuffer(data[1], fs.Size);
    finally
      fs.Free;
    end;
  except
    Exit;
  end;
  Result := Doc.AddImage(data, string(UTF8Encode(Alt)));
end;

procedure TImporter.Run(const Text: UnicodeString; Doc: TRichDoc; Warnings: TStrings; const BaseDir: string);
var
  lines: TLines;
  t: UnicodeString;
  p, q, k, sp: Integer;
  e: TDocPos;
  f: TRunFormat;
  lp: TParaProps;
  id: Integer;
begin
  FBase := BaseDir;
  { split into lines }
  t := UnicodeString(StringReplace(StringReplace(string(Text), #13#10, #10, [rfReplaceAll]), #13, #10, [rfReplaceAll]));
  lines := nil;
  p := 1;
  while p <= Length(t) + 1 do
  begin
    q := p;
    while (q <= Length(t)) and (t[q] <> #10) do Inc(q);
    SetLength(lines, Length(lines) + 1);
    lines[High(lines)] := Copy(t, p, q - p);
    p := q + 1;
  end;
  Blocks(lines, False);

  Doc.Clear;
  EnsureStyles(Doc);
  for k := 0 to High(FParas) do
  begin
    if k > 0 then Doc.InsertText(DocPos(k - 1, Doc.ParaLength(k - 1)), #10, EmptyFormat);
    e := DocPos(k, 0);
    for sp := 0 to High(FParas[k].Spans) do
      with FParas[k].Spans[sp] do
      begin
        f := EmptyFormat;
        if Code then f.Style := 'Code'
        else if Link <> '' then
        begin
          { a link looks like Hyperlink; bold and italic inside it are direct formatting }
          f.Style := 'Hyperlink';
          if Strong then f.Props := PropsFlag(ffBold, True);
          if Emph then f.Props := OverlayChar(f.Props, PropsFlag(ffItalic, True), []);
        end
        else if Strong then
        begin
          f.Style := 'Strong';
          if Emph then f.Props := PropsFlag(ffItalic, True);
        end
        else if Emph then f.Style := 'Emphasis';
        f.Link := Link;
        if Image <> '' then
        begin
          id := LoadPicture(Doc, Image, Text);
          if id > 0 then
          begin
            e := Doc.InsertImage(e, id, 0, 0, f);
            Continue;
          end;
          FImages := True;
        end;
        if Strike then f.Props := OverlayChar(f.Props, PropsFlag(ffStrike, True), []);
        e := Doc.InsertText(e, Text, f);
      end;
    Doc.SetParaStyle(k, k, FParas[k].Style);
    if (FParas[k].Start > 1) and (FParas[k].Style = 'List Number') then
    begin
      lp := Default(TParaProps);
      lp.Has := [pfListStart];
      lp.V.ListStart := FParas[k].Start;
      Doc.ApplyPara(k, k, lp);
    end;
    if FParas[k].Level > 0 then
    begin
      { the style gives the kind of list; the level is direct formatting }
      lp := Default(TParaProps);
      lp.Has := [pfList];
      lp.V.ListKind := Doc.ParaStyle(k).ListKind;
      lp.V.ListLevel := FParas[k].Level;
      Doc.ApplyPara(k, k, lp);
    end;
  end;
  { the paragraphs of the tables become cells; from the last table back, so the numbers of the others stay right }
  for k := High(FParas) downto 0 do
    if FParas[k].TblRows > 0 then Doc.ConvertToTable(k, FParas[k].TblRows, FParas[k].TblCols, FParas[k].TblHead);
  Doc.ClearUndo;
  if Warnings <> nil then
  begin
    if FTables then Warnings.Add('Tables inside quotes were imported as plain rows of text.');
    if FRules then Warnings.Add('Horizontal rules were dropped.');
    if FImages then Warnings.Add('Images that could not be loaded (web addresses, missing files, other kinds than PNG and JPEG) were replaced by their description.');
  end;
end;

procedure ImportMarkdown(Doc: TRichDoc; const Text: UnicodeString; Warnings: TStrings; const BaseDir: string);
var
  imp: TImporter;
begin
  imp := TImporter.Create;
  try
    imp.Run(Text, Doc, Warnings, BaseDir);
  finally
    imp.Free;
  end;
end;

end.

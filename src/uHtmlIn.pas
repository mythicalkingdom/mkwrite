unit uHtmlIn;
{$mode objfpc}{$H+}
{ HTML read into a document, for pasting what a web page or another program puts on the clipboard. It is for common things
  and ignores the rest: paragraphs and headings (h1-h6 become Heading 1-6), blockquote (Quote), bold, italic, underline,
  strike-through, links, colour in style attributes, lists (ul, ol, nested), line breaks (a new paragraph), table cells
  (separated by tabs, a row is a paragraph). Pictures, scripts and style sheets are skipped. }

interface

uses
  Classes, SysUtils, Math, uRich;

{ Html is UTF-8 (or UTF-16 with a byte order mark); only what is between <!--StartFragment--> and <!--EndFragment--> if
  they are there }
procedure ImportHtml(Doc: TRichDoc; const Html: string);

implementation

type
  { what a <span> or <font> changed, to be undone at its end }
  TSpan = record
    Bold, Ital, Under, Strike, Sup, Sub: Integer;
    ColorOn: Boolean;
    Color: Cardinal;
    HiOn: Boolean;
    Hi: Cardinal;
  end;

function DecodeEntities(const s: string): string;
var
  i, j, code: Integer;
  nm, num: string;
begin
  Result := '';
  i := 1;
  while i <= Length(s) do
  begin
    if s[i] <> '&' then begin Result := Result + s[i]; Inc(i); Continue; end;
    j := i + 1;
    while (j <= Length(s)) and (j - i < 10) and (s[j] <> ';') and (s[j] in ['a'..'z', 'A'..'Z', '0'..'9', '#']) do Inc(j);
    if (j <= Length(s)) and (s[j] = ';') then
    begin
      nm := Copy(s, i + 1, j - i - 1);
      code := -1;
      if (Length(nm) > 1) and (nm[1] = '#') then
      begin
        num := Copy(nm, 2, 10);
        if (num <> '') and (num[1] in ['x', 'X']) then code := StrToIntDef('$' + Copy(num, 2, 8), -1)
        else code := StrToIntDef(num, -1);
      end
      else if nm = 'amp' then code := 38
      else if nm = 'lt' then code := 60
      else if nm = 'gt' then code := 62
      else if nm = 'quot' then code := 34
      else if nm = 'apos' then code := 39
      else if nm = 'nbsp' then code := 32
      else if nm = 'ndash' then code := $2013
      else if nm = 'mdash' then code := $2014
      else if nm = 'hellip' then code := $2026
      else if nm = 'lsquo' then code := $2018
      else if nm = 'rsquo' then code := $2019
      else if nm = 'ldquo' then code := $201C
      else if nm = 'rdquo' then code := $201D
      else if nm = 'bull' then code := $2022
      else if nm = 'copy' then code := $A9
      else if nm = 'reg' then code := $AE
      else if nm = 'trade' then code := $2122
      else if nm = 'euro' then code := $20AC;
      if (code > 0) and (code < $110000) then
      begin
        Result := Result + UTF8Encode(UnicodeString(WideChar(code)));
        if code > $FFFF then Result := Copy(Result, 1, Length(Result) - 3) + UTF8Encode(UnicodeString(WideChar($FFFD)));
        i := j + 1;
        Continue;
      end;
    end;
    Result := Result + '&';
    Inc(i);
  end;
end;

{ the value of an attribute in the text of a tag (between the name and the >) }
function AttrOf(const Tag, Name: string): string;
var
  l: string;
  p, q: Integer;
  qc: Char;
begin
  Result := '';
  l := LowerCase(Tag);
  p := 1;
  repeat
    p := Pos(Name + '=', Copy(l, p, MaxInt)) + p - 1;
    if p < 1 then Exit;
    if (p = 1) or (l[p - 1] in [' ', #9, #10, #13, '"', '''']) then Break;
    Inc(p);
  until False;
  Inc(p, Length(Name) + 1);
  if p > Length(Tag) then Exit;
  if Tag[p] in ['"', ''''] then
  begin
    qc := Tag[p];
    q := p + 1;
    while (q <= Length(Tag)) and (Tag[q] <> qc) do Inc(q);
    Result := Copy(Tag, p + 1, q - p - 1);
  end
  else
  begin
    q := p;
    while (q <= Length(Tag)) and not (Tag[q] in [' ', #9, #10, #13, '>']) do Inc(q);
    Result := Copy(Tag, p, q - p);
  end;
  Result := DecodeEntities(Result);
end;

function CssValue(const Css, Prop: string): string;
var
  l: string;
  p, q: Integer;
begin
  Result := '';
  l := LowerCase(Css);
  p := Pos(Prop + ':', l);
  if p < 1 then Exit;
  Inc(p, Length(Prop) + 1);
  q := p;
  while (q <= Length(l)) and (l[q] <> ';') do Inc(q);
  Result := Trim(Copy(l, p, q - p));
end;

function CssColor(const v: string; out C: Cardinal): Boolean;
var
  s: string;
  r, g, b: Integer;
  parts: TStringList;
begin
  Result := False;
  s := Trim(v);
  if (Length(s) = 7) and (s[1] = '#') then
  begin
    C := Cardinal(StrToIntDef('$' + Copy(s, 2, 6), -1));
    Result := C <= $FFFFFF;
  end
  else if (Length(s) = 4) and (s[1] = '#') then
  begin
    r := StrToIntDef('$' + s[2], -1); g := StrToIntDef('$' + s[3], -1); b := StrToIntDef('$' + s[4], -1);
    if (r >= 0) and (g >= 0) and (b >= 0) then begin C := Cardinal((r * 17 shl 16) or (g * 17 shl 8) or (b * 17)); Result := True; end;
  end
  else if Copy(s, 1, 4) = 'rgb(' then
  begin
    parts := TStringList.Create;
    try
      parts.Delimiter := ',';
      parts.StrictDelimiter := True;
      parts.DelimitedText := StringReplace(Copy(s, 5, Length(s) - 5), ' ', '', [rfReplaceAll]);
      if parts.Count >= 3 then
      begin
        r := StrToIntDef(parts[0], -1); g := StrToIntDef(parts[1], -1); b := StrToIntDef(parts[2], -1);
        if (r >= 0) and (g >= 0) and (b >= 0) then begin C := Cardinal((r shl 16) or (g shl 8) or b); Result := True; end;
      end;
    finally
      parts.Free;
    end;
  end;
end;

procedure ImportHtml(Doc: TRichDoc; const Html: string);
var
  src: string;
  paras: TParaArray;
  runs: TRunArray;
  bold, ital, under, strike, sup, sub: Integer;
  linkStack: array of string;
  spans: array of TSpan;
  boxSpan: array of Boolean;     { for each open <p> and <div>: did it bring a span of its own }
  lists: array of TListKind;
  blockStyle: string;          { style of the paragraph being made }
  listItem: Boolean;
  inQuote, skipDepth: Integer;
  skipTag: string;
  pendingSpace, atStart: Boolean;
  i, k, n: Integer;
  tag, name, body, low: string;
  closing, selfClose: Boolean;
  text: string;
  u: UnicodeString;

  function CurFmt: TRunFormat;
  var
    q: Integer;
  begin
    Result := Default(TRunFormat);
    if bold > 0 then Result.Props := OverlayChar(Result.Props, PropsFlag(ffBold, True), []);
    if ital > 0 then Result.Props := OverlayChar(Result.Props, PropsFlag(ffItalic, True), []);
    if under > 0 then Result.Props := OverlayChar(Result.Props, PropsFlag(ffUnderline, True), []);
    if strike > 0 then Result.Props := OverlayChar(Result.Props, PropsFlag(ffStrike, True), []);
    if sup > 0 then Result.Props := OverlayChar(OverlayChar(Result.Props, PropsFlag(ffSuper, True), []), PropsFlag(ffSub, False), [])
    else if sub > 0 then Result.Props := OverlayChar(OverlayChar(Result.Props, PropsFlag(ffSub, True), []), PropsFlag(ffSuper, False), []);
    for q := High(spans) downto 0 do
      if spans[q].ColorOn then begin Result.Props := OverlayChar(Result.Props, PropsColor(spans[q].Color), []); Break; end;
    for q := High(spans) downto 0 do
      if spans[q].HiOn then begin Result.Props := OverlayChar(Result.Props, PropsHighlight(spans[q].Hi), []); Break; end;
    if (Length(linkStack) > 0) and (linkStack[High(linkStack)] <> '') then
    begin
      Result.Link := linkStack[High(linkStack)];
      Result.Style := 'Hyperlink';
    end;
  end;

  procedure AddText(const s: UnicodeString);
  var
    r: TRun;
    f: TRunFormat;
  begin
    if s = '' then Exit;
    f := CurFmt;
    r.Text := s;
    r.Fmt := f;
    SetLength(runs, Length(runs) + 1);
    runs[High(runs)] := r;
  end;

  { ends the paragraph being made }
  procedure Flush(Force: Boolean);
  var
    p: TPara;
    q: Integer;
    empty: Boolean;
  begin
    empty := True;
    for q := 0 to High(runs) do if runs[q].Text <> '' then empty := False;
    if empty and not Force then begin runs := nil; pendingSpace := False; atStart := True; Exit; end;
    p := Default(TPara);
    p.StyleName := blockStyle;
    p.Runs := runs;
    if listItem then
    begin
      Include(p.Direct.Has, pfList);
      p.Direct.V.ListLevel := Min(MaxListLevel, Max(0, Length(lists) - 1));
      if (Length(lists) > 0) and (lists[High(lists)] = lkNumber) then p.StyleName := 'List Number' else p.StyleName := 'List Bullet';
      p.Direct.V.ListKind := lists[High(lists)];
    end;
    SetLength(paras, Length(paras) + 1);
    paras[High(paras)] := p;
    runs := nil;
    pendingSpace := False;
    atStart := True;
  end;

  procedure Words(const s: string);
  var
    t: UnicodeString;
    q: Integer;
    buf: UnicodeString;
  begin
    t := UTF8Decode(DecodeEntities(s));
    buf := '';
    for q := 1 to Length(t) do
      if t[q] in [#9, #10, #13, ' '] then pendingSpace := True
      else
      begin
        if pendingSpace and not atStart then buf := buf + ' ';
        pendingSpace := False;
        atStart := False;
        buf := buf + t[q];
      end;
    if buf <> '' then AddText(buf);
    { a space at the end of the text is kept for the next word }
  end;

  procedure PushSpan(const Attrs: string);
  var
    sp: TSpan;
    c: Cardinal;
    v, css, w: string;
  begin
    sp := Default(TSpan);
    css := LowerCase(AttrOf(Attrs, 'style'));
    v := AttrOf(Attrs, 'color');
    if v = '' then v := CssValue(css, 'color');
    if (v <> '') and CssColor(LowerCase(v), c) then begin sp.ColorOn := True; sp.Color := c; end;
    v := CssValue(css, 'background-color');
    if v = '' then v := CssValue(css, 'background');
    if (v <> '') and CssColor(LowerCase(v), c) and (c <> $FFFFFF) then begin sp.HiOn := True; sp.Hi := c; end;
    w := CssValue(css, 'font-weight');
    if (w = 'bold') or (StrToIntDef(w, 0) >= 600) then begin sp.Bold := 1; Inc(bold); end;
    if CssValue(css, 'font-style') = 'italic' then begin sp.Ital := 1; Inc(ital); end;
    if CssValue(css, 'vertical-align') = 'super' then begin sp.Sup := 1; Inc(sup); end
    else if CssValue(css, 'vertical-align') = 'sub' then begin sp.Sub := 1; Inc(sub); end;
    if Pos('underline', CssValue(css, 'text-decoration')) > 0 then begin sp.Under := 1; Inc(under); end;
    if Pos('line-through', CssValue(css, 'text-decoration')) > 0 then begin sp.Strike := 1; Inc(strike); end;
    SetLength(spans, Length(spans) + 1);
    spans[High(spans)] := sp;
  end;

  procedure PopSpan;
  var
    sp: TSpan;
  begin
    if Length(spans) = 0 then Exit;
    sp := spans[High(spans)];
    SetLength(spans, Length(spans) - 1);
    Dec(bold, sp.Bold); Dec(ital, sp.Ital); Dec(under, sp.Under); Dec(strike, sp.Strike); Dec(sup, sp.Sup); Dec(sub, sp.Sub);
  end;

begin
  src := Html;
  { UTF-16 with a byte order mark }
  if (Length(src) >= 2) and (src[1] = #$FF) and (src[2] = #$FE) then
  begin
    SetLength(u, (Length(src) - 2) div 2);
    if Length(u) > 0 then Move(src[3], u[1], Length(u) * 2);
    src := UTF8Encode(u);
  end;
  if (Length(src) >= 3) and (src[1] = #$EF) and (src[2] = #$BB) and (src[3] = #$BF) then Delete(src, 1, 3);
  k := Pos('<!--StartFragment-->', src);
  if k > 0 then
  begin
    n := Pos('<!--EndFragment-->', src);
    if n > k then src := Copy(src, k + 20, n - k - 20) else src := Copy(src, k + 20, MaxInt);
  end
  else
  begin
    { only the body }
    low := LowerCase(src);
    k := Pos('<body', low);
    if k > 0 then
    begin
      n := Pos('>', Copy(src, k, MaxInt));
      if n > 0 then src := Copy(src, k + n, MaxInt);
    end;
  end;
  paras := nil;
  runs := nil;
  bold := 0; ital := 0; under := 0; strike := 0; sup := 0; sub := 0;
  linkStack := nil; spans := nil; boxSpan := nil; lists := nil;
  blockStyle := 'Normal';
  listItem := False;
  inQuote := 0;
  skipDepth := 0;
  skipTag := '';
  pendingSpace := False;
  atStart := True;
  i := 1;
  while i <= Length(src) do
  begin
    if src[i] <> '<' then
    begin
      k := i;
      while (k <= Length(src)) and (src[k] <> '<') do Inc(k);
      if skipDepth = 0 then Words(Copy(src, i, k - i));
      i := k;
      Continue;
    end;
    { a comment }
    if Copy(src, i, 4) = '<!--' then
    begin
      k := Pos('-->', Copy(src, i, MaxInt));
      if k = 0 then Break;
      Inc(i, k + 2);
      Continue;
    end;
    k := i + 1;
    while (k <= Length(src)) and (src[k] <> '>') do Inc(k);
    tag := Copy(src, i + 1, k - i - 1);
    i := k + 1;
    closing := (tag <> '') and (tag[1] = '/');
    if closing then Delete(tag, 1, 1);
    selfClose := (tag <> '') and (tag[Length(tag)] = '/');
    name := '';
    n := 1;
    while (n <= Length(tag)) and not (tag[n] in [' ', #9, #10, #13, '/']) do begin name := name + LowerCase(tag[n]); Inc(n); end;
    body := Copy(tag, n, MaxInt);
    if (name = '') or (name[1] = '!') or (name[1] = '?') then Continue;
    { what is skipped: scripts, style sheets, the head }
    if skipDepth > 0 then
    begin
      if (name = skipTag) then
        if closing then Dec(skipDepth) else if not selfClose then Inc(skipDepth);
      Continue;
    end;
    if (not closing) and ((name = 'script') or (name = 'style') or (name = 'head') or (name = 'title')) and not selfClose then
    begin
      skipDepth := 1;
      skipTag := name;
      Continue;
    end;
    { a space before a tag belongs to the text before it, not to the style the tag starts }
    if pendingSpace and not atStart and ((name = 'sup') or (name = 'sub') or (name = 'b') or (name = 'strong') or (name = 'i') or (name = 'em') or (name = 'u') or
      (name = 's') or (name = 'a') or (name = 'span') or (name = 'font') or (name = 'cite') or (name = 'del') or (name = 'ins') or (name = 'strike')) then
    begin
      if not closing then AddText(' ');
      pendingSpace := closing;
    end;
    if (name = 'b') or (name = 'strong') then begin if closing then bold := Max(0, bold - 1) else Inc(bold); end
    else if (name = 'i') or (name = 'em') or (name = 'cite') or (name = 'var') then begin if closing then ital := Max(0, ital - 1) else Inc(ital); end
    else if (name = 'u') or (name = 'ins') then begin if closing then under := Max(0, under - 1) else Inc(under); end
    else if name = 'sup' then begin if closing then sup := Max(0, sup - 1) else Inc(sup); end
    else if name = 'sub' then begin if closing then sub := Max(0, sub - 1) else Inc(sub); end
    else if (name = 's') or (name = 'strike') or (name = 'del') then begin if closing then strike := Max(0, strike - 1) else Inc(strike); end
    else if name = 'a' then
    begin
      if closing then begin if Length(linkStack) > 0 then SetLength(linkStack, Length(linkStack) - 1); end
      else
      begin
        SetLength(linkStack, Length(linkStack) + 1);
        linkStack[High(linkStack)] := AttrOf(body, 'href');
      end;
    end
    else if (name = 'span') or (name = 'font') then
    begin
      if closing then PopSpan else if not selfClose then PushSpan(body);
    end
    else if name = 'br' then Flush(True)
    else if (name = 'p') or (name = 'div') or (name = 'tr') or (name = 'section') or (name = 'article') or (name = 'pre') or (name = 'table') then
    begin
      Flush(False);
      if (name = 'p') or (name = 'div') then
      begin
        if closing then
        begin
          if Length(boxSpan) > 0 then
          begin
            if boxSpan[High(boxSpan)] then PopSpan;
            SetLength(boxSpan, Length(boxSpan) - 1);
          end;
        end
        else if not selfClose then
        begin
          SetLength(boxSpan, Length(boxSpan) + 1);
          boxSpan[High(boxSpan)] := AttrOf(body, 'style') <> '';
          if boxSpan[High(boxSpan)] then PushSpan(body);
        end;
      end;
    end
    else if (name = 'td') or (name = 'th') then
    begin
      if not closing and (Length(runs) > 0) then begin AddText(#9); pendingSpace := False; atStart := True; end;
    end
    else if (Length(name) = 2) and (name[1] = 'h') and (name[2] in ['1'..'6']) then
    begin
      Flush(False);
      if closing then blockStyle := 'Normal' else blockStyle := 'Heading ' + name[2];
    end
    else if name = 'blockquote' then
    begin
      Flush(False);
      if closing then begin Dec(inQuote); if inQuote <= 0 then begin inQuote := 0; blockStyle := 'Normal'; end; end
      else begin Inc(inQuote); blockStyle := 'Quote'; end;
    end
    else if (name = 'ul') or (name = 'ol') then
    begin
      Flush(False);
      if closing then begin if Length(lists) > 0 then SetLength(lists, Length(lists) - 1); end
      else
      begin
        SetLength(lists, Length(lists) + 1);
        if name = 'ol' then lists[High(lists)] := lkNumber else lists[High(lists)] := lkBullet;
      end;
    end
    else if name = 'li' then
    begin
      Flush(False);
      listItem := (not closing) and (Length(lists) > 0);
    end;
    if closing and ((name = 'p') or (name = 'div') or (name = 'tr') or (name = 'li') or (name = 'pre')) then
    begin
      Flush(False);
      if name = 'li' then listItem := False;
    end;
  end;
  Flush(False);
  if Length(paras) = 0 then Exit;
  Doc.SetPlainText('');
  Doc.ReplaceBlock(0, 1, paras);
end;

end.

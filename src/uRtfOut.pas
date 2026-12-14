unit uRtfOut;
{$mode objfpc}{$H+}
{ A document as RTF text, for the clipboard (other programs read it when text is pasted): the look of every paragraph and run
  is written as it is on the page (the styles are resolved), so it needs no stylesheet of ours on the other side. Bold,
  italic, underline, strike-through, fonts, sizes, colours, links, alignment, indents, spacing, tab stops and lists (as a
  marker and a hanging indent). Tables come out as their paragraphs; pictures are left out. }

interface

uses
  Classes, SysUtils, Math, uRich;

function RtfFromDoc(Doc: TRichDoc): string;

implementation

const
  BS = '\';

function Esc(const s: UnicodeString): string;
var
  i: Integer;
  c: Integer;
begin
  Result := '';
  for i := 1 to Length(s) do
  begin
    c := Ord(s[i]);
    if c = 9 then Result := Result + BS + 'tab '
    else if c = 160 then Result := Result + BS + '~'
    else if (c < 32) or (c = Ord(ImageChar)) then Continue
    else if s[i] = '\' then Result := Result + '\\'
    else if s[i] = '{' then Result := Result + '\{'
    else if s[i] = '}' then Result := Result + '\}'
    else if c < 128 then Result := Result + Char(c)
    else
    begin
      if c > 32767 then c := c - 65536;
      Result := Result + BS + 'u' + IntToStr(c) + '?';
    end;
  end;
end;

function ListMarker(const St: TParaStyle; Num: Integer): UnicodeString;
begin
  if St.ListKind = lkBullet then
  begin
    if St.ListBullet <> #0 then Result := St.ListBullet else Result := #$2022;
  end
  else Result := UnicodeString(IntToStr(Num)) + '.';
end;

function RtfFromDoc(Doc: TRichDoc): string;
var
  fonts: TStringList;
  colors: TList;
  body: string;
  i, j, k, n, num, lastLvl: Integer;
  p: TPara;
  st: TParaStyle;
  a: TCharAttrs;
  fmt: string;
  link: string;
  r: TRun;
  hdr, para, runs: string;
  c: Cardinal;
  prevList: Boolean;
  cnt: array[0..8] of Integer;

  function FontNo(const Name: string): Integer;
  begin
    Result := fonts.IndexOf(Name);
    if Result < 0 then Result := fonts.Add(Name);
  end;

  function ColorNo(C: Cardinal): Integer;
  var
    q: Integer;
  begin
    for q := 0 to colors.Count - 1 do
      if PtrUInt(colors[q]) = C then Exit(q + 1);
    colors.Add(Pointer(PtrUInt(C)));
    Result := colors.Count;
  end;

begin
  fonts := TStringList.Create;
  colors := TList.Create;
  try
    body := '';
    FontNo(Doc.DefaultAttrs.FontName);
    prevList := False;
    lastLvl := 0;
    FillChar(cnt, SizeOf(cnt), 0);
    for i := 0 to Doc.ParaCount - 1 do
    begin
      p := Doc.ParaAt(i);
      st := Doc.ParaStyle(i);
      para := BS + 'pard';
      case st.Align of
        pgCenter: para := para + BS + 'qc';
        pgRight: para := para + BS + 'qr';
        pgJustify: para := para + BS + 'qj';
      end;
      if st.ListKind <> lkNone then
      begin
        n := Min(8, Max(0, st.ListLevel));
        { numbers run on through a list and start again when it starts again }
        if not prevList then FillChar(cnt, SizeOf(cnt), 0);
        for k := n + 1 to 8 do cnt[k] := 0;
        if (st.ListStart > 0) then cnt[n] := st.ListStart - 1;
        Inc(cnt[n]);
        num := cnt[n];
        para := para + BS + 'li' + IntToStr(st.LeftIndent + 360 * (n + 1)) + BS + 'fi-360';
        prevList := True;
      end
      else
      begin
        prevList := False;
        if st.LeftIndent <> 0 then para := para + BS + 'li' + IntToStr(st.LeftIndent);
        if st.FirstIndent <> 0 then para := para + BS + 'fi' + IntToStr(st.FirstIndent);
        num := 0;
      end;
      if st.RightIndent <> 0 then para := para + BS + 'ri' + IntToStr(st.RightIndent);
      if st.SpaceBefore <> 0 then para := para + BS + 'sb' + IntToStr(st.SpaceBefore);
      if st.SpaceAfter <> 0 then para := para + BS + 'sa' + IntToStr(st.SpaceAfter);
      if st.LinePercent > 0 then para := para + BS + 'sl' + IntToStr(st.LinePercent * 240 div 100) + BS + 'slmult1';
      for k := 0 to High(st.Tabs) do
      begin
        case st.Tabs[k].Align of
          taCenter: para := para + BS + 'tqc';
          taRight: para := para + BS + 'tqr';
          taDecimal: para := para + BS + 'tqdec';
        end;
        case st.Tabs[k].Leader of
          tlDots: para := para + BS + 'tldot';
          tlDashes: para := para + BS + 'tlhyph';
          tlLine: para := para + BS + 'tlul';
        end;
        para := para + BS + 'tx' + IntToStr(st.Tabs[k].Pos);
      end;
      runs := '';
      if st.ListKind <> lkNone then
      begin
        a := Doc.ResolveRun(i, 0);
        runs := runs + '{' + BS + 'f' + IntToStr(FontNo(a.FontName)) + BS + 'fs' + IntToStr(a.SizeHalfPt) + ' ' + Esc(ListMarker(st, num)) + BS + 'tab }';
      end;
      for j := 0 to High(p.Runs) do
      begin
        r := p.Runs[j];
        if (r.Fmt.Image <> 0) or (r.Text = '') then Continue;
        a := Doc.ResolveRun(i, j);
        fmt := BS + 'f' + IntToStr(FontNo(a.FontName)) + BS + 'fs' + IntToStr(a.SizeHalfPt);
        if ffBold in a.Flags then fmt := fmt + BS + 'b';
        if ffItalic in a.Flags then fmt := fmt + BS + 'i';
        if ffUnderline in a.Flags then fmt := fmt + BS + 'ul';
        if ffStrike in a.Flags then fmt := fmt + BS + 'strike';
        if ffSuper in a.Flags then fmt := fmt + BS + 'super' else if ffSub in a.Flags then fmt := fmt + BS + 'sub';
        c := a.Color and $FFFFFF;
        if c <> 0 then fmt := fmt + BS + 'cf' + IntToStr(ColorNo(c));
        if a.Highlight <> 0 then fmt := fmt + BS + 'highlight' + IntToStr(ColorNo(a.Highlight and $FFFFFF));
        link := r.Fmt.Link;
        if (link <> '') and (link[1] <> '#') then
          runs := runs + '{' + BS + 'field{' + BS + '*' + BS + 'fldinst HYPERLINK "' + StringReplace(link, '"', '%22', [rfReplaceAll]) + '"}{' + BS + 'fldrslt {' + fmt + ' ' + Esc(r.Text) + '}}}'
        else
          runs := runs + '{' + fmt + ' ' + Esc(r.Text) + '}';
      end;
      body := body + '{' + para + ' ' + runs + BS + 'par}' + #10;
    end;
    hdr := '{' + BS + 'rtf1' + BS + 'ansi' + BS + 'ansicpg1252' + BS + 'deff0{' + BS + 'fonttbl';
    for i := 0 to fonts.Count - 1 do
      hdr := hdr + '{' + BS + 'f' + IntToStr(i) + BS + 'fnil ' + fonts[i] + ';}';
    hdr := hdr + '}{' + BS + 'colortbl;';
    for i := 0 to colors.Count - 1 do
    begin
      c := Cardinal(PtrUInt(colors[i]));
      hdr := hdr + BS + 'red' + IntToStr((c shr 16) and $FF) + BS + 'green' + IntToStr((c shr 8) and $FF) + BS + 'blue' + IntToStr(c and $FF) + ';';
    end;
    hdr := hdr + '}' + #10;
    Result := hdr + body + '}';
  finally
    colors.Free;
    fonts.Free;
  end;
end;

end.

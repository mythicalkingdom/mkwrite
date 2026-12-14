unit uRtf;
{$mode objfpc}{$H+}
{ RTF import (one way: mkwrite does not write RTF). What is read:

    text, with the character formatting that was applied directly: bold, italic, underline, strike-through, font, size, colour
    paragraphs: alignment, indents, space before and after, line spacing, page break before, "keep with next"
    paragraph styles named Heading 1..6, Title, Quote, List Bullet, List Number, Normal become the styles of mkwrite
      (their own formatting is then not copied); other styles keep what they looked like, as direct formatting
    bulleted and numbered lists (from the list text that the writer left in front of each item)
    tables (one paragraph per cell; header rows; the column widths)
    hyperlinks, PNG and JPEG pictures, the page size and margins, special characters (\'hh, \uN, dashes, quotes, bullets)

  The font and size most of the text has become the font and size of Normal. What is dropped is reported in Warnings:
  headers and footers, footnotes, other kinds of pictures, drawings, nested tables. }

interface

uses SysUtils, Classes, uRich;

procedure ImportRtf(Doc: TRichDoc; const Data: RawByteString; Warnings: TStrings = nil);
function LooksLikeRtf(const Data: RawByteString): Boolean;

implementation

type
  TDest = (dNormal, dSkip, dFontTbl, dColorTbl, dStyleSheet, dStyleName, dListText, dPict, dFldInst);

  TSpan = record
    Text: UnicodeString;
    Bold, Italic, Under, Strike: Boolean;
    Font: Integer;
    Size, Color: Integer;       { half points, 0 = not set; colour index into the table, 0 = automatic }
    Hi: Integer;                { highlight: colour index, 0 = none }
    VA: Integer;                { 0 baseline, 1 superscript, 2 subscript }
    Link: string;
    Image, ImgW, ImgH: Integer;
    Bin: RawByteString;         { a picture's bytes }
  end;

  { everything that a group can change and that ends with the group }
  TState = record
    Dest: TDest;
    Bold, Italic, Under, Strike: Boolean;
    Font, Size, Color, Hi, VA: Integer;
    Uc: Integer;                { characters to skip after \u }
    Align: TParaAlign;
    Left, Right, First, Before, After: Integer;
    Line: Integer;              { 100 = single }
    PageBreak, Keep: Boolean;
    InTbl: Boolean;
    StyleNum: Integer;          { \sN, -1 = none }
    Link: string;
    HeadRow: Boolean;
    Ilvl: Integer;
    HasLs: Boolean;
    Tabs: TTabArray;            { \txN stops of the paragraph }
    TabLead: TTabLeader;        { the leader the next \txN gets (\tldot, \tlhyph, \tlul) }
    TabKind: TTabAlign;         { the kind the next \txN gets (\tqr, \tqc, \tqdec) }
  end;

  TFont = record
    Name: string;
  end;

  { what a paragraph style of the file looked like }
  TStyleRec = record
    Num: Integer;
    Name: string;
    Mapped: string;             { the style of mkwrite it stands for, '' = none }
    St: TState;
  end;

  TPar = record
    Spans: array of TSpan;
    St: TState;                 { paragraph properties at its end }
    Mapped: string;
    Marker: string;             { the list text }
    CellEnd: Boolean;           { this paragraph is the content of a table cell }
    RowEnd: Boolean;            { and the row ends here (the cell is the last of its row) }
    RowHead: Boolean;
    ColX: array of Integer;     { cell boundaries of the row, on its last cell }
    RowLeft: Integer;
  end;

  TImp = class
  private
    FD: RawByteString;
    FPos: Integer;
    FStack: array of TState;
    FCur: TState;
    FFonts: array of TFont;
    FColors: array of Cardinal;
    FStyles: array of TStyleRec;
    FPars: array of TPar;
    FPar: TPar;
    FDefFont, FCodePage: Integer;
    FDefSt: TState;
    FSkip: Integer;             { characters still to skip after \u }
    FName: string;              { text being collected: font name, style name, field instruction }
    FMarker: string;
    FCurFont, FCurStyle: Integer;
    FColR, FColG, FColB: Integer;
    FColSet: Boolean;
    FHex: string;
    FPicKind: Integer;          { 0 none, 1 png, 2 jpeg, 3 other }
    FPicW, FPicH, FPicSx, FPicSy: Integer;
    FRowX: array of Integer;
    FRowLeft: Integer;
    FRowCells: Integer;
    FRowHead: Boolean;
    FPendingBreak: Boolean;
    FWarnHF, FWarnFoot, FWarnPic, FWarnDraw, FWarnNest, FWarnCp: Boolean;
    FPaperW, FPaperH, FMarL, FMarR, FMarT, FMarB: Integer;
    FLandscape: Boolean;
    procedure Push;
    procedure Pop;
    procedure AddText(const s: UnicodeString);
    procedure AddByte(b: Integer);
    procedure Control(const w: string; HasN: Boolean; n: Integer);
    procedure EndPara;
    procedure EndGroupOf(d: TDest);
    procedure NewPar;
    procedure Parse;
    procedure Emit(Doc: TRichDoc; Warnings: TStrings);
    procedure FinishPicture;
    procedure SkipName(const w: string; var d: TDest);
  public
    procedure Run(Doc: TRichDoc; const Data: RawByteString; Warnings: TStrings);
  end;

const
  Cp1252: array[$80..$9F] of Word = (
    $20AC, $81, $201A, $0192, $201E, $2026, $2020, $2021, $02C6, $2030, $0160, $2039, $0152, $8D, $017D, $8F,
    $90, $2018, $2019, $201C, $201D, $2022, $2013, $2014, $02DC, $2122, $0161, $203A, $0153, $9D, $017E, $0178);

function LooksLikeRtf(const Data: RawByteString): Boolean;
begin
  Result := Copy(Data, 1, 5) = '{\rtf';
end;

function IsAlpha(c: Char): Boolean;
begin
  Result := c in ['a'..'z', 'A'..'Z'];
end;

function HexVal(c: Char): Integer;
begin
  case c of
    '0'..'9': Result := Ord(c) - 48;
    'a'..'f': Result := Ord(c) - 87;
    'A'..'F': Result := Ord(c) - 55;
  else Result := -1;
  end;
end;

function MapStyleName(const N: string): string;
var
  l: string;
begin
  l := LowerCase(N);
  Result := '';
  if (Copy(l, 1, 8) = 'heading ') and (Length(l) = 9) and (l[9] in ['1'..'6']) then Result := 'Heading ' + l[9]
  else if l = 'title' then Result := 'Title'
  else if (l = 'quote') then Result := 'Quote'
  else if (l = 'list bullet') then Result := 'List Bullet'
  else if (l = 'list number') then Result := 'List Number'
  else if (l = 'normal') or (l = 'default') or (l = 'default paragraph font') then Result := 'Normal';
end;

procedure InitState(out s: TState);
begin
  s := Default(TState);
  s.Dest := dNormal;
  s.Uc := 1;
  s.Align := pgLeft;
  s.Line := 100;
  s.StyleNum := -1;
  s.Font := -1;
end;

{ \pard and \plain }
procedure ResetPara(var s: TState);
begin
  s.Align := pgLeft;
  s.Left := 0; s.Right := 0; s.First := 0; s.Before := 0; s.After := 0;
  s.Line := 100;
  s.PageBreak := False;
  s.Keep := False;
  s.InTbl := False;
  s.StyleNum := -1;
  s.HasLs := False;
  s.Ilvl := 0;
  s.Tabs := nil;
  s.TabKind := taLeft;
  s.TabLead := tlNone;
end;

procedure ResetChar(var s: TState);
begin
  s.Bold := False; s.Italic := False; s.Under := False; s.Strike := False;
  s.Size := 0;
  s.Color := 0;
  s.Hi := 0;
  s.VA := 0;
  s.Font := -1;
end;

procedure TImp.Push;
begin
  SetLength(FStack, Length(FStack) + 1);
  FStack[High(FStack)] := FCur;
end;

procedure TImp.NewPar;
begin
  FPar := Default(TPar);
  FPar.Spans := nil;
end;

procedure TImp.Pop;
var
  d: TDest;
  link: string;
begin
  if Length(FStack) = 0 then Exit;
  d := FCur.Dest;
  link := '';
  if d = dFldInst then
  begin
    { HYPERLINK "address" }
    link := Trim(FName);
    if SameText(Copy(link, 1, 9), 'HYPERLINK') then
    begin
      link := Trim(Copy(link, 10, MaxInt));
      if (link <> '') and (link[1] = '"') then
      begin
        Delete(link, 1, 1);
        if Pos('"', link) > 0 then link := Copy(link, 1, Pos('"', link) - 1);
      end
      else if Pos(' ', link) > 0 then link := Copy(link, 1, Pos(' ', link) - 1);
    end
    else link := '';
  end;
  EndGroupOf(d);
  FCur := FStack[High(FStack)];
  SetLength(FStack, Length(FStack) - 1);
  if link <> '' then FCur.Link := link;    { the field group goes on: its result is the link text }
end;

procedure TImp.EndGroupOf(d: TDest);
var
  k: Integer;
begin
  case d of
    dFontTbl:
      ;
    dListText:
      FPar.Marker := FPar.Marker + FMarker;
    dPict:
      FinishPicture;
    dStyleName:
      begin
        k := High(FStyles);
        if k >= 0 then begin FStyles[k].Name := Trim(FName); FStyles[k].Mapped := MapStyleName(FStyles[k].Name); end;
      end;
  end;
end;

procedure TImp.AddText(const s: UnicodeString);
var
  sp: TSpan;
  n: Integer;
begin
  if s = '' then Exit;
  case FCur.Dest of
    dSkip, dStyleSheet, dColorTbl, dPict: Exit;
    dFontTbl, dStyleName, dFldInst: begin FName := FName + UTF8Encode(s); Exit; end;
    dListText: begin FMarker := FMarker + UTF8Encode(s); Exit; end;
  end;
  n := Length(FPar.Spans);
  if (n > 0) and (FPar.Spans[n - 1].Image = 0) and (FPar.Spans[n - 1].Bold = FCur.Bold) and (FPar.Spans[n - 1].Italic = FCur.Italic) and
     (FPar.Spans[n - 1].Under = FCur.Under) and (FPar.Spans[n - 1].Strike = FCur.Strike) and (FPar.Spans[n - 1].Font = FCur.Font) and
     (FPar.Spans[n - 1].Size = FCur.Size) and (FPar.Spans[n - 1].Color = FCur.Color) and (FPar.Spans[n - 1].Hi = FCur.Hi) and (FPar.Spans[n - 1].VA = FCur.VA) and (FPar.Spans[n - 1].Link = FCur.Link) then
  begin
    FPar.Spans[n - 1].Text := FPar.Spans[n - 1].Text + s;
    Exit;
  end;
  sp := Default(TSpan);
  sp.Text := s;
  sp.Bold := FCur.Bold; sp.Italic := FCur.Italic; sp.Under := FCur.Under; sp.Strike := FCur.Strike;
  sp.Font := FCur.Font; sp.Size := FCur.Size; sp.Color := FCur.Color; sp.Hi := FCur.Hi; sp.VA := FCur.VA; sp.Link := FCur.Link;
  SetLength(FPar.Spans, n + 1);
  FPar.Spans[n] := sp;
end;

{ a character of the file's code page }
procedure TImp.AddByte(b: Integer);
begin
  if FSkip > 0 then begin Dec(FSkip); Exit; end;
  if (b >= $80) and (b <= $9F) and ((FCodePage = 1252) or (FCodePage = 0)) then AddText(WideChar(Cp1252[b]))
  else AddText(WideChar(b));
end;

procedure TImp.EndPara;
var
  k: Integer;
begin
  if FCur.Dest in [dSkip, dStyleSheet, dColorTbl, dFontTbl, dPict, dFldInst, dStyleName] then Exit;
  if FCur.Dest = dListText then Exit;
  FPar.St := FCur;
  FPar.Mapped := '';
  if FCur.StyleNum >= 0 then
    for k := 0 to High(FStyles) do
      if FStyles[k].Num = FCur.StyleNum then begin FPar.Mapped := FStyles[k].Mapped; Break; end;
  if FPendingBreak then begin FPar.St.PageBreak := True; FPendingBreak := False; end;
  SetLength(FPars, Length(FPars) + 1);
  FPars[High(FPars)] := FPar;
  NewPar;
end;

procedure TImp.SkipName(const w: string; var d: TDest);
begin
  if (w = 'fonttbl') then d := dFontTbl
  else if (w = 'colortbl') then begin d := dColorTbl; FColSet := False; FColR := 0; FColG := 0; FColB := 0; end
  else if (w = 'stylesheet') then d := dStyleSheet
  else if (w = 'listtext') or (w = 'pntext') then begin d := dListText; FMarker := ''; end
  else if (w = 'pict') then
  begin
    d := dPict; FHex := ''; FPicKind := 0; FPicW := 0; FPicH := 0; FPicSx := 100; FPicSy := 100;
  end
  else if (w = 'fldinst') then begin d := dFldInst; FName := ''; end
  else if (w = 'info') or (w = 'listtable') or (w = 'listoverridetable') or (w = 'rsidtbl') or (w = 'pgdsctbl') or (w = 'revtbl') or
          (w = 'filetbl') or (w = 'template') or (w = 'private') or (w = 'xmlnstbl') or (w = 'mmathPr') or (w = 'pn') or
          (w = 'pnseclvl') or (w = 'bkmkstart') or (w = 'bkmkend') or (w = 'datastore') or (w = 'themedata') or (w = 'nonshppict') or
          (w = 'userprops') or (w = 'colorschememapping') or (w = 'latentstyles') or (w = 'generator') or (w = 'defchp') or
          (w = 'defpap') or (w = 'upr') or (w = 'ud') or (w = 'ftnsep') or (w = 'ftnsepc') or (w = 'aftnsep') or (w = 'aftnsepc') then
    d := dSkip
  else if (Copy(w, 1, 6) = 'header') or (Copy(w, 1, 6) = 'footer') then begin d := dSkip; FWarnHF := True; end
  else if (w = 'footnote') or (w = 'annotation') then begin d := dSkip; FWarnFoot := True; end
  else if (w = 'shp') or (w = 'shpinst') or (w = 'do') then begin d := dSkip; FWarnDraw := True; end;
end;

procedure TImp.FinishPicture;
var
  sp: TSpan;
  i, hi, n: Integer;
  bin: RawByteString;
begin
  if FPicKind = 3 then begin FWarnPic := True; Exit; end;
  if FPicKind = 0 then Exit;
  SetLength(bin, Length(FHex) div 2 + 1);
  n := 0;
  hi := -1;
  for i := 1 to Length(FHex) do
    if HexVal(FHex[i]) >= 0 then
      if hi < 0 then hi := HexVal(FHex[i])
      else begin Inc(n); bin[n] := Chr(hi * 16 + HexVal(FHex[i])); hi := -1; end;
  SetLength(bin, n);
  sp := Default(TSpan);
  sp.Image := 1;
  sp.Bin := bin;
  sp.ImgW := FPicW * FPicSx div 100;
  sp.ImgH := FPicH * FPicSy div 100;
  SetLength(FPar.Spans, Length(FPar.Spans) + 1);
  FPar.Spans[High(FPar.Spans)] := sp;
end;

procedure TImp.Control(const w: string; HasN: Boolean; n: Integer);
var
  k: Integer;
begin
  { destinations and the things in them that are not formatting }
  case FCur.Dest of
    dFontTbl:
      begin
        if w = 'f' then FCurFont := n;
        Exit;
      end;
    dColorTbl:
      begin
        if w = 'red' then begin FColR := n and 255; FColSet := True; end
        else if w = 'green' then begin FColG := n and 255; FColSet := True; end
        else if w = 'blue' then begin FColB := n and 255; FColSet := True; end;
        Exit;
      end;
    dPict:
      begin
        if w = 'pngblip' then FPicKind := 1
        else if w = 'jpegblip' then FPicKind := 2
        else if (w = 'emfblip') or (w = 'wmetafile') or (w = 'macpict') or (w = 'pmmetafile') or (w = 'dibitmap') or (w = 'wbitmap') then FPicKind := 3
        else if w = 'picwgoal' then FPicW := n
        else if w = 'pichgoal' then FPicH := n
        else if w = 'picscalex' then FPicSx := n
        else if w = 'picscaley' then FPicSy := n;
        Exit;
      end;
    dSkip, dFldInst:
      Exit;
    dListText:
      if not ((w = 'tab') or (w = 'bullet')) then Exit;
    dStyleSheet, dStyleName: ;
  end;

  { text }
  if w = 'par' then
  begin
    { a paragraph break inside a table cell: the cell is one paragraph }
    if FCur.InTbl then begin if Length(FPar.Spans) > 0 then AddText(' '); end else EndPara;
    Exit;
  end
  else if w = 'line' then begin AddText(' '); Exit; end
  else if w = 'tab' then begin AddText(#9); Exit; end
  else if w = 'emdash' then begin AddText(#$2014); Exit; end
  else if w = 'endash' then begin AddText(#$2013); Exit; end
  else if w = 'emspace' then begin AddText(#$2003); Exit; end
  else if w = 'enspace' then begin AddText(#$2002); Exit; end
  else if w = 'bullet' then begin AddText(#$2022); Exit; end
  else if w = 'lquote' then begin AddText(#$2018); Exit; end
  else if w = 'rquote' then begin AddText(#$2019); Exit; end
  else if w = 'ldblquote' then begin AddText(#$201C); Exit; end
  else if w = 'rdblquote' then begin AddText(#$201D); Exit; end
  else if w = 'u' then
  begin
    if n < 0 then n := n + 65536;
    AddText(WideChar(n));
    FSkip := FCur.Uc;
    Exit;
  end;

  { character formatting }
  if w = 'plain' then ResetChar(FCur)
  else if w = 'b' then FCur.Bold := (not HasN) or (n <> 0)
  else if w = 'i' then FCur.Italic := (not HasN) or (n <> 0)
  else if (w = 'ul') or (w = 'uld') or (w = 'uldb') or (w = 'ulw') or (w = 'ulth') then FCur.Under := (not HasN) or (n <> 0)
  else if w = 'ulnone' then FCur.Under := False
  else if w = 'strike' then FCur.Strike := (not HasN) or (n <> 0)
  else if w = 'fs' then FCur.Size := n
  else if w = 'f' then FCur.Font := n
  else if w = 'cf' then FCur.Color := n
  else if w = 'highlight' then FCur.Hi := n
  else if w = 'super' then FCur.VA := 1
  else if w = 'sub' then FCur.VA := 2
  else if w = 'nosupersub' then FCur.VA := 0
  else if w = 'uc' then FCur.Uc := n
  { paragraph formatting }
  else if w = 'pard' then ResetPara(FCur)
  else if w = 'ql' then FCur.Align := pgLeft
  else if w = 'qc' then FCur.Align := pgCenter
  else if w = 'qr' then FCur.Align := pgRight
  else if w = 'qj' then FCur.Align := pgJustify
  else if (w = 'li') or (w = 'lin') then FCur.Left := n
  else if (w = 'ri') or (w = 'rin') then FCur.Right := n
  else if w = 'fi' then FCur.First := n
  else if w = 'tqr' then FCur.TabKind := taRight
  else if w = 'tqc' then FCur.TabKind := taCenter
  else if w = 'tqdec' then FCur.TabKind := taDecimal
  else if w = 'tldot' then FCur.TabLead := tlDots
  else if w = 'tlhyph' then FCur.TabLead := tlDashes
  else if (w = 'tlul') or (w = 'tlth') then FCur.TabLead := tlLine
  else if w = 'tx' then
  begin
    if HasN and (n >= 0) then
    begin
      SetLength(FCur.Tabs, Length(FCur.Tabs) + 1);
      FCur.Tabs[High(FCur.Tabs)].Pos := n;
      FCur.Tabs[High(FCur.Tabs)].Align := FCur.TabKind;
      FCur.Tabs[High(FCur.Tabs)].Leader := FCur.TabLead;
      SortTabs(FCur.Tabs);
    end;
    FCur.TabKind := taLeft;
    FCur.TabLead := tlNone;
  end
  else if w = 'sb' then FCur.Before := n
  else if w = 'sa' then FCur.After := n
  else if w = 'sl' then begin if n > 0 then FCur.Line := n * 100 div 240 else FCur.Line := 100; end
  else if w = 'slmult' then begin if (n = 0) then FCur.Line := 100; end
  else if (w = 'pagebb') then FCur.PageBreak := True
  else if (w = 'page') then FPendingBreak := True
  else if w = 'keepn' then FCur.Keep := True
  else if w = 'ilvl' then FCur.Ilvl := n
  else if w = 'ls' then FCur.HasLs := n > 0
  else if w = 's' then
  begin
    if FCur.Dest = dStyleSheet then
    begin
      SetLength(FStyles, Length(FStyles) + 1);
      FStyles[High(FStyles)] := Default(TStyleRec);
      FStyles[High(FStyles)].Num := n;
      FCur.Dest := dStyleName;
      FName := '';
    end
    else
    begin
      FCur.StyleNum := n;
      for k := 0 to High(FStyles) do
        if (FStyles[k].Num = n) and (FStyles[k].Mapped = '') then
        begin
          { a style of the file with no style of mkwrite to go to: it is applied as the direct formatting it was }
          FCur.Bold := FStyles[k].St.Bold; FCur.Italic := FStyles[k].St.Italic; FCur.Under := FStyles[k].St.Under;
          FCur.Strike := FStyles[k].St.Strike; FCur.Size := FStyles[k].St.Size;
          if FStyles[k].St.Font >= 0 then FCur.Font := FStyles[k].St.Font;
          if FStyles[k].St.Color > 0 then FCur.Color := FStyles[k].St.Color;
          FCur.Align := FStyles[k].St.Align; FCur.Left := FStyles[k].St.Left; FCur.Right := FStyles[k].St.Right;
          FCur.First := FStyles[k].St.First; FCur.Before := FStyles[k].St.Before; FCur.After := FStyles[k].St.After;
          FCur.Line := FStyles[k].St.Line;
          Break;
        end;
    end;
  end
  { tables }
  else if w = 'trowd' then begin FRowX := nil; FRowCells := 0; FRowHead := False; FRowLeft := 0; end
  else if w = 'trleft' then FRowLeft := n
  else if w = 'cellx' then begin SetLength(FRowX, Length(FRowX) + 1); FRowX[High(FRowX)] := n; end
  else if w = 'trhdr' then FRowHead := True
  else if w = 'intbl' then FCur.InTbl := True
  else if w = 'itap' then begin if n > 1 then FWarnNest := True; end
  else if w = 'cell' then
  begin
    FCur.InTbl := True;
    EndPara;
    FPars[High(FPars)].CellEnd := True;
    Inc(FRowCells);
  end
  else if w = 'row' then
  begin
    if (FRowCells > 0) and (Length(FPars) > 0) then
    begin
      FPars[High(FPars)].RowEnd := True;
      FPars[High(FPars)].RowHead := FRowHead;
      FPars[High(FPars)].ColX := Copy(FRowX);
      FPars[High(FPars)].RowLeft := FRowLeft;
    end;
    FRowCells := 0;
  end
  { the document }
  else if w = 'deff' then FDefFont := n
  else if w = 'ansicpg' then
  begin
    FCodePage := n;
    if (n <> 1252) and (n <> 0) then FWarnCp := True;
  end
  else if w = 'paperw' then FPaperW := n
  else if w = 'paperh' then FPaperH := n
  else if w = 'margl' then FMarL := n
  else if w = 'margr' then FMarR := n
  else if w = 'margt' then FMarT := n
  else if w = 'margb' then FMarB := n
  else if w = 'landscape' then FLandscape := True;
end;

procedure TImp.Parse;
var
  c: Char;
  w: string;
  n, sign, hv, h2: Integer;
  HasN, star: Boolean;
  d: TDest;
  start: Integer;
  txt: UnicodeString;
begin
  FPos := 1;
  star := False;
  while FPos <= Length(FD) do
  begin
    c := FD[FPos];
    case c of
      #13, #10: Inc(FPos);
      '{':
        begin
          Push;
          Inc(FPos);
          star := False;
          { a group that opens with \* is a destination that may be unknown: it is dropped unless it is one we read }
          if (Copy(FD, FPos, 2) = '\*') then
          begin
            Inc(FPos, 2);
            star := True;
          end;
          if star then
          begin
            { peek the destination word }
            start := FPos;
            if (FPos <= Length(FD)) and (FD[FPos] = '\') then
            begin
              Inc(FPos);
              w := '';
              while (FPos <= Length(FD)) and IsAlpha(FD[FPos]) do begin w := w + FD[FPos]; Inc(FPos); end;
              d := FCur.Dest;
              if (w = 'fldinst') or (w = 'shppict') or (w = 'listtext') or (w = 'pntext') or (w = 'pn') then
              begin
                if w <> 'shppict' then SkipName(w, d);
                FCur.Dest := d;
                if (w = 'pn') then FCur.Dest := dSkip;
              end
              else
              begin
                FCur.Dest := dSkip;
              end;
              FPos := start;
              if FCur.Dest <> dSkip then
              begin
                { read the word again as a normal control word }
              end;
            end
            else
              FCur.Dest := dSkip;
          end;
        end;
      '}':
        begin
          Pop;
          Inc(FPos);
        end;
      '\':
        begin
          Inc(FPos);
          if FPos > Length(FD) then Break;
          c := FD[FPos];
          if IsAlpha(c) then
          begin
            w := '';
            while (FPos <= Length(FD)) and IsAlpha(FD[FPos]) do begin w := w + FD[FPos]; Inc(FPos); end;
            HasN := False;
            n := 0;
            sign := 1;
            if (FPos <= Length(FD)) and (FD[FPos] = '-') then begin sign := -1; Inc(FPos); end;
            while (FPos <= Length(FD)) and (FD[FPos] in ['0'..'9']) do
            begin
              HasN := True;
              n := n * 10 + Ord(FD[FPos]) - 48;
              Inc(FPos);
            end;
            n := n * sign;
            if (FPos <= Length(FD)) and (FD[FPos] = ' ') then Inc(FPos);   { the space that ends a control word }
            { a destination written without \* }
            d := FCur.Dest;
            if (d in [dNormal, dStyleSheet]) and (FCur.Dest <> dSkip) then
            begin
              SkipName(w, d);
              if d <> FCur.Dest then begin FCur.Dest := d; Continue; end;
            end;
            Control(w, HasN, n);
          end
          else
          begin
            case c of
              '''':
                begin
                  hv := -1; h2 := -1;
                  if FPos + 2 <= Length(FD) then begin hv := HexVal(FD[FPos + 1]); h2 := HexVal(FD[FPos + 2]); end;
                  if (hv >= 0) and (h2 >= 0) then
                  begin
                    if not (FCur.Dest in [dSkip, dPict, dColorTbl]) then AddByte(hv * 16 + h2);
                    Inc(FPos, 3);
                  end
                  else Inc(FPos);
                end;
              '\', '{', '}':
                begin
                  if FSkip > 0 then Dec(FSkip) else AddText(WideChar(c));
                  Inc(FPos);
                end;
              '~': begin AddText(#160); Inc(FPos); end;
              '_': begin AddText('-'); Inc(FPos); end;
              '-', ':', '|': Inc(FPos);
              '*': begin FCur.Dest := dSkip; Inc(FPos); end;
            else
              Inc(FPos);
            end;
          end;
        end;
    else
      begin
        { plain text up to the next special character }
        if FCur.Dest = dPict then
        begin
          start := FPos;
          while (FPos <= Length(FD)) and not (FD[FPos] in ['{', '}', '\']) do Inc(FPos);
          FHex := FHex + Copy(FD, start, FPos - start);
          Continue;
        end;
        if FCur.Dest = dSkip then
        begin
          while (FPos <= Length(FD)) and not (FD[FPos] in ['{', '}', '\']) do Inc(FPos);
          Continue;
        end;
        txt := '';
        while (FPos <= Length(FD)) and not (FD[FPos] in ['{', '}', '\', #13, #10]) do
        begin
          if (FCur.Dest = dFontTbl) or (FCur.Dest = dStyleName) then
          begin
            if FD[FPos] = ';' then
            begin
              if (FCur.Dest = dFontTbl) then
              begin
                if FCurFont >= 0 then
                begin
                  if FCurFont > High(FFonts) then SetLength(FFonts, FCurFont + 1);
                  FFonts[FCurFont].Name := Trim(FName);
                end;
                FName := '';
              end
              else begin
                FCur.Dest := dStyleSheet;
                if High(FStyles) >= 0 then
                begin
                  FStyles[High(FStyles)].Name := Trim(FName);
                  FStyles[High(FStyles)].Mapped := MapStyleName(FStyles[High(FStyles)].Name);
                  FStyles[High(FStyles)].St := FCur;
                end;
              end;
              Inc(FPos);
              Continue;
            end;
            FName := FName + FD[FPos];
            Inc(FPos);
            Continue;
          end;
          if FCur.Dest = dColorTbl then
          begin
            if FD[FPos] = ';' then
            begin
              if FColSet then
              begin
                SetLength(FColors, Length(FColors) + 1);
                FColors[High(FColors)] := (Cardinal(FColR) shl 16) or (Cardinal(FColG) shl 8) or Cardinal(FColB);
              end
              else
              begin
                SetLength(FColors, Length(FColors) + 1);
                FColors[High(FColors)] := $FFFFFFFF;
              end;
              FColSet := False; FColR := 0; FColG := 0; FColB := 0;
            end;
            Inc(FPos);
            Continue;
          end;
          if Ord(FD[FPos]) >= $80 then AddByte(Ord(FD[FPos]))
          else if FSkip > 0 then Dec(FSkip)
          else txt := txt + WideChar(Ord(FD[FPos]));
          Inc(FPos);
        end;
        if txt <> '' then AddText(txt);
      end;
    end;
  end;
  { text left without a paragraph mark }
  if Length(FPar.Spans) > 0 then EndPara;
end;

procedure TImp.Emit(Doc: TRichDoc; Warnings: TStrings);
var
  sizeCnt, fontCnt: array of Integer;
  i, j, k, bodySize, bodyFont, bestN, id, kind, level, a, b, r, c, cur, cols, nt, fi: Integer;
  p, blank: TPar;
  sp: TSpan;
  f: TRunFormat;
  e: TDocPos;
  pr: TParaProps;
  cp: TCharProps;
  st: TStyleDef;
  pg: TPageSetup;
  tp: TTableProps;
  sname, bodyName: string;
  numeric: Boolean;
  plan: array of TPar;
  rowCells, widths: array of Integer;
  firstOfTbl, tblRows, tblCols, tblHead: array of Integer;
  tblW: array of array of Integer;
  total, maxW, x0: Integer;
begin
  { the font and size most of the text has: they become those of Normal }
  SetLength(sizeCnt, 400);
  SetLength(fontCnt, Length(FFonts) + 1);
  for i := 0 to High(FPars) do
    for j := 0 to High(FPars[i].Spans) do
    begin
      sp := FPars[i].Spans[j];
      if sp.Image <> 0 then Continue;
      k := sp.Size;
      if k = 0 then k := 24;
      if k > 399 then k := 399;
      Inc(sizeCnt[k], Length(sp.Text));
      k := sp.Font;
      if k < 0 then k := FDefFont;
      if (k >= 0) and (k <= High(FFonts)) then Inc(fontCnt[k], Length(sp.Text));
    end;
  bodySize := 24; bestN := 0;
  for i := 1 to 399 do if sizeCnt[i] > bestN then begin bestN := sizeCnt[i]; bodySize := i; end;
  bodyFont := -1; bestN := 0;
  for i := 0 to High(FFonts) do if fontCnt[i] > bestN then begin bestN := fontCnt[i]; bodyFont := i; end;
  bodyName := '';
  if bodyFont >= 0 then bodyName := FFonts[bodyFont].Name;

  Doc.Clear;
  if Doc.FindStyle('Normal', i) then
  begin
    st := Doc.StyleAt(i);
    if bodyName <> '' then
    begin
      Include(st.Char.Has, cfName);
      st.Char.FontName := bodyName;
    end;
    Include(st.Char.Has, cfSize);
    st.Char.SizeHalfPt := bodySize;
    Doc.DefineStyle(st);
  end;

  { the page }
  if (FPaperW > 0) and (FPaperH > 0) then
  begin
    pg := Doc.PageSetup;
    pg.Width := FPaperW; pg.Height := FPaperH;
    if FMarL > 0 then pg.MarginLeft := FMarL;
    if FMarR > 0 then pg.MarginRight := FMarR;
    if FMarT > 0 then pg.MarginTop := FMarT;
    if FMarB > 0 then pg.MarginBottom := FMarB;
    Doc.PageSetup := pg;
  end;
  pg := Doc.PageSetup;
  maxW := pg.Width - pg.MarginLeft - pg.MarginRight;

  { each cell of a table is a paragraph of its own; short rows are filled up with empty cells }
  plan := nil;
  blank := Default(TPar);
  InitState(blank.St);
  i := 0;
  while i < Length(FPars) do
  begin
    if not FPars[i].CellEnd then
    begin
      SetLength(plan, Length(plan) + 1);
      plan[High(plan)] := FPars[i];
      Inc(i);
      Continue;
    end;
    a := i;
    b := i;
    while (b + 1 < Length(FPars)) and FPars[b + 1].CellEnd do Inc(b);
    rowCells := nil;
    cur := 0;
    cols := 0;
    for j := a to b do
    begin
      Inc(cur);
      if FPars[j].RowEnd or (j = b) then
      begin
        SetLength(rowCells, Length(rowCells) + 1);
        rowCells[High(rowCells)] := cur;
        if cur > cols then cols := cur;
        cur := 0;
      end;
    end;
    nt := 0;
    j := a;
    r := 0;
    while (r < Length(rowCells)) and FPars[j + rowCells[r] - 1].RowHead do begin Inc(nt); Inc(j, rowCells[r]); Inc(r); end;
    { widths from the first row }
    widths := nil;
    j := a + rowCells[0] - 1;
    if (Length(FPars[j].ColX) = cols) and (cols > 0) then
    begin
      SetLength(widths, cols);
      x0 := FPars[j].RowLeft;
      total := 0;
      for c := 0 to cols - 1 do
      begin
        widths[c] := FPars[j].ColX[c] - x0;
        x0 := FPars[j].ColX[c];
        if widths[c] < 200 then widths[c] := 200;
        Inc(total, widths[c]);
      end;
      if (total > maxW) and (total > 0) then
        for c := 0 to cols - 1 do widths[c] := widths[c] * maxW div total;
    end;
    SetLength(firstOfTbl, Length(firstOfTbl) + 1); firstOfTbl[High(firstOfTbl)] := Length(plan);
    SetLength(tblRows, Length(tblRows) + 1); tblRows[High(tblRows)] := Length(rowCells);
    SetLength(tblCols, Length(tblCols) + 1); tblCols[High(tblCols)] := cols;
    SetLength(tblHead, Length(tblHead) + 1); tblHead[High(tblHead)] := nt;
    SetLength(tblW, Length(tblW) + 1); tblW[High(tblW)] := widths;
    j := a;
    for r := 0 to High(rowCells) do
    begin
      for c := 0 to rowCells[r] - 1 do
      begin
        SetLength(plan, Length(plan) + 1);
        plan[High(plan)] := FPars[j];
        Inc(j);
      end;
      for c := rowCells[r] to cols - 1 do
      begin
        SetLength(plan, Length(plan) + 1);
        plan[High(plan)] := blank;
      end;
    end;
    i := b + 1;
  end;

  { the paragraphs }
  for i := 0 to High(plan) do
  begin
    p := plan[i];
    if i > 0 then Doc.InsertText(DocPos(i - 1, Doc.ParaLength(i - 1)), #10, EmptyFormat);
    e := DocPos(i, 0);
    for j := 0 to High(p.Spans) do
    begin
      sp := p.Spans[j];
      f := EmptyFormat;
      if sp.Image <> 0 then
      begin
        id := Doc.AddImage(sp.Bin, '');
        if id > 0 then e := Doc.InsertImage(e, id, sp.ImgW, sp.ImgH, f) else FWarnPic := True;
        Continue;
      end;
      cp := Default(TCharProps);
      if sp.Link <> '' then
      begin
        f.Style := 'Hyperlink';
        f.Link := sp.Link;
      end
      else
      begin
        if sp.Bold and (p.Mapped = '') then begin Include(cp.Has, cfBold); Include(cp.Flags, ffBold); end;
        if sp.Italic then begin Include(cp.Has, cfItalic); Include(cp.Flags, ffItalic); end;
        if sp.Under then begin Include(cp.Has, cfUnderline); Include(cp.Flags, ffUnderline); end;
        if (sp.Color > 0) and (sp.Color <= High(FColors)) and (FColors[sp.Color] <> $FFFFFFFF) and (p.Mapped = '') then
        begin
          Include(cp.Has, cfColor);
          cp.Color := FColors[sp.Color];
        end;
        if (sp.Hi > 0) and (sp.Hi <= High(FColors)) and (FColors[sp.Hi] <> $FFFFFFFF) then
        begin
          Include(cp.Has, cfHighlight);
          cp.Highlight := HighlightOn or FColors[sp.Hi];
        end;
      end;
      if sp.Strike then begin Include(cp.Has, cfStrike); Include(cp.Flags, ffStrike); end;
      if sp.VA = 1 then begin cp.Has := cp.Has + [cfSuper, cfSub]; Include(cp.Flags, ffSuper); end
      else if sp.VA = 2 then begin cp.Has := cp.Has + [cfSuper, cfSub]; Include(cp.Flags, ffSub); end;
      if (sp.Size > 0) and (sp.Size <> bodySize) and (p.Mapped = '') then
      begin
        Include(cp.Has, cfSize);
        cp.SizeHalfPt := sp.Size;
      end;
      fi := sp.Font;
      if fi < 0 then fi := FDefFont;
      if (fi >= 0) and (fi <= High(FFonts)) and (p.Mapped = '') and (FFonts[fi].Name <> '') and (FFonts[fi].Name <> bodyName) then
      begin
        Include(cp.Has, cfName);
        cp.FontName := FFonts[fi].Name;
      end;
      f.Props := cp;
      e := Doc.InsertText(e, sp.Text, f);
    end;
    { the style and the paragraph's own formatting }
    sname := p.Mapped;
    if sname = '' then sname := 'Normal';
    numeric := False;
    kind := 0;
    level := 0;
    if p.Marker <> '' then
    begin
      for k := 1 to Length(p.Marker) do if p.Marker[k] in ['0'..'9', 'a'..'z', 'A'..'Z'] then numeric := True;
      if numeric then kind := 2 else kind := 1;
    end
    else if p.St.HasLs and (p.Mapped = '') then kind := 1;
    if (kind <> 0) and ((p.Mapped = '') or (p.Mapped = 'Normal')) then
    begin
      if kind = 1 then sname := 'List Bullet' else sname := 'List Number';
      level := p.St.Ilvl;
      if level > 8 then level := 8;
    end;
    Doc.SetParaStyle(i, i, sname);
    pr := Default(TParaProps);
    if (kind = 0) and (p.Mapped = '') then
    begin
      if p.St.Left <> 0 then begin Include(pr.Has, pfLeft); pr.V.LeftIndent := p.St.Left; end;
      if p.St.First <> 0 then begin Include(pr.Has, pfFirst); pr.V.FirstIndent := p.St.First; end;
    end;
    if (p.St.Right <> 0) and (p.Mapped = '') then begin Include(pr.Has, pfRight); pr.V.RightIndent := p.St.Right; end;
    if Length(p.St.Tabs) > 0 then begin Include(pr.Has, pfTabs); pr.V.Tabs := Copy(p.St.Tabs); end;
    if p.St.Align <> pgLeft then begin Include(pr.Has, pfAlign); pr.V.Align := p.St.Align; end;
    if (p.Mapped = '') or (p.Mapped = 'Normal') then
    begin
      if p.St.Before <> 0 then begin Include(pr.Has, pfBefore); pr.V.SpaceBefore := p.St.Before; end;
      if p.St.After <> 0 then begin Include(pr.Has, pfAfter); pr.V.SpaceAfter := p.St.After; end;
      if p.St.Line <> 100 then begin Include(pr.Has, pfLine); pr.V.LinePercent := p.St.Line; end;
    end;
    if p.St.PageBreak then begin Include(pr.Has, pfBreak); pr.V.BreakBefore := True; end;
    if p.St.Keep then begin Include(pr.Has, pfKeep); pr.V.KeepNext := True; end;
    if level > 0 then
    begin
      Include(pr.Has, pfList);
      pr.V.ListKind := Doc.ParaStyle(i).ListKind;
      pr.V.ListLevel := level;
    end;
    if pr.Has <> [] then Doc.ApplyPara(i, i, pr);
  end;
  { the paragraphs of the tables become cells; from the last table back, so the numbers of the others stay right }
  for k := High(firstOfTbl) downto 0 do
  begin
    Doc.ConvertToTable(firstOfTbl[k], tblRows[k], tblCols[k], tblHead[k]);
    if Length(tblW[k]) = tblCols[k] then
    begin
      tp := Doc.TableProps(firstOfTbl[k]);
      if Length(tp.Cols) = tblCols[k] then
      begin
        tp.Cols := tblW[k];
        Doc.SetTableProps(firstOfTbl[k], tp);
      end;
    end;
  end;
  Doc.ClearUndo;

  if Warnings <> nil then
  begin
    if FWarnHF then Warnings.Add('Headers and footers were not imported.');
    if FWarnFoot then Warnings.Add('Footnotes and comments were left out.');
    if FWarnPic then Warnings.Add('Pictures that are not PNG or JPEG were left out.');
    if FWarnDraw then Warnings.Add('Drawings and shapes were left out.');
    if FWarnNest then Warnings.Add('Tables inside tables were imported as one table.');
    if FWarnCp then Warnings.Add('The text is not in the Western code page: accented letters may be wrong.');
  end;
end;

procedure TImp.Run(Doc: TRichDoc; const Data: RawByteString; Warnings: TStrings);
begin
  FD := Data;
  InitState(FCur);
  FDefSt := FCur;
  FStack := nil;
  FFonts := nil;
  FColors := nil;
  FStyles := nil;
  FPars := nil;
  FCurFont := -1;
  FDefFont := 0;
  FCodePage := 1252;
  FSkip := 0;
  FPicSx := 100; FPicSy := 100;
  NewPar;
  Parse;
  Emit(Doc, Warnings);
end;

procedure ImportRtf(Doc: TRichDoc; const Data: RawByteString; Warnings: TStrings);
var
  imp: TImp;
begin
  if not LooksLikeRtf(Data) then raise Exception.Create('This is not an RTF file');
  imp := TImp.Create;
  try
    imp.Run(Doc, Data, Warnings);
  finally
    imp.Free;
  end;
end;

end.

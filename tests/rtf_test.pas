program rtf_test;
{$mode objfpc}{$H+}
uses SysUtils, Classes, uRich, uRtf;

const
  BS = '\';

var
  fails: Integer = 0;
  d: TRichDoc;
  w: TStringList;
  k: Integer;
  pa: TPara;
  tb: TTableProps;

procedure Check(c: Boolean; const msg: string);
begin
  if not c then begin Inc(fails); WriteLn('FAIL: ', msg); end;
end;

function Rtf(const body: string): string;
begin
  Result := '{' + BS + 'rtf1' + BS + 'ansi' + BS + 'deff0{' + BS + 'fonttbl{' + BS + 'f0 Arial;}{' + BS + 'f1 Courier New;}}' +
    '{' + BS + 'colortbl;' + BS + 'red255' + BS + 'green0' + BS + 'blue0;}' + body + '}';
end;

function Load(const body: string): TRichDoc;
begin
  Result := TRichDoc.Create;
  w.Clear;
  ImportRtf(Result, Rtf(body), w);
end;

begin
  w := TStringList.Create;

  { text, characters and paragraphs }
  d := TRichDoc.Create;
  ImportRtf(d, Rtf(BS + 'pard Hello ' + BS + 'b bold' + BS + 'b0  and ' + BS + 'i italic' + BS + 'i0 , caf' + BS + '''e9 ' + BS + 'u8364?' + BS + 'par' +
    BS + 'pard' + BS + 'qc' + BS + 'li720 Centered' + BS + 'par'), w);
  Check(d.ParaCount = 2, 'two paragraphs: ' + IntToStr(d.ParaCount));
  Check(d.PlainText = 'Hello bold and italic, caf'#$E9' '#$20AC#10'Centered', 'text');
  Check(d.ParaStyle(1).Align = pgCenter, 'centered');
  Check(d.ParaStyle(1).LeftIndent = 720, 'left indent');
  pa := d.ParaAt(0);
  Check((Length(pa.Runs) >= 3) and (pa.Runs[1].Text = 'bold') and (cfBold in pa.Runs[1].Fmt.Props.Has) and (ffBold in pa.Runs[1].Fmt.Props.Flags), 'bold run');
  Check(not (cfBold in pa.Runs[0].Fmt.Props.Has), 'plain run');
  d.Free;

  { the font and size most of the text has go to Normal; other fonts and sizes stay direct }
  d := Load(BS + 'pard' + BS + 'fs28 Body text in the body size ' + BS + 'f1' + BS + 'fs20 code' + BS + 'par');
  d.FindStyle('Normal', k);
  Check((d.StyleAt(k).Char.FontName = 'Arial') and (d.StyleAt(k).Char.SizeHalfPt = 28), 'Normal gets the body font and size');
  pa := d.ParaAt(0);
  Check((Length(pa.Runs) = 2) and not (cfSize in pa.Runs[0].Fmt.Props.Has) and (cfSize in pa.Runs[1].Fmt.Props.Has) and
        (pa.Runs[1].Fmt.Props.SizeHalfPt = 20) and (pa.Runs[1].Fmt.Props.FontName = 'Courier New'), 'other font and size are direct');
  d.Free;

  { styles of the file }
  d := Load('{' + BS + 'stylesheet{' + BS + 'ql Normal;}{' + BS + 's1' + BS + 'b' + BS + 'fs40 heading 1;}{' + BS + 's2' + BS + 'i' + BS + 'fs30 My Own;}}' +
    BS + 'pard' + BS + 'plain' + BS + 's1 Chapter' + BS + 'par' + BS + 'pard' + BS + 'plain' + BS + 's2 Odd' + BS + 'par' + BS + 'pard' + BS + 'plain Plain' + BS + 'par');
  Check(d.ParaStyleName(0) = 'Heading 1', 'heading 1 maps to Heading 1: ' + d.ParaStyleName(0));
  Check(not (cfSize in d.ParaAt(0).Runs[0].Fmt.Props.Has), 'a mapped style brings no direct size');
  Check((d.ParaStyleName(1) = 'Normal') and (ffItalic in d.ParaAt(1).Runs[0].Fmt.Props.Flags) and (d.ParaAt(1).Runs[0].Fmt.Props.SizeHalfPt = 30), 'an unknown style is kept as direct formatting');
  d.Free;

  { lists, from the text the writer put in front of the items }
  d := Load('{' + BS + '*' + BS + 'listtable}' + BS + 'pard{' + BS + 'listtext' + BS + 'f2' + BS + '''b7' + BS + 'tab}' + BS + 'ls1 one' + BS + 'par' +
    BS + 'pard{' + BS + 'listtext 1.' + BS + 'tab}' + BS + 'ls2' + BS + 'ilvl1 two' + BS + 'par');
  Check(d.PlainText = 'one'#10'two', 'list text is not part of the text: ' + IntToStr(Length(d.PlainText)));
  Check((d.ParaStyle(0).ListKind = lkBullet) and (d.ParaStyle(1).ListKind = lkNumber) and (d.ParaStyle(1).ListLevel = 1), 'bullet and numbered items');
  d.Free;

  { a table }
  d := Load(BS + 'trowd' + BS + 'trhdr' + BS + 'cellx3000' + BS + 'cellx6000' + BS + 'pard' + BS + 'intbl A' + BS + 'cell' + BS + 'pard' + BS + 'intbl B' + BS + 'cell' + BS + 'row' +
    BS + 'trowd' + BS + 'cellx3000' + BS + 'cellx6000' + BS + 'pard' + BS + 'intbl C' + BS + 'cell' + BS + 'row' +
    BS + 'pard After' + BS + 'par');
  Check(d.ParaCount = 5, 'a table of 4 cells and a paragraph: ' + IntToStr(d.ParaCount));
  Check((d.ParaAt(0).Cell.Table > 0) and (d.ParaAt(3).Cell.Table = d.ParaAt(0).Cell.Table) and (d.ParaAt(4).Cell.Table = 0), 'cells');
  tb := d.TableProps(0);
  Check((Length(tb.Cols) = 2) and (tb.HeaderRows = 1) and (tb.Cols[0] = 3000), 'columns and header row');
  d.Free;

  { a hyperlink, a picture of another kind, things that are left out }
  d := Load('{' + BS + 'header Header text}' + BS + 'pard See {' + BS + 'field{' + BS + '*' + BS + 'fldinst HYPERLINK "http://example.org/"}{' + BS + 'fldrslt the site}} now' + BS + 'par' +
    '{' + BS + 'pict' + BS + 'wmetafile8 0102}' + '{' + BS + '*' + BS + 'unknown text that must not show}');
  Check(d.PlainText = 'See the site now', 'text with a link');
  Check(d.ParaAt(0).Runs[1].Fmt.Link = 'http://example.org/', 'link target');
  Check(w.Count = 2, 'warnings for the header and the picture: ' + IntToStr(w.Count));
  d.Free;

  { a PNG picture }
  d := Load(BS + 'pard{' + BS + 'pict' + BS + 'pngblip' + BS + 'picwgoal1440' + BS + 'pichgoal720 ' +
    '89504E470D0A1A0A0000000D4948445200000001000000010806000000' + '1F15C4890000000D49444154789C63F8FFFF3F0005FE02FEA7D1C7F00000000049454E44AE426082}' + BS + 'par');
  Check(d.ImageCount = 1, 'the picture is kept: ' + IntToStr(d.ImageCount));
  d.Free;

  { tab stops }
  d := Load(BS + 'pard' + BS + 'tx720' + BS + 'tqr' + BS + 'tldot' + BS + 'tx3600' + BS + 'tqdec' + BS + 'tx5000 a' + BS + 'tab b' + BS + 'par' + BS + 'pard plain' + BS + 'par');
  Check((Length(d.ParaStyle(0).Tabs) = 3) and (d.ParaStyle(0).Tabs[0].Pos = 720) and (d.ParaStyle(0).Tabs[0].Align = taLeft) and
        (d.ParaStyle(0).Tabs[1].Align = taRight) and (d.ParaStyle(0).Tabs[1].Leader = tlDots) and (d.ParaStyle(0).Tabs[0].Leader = tlNone) and (d.ParaStyle(0).Tabs[2].Align = taDecimal), 'tab stops');
  Check(Length(d.ParaStyle(1).Tabs) = 0, 'pard clears tab stops');
  d.Free;

  w.Free;
  if fails = 0 then WriteLn('all rtf tests passed') else Halt(1);
end.

program odt_dump;
{ prints what mkwrite makes of an .odt file: mkwrite style sheet and paragraphs (a debugging aid) }
{$mode objfpc}{$H+}
uses SysUtils, Classes, uRich, uOdt;
var
  d: TRichDoc;
  w: TStringList;
  i, j: Integer;
  s: TStyleDef;
  r: TRun;
begin
  d := TRichDoc.Create;
  w := TStringList.Create;
  LoadOdt(d, ParamStr(1), w);
  for i := 0 to d.StyleCount - 1 do
  begin
    s := d.StyleAt(i);
    WriteLn('style [', s.Name, '] based=[', s.BasedOn, '] next=[', s.NextStyle, '] role=[', s.Role, '] outline=', s.OutlineLevel,
      ' size=', BoolToStr(cfSize in s.Char.Has, True), ':', s.Char.SizeHalfPt, ' bold=', BoolToStr(cfBold in s.Char.Has, True),
      ' left=', s.Para.V.LeftIndent);
  end;
  for i := 0 to d.ParaCount - 1 do
  begin
    Write('para [', d.ParaStyleName(i), '] ', d.ParaStyle(i).Align, ' ');
    for j := 0 to d.RunCount(i) - 1 do
    begin
      r := d.Run(i, j);
      Write('{', string(UTF8Encode(r.Text)), '|', r.Fmt.Style, '|', d.ResolveRun(i, j).SizeHalfPt, '}');
    end;
    WriteLn;
  end;
  for i := 0 to w.Count - 1 do WriteLn('WARNING: ', w[i]);
end.

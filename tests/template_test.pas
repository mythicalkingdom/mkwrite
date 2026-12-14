program template_test;
{$mode objfpc}{$H+}
uses {$IFDEF UNIX}cwstring,{$ENDIF} SysUtils, Classes, uRich, uOdt, uTemplates;

var
  fails: Integer = 0;
  d, e: TRichDoc;
  k: Integer;
  names: TStringList;

procedure Check(c: Boolean; const msg: string);
begin
  if not c then begin Inc(fails); WriteLn('FAIL: ', msg); end;
end;

begin
  for k := 0 to BuiltInCount - 1 do
  begin
    d := TRichDoc.Create;
    BuildTemplate(k, d);
    Check(d.ParaCount >= 8, BuiltInNames[k] + ' has its paragraphs: ' + IntToStr(d.ParaCount));
    Check(d.PlainText <> '', BuiltInNames[k] + ' has text');
    d.Free;
  end;
  d := TRichDoc.Create;
  BuildTemplate(0, d);
  Check(d.ParaStyle(0).Align = pgRight, 'the letter starts with your address on the right');
  Check(d.ParaStyle(5).Align = pgLeft, 'and a paragraph after it is not right aligned: ' + IntToStr(Ord(d.ParaStyle(5).Align)));
  d.Free;
  d := TRichDoc.Create;
  BuildTemplate(1, d);
  Check(d.ParaStyleName(0) = 'Title', 'the resume starts with a title');
  Check(d.ParaStyleName(2) = 'Heading 1', 'then headings');
  Check(d.ParaStyle(7).ListKind <> lkNone, 'and bullets');
  d.Free;
  Check(SafeName('a/b:c*') = 'abc', 'file names are made safe: ' + SafeName('a/b:c*'));
  Check(SafeName('..hid') = 'hid', 'no leading dots');
  { a user template is an ODT file in the folder of templates }
  d := TRichDoc.Create;
  d.SetPlainText('my letter head');
  ForceDirectories(TemplateDir);
  SaveOdt(d, UserTemplatePath('zz-test-template'));
  names := TStringList.Create;
  UserTemplates(names);
  Check(names.IndexOf('zz-test-template') >= 0, 'it is listed');
  e := TRichDoc.Create;
  LoadOdt(e, UserTemplatePath('zz-test-template'));
  Check(e.PlainText = 'my letter head', 'and opens');
  DeleteFile(UserTemplatePath('zz-test-template'));
  names.Free;
  d.Free;
  e.Free;
  if fails = 0 then WriteLn('all template tests passed') else Halt(1);
end.

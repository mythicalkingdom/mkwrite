program print_test;
{$mode objfpc}{$H+}
{ the parts of printing that need no printer: the page count, the list of printers, and the answer when the printer is not there
  (on Linux: the PDF is made and handed to lp, which refuses a printer that does not exist) }
uses SysUtils, Classes, uRich, uPrint;

var
  fails: Integer = 0;
  d: TRichDoc;
  names: TStringList;
  def: Integer;
  err: string;
  i: Integer;
  s: UnicodeString;

procedure Check(c: Boolean; const msg: string);
begin
  if not c then begin Inc(fails); WriteLn('FAIL: ', msg); end;
end;

begin
  d := TRichDoc.Create;
  Check(PageCountOf(d) = 1, 'an empty document is one page');
  s := '';
  for i := 1 to 400 do s := s + 'A line of text that fills the page a little more.'#10;
  d.SetPlainText(s);
  Check(PageCountOf(d) > 3, 'a long document is several pages: ' + IntToStr(PageCountOf(d)));
  names := TStringList.Create;
  ListPrinters(names, def);
  Check((def = -1) or ((def >= 0) and (def < names.Count)), 'the default printer is one of them');
  {$IFNDEF WINDOWS}
  Check(not PrintDocument(d, 'no-such-printer-mkwrite', 'test', 1, 1, 1, err), 'a printer that is not there is refused');
  Check(err <> '', 'and says so: ' + err);
  {$ENDIF}
  names.Free;
  d.Free;
  if fails = 0 then WriteLn('all printing tests passed') else Halt(1);
end.

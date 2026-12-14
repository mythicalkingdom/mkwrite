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
  i, k: Integer;
  s: UnicodeString;
  ps: TPageSetup;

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
  { other paper: the page setup to print with, and the page count it gives; the document itself is left alone }
  ps := d.PageSetup;
  Check((PageSetupFor(ps, 3, 0).Width = 11906) and (PageSetupFor(ps, 3, 0).Height = 16838), 'A4 portrait');
  Check((PageSetupFor(ps, 1, 2).Width = 15840) and (PageSetupFor(ps, 1, 2).Height = 12240), 'Letter landscape');
  Check((PageSetupFor(ps, 0, 2).Width = ps.Height) and (PageSetupFor(ps, 0, 2).Height = ps.Width), 'the document paper turned');
  Check(PageSetupFor(ps, 0, 0).Width = ps.Width, 'nothing chosen leaves it');
  k := PageCountOf(d);
  Check(PageCountOn(d, PageSetupFor(ps, 4, 0)) > k, 'smaller paper needs more pages');
  Check(PageCountOn(d, PageSetupFor(ps, 2, 0)) < k, 'longer paper needs fewer pages');
  Check((d.PageSetup.Width = ps.Width) and (PageCountOf(d) = k), 'the document is as it was');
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

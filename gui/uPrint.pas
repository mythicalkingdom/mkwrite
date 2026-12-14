unit uPrint;
{$mode objfpc}{$H+}
{ Printing. On Linux the document is made into a PDF and handed to CUPS (the `lp` command), which every printer there takes.
  On Windows the pages are drawn straight on the printer's device context, with the same layout as the PDF. }

interface

uses
  Classes, SysUtils, uRich;

{ the printers the system knows; Default is the index of the one it prefers (-1 = none known) }
function ListPrinters(Names: TStrings; out Default: Integer): Boolean;

{ the number of pages the document comes to }
function PageCountOf(Doc: TRichDoc): Integer;

{ prints pages FromPage..ToPage (1-based) Copies times; False with Err filled in when it could not be done }
function PrintDocument(Doc: TRichDoc; const Printer, Title: string; Copies, FromPage, ToPage: Integer; out Err: string): Boolean;

{ the same on other paper: the page setup Over is used for the printing only, the document is left as it was }
function PageCountOn(Doc: TRichDoc; const Over: TPageSetup): Integer;
function PrintDocumentOn(Doc: TRichDoc; const Over: TPageSetup; const Printer, Title: string; Copies, FromPage, ToPage: Integer; out Err: string): Boolean;

implementation

uses
{$IFDEF WINDOWS}
  Windows, WinSpool, Graphics, Math, uPrintDraw, uPdf;
{$ELSE}
  Process, Math, uPdf;
{$ENDIF}

function PageCountOf(Doc: TRichDoc): Integer;
var
  pl: TPrintLayout;
begin
  pl := TPrintLayout.Create(Doc);
  try
    Result := pl.Layout.PageCount;
  finally
    pl.Free;
  end;
end;

function PageCountOn(Doc: TRichDoc; const Over: TPageSetup): Integer;
var
  orig: TPageSetup;
begin
  orig := Doc.PageSetup;
  Doc.SetPageQuiet(Over);
  try
    Result := PageCountOf(Doc);
  finally
    Doc.SetPageQuiet(orig);
  end;
end;

function PrintDocumentOn(Doc: TRichDoc; const Over: TPageSetup; const Printer, Title: string; Copies, FromPage, ToPage: Integer; out Err: string): Boolean;
var
  orig: TPageSetup;
begin
  orig := Doc.PageSetup;
  Doc.SetPageQuiet(Over);
  try
    Result := PrintDocument(Doc, Printer, Title, Copies, FromPage, ToPage, Err);
  finally
    Doc.SetPageQuiet(orig);
  end;
end;

{$IFDEF WINDOWS}

function ListPrinters(Names: TStrings; out Default: Integer): Boolean;
var
  needed, returned, len: DWORD;
  buf: array of Byte;
  p: PPRINTER_INFO_4W;
  i: Integer;
  def: array[0..511] of WideChar;
  dn: string;
begin
  Names.Clear;
  Default := -1;
  needed := 0;
  returned := 0;
  EnumPrintersW(PRINTER_ENUM_LOCAL or PRINTER_ENUM_CONNECTIONS, nil, 4, nil, 0, @needed, @returned);
  if needed > 0 then
  begin
    SetLength(buf, needed);
    if EnumPrintersW(PRINTER_ENUM_LOCAL or PRINTER_ENUM_CONNECTIONS, nil, 4, @buf[0], needed, @needed, @returned) then
    begin
      p := PPRINTER_INFO_4W(@buf[0]);
      for i := 0 to Integer(returned) - 1 do
      begin
        Names.Add(UTF8Encode(UnicodeString(p^.pPrinterName)));
        Inc(p);
      end;
    end;
  end;
  len := Length(def);
  if GetDefaultPrinterW(@def[0], @len) then
  begin
    dn := UTF8Encode(UnicodeString(PWideChar(@def[0])));
    Default := Names.IndexOf(dn);
  end;
  if (Default < 0) and (Names.Count > 0) then Default := 0;
  Result := Names.Count > 0;
end;

function PrintDocument(Doc: TRichDoc; const Printer, Title: string; Copies, FromPage, ToPage: Integer; out Err: string): Boolean;
var
  dc: HDC;
  di: DOCINFOW;
  pl: TPrintLayout;
  cv: TCanvas;
  nm, ttl: UnicodeString;
  c, pg: Integer;
  sx, sy: Double;
  ox, oy: Integer;
begin
  Result := False;
  Err := '';
  nm := UTF8Decode(Printer);
  dc := CreateDCW('WINSPOOL', PWideChar(nm), nil, nil);
  if dc = 0 then begin Err := 'The printer ' + Printer + ' cannot be used.'; Exit; end;
  pl := TPrintLayout.Create(Doc);
  cv := TCanvas.Create;
  try
    ttl := UTF8Decode(Title);
    di := Default(DOCINFOW);
    di.cbSize := SizeOf(di);
    di.lpszDocName := PWideChar(ttl);
    if StartDocW(dc, @di) <= 0 then begin Err := 'The printer did not accept the document.'; Exit; end;
    sx := GetDeviceCaps(dc, LOGPIXELSX) / 96;
    sy := GetDeviceCaps(dc, LOGPIXELSY) / 96;
    ox := GetDeviceCaps(dc, PHYSICALOFFSETX);
    oy := GetDeviceCaps(dc, PHYSICALOFFSETY);
    cv.Handle := dc;
    FromPage := Max(1, FromPage);
    ToPage := Min(pl.Layout.PageCount, ToPage);
    for c := 1 to Max(1, Copies) do
      for pg := FromPage to ToPage do
      begin
        StartPage(dc);
        cv.Refresh;
        DrawPage(Doc, pl, pg - 1, cv, sx, sy, ox, oy);
        EndPage(dc);
      end;
    EndDoc(dc);
    Result := True;
  finally
    cv.Handle := 0;
    cv.Free;
    pl.Free;
    DeleteDC(dc);
  end;
end;

{$ELSE}

function ListPrinters(Names: TStrings; out Default: Integer): Boolean;
var
  s, dn: string;
  sl: TStringList;
  i, k: Integer;
begin
  Names.Clear;
  Default := -1;
  Result := False;
  sl := TStringList.Create;
  try
    try
      if not RunCommand('lpstat', ['-e'], s) then s := '';
    except
      s := '';
    end;
    sl.Text := s;
    for i := 0 to sl.Count - 1 do
      if Trim(sl[i]) <> '' then Names.Add(Trim(sl[i]));
    try
      if RunCommand('lpstat', ['-d'], s) then
      begin
        k := Pos(':', s);
        if k > 0 then
        begin
          dn := Trim(Copy(s, k + 1, 200));
          Default := Names.IndexOf(dn);
        end;
      end;
    except
    end;
  finally
    sl.Free;
  end;
  if (Default < 0) and (Names.Count > 0) then Default := 0;
  Result := Names.Count > 0;
end;

function PrintDocument(Doc: TRichDoc; const Printer, Title: string; Copies, FromPage, ToPage: Integer; out Err: string): Boolean;
var
  tmp, outp: string;
  args: array of string;
  total: Integer;
begin
  Result := False;
  Err := '';
  tmp := GetTempFileName(GetTempDir, 'mkw') + '.pdf';
  try
    try
      ExportPdf(Doc, tmp);
    except
      on E: Exception do begin Err := 'The pages could not be made: ' + E.Message; Exit; end;
    end;
    total := PageCountOf(Doc);
    SetLength(args, 0);
    SetLength(args, 6);
    args[0] := '-d'; args[1] := Printer;
    args[2] := '-n'; args[3] := IntToStr(Max(1, Copies));
    args[4] := '-t'; args[5] := Title;
    if (FromPage > 1) or (ToPage < total) then
    begin
      SetLength(args, 8);
      args[6] := '-o';
      args[7] := 'page-ranges=' + IntToStr(Max(1, FromPage)) + '-' + IntToStr(Max(FromPage, ToPage));
    end;
    SetLength(args, Length(args) + 1);
    args[High(args)] := tmp;
    outp := '';
    try
      if not RunCommand('lp', args, outp) then
      begin
        Err := Trim(outp);
        if Err = '' then Err := 'The print command (lp) failed. Is CUPS installed?';
        Exit;
      end;
    except
      on E: Exception do begin Err := 'The print command (lp) could not be run: ' + E.Message; Exit; end;
    end;
    Result := True;
  finally
    DeleteFile(tmp);
  end;
end;

{$ENDIF}

end.

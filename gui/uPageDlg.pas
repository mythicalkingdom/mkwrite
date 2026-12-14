unit uPageDlg;
{$mode objfpc}{$H+}
{ The Page Setup dialog: paper size, orientation and margins (in inches). }

interface

uses
  Classes, SysUtils, Math, Forms, Controls, StdCtrls, Dialogs, uRich, uTheme, uFlat;

function PageSetupDialog(Owner: TComponent; var ps: TPageSetup): Boolean;

implementation

const
  PaperNames: array[0..4] of string = ('Letter (8.5 x 11 in)', 'Legal (8.5 x 14 in)', 'A4 (210 x 297 mm)', 'A5 (148 x 210 mm)', 'Custom');
  PaperW: array[0..3] of Integer = (12240, 12240, 11906, 8391);
  PaperH: array[0..3] of Integer = (15840, 20160, 16838, 11906);

var
  FS: TFormatSettings;

function InchStr(tw: Integer): string;
begin
  Result := FormatFloat('0.##', tw / 1440, FS);
end;

function ParseInch(const s: string; var tw: Integer): Boolean;
var
  v: Double;
begin
  Result := TryStrToFloat(Trim(StringReplace(s, ',', '.', [])), v, FS) and (v >= 0) and (v < 40);
  if Result then tw := Round(v * 1440);
end;

function PageSetupDialog(Owner: TComponent; var ps: TPageSetup): Boolean;
var
  f: TForm;
  paper, orient, cols: TFlatCombo;
  m: array[0..3] of TEdit;
  gap: TEdit;
  gw: Integer;
  i, w, h, k: Integer;
  portrait, ok: Boolean;
  r: TPageSetup;
  names: array[0..3] of string = ('Top', 'Bottom', 'Left', 'Right');
  vals: array[0..3] of Integer;
begin
  Result := False;
  f := TForm.CreateNew(Owner);
  try
    f.Scaled := False;
    f.Caption := 'Page Setup';
    f.BorderStyle := bsDialog;
    f.Position := poOwnerFormCenter;
    f.ClientWidth := S_(400);
    f.ClientHeight := S_(392);
    ThemeDialog(f);
    FlatLabel(f, 'Paper', S_(20), S_(26));
    paper := TFlatCombo.Create(f);
    paper.Parent := f;
    paper.SetBounds(S_(130), S_(20), S_(250), S_(32));
    for i := 0 to High(PaperNames) do paper.Items.Add(PaperNames[i]);
    FlatLabel(f, 'Orientation', S_(20), S_(70));
    orient := TFlatCombo.Create(f);
    orient.Parent := f;
    orient.SetBounds(S_(130), S_(64), S_(250), S_(32));
    orient.Items.Add('Portrait');
    orient.Items.Add('Landscape');
    portrait := ps.Width <= ps.Height;
    if portrait then orient.ItemIndex := 0 else orient.ItemIndex := 1;
    paper.ItemIndex := 4;
    if portrait then begin w := ps.Width; h := ps.Height; end else begin w := ps.Height; h := ps.Width; end;
    for i := 0 to 3 do
      if (abs(PaperW[i] - w) < 8) and (abs(PaperH[i] - h) < 8) then paper.ItemIndex := i;
    vals[0] := ps.MarginTop; vals[1] := ps.MarginBottom; vals[2] := ps.MarginLeft; vals[3] := ps.MarginRight;
    FlatLabel(f, 'Margins (inches)', S_(20), S_(118), True);
    for i := 0 to 3 do
    begin
      FlatLabel(f, names[i], S_(20) + (i mod 2) * S_(190), S_(160) + (i div 2) * S_(48) + S_(6));
      m[i] := FlatField(f, S_(90) + (i mod 2) * S_(190), S_(160) + (i div 2) * S_(48), S_(80));
      m[i].Text := InchStr(vals[i]);
    end;
    FlatLabel(f, 'Columns', S_(20), S_(280) + S_(6));
    cols := TFlatCombo.Create(f);
    cols.Parent := f;
    cols.SetBounds(S_(130), S_(280), S_(80), S_(32));
    for i := 1 to 4 do cols.Items.Add(IntToStr(i));
    cols.ItemIndex := Max(1, Min(ps.Columns, 4)) - 1;
    FlatLabel(f, 'Gap (inches)', S_(226), S_(280) + S_(6));
    gap := FlatField(f, S_(324), S_(280), S_(56));
    if ps.ColumnGap > 0 then gap.Text := InchStr(ps.ColumnGap) else gap.Text := '0.5';
    FlatButton(f, 'OK', S_(200), S_(334), S_(86), True, mrOk);
    FlatButton(f, 'Cancel', S_(294), S_(334), S_(86), False, mrCancel);
    if f.ShowModal <> mrOk then Exit;
    CloseFlatPopups;
    r := ps;
    ok := True;
    for i := 0 to 3 do ok := ok and ParseInch(m[i].Text, vals[i]);
    if not ok then begin MessageDlg('Page Setup', 'The margins must be numbers of inches.', mtError, [mbOK], 0); Exit; end;
    k := paper.ItemIndex;
    if k < 4 then begin w := PaperW[k]; h := PaperH[k]; end
    else if portrait then begin w := ps.Width; h := ps.Height; end
    else begin w := ps.Height; h := ps.Width; end;
    if orient.ItemIndex = 0 then begin r.Width := w; r.Height := h; end else begin r.Width := h; r.Height := w; end;
    r.MarginTop := vals[0]; r.MarginBottom := vals[1]; r.MarginLeft := vals[2]; r.MarginRight := vals[3];
    if (r.MarginLeft + r.MarginRight >= r.Width - 720) or (r.MarginTop + r.MarginBottom >= r.Height - 720) then
    begin
      MessageDlg('Page Setup', 'The margins leave no room for text on the page.', mtError, [mbOK], 0);
      Exit;
    end;
    r.Columns := cols.ItemIndex + 1;
    if not ParseInch(gap.Text, gw) or (gw < 0) then begin MessageDlg('Page Setup', 'The gap must be a number of inches.', mtError, [mbOK], 0); Exit; end;
    if gw < 72 then gw := 72;
    r.ColumnGap := gw;
    ps := r;
    Result := True;
  finally
    f.Free;
  end;
end;

initialization
  FS := DefaultFormatSettings;
  FS.DecimalSeparator := '.';
end.

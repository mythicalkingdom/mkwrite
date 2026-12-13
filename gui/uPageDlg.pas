unit uPageDlg;
{$mode objfpc}{$H+}
{ The Page Setup dialog: paper size, orientation and margins (in inches). }

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, Dialogs, uRich;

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
  paper, orient: TComboBox;
  m: array[0..3] of TEdit;
  i, w, h, k: Integer;
  portrait: Boolean;
  r: TPageSetup;
  ok: Boolean;
  ok1, cancel: TButton;
  lbl: TLabel;
  names: array[0..3] of string = ('Top', 'Bottom', 'Left', 'Right');
  vals: array[0..3] of Integer;

  function Lab(const t: string; x, y: Integer): TLabel;
  begin
    Result := TLabel.Create(f);
    Result.Parent := f;
    Result.SetBounds(x, y + 4, 90, 20);
    Result.Caption := t;
  end;

begin
  Result := False;
  f := TForm.CreateNew(Owner);
  try
    f.Caption := 'Page Setup';
    f.BorderStyle := bsDialog;
    f.Position := poOwnerFormCenter;
    f.ClientWidth := 360;
    f.ClientHeight := 270;
    Lab('Paper', 16, 16);
    paper := TComboBox.Create(f);
    paper.Parent := f;
    paper.SetBounds(110, 16, 230, 26);
    paper.Style := csDropDownList;
    for i := 0 to High(PaperNames) do paper.Items.Add(PaperNames[i]);
    Lab('Orientation', 16, 52);
    orient := TComboBox.Create(f);
    orient.Parent := f;
    orient.SetBounds(110, 52, 230, 26);
    orient.Style := csDropDownList;
    orient.Items.Add('Portrait');
    orient.Items.Add('Landscape');
    portrait := ps.Width <= ps.Height;
    if portrait then orient.ItemIndex := 0 else orient.ItemIndex := 1;
    paper.ItemIndex := 4;
    if portrait then begin w := ps.Width; h := ps.Height; end else begin w := ps.Height; h := ps.Width; end;
    for i := 0 to 3 do
      if (abs(PaperW[i] - w) < 8) and (abs(PaperH[i] - h) < 8) then paper.ItemIndex := i;
    vals[0] := ps.MarginTop; vals[1] := ps.MarginBottom; vals[2] := ps.MarginLeft; vals[3] := ps.MarginRight;
    Lab('Margins (inches)', 16, 96);
    for i := 0 to 3 do
    begin
      Lab(names[i], 40 + (i mod 2) * 160, 124 + (i div 2) * 36);
      m[i] := TEdit.Create(f);
      m[i].Parent := f;
      m[i].SetBounds(110 + (i mod 2) * 160 - 40 + 40 - 0, 124 + (i div 2) * 36, 60, 26);
      m[i].Text := InchStr(vals[i]);
    end;
    ok1 := TButton.Create(f);
    ok1.Parent := f;
    ok1.SetBounds(170, 226, 80, 30);
    ok1.Caption := 'OK';
    ok1.ModalResult := mrOk;
    ok1.Default := True;
    cancel := TButton.Create(f);
    cancel.Parent := f;
    cancel.SetBounds(260, 226, 80, 30);
    cancel.Caption := 'Cancel';
    cancel.ModalResult := mrCancel;
    cancel.Cancel := True;
    if f.ShowModal <> mrOk then Exit;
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

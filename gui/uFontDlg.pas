unit uFontDlg;
{$mode objfpc}{$H+}
{ The default font of the document: the font and size the text has where no style says otherwise. }

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, LCLType, uTheme, uFlat;

{ SizeHalfPt: the size in half points; False when cancelled }
function FontDialog(Owner: TComponent; var FontName: string; var SizeHalfPt: Integer): Boolean;

procedure AboutDialog(Owner: TComponent; const Version: string);

implementation

procedure AboutDialog(Owner: TComponent; const Version: string);
var
  f: TForm;
  l: TLabel;
begin
  f := TForm.CreateNew(Owner);
  try
    f.Scaled := False;
    f.Caption := 'About mkwrite';
    f.BorderStyle := bsDialog;
    f.Position := poOwnerFormCenter;
    f.ClientWidth := S_(420);
    f.ClientHeight := S_(230);
    ThemeDialog(f);
    l := FlatLabel(f, 'mkwrite', S_(24), S_(20), True);
    l.Font.Size := 20;
    FlatLabel(f, 'Version ' + Version, S_(24), S_(66));
    FlatLabel(f, 'A word processor with real styles.', S_(24), S_(100));
    FlatLabel(f, 'Loads and saves OpenDocument text (.odt).', S_(24), S_(126));
    FlatLabel(f, 'Free software, GNU GPL version 3.', S_(24), S_(152));
    FlatButton(f, 'OK', S_(310), S_(180), S_(86), True, mrOk);
    f.ShowModal;
    CloseFlatPopups;
  finally
    f.Free;
  end;
end;

function FontDialog(Owner: TComponent; var FontName: string; var SizeHalfPt: Integer): Boolean;
var
  f: TForm;
  cf: TFlatCombo;
  eSize: TEdit;
  v: Double;
  FS: TFormatSettings;
begin
  Result := False;
  FS := DefaultFormatSettings;
  FS.DecimalSeparator := '.';
  f := TForm.CreateNew(Owner);
  try
    f.Scaled := False;
    f.Caption := 'Default Font';
    f.BorderStyle := bsDialog;
    f.Position := poOwnerFormCenter;
    f.ClientWidth := S_(440);
    f.ClientHeight := S_(160);
    ThemeDialog(f);
    FlatLabel(f, 'Font', S_(20), S_(26));
    cf := TFlatCombo.Create(f);
    cf.Parent := f;
    cf.SetBounds(S_(120), S_(20), S_(300), S_(32));
    cf.Editable := True;
    cf.Items.Assign(Screen.Fonts);
    cf.Text := FontName;
    FlatLabel(f, 'Size (pt)', S_(20), S_(72));
    eSize := FlatField(f, S_(120), S_(66), S_(80));
    eSize.Text := FormatFloat('0.#', SizeHalfPt / 2, FS);
    FlatButton(f, 'OK', S_(240), S_(112), S_(86), True, mrOk);
    FlatButton(f, 'Cancel', S_(334), S_(112), S_(86), False, mrCancel);
    if f.ShowModal = mrOk then
    begin
      CloseFlatPopups;
      if (Trim(cf.Text) <> '') and TryStrToFloat(Trim(StringReplace(eSize.Text, ',', '.', [])), v, FS) and (v >= 1) and (v <= 400) then
      begin
        FontName := Trim(cf.Text);
        SizeHalfPt := Round(v * 2);
        Result := True;
      end;
    end
    else CloseFlatPopups;
  finally
    f.Free;
  end;
end;

end.

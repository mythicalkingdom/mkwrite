unit uTableDlg;
{$mode objfpc}{$H+}
{ The Insert Table dialog: the number of rows and columns. }

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, LCLType, uTheme, uFlat;

{ Rows and Cols are the suggestion and the answer; False when cancelled }
function TableDialog(Owner: TComponent; var Rows, Cols: Integer): Boolean;

implementation

type
  TEnterKey = class
    procedure KeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
  end;

procedure TEnterKey.KeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  if Key = VK_RETURN then
  begin
    (GetParentForm(Sender as TControl)).ModalResult := mrOk;
    Key := 0;
  end;
end;

var
  EnterKey: TEnterKey;

function TableDialog(Owner: TComponent; var Rows, Cols: Integer): Boolean;
var
  f: TForm;
  eRows, eCols: TEdit;
  r, c: Integer;
begin
  Result := False;
  f := TForm.CreateNew(Owner);
  try
    f.Scaled := False;
    f.Caption := 'Insert Table';
    f.BorderStyle := bsDialog;
    f.Position := poOwnerFormCenter;
    f.ClientWidth := S_(300);
    f.ClientHeight := S_(150);
    ThemeDialog(f);
    FlatLabel(f, 'Rows', S_(20), S_(26));
    eRows := FlatField(f, S_(110), S_(20), S_(80));
    eRows.Text := IntToStr(Rows);
    eRows.OnKeyDown := @EnterKey.KeyDown;
    FlatLabel(f, 'Columns', S_(20), S_(66));
    eCols := FlatField(f, S_(110), S_(60), S_(80));
    eCols.Text := IntToStr(Cols);
    eCols.OnKeyDown := @EnterKey.KeyDown;
    FlatButton(f, 'OK', S_(100), S_(104), S_(86), True, mrOk);
    FlatButton(f, 'Cancel', S_(194), S_(104), S_(86), False, mrCancel);
    f.ActiveControl := eRows;
    if f.ShowModal = mrOk then
    begin
      CloseFlatPopups;
      r := StrToIntDef(Trim(eRows.Text), 0);
      c := StrToIntDef(Trim(eCols.Text), 0);
      if (r >= 1) and (r <= 200) and (c >= 1) and (c <= 20) then
      begin
        Rows := r;
        Cols := c;
        Result := True;
      end;
    end
    else CloseFlatPopups;
  finally
    f.Free;
  end;
end;

initialization
  EnterKey := TEnterKey.Create;
finalization
  EnterKey.Free;
end.

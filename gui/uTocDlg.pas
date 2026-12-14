unit uTocDlg;
{$mode objfpc}{$H+}
{ The Insert Table of Contents dialog: how many heading levels, and whether the entries have page numbers. }

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, LCLType, uTheme, uFlat;

{ Levels and Pages are the suggestion and the answer; False when cancelled }
function TocDialog(Owner: TComponent; var Levels: Integer; var Pages: Boolean): Boolean;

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

function TocDialog(Owner: TComponent; var Levels: Integer; var Pages: Boolean): Boolean;
var
  f: TForm;
  eLev: TEdit;
  cPages: TCheckBox;
  n: Integer;
begin
  Result := False;
  f := TForm.CreateNew(Owner);
  try
    f.Scaled := False;
    f.Caption := 'Table of Contents';
    f.BorderStyle := bsDialog;
    f.Position := poOwnerFormCenter;
    f.ClientWidth := S_(340);
    f.ClientHeight := S_(180);
    ThemeDialog(f);
    FlatLabel(f, 'Heading levels (1 to 9)', S_(20), S_(26));
    eLev := FlatField(f, S_(220), S_(20), S_(70));
    eLev.Text := IntToStr(Levels);
    eLev.OnKeyDown := @EnterKey.KeyDown;
    cPages := TCheckBox.Create(f);
    cPages.Parent := f;
    cPages.Caption := 'Show page numbers';
    cPages.Font.Height := -S_(15);
    cPages.Checked := Pages;
    cPages.SetBounds(S_(20), S_(64), S_(260), S_(24));
    FlatLabel(f, 'Styles with an outline level are listed.', S_(20), S_(98));
    FlatButton(f, 'OK', S_(130), S_(134), S_(86), True, mrOk);
    FlatButton(f, 'Cancel', S_(224), S_(134), S_(86), False, mrCancel);
    f.ActiveControl := eLev;
    if f.ShowModal = mrOk then
    begin
      CloseFlatPopups;
      n := StrToIntDef(Trim(eLev.Text), 0);
      if (n >= 1) and (n <= 9) then
      begin
        Levels := n;
        Pages := cPages.Checked;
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

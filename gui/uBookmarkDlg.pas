unit uBookmarkDlg;
{$mode objfpc}{$H+}
{ The Bookmarks dialog: the names in the document, add one at the caret's paragraph, delete one, or go to one.
  A link to a bookmark is a link whose target is #name (Format > Link). }

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, LCLType, BCButton, uRich, uTheme, uFlat;

{ Add and Delete change the document; the result is the paragraph to go to, or -1 }
function BookmarkDialog(Owner: TComponent; Doc: TRichDoc; CaretPara: Integer): Integer;

implementation

type
  TDlg = class(TForm)
  private
    FDoc: TRichDoc;
    FCaret: Integer;
    FGoto: Integer;
    FList: TFlatListView;
    FName: TEdit;
    FNames: TNameList;
    procedure Fill;
    procedure ListSelect(Sender: TObject);
    procedure AddClick(Sender: TObject);
    procedure DelClick(Sender: TObject);
    procedure GoClick(Sender: TObject);
    procedure NameKey(Sender: TObject; var Key: Word; Shift: TShiftState);
  public
    constructor Build(AOwner: TComponent; ADoc: TRichDoc; ACaret: Integer);
  end;

constructor TDlg.Build(AOwner: TComponent; ADoc: TRichDoc; ACaret: Integer);
var
  b: TBCButton;
begin
  inherited CreateNew(AOwner);
  Scaled := False;
  FDoc := ADoc;
  FCaret := ACaret;
  FGoto := -1;
  Caption := 'Bookmarks';
  BorderStyle := bsDialog;
  Position := poOwnerFormCenter;
  ClientWidth := S_(440);
  ClientHeight := S_(380);
  ThemeDialog(Self);
  FlatLabel(Self, 'Bookmark name', S_(20), S_(18));
  FName := FlatField(Self, S_(20), S_(40), S_(290));
  FName.OnKeyDown := @NameKey;
  b := FlatButton(Self, 'Add here', S_(322), S_(40), S_(98), True);
  b.OnClick := @AddClick;
  FList := TFlatListView.Create(Self);
  FList.Parent := Self;
  FList.SetBounds(S_(20), S_(90), S_(290), S_(210));
  FList.OnSelect := @ListSelect;
  b := FlatButton(Self, 'Go To', S_(322), S_(90), S_(98), False);
  b.OnClick := @GoClick;
  b := FlatButton(Self, 'Delete', S_(322), S_(130), S_(98), False);
  b.OnClick := @DelClick;
  FlatButton(Self, 'Close', S_(322), S_(330), S_(98), False, mrCancel);
  FlatLabel(Self, 'To link to one: Format > Link, and give  #name  as the address.', S_(20), S_(318), False).Font.Height := -S_(12);
  Fill;
end;

procedure TDlg.Fill;
var
  i: Integer;
begin
  FNames := FDoc.BookmarkNames;
  FList.Clear;
  for i := 0 to High(FNames) do FList.Add(FNames[i]);
  if Length(FNames) > 0 then FList.ItemIndex := 0;
  FName.Text := FDoc.ParaBookmark(FCaret);
end;

procedure TDlg.ListSelect(Sender: TObject);
begin
  if (FList.ItemIndex >= 0) and (FList.ItemIndex <= High(FNames)) then FName.Text := FNames[FList.ItemIndex];
end;

procedure TDlg.AddClick(Sender: TObject);
var
  n: string;
begin
  n := Trim(FName.Text);
  if (n = '') or (Pos('"', n) > 0) or (Pos('#', n) = 1) then
  begin
    FName.Text := '';
    Exit;
  end;
  FDoc.SetBookmark(FCaret, n);
  Fill;
end;

procedure TDlg.DelClick(Sender: TObject);
var
  p: Integer;
begin
  if (FList.ItemIndex < 0) or (FList.ItemIndex > High(FNames)) then Exit;
  p := FDoc.FindBookmark(FNames[FList.ItemIndex]);
  if p >= 0 then FDoc.SetBookmark(p, '');
  Fill;
end;

procedure TDlg.GoClick(Sender: TObject);
begin
  if (FList.ItemIndex < 0) or (FList.ItemIndex > High(FNames)) then Exit;
  FGoto := FDoc.FindBookmark(FNames[FList.ItemIndex]);
  if FGoto >= 0 then ModalResult := mrOk;
end;

procedure TDlg.NameKey(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  if Key = VK_RETURN then begin AddClick(nil); Key := 0; end;
end;

function BookmarkDialog(Owner: TComponent; Doc: TRichDoc; CaretPara: Integer): Integer;
var
  f: TDlg;
begin
  Result := -1;
  f := TDlg.Build(Owner, Doc, CaretPara);
  try
    f.ShowModal;
    CloseFlatPopups;
    Result := f.FGoto;
  finally
    f.Free;
  end;
end;

end.

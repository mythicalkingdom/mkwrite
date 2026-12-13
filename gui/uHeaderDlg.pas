unit uHeaderDlg;
{$mode objfpc}{$H+}
{ Edit the header and footer: two small editors, with buttons for the page number and page count fields. }

interface

uses
  Classes, Math, SysUtils, Forms, Controls, StdCtrls, ExtCtrls, Graphics, uRich, uRichView, uTheme, uFlat;

procedure EditHeaderFooter(Owner: TComponent; Doc: TRichDoc);

implementation

type
  THeaderForm = class(TForm)
  private
    FHead, FFoot, FActive: TRichView;
    procedure Enter(Sender: TObject);
    procedure PageClick(Sender: TObject);
    procedure CountClick(Sender: TObject);
    procedure AlignClick(Sender: TObject);
  public
    constructor Build(AOwner: TComponent; Doc: TRichDoc);
  end;

constructor THeaderForm.Build(AOwner: TComponent; Doc: TRichDoc);
var
  w, y: Integer;

  function Pane(const cap: string; story: TRichDoc): TRichView;
  begin
    FlatLabel(Self, cap, S_(20), y, True);
    Inc(y, S_(26));
    Result := TRichView.Create(Self);
    Result.Parent := Self;
    Result.SetBounds(S_(20), y, w, S_(110));
    Result.AttachDoc(story, True);
    Result.OnEnter := @Enter;
    Inc(y, S_(124));
  end;

begin
  inherited CreateNew(AOwner);
  Scaled := False;
  ThemeDialog(Self);
  Caption := 'Header and Footer';
  BorderStyle := bsDialog;
  Position := poOwnerFormCenter;
  w := Doc.PageSetup.Width * 96 div 1440 - (Doc.PageSetup.MarginLeft + Doc.PageSetup.MarginRight) * 96 div 1440 + 40;
  w := Max(S_(440), Min(S_(760), w));
  ClientWidth := w + S_(40);
  y := S_(14);
  FHead := Pane('Header', Doc.Header);
  FFoot := Pane('Footer', Doc.Footer);
  FActive := FFoot;
  FlatButton(Self, 'Page number', S_(20), y, S_(120), False).OnClick := @PageClick;
  FlatButton(Self, 'Page count', S_(148), y, S_(110), False).OnClick := @CountClick;
  FlatButton(Self, 'Left', S_(276), y, S_(60), False).OnClick := @AlignClick;
  FlatButton(Self, 'Center', S_(342), y, S_(70), False).OnClick := @AlignClick;
  FlatButton(Self, 'Right', S_(418), y, S_(60), False).OnClick := @AlignClick;
  Controls[ControlCount - 3].Tag := 0;
  Controls[ControlCount - 2].Tag := 1;
  Controls[ControlCount - 1].Tag := 2;
  Inc(y, S_(52));
  FlatButton(Self, 'Close', w + S_(40) - S_(106), y, S_(86), True, mrOk);
  ClientHeight := y + S_(54);
end;

procedure THeaderForm.Enter(Sender: TObject);
begin
  FActive := Sender as TRichView;
end;

procedure THeaderForm.PageClick(Sender: TObject);
begin
  FActive.InsertField(fkPage);
  FActive.SetFocus;
end;

procedure THeaderForm.CountClick(Sender: TObject);
begin
  FActive.InsertField(fkPages);
  FActive.SetFocus;
end;

procedure THeaderForm.AlignClick(Sender: TObject);
begin
  case (Sender as TControl).Tag of
    0: FActive.SetAlign(pgLeft);
    1: FActive.SetAlign(pgCenter);
    2: FActive.SetAlign(pgRight);
  end;
  FActive.SetFocus;
end;

procedure EditHeaderFooter(Owner: TComponent; Doc: TRichDoc);
var
  f: THeaderForm;
begin
  f := THeaderForm.Build(Owner, Doc);
  try
    f.ShowModal;
  finally
    f.Free;
  end;
end;

end.

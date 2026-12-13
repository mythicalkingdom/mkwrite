unit uHeaderDlg;
{$mode objfpc}{$H+}
{ Edit the header and footer: two small editors, with buttons for the page number and page count fields. }

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, ExtCtrls, Graphics, uRich, uRichView;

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
  b: TButton;

  function Btn(const cap: string; x, wd: Integer; h: TNotifyEvent; tag: Integer): TButton;
  begin
    Result := TButton.Create(Self);
    Result.Parent := Self;
    Result.SetBounds(x, y, wd, 28);
    Result.Caption := cap;
    Result.OnClick := h;
    Result.Tag := tag;
    Result.TabStop := False;
  end;

  function Pane(const cap: string; story: TRichDoc): TRichView;
  var
    l: TLabel;
  begin
    l := TLabel.Create(Self);
    l.Parent := Self;
    l.SetBounds(16, y, 300, 20);
    l.Caption := cap;
    Inc(y, 22);
    Result := TRichView.Create(Self);
    Result.Parent := Self;
    Result.SetBounds(16, y, w, 110);
    Result.AttachDoc(story, True);
    Result.OnEnter := @Enter;
    Inc(y, 120);
  end;

begin
  inherited CreateNew(AOwner);
  Caption := 'Header and Footer';
  BorderStyle := bsDialog;
  Position := poOwnerFormCenter;
  w := Doc.PageSetup.Width * 96 div 1440 - (Doc.PageSetup.MarginLeft + Doc.PageSetup.MarginRight) * 96 div 1440 + 40;
  if w < 420 then w := 420;
  if w > 760 then w := 760;
  ClientWidth := w + 32;
  y := 12;
  FHead := Pane('Header', Doc.Header);
  FFoot := Pane('Footer', Doc.Footer);
  FActive := FFoot;
  Btn('Page number', 16, 110, @PageClick, 0);
  Btn('Page count', 134, 110, @CountClick, 0);
  Btn('Left', 262, 60, @AlignClick, 0);
  Btn('Center', 328, 60, @AlignClick, 1);
  Btn('Right', 394, 60, @AlignClick, 2);
  Inc(y, 40);
  b := Btn('Close', w + 32 - 96, 80, nil, 0);
  b.ModalResult := mrOk;
  b.Default := True;
  ClientHeight := y + 36;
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
  case (Sender as TButton).Tag of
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

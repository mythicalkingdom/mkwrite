unit uPreviewDlg;
{$mode objfpc}{$H+}
{ Print Preview: the pages as they will come out of the printer (the same layout and drawing as printing), one at a time, with a
  choice of paper and orientation. The result says whether the user went on to print. }

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, ExtCtrls, Graphics, Dialogs, LCLType, Math, BCButton,
  uRich, uPdf, uPrintDraw, uTheme, uFlat;

const
  PaperNames: array[0..4] of string = ('As the document', 'Letter (8.5 x 11 in)', 'Legal (8.5 x 14 in)', 'A4 (210 x 297 mm)', 'A5 (148 x 210 mm)');
  OrientNames: array[0..2] of string = ('As the document', 'Portrait', 'Landscape');

{ Paper and Orient are the choices (see PageSetupFor); they come back as the user left them. True = the Print button was used. }
function PreviewDialog(Owner: TComponent; Doc: TRichDoc; var Paper, Orient: Integer): Boolean;

implementation

type
  TPreview = class(TForm)
  private
    FDoc: TRichDoc;
    FPL: TPrintLayout;
    FPage: Integer;
    FBox: TPaintBox;
    FBmp: TBitmap;
    FPaper, FOrient: TFlatCombo;
    FLabel: TLabel;
    FPrev, FNext, FPrint, FClose: TBCButton;
    procedure Rebuild;
    procedure Render;
    procedure BoxPaint(Sender: TObject);
    procedure PaperChanged(Sender: TObject);
    procedure Resized(Sender: TObject);
    procedure PrevClick(Sender: TObject);
    procedure NextClick(Sender: TObject);
    procedure PrintClick(Sender: TObject);
    procedure CloseClick(Sender: TObject);
    procedure FormKey(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure GoTo_(n: Integer);
  public
    constructor Create(AOwner: TComponent; ADoc: TRichDoc); reintroduce;
    destructor Destroy; override;
  end;

constructor TPreview.Create(AOwner: TComponent; ADoc: TRichDoc);
begin
  inherited CreateNew(AOwner);
  FDoc := ADoc;
  Scaled := False;
  Caption := 'Print Preview';
  BorderStyle := bsSizeable;
  Position := poOwnerFormCenter;
  ClientWidth := S_(820);
  ClientHeight := S_(760);
  KeyPreview := True;
  OnKeyDown := @FormKey;
  ThemeDialog(Self);
  FPaper := TFlatCombo.Create(Self);
  FPaper.Parent := Self;
  FPaper.SetBounds(S_(16), S_(12), S_(190), S_(32));
  FOrient := TFlatCombo.Create(Self);
  FOrient.Parent := Self;
  FOrient.SetBounds(S_(214), S_(12), S_(140), S_(32));
  FPrev := FlatButton(Self, '<', S_(372), S_(11), S_(40), False);
  FPrev.OnClick := @PrevClick;
  FLabel := FlatLabel(Self, 'Page 1 of 1', S_(422), S_(18));
  FNext := FlatButton(Self, '>', S_(530), S_(11), S_(40), False);
  FNext.OnClick := @NextClick;
  FPrint := FlatButton(Self, 'Print...', S_(600), S_(11), S_(90), True);
  FPrint.OnClick := @PrintClick;
  FClose := FlatButton(Self, 'Close', S_(698), S_(11), S_(90), False);
  FClose.OnClick := @CloseClick;
  FBox := TPaintBox.Create(Self);
  FBox.Parent := Self;
  FBox.SetBounds(0, S_(56), ClientWidth, ClientHeight - S_(56));
  FBox.Anchors := [akLeft, akTop, akRight, akBottom];
  FBox.OnPaint := @BoxPaint;
  FBmp := TBitmap.Create;
end;

destructor TPreview.Destroy;
begin
  FBmp.Free;
  FPL.Free;
  inherited Destroy;
end;

procedure TPreview.Rebuild;
var
  orig: TPageSetup;
begin
  FreeAndNil(FPL);
  orig := FDoc.PageSetup;
  FDoc.SetPageQuiet(PageSetupFor(orig, FPaper.ItemIndex, FOrient.ItemIndex));
  try
    FPL := TPrintLayout.Create(FDoc);
  finally
    FDoc.SetPageQuiet(orig);
  end;
  if FPage >= FPL.Layout.PageCount then FPage := FPL.Layout.PageCount - 1;
  if FPage < 0 then FPage := 0;
  Render;
end;

{ draws the page into a bitmap that fits the room }
procedure TPreview.Render;
var
  orig: TPageSetup;
  s: Double;
  w, h, mx, my: Integer;
begin
  if FPL = nil then Exit;
  mx := FBox.Width - S_(24);
  my := FBox.Height - S_(24);
  s := Min(mx / FPL.Layout.PageW, my / FPL.Layout.PageH);
  if s < 0.1 then s := 0.1;
  w := Round(FPL.Layout.PageW * s);
  h := Round(FPL.Layout.PageH * s);
  FBmp.SetSize(w, h);
  FBmp.Canvas.Brush.Color := clWhite;
  FBmp.Canvas.Brush.Style := bsSolid;
  FBmp.Canvas.FillRect(0, 0, w, h);
  orig := FDoc.PageSetup;
  FDoc.SetPageQuiet(PageSetupFor(orig, FPaper.ItemIndex, FOrient.ItemIndex));
  try
    DrawPage(FDoc, FPL, FPage, FBmp.Canvas, s, s, 0, 0);
  finally
    FDoc.SetPageQuiet(orig);
  end;
  FLabel.Caption := Format('Page %d of %d', [FPage + 1, FPL.Layout.PageCount]);
  FBox.Invalidate;
end;

procedure TPreview.BoxPaint(Sender: TObject);
var
  x, y: Integer;
begin
  FBox.Canvas.Brush.Color := Theme.Bg;
  FBox.Canvas.FillRect(0, 0, FBox.Width, FBox.Height);
  if (FBmp.Width = 0) then Exit;
  x := (FBox.Width - FBmp.Width) div 2;
  y := (FBox.Height - FBmp.Height) div 2;
  FBox.Canvas.Pen.Color := Theme.Line;
  FBox.Canvas.Brush.Style := bsClear;
  FBox.Canvas.Rectangle(x - 1, y - 1, x + FBmp.Width + 1, y + FBmp.Height + 1);
  FBox.Canvas.Draw(x, y, FBmp);
end;

procedure TPreview.PaperChanged(Sender: TObject);
begin
  Rebuild;
end;

procedure TPreview.Resized(Sender: TObject);
begin
  Render;
end;

procedure TPreview.GoTo_(n: Integer);
begin
  if FPL = nil then Exit;
  n := Max(0, Min(n, FPL.Layout.PageCount - 1));
  if n = FPage then Exit;
  FPage := n;
  Render;
end;

procedure TPreview.PrevClick(Sender: TObject);
begin
  GoTo_(FPage - 1);
end;

procedure TPreview.NextClick(Sender: TObject);
begin
  GoTo_(FPage + 1);
end;

procedure TPreview.PrintClick(Sender: TObject);
begin
  ModalResult := mrOk;
end;

procedure TPreview.CloseClick(Sender: TObject);
begin
  ModalResult := mrCancel;
end;

procedure TPreview.FormKey(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  case Key of
    VK_NEXT, VK_RIGHT, VK_DOWN: begin GoTo_(FPage + 1); Key := 0; end;
    VK_PRIOR, VK_LEFT, VK_UP: begin GoTo_(FPage - 1); Key := 0; end;
    VK_HOME: begin GoTo_(0); Key := 0; end;
    VK_END: begin GoTo_(MaxInt); Key := 0; end;
    VK_ESCAPE: begin ModalResult := mrCancel; Key := 0; end;
  end;
end;

function PreviewDialog(Owner: TComponent; Doc: TRichDoc; var Paper, Orient: Integer): Boolean;
var
  f: TPreview;
  i: Integer;
begin
  f := TPreview.Create(Owner, Doc);
  try
    for i := 0 to High(PaperNames) do f.FPaper.Items.Add(PaperNames[i]);
    for i := 0 to High(OrientNames) do f.FOrient.Items.Add(OrientNames[i]);
    f.FPaper.ItemIndex := Paper;
    f.FOrient.ItemIndex := Orient;
    f.FPaper.OnSelect := @f.PaperChanged;
    f.FOrient.OnSelect := @f.PaperChanged;
    f.Rebuild;
    f.OnResize := @f.Resized;
    Result := f.ShowModal = mrOk;
    CloseFlatPopups;
    Paper := f.FPaper.ItemIndex;
    Orient := f.FOrient.ItemIndex;
  finally
    f.Free;
  end;
end;

end.

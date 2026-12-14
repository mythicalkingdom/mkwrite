unit uSymbolDlg;
{$mode objfpc}{$H+}
{ Special characters: pick from groups of symbols and insert them where the caret is. The dialog stays open so that several can be inserted. }

interface

uses
  Classes, SysUtils, Math, Forms, Controls, StdCtrls, Graphics, LCLType, BGRABitmap, BGRABitmapTypes, BGRAVirtualScreen, uTheme, uFlat;

type
  TSymbolEvent = procedure(const S: UnicodeString) of object;

{ OnInsert gets the character each time Insert is pressed (or a symbol is double clicked) }
procedure SymbolDialog(Owner: TComponent; OnInsert: TSymbolEvent);

implementation

const
  CatCount = 8;
  CatNames: array[0..7] of string = ('Punctuation', 'Currency', 'Math', 'Fractions and numbers', 'Arrows', 'Symbols', 'Latin letters', 'Greek');
  Cat0: UnicodeString =
    #$2018#$2019#$201C#$201D#$00AB#$00BB#$2039#$203A#$201E#$2013#$2014#$2026
    + #$2022#$00B7#$2020#$2021#$00A7#$00B6#$2030#$2032#$2033#$00A1#$00BF#$203B
    + #$203D#$00A0;
  Cat1: UnicodeString =
    #$20AC#$00A3#$00A5#$00A2#$00A4#$20B9#$20BD#$20A9#$20AA#$20AB#$20BA#$0E3F
    + #$20B4#$20A6#$20B1#$20A1;
  Cat2: UnicodeString =
    #$00B1#$00D7#$00F7#$2260#$2248#$2264#$2265#$221E#$221A#$2211#$220F#$222B
    + #$2202#$2206#$2207#$2208#$2209#$2282#$2283#$2229#$222A#$2227#$2228#$00AC
    + #$2200#$2203#$2205#$00B0#$00B5#$2261#$221D#$2295#$2297#$2032;
  Cat3: UnicodeString =
    #$00BD#$2153#$2154#$00BC#$00BE#$2155#$215B#$215C#$215D#$215E#$2070#$00B9
    + #$00B2#$00B3#$2074#$2075#$2076#$2077#$2078#$2079#$2080#$2081#$2082#$2083
    + #$2084#$2085#$2086#$2087#$2088#$2089;
  Cat4: UnicodeString =
    #$2190#$2191#$2192#$2193#$2194#$2195#$21D0#$21D1#$21D2#$21D3#$21D4#$2196
    + #$2197#$2198#$2199#$21A9#$21AA#$21BA#$21BB#$279C;
  Cat5: UnicodeString =
    #$00A9#$00AE#$2122#$2120#$2713#$2717#$2714#$2718#$2605#$2606#$2665#$2666
    + #$2663#$2660#$263A#$263B#$2600#$2601#$2602#$260E#$2709#$270E#$2702#$26A0
    + #$266A#$266B#$2640#$2642#$262E#$262F;
  Cat6: UnicodeString =
    #$00C0#$00C1#$00C2#$00C3#$00C4#$00C5#$00C6#$00C7#$00C8#$00C9#$00CA#$00CB
    + #$00CC#$00CD#$00CE#$00CF#$00D0#$00D1#$00D2#$00D3#$00D4#$00D5#$00D6#$00D8
    + #$00D9#$00DA#$00DB#$00DC#$00DD#$00DE#$00DF#$00E0#$00E1#$00E2#$00E3#$00E4
    + #$00E5#$00E6#$00E7#$00E8#$00E9#$00EA#$00EB#$00EC#$00ED#$00EE#$00EF#$00F0
    + #$00F1#$00F2#$00F3#$00F4#$00F5#$00F6#$00F8#$00F9#$00FA#$00FB#$00FC#$00FD
    + #$00FE#$00FF#$0152#$0153#$0160#$0161#$017D#$017E#$0141#$0142;
  Cat7: UnicodeString =
    #$0391#$0392#$0393#$0394#$0395#$0396#$0397#$0398#$0399#$039A#$039B#$039C
    + #$039D#$039E#$039F#$03A0#$03A1#$03A3#$03A4#$03A5#$03A6#$03A7#$03A8#$03A9
    + #$03B1#$03B2#$03B3#$03B4#$03B5#$03B6#$03B7#$03B8#$03B9#$03BA#$03BB#$03BC
    + #$03BD#$03BE#$03BF#$03C0#$03C1#$03C2#$03C3#$03C4#$03C5#$03C6#$03C7#$03C8
    + #$03C9;

function CatChars(i: Integer): UnicodeString;
begin
  case i of
    0: Result := Cat0;
    1: Result := Cat1;
    2: Result := Cat2;
    3: Result := Cat3;
    4: Result := Cat4;
    5: Result := Cat5;
    6: Result := Cat6;
    7: Result := Cat7;
  else
    Result := '';
  end;
end;

type
  TSymbolGrid = class(TBGRAVirtualScreen)
  private
    FChars: UnicodeString;
    FSel, FHover: Integer;
    FOnSelect, FOnPick: TNotifyEvent;
    procedure DoRedraw(Sender: TObject; B: TBGRABitmap);
    procedure DoMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
    procedure DoDown(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
    procedure DoDbl(Sender: TObject);
    function CellAt(X, Y: Integer): Integer;
    function Cols: Integer;
    function CellW: Integer;
    procedure SetChars(const v: UnicodeString);
  public
    constructor Create(AOwner: TComponent); override;
    property Chars: UnicodeString read FChars write SetChars;
    property Selected: Integer read FSel;
    property OnSelect: TNotifyEvent read FOnSelect write FOnSelect;
    property OnPick: TNotifyEvent read FOnPick write FOnPick;
  end;

  TSymbolForm = class(TForm)
  private
    FGrid: TSymbolGrid;
    FCat: TFlatCombo;
    FInfo: TLabel;
    FOnInsert: TSymbolEvent;
    procedure CatSelect(Sender: TObject);
    procedure GridSelect(Sender: TObject);
    procedure DoInsert(Sender: TObject);
  public
    constructor Build(AOwner: TComponent; AOnInsert: TSymbolEvent);
  end;

constructor TSymbolGrid.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FSel := -1;
  FHover := -1;
  OnRedraw := @DoRedraw;
  OnMouseMove := @DoMove;
  OnMouseDown := @DoDown;
  OnDblClick := @DoDbl;
end;

function TSymbolGrid.Cols: Integer;
begin
  Result := 12;
end;

function TSymbolGrid.CellW: Integer;
begin
  Result := Width div Cols;
end;

function TSymbolGrid.CellAt(X, Y: Integer): Integer;
begin
  Result := (Y div CellW) * Cols + X div CellW;
  if (X < 0) or (Y < 0) or (Result < 0) or (Result >= Length(FChars)) or (X >= CellW * Cols) then Result := -1;
end;

procedure TSymbolGrid.SetChars(const v: UnicodeString);
begin
  FChars := v;
  FSel := -1;
  FHover := -1;
  DiscardBitmap;
  if Assigned(FOnSelect) then FOnSelect(Self);
end;

procedure TSymbolGrid.DoRedraw(Sender: TObject; B: TBGRABitmap);
var
  i, cw, x, y: Integer;
  s: string;
  sz: TSize;
begin
  B.Fill(Pix(Theme.Bg));
  cw := CellW;
  B.FontQuality := fqFineAntialiasing;
  if Screen.Fonts.IndexOf('DejaVu Sans') >= 0 then B.FontName := 'DejaVu Sans' else B.FontName := Theme.SansName;
  B.FontHeight := Max(10, cw * 5 div 9);
  B.FontStyle := [];
  for i := 0 to Length(FChars) - 1 do
  begin
    x := (i mod Cols) * cw;
    y := (i div Cols) * cw;
    if i = FSel then B.FillRoundRectAntialias(x + 1, y + 1, x + cw - 1, y + cw - 1, S_(6), S_(6), Pix(Theme.AccentSoft))
    else if i = FHover then B.FillRoundRectAntialias(x + 1, y + 1, x + cw - 1, y + cw - 1, S_(6), S_(6), Pix(Theme.Hover));
    s := UTF8Encode(UnicodeString(FChars[i + 1]));
    sz := B.TextSize(s);
    B.TextOut(x + (cw - sz.cx) div 2, y + (cw - sz.cy) div 2, s, Pix(Theme.Text));
  end;
end;

procedure TSymbolGrid.DoMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
var
  h: Integer;
begin
  h := CellAt(X, Y);
  if h <> FHover then begin FHover := h; DiscardBitmap; end;
end;

procedure TSymbolGrid.DoDown(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  h: Integer;
begin
  h := CellAt(X, Y);
  if h < 0 then Exit;
  FSel := h;
  DiscardBitmap;
  if Assigned(FOnSelect) then FOnSelect(Self);
end;

procedure TSymbolGrid.DoDbl(Sender: TObject);
begin
  if (FSel >= 0) and Assigned(FOnPick) then FOnPick(Self);
end;

constructor TSymbolForm.Build(AOwner: TComponent; AOnInsert: TSymbolEvent);
var
  i: Integer;
begin
  inherited CreateNew(AOwner);
  FOnInsert := AOnInsert;
  Scaled := False;
  ThemeDialog(Self);
  Caption := 'Special Characters';
  BorderStyle := bsDialog;
  Position := poOwnerFormCenter;
  ClientWidth := S_(480);
  ClientHeight := S_(420);
  FlatLabel(Self, 'Group', S_(20), S_(26));
  FCat := TFlatCombo.Create(Self);
  FCat.Parent := Self;
  FCat.SetBounds(S_(90), S_(20), S_(250), S_(32));
  for i := 0 to CatCount - 1 do FCat.Items.Add(CatNames[i]);
  FCat.OnSelect := @CatSelect;
  FGrid := TSymbolGrid.Create(Self);
  FGrid.Parent := Self;
  FGrid.SetBounds(S_(20), S_(68), S_(440), S_(220));
  FGrid.OnSelect := @GridSelect;
  FGrid.OnPick := @DoInsert;
  FInfo := FlatLabel(Self, '', S_(20), S_(300));
  FlatButton(Self, 'Insert', S_(290), S_(364), S_(86), True).OnClick := @DoInsert;
  FlatButton(Self, 'Close', S_(384), S_(364), S_(76), False, mrCancel);
  FCat.ItemIndex := 0;
  FGrid.Chars := CatChars(0);
end;

procedure TSymbolForm.CatSelect(Sender: TObject);
begin
  if FCat.ItemIndex >= 0 then FGrid.Chars := CatChars(FCat.ItemIndex);
end;

procedure TSymbolForm.GridSelect(Sender: TObject);
begin
  if FGrid.Selected < 0 then FInfo.Caption := 'Pick a character, then Insert (or double click it).'
  else FInfo.Caption := 'U+' + IntToHex(Ord(FGrid.Chars[FGrid.Selected + 1]), 4);
end;

procedure TSymbolForm.DoInsert(Sender: TObject);
begin
  if (FGrid.Selected >= 0) and Assigned(FOnInsert) then FOnInsert(UnicodeString(FGrid.Chars[FGrid.Selected + 1]));
end;

procedure SymbolDialog(Owner: TComponent; OnInsert: TSymbolEvent);
var
  f: TSymbolForm;
begin
  f := TSymbolForm.Build(Owner, OnInsert);
  try
    f.ShowModal;
    CloseFlatPopups;
  finally
    f.Free;
  end;
end;

end.

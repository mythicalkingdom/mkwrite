unit uClip;
{$mode objfpc}{$H+}
{ Copy and paste that keeps the formatting. What is copied is kept with the styles it used and the pictures in it, so it
  can be put into another document (another tab) whose style sheet is not the same: styles that the other document lacks
  are added to it, a style it has is used as it is there, and pictures are added to the document's own. No GUI. }

interface

uses
  Classes, SysUtils, uRich, uHtml, uHtmlIn, uRtf, uRtfOut;

type
  TClipImage = record
    Id: Integer;             { its number in the document it was copied from }
    Img: TDocImage;
  end;

  TRichClip = record
    Paras: TParaArray;
    Sheet: TStyleDefArray;
    Images: array of TClipImage;
    Text: string;            { the plain text that went on the system clipboard with it, UTF-8 }
    Default: TCharAttrs;     { the default font of the document it came from }
  end;

{ the text from A to B with formatting; Plain is what was put on the clipboard as text }
procedure ClipCapture(Doc: TRichDoc; A, B: TDocPos; const Plain: string; out Clip: TRichClip);
{ true when the clipboard text is still the text of the clip (line ends do not count), i.e. nothing else was copied since }
function ClipMatches(const Clip: TRichClip; const ClipboardText: string): Boolean;
{ the paragraphs ready to insert into Doc: its missing styles added, pictures added to it }
function ClipPrepare(Doc: TRichDoc; const Clip: TRichClip): TParaArray;

{ the clip as other programs take it: a page of HTML, and RTF (UTF-8 text / 7 bit text) }
function ClipHtml(const Clip: TRichClip): string;
function ClipRtf(const Clip: TRichClip): string;
{ the HTML the way the Windows clipboard has it ("HTML Format": a header with where the fragment is) }
function WindowsHtml(const Html: string): string;
{ what other programs put on the clipboard, read as a clip; False if there was nothing in it }
function ClipFromHtml(const Html: string; out Clip: TRichClip): Boolean;
function ClipFromRtf(const Rtf: string; out Clip: TRichClip): Boolean;

implementation

function NoCR(const s: string): string;
var
  i: Integer;
begin
  Result := '';
  for i := 1 to Length(s) do
    if s[i] <> #13 then Result := Result + s[i];
end;

procedure ClipCapture(Doc: TRichDoc; A, B: TDocPos; const Plain: string; out Clip: TRichClip);
var
  i, j, k, n: Integer;
  have: Boolean;
begin
  Clip := Default(TRichClip);
  Clip.Paras := Doc.Slice(A, B);
  Clip.Sheet := Doc.StyleSheet;
  Clip.Default := Doc.DefaultAttrs;
  Clip.Text := Plain;
  for i := 0 to High(Clip.Paras) do
    for j := 0 to High(Clip.Paras[i].Runs) do
    begin
      k := Clip.Paras[i].Runs[j].Fmt.Image;
      if k = 0 then Continue;
      have := False;
      for n := 0 to High(Clip.Images) do
        if Clip.Images[n].Id = k then have := True;
      if have then Continue;
      SetLength(Clip.Images, Length(Clip.Images) + 1);
      Clip.Images[High(Clip.Images)].Id := k;
      Clip.Images[High(Clip.Images)].Img := Doc.ImageAt(k);
    end;
end;

function ClipMatches(const Clip: TRichClip; const ClipboardText: string): Boolean;
begin
  Result := (Length(Clip.Paras) > 0) and (NoCR(Clip.Text) = NoCR(ClipboardText));
end;

function ClipPrepare(Doc: TRichDoc; const Clip: TRichClip): TParaArray;
var
  i, j, k, m: Integer;
  runs: TRunArray;
  r: TRun;

  { the style, and those it is based on, from the clip's sheet when the document has none of that name }
  procedure NeedStyle(const Name: string; Depth: Integer);
  var
    n, idx: Integer;
  begin
    if (Name = '') or (Depth > 12) or Doc.FindStyle(Name, idx) then Exit;
    for n := 0 to High(Clip.Sheet) do
      if Clip.Sheet[n].Name = Name then
      begin
        NeedStyle(Clip.Sheet[n].BasedOn, Depth + 1);
        Doc.DefineStyle(Clip.Sheet[n]);
        Exit;
      end;
  end;

  { the number the picture has in Doc: one with the same bytes is used again, else it is added; 0 if it cannot be }
  function ImageIn(OldId: Integer): Integer;
  var
    n, q: Integer;
    img: TDocImage;
  begin
    Result := 0;
    for n := 0 to High(Clip.Images) do
      if Clip.Images[n].Id = OldId then
      begin
        img := Clip.Images[n].Img;
        for q := 1 to Doc.ImageCount do
          if Doc.ImageAt(q).Data = img.Data then Exit(q);
        Result := Doc.AddImage(img.Data, img.Alt);
        Exit;
      end;
  end;

begin
  Result := Copy(Clip.Paras, 0, Length(Clip.Paras));
  for i := 0 to High(Result) do
  begin
    NeedStyle(Result[i].StyleName, 0);
    runs := nil;
    for j := 0 to High(Result[i].Runs) do
    begin
      r := Result[i].Runs[j];
      if r.Fmt.Image <> 0 then
      begin
        k := ImageIn(r.Fmt.Image);
        if k = 0 then Continue;               { a picture that cannot be had is left out }
        r.Fmt.Image := k;
      end;
      NeedStyle(r.Fmt.Style, 0);
      m := Length(runs);
      SetLength(runs, m + 1);
      runs[m] := r;
    end;
    Result[i].Runs := runs;
  end;
end;

{ a document of just the clip, with the styles it came with }
function ClipDoc(const Clip: TRichClip): TRichDoc;
var
  i: Integer;
  paras: TParaArray;
begin
  Result := TRichDoc.Create;
  Result.ClearStyles;
  for i := 0 to High(Clip.Sheet) do Result.DefineStyle(Clip.Sheet[i]);
  if Clip.Default.FontName <> '' then Result.DefaultAttrs := Clip.Default;
  paras := ClipPrepare(Result, Clip);
  Result.SetPlainText('');
  Result.ReplaceBlock(0, 1, paras);
end;

function ClipHtml(const Clip: TRichClip): string;
var
  d: TRichDoc;
begin
  d := ClipDoc(Clip);
  try
    Result := HtmlFromDoc(d, True, '');
  finally
    d.Free;
  end;
end;

function ClipRtf(const Clip: TRichClip): string;
var
  d: TRichDoc;
begin
  d := ClipDoc(Clip);
  try
    Result := RtfFromDoc(d);
  finally
    d.Free;
  end;
end;

function WindowsHtml(const Html: string): string;
const
  Head = 'Version:0.9'#13#10'StartHTML:%.10d'#13#10'EndHTML:%.10d'#13#10'StartFragment:%.10d'#13#10'EndFragment:%.10d'#13#10;
  Pre = '<html><body><!--StartFragment-->';
  Post = '<!--EndFragment--></body></html>';
var
  hl, sh, sf, ef, eh: Integer;
  body: string;
  k, n: Integer;
begin
  { the page's own body goes in the fragment }
  body := Html;
  k := Pos('<body', LowerCase(body));
  if k > 0 then
  begin
    n := Pos('>', Copy(body, k, MaxInt));
    if n > 0 then body := Copy(body, k + n, MaxInt);
    k := Pos('</body>', LowerCase(body));
    if k > 0 then body := Copy(body, 1, k - 1);
  end;
  hl := Length(Format(Head, [0, 0, 0, 0]));
  sh := hl;
  sf := hl + Length(Pre);
  ef := sf + Length(body);
  eh := ef + Length(Post);
  Result := Format(Head, [sh, eh, sf, ef]) + Pre + body + Post;
end;

function ClipFromHtml(const Html: string; out Clip: TRichClip): Boolean;
var
  d: TRichDoc;
begin
  Clip := Default(TRichClip);
  d := TRichDoc.Create;
  try
    ImportHtml(d, Html);
    Result := d.PlainText <> '';
    if Result then ClipCapture(d, DocPos(0, 0), d.DocEnd, '', Clip);
  finally
    d.Free;
  end;
end;

function ClipFromRtf(const Rtf: string; out Clip: TRichClip): Boolean;
var
  d: TRichDoc;
  w: TStringList;
begin
  Clip := Default(TRichClip);
  d := TRichDoc.Create;
  w := TStringList.Create;
  try
    ImportRtf(d, Rtf, w);
    Result := d.PlainText <> '';
    if Result then ClipCapture(d, DocPos(0, 0), d.DocEnd, '', Clip);
  finally
    w.Free;
    d.Free;
  end;
end;

end.

unit uTemplates;
{$mode objfpc}{$H+}
{ New from template: a few ready-made documents (letter, resume, report, meeting notes) built from the styles of the document they
  start in, and the user's own templates, which are ODT files in the "templates" folder of the settings. }

interface

uses
  Classes, SysUtils, uRich;

const
  BuiltInCount = 4;
  BuiltInNames: array[0..BuiltInCount - 1] of string = ('Letter', 'Resume', 'Report', 'Meeting Notes');

{ the folder of the user's templates }
function TemplateDir: string;
{ the names of the user's templates (without .odt), sorted }
procedure UserTemplates(Names: TStrings);
function UserTemplatePath(const Name: string): string;
{ a file name made from a name the user typed }
function SafeName(const Name: string): string;
{ fills Doc (an empty document with its styles) with the built-in template number Kind }
procedure BuildTemplate(Kind: Integer; Doc: TRichDoc);

implementation

function TemplateDir: string;
begin
  Result := GetAppConfigDir(False) + 'templates' + DirectorySeparator;
end;

function SafeName(const Name: string): string;
var
  i: Integer;
begin
  Result := '';
  for i := 1 to Length(Name) do
    if not (Name[i] in ['/', '\', ':', '*', '?', '"', '<', '>', '|', #0..#31]) then Result := Result + Name[i];
  Result := Trim(Result);
  while (Result <> '') and (Result[1] = '.') do Delete(Result, 1, 1);
end;

function UserTemplatePath(const Name: string): string;
begin
  Result := TemplateDir + SafeName(Name) + '.odt';
end;

procedure UserTemplates(Names: TStrings);
var
  sr: TSearchRec;
  sl: TStringList;
begin
  Names.Clear;
  sl := TStringList.Create;
  try
    sl.Sorted := True;
    if SysUtils.FindFirst(TemplateDir + '*.odt', faAnyFile, sr) = 0 then
    begin
      repeat
        sl.Add(ChangeFileExt(sr.Name, ''));
      until SysUtils.FindNext(sr) <> 0;
      SysUtils.FindClose(sr);
    end;
    Names.AddStrings(sl);
  finally
    sl.Free;
  end;
end;

type
  TBuilder = class
    Doc: TRichDoc;
    First: Boolean;
    procedure Add(const Text, Style: string; Align: TParaAlign = pgLeft);
  end;

{ a paragraph at the end; the first one goes into the empty paragraph the document starts with }
procedure TBuilder.Add(const Text, Style: string; Align: TParaAlign);
var
  p: Integer;
begin
  if not First then Doc.InsertText(DocPos(Doc.ParaCount - 1, Doc.ParaLength(Doc.ParaCount - 1)), #10, EmptyFormat);
  First := False;
  p := Doc.ParaCount - 1;
  Doc.InsertText(DocPos(p, 0), UTF8Decode(Text), EmptyFormat);
  Doc.SetParaStyle(p, p, Style);
  { a split paragraph keeps the alignment of the one before }
  if Align <> pgLeft then Doc.ApplyPara(p, p, ParaAlign(Align))
  else Doc.ApplyPara(p, p, Default(TParaProps), [pfAlign]);
end;

procedure BuildTemplate(Kind: Integer; Doc: TRichDoc);
var
  b: TBuilder;
begin
  Doc.SetPlainText('');
  b := TBuilder.Create;
  try
    b.Doc := Doc;
    b.First := True;
    case Kind of
      0:
        begin
          b.Add('Your Name', 'Normal', pgRight);
          b.Add('Street Address', 'Normal', pgRight);
          b.Add('City, State ZIP', 'Normal', pgRight);
          b.Add('', 'Normal');
          b.Add('Date', 'Normal', pgRight);
          b.Add('', 'Normal');
          b.Add('Recipient Name', 'Normal');
          b.Add('Street Address', 'Normal');
          b.Add('City, State ZIP', 'Normal');
          b.Add('', 'Normal');
          b.Add('Dear Name,', 'Normal');
          b.Add('', 'Normal');
          b.Add('Write the body of your letter here. Start with why you are writing, give the details in the paragraphs that follow, and end with what you would like to happen next.', 'Normal');
          b.Add('', 'Normal');
          b.Add('Sincerely,', 'Normal');
          b.Add('', 'Normal');
          b.Add('', 'Normal');
          b.Add('Your Name', 'Normal');
        end;
      1:
        begin
          b.Add('Your Name', 'Title', pgLeft);
          b.Add('Street Address, City, State ZIP  |  Phone  |  Email', 'Normal');
          b.Add('Objective', 'Heading 1');
          b.Add('One or two sentences about the work you are looking for and what you bring to it.', 'Normal');
          b.Add('Experience', 'Heading 1');
          b.Add('Job Title, Employer, City', 'Heading 2');
          b.Add('Month Year to Month Year', 'Normal');
          b.Add('What you did and what came of it', 'List Bullet');
          b.Add('Another thing you are proud of', 'List Bullet');
          b.Add('Job Title, Employer, City', 'Heading 2');
          b.Add('Month Year to Month Year', 'Normal');
          b.Add('What you did and what came of it', 'List Bullet');
          b.Add('Education', 'Heading 1');
          b.Add('Degree, School, Year', 'Normal');
          b.Add('Skills', 'Heading 1');
          b.Add('A skill', 'List Bullet');
          b.Add('Another skill', 'List Bullet');
        end;
      2:
        begin
          b.Add('Report Title', 'Title', pgCenter);
          b.Add('Your Name, Date', 'Normal', pgCenter);
          b.Add('Summary', 'Heading 1');
          b.Add('A short summary of what the report says and what it recommends.', 'Normal');
          b.Add('Background', 'Heading 1');
          b.Add('Why this report was written and what the reader needs to know first.', 'Normal');
          b.Add('Findings', 'Heading 1');
          b.Add('First Finding', 'Heading 2');
          b.Add('Describe it here.', 'Normal');
          b.Add('Second Finding', 'Heading 2');
          b.Add('Describe it here.', 'Normal');
          b.Add('Conclusion', 'Heading 1');
          b.Add('What follows from the findings, and what should happen next.', 'Normal');
        end;
      3:
        begin
          b.Add('Meeting Notes', 'Title');
          b.Add('Date:  Time:  Place:', 'Normal');
          b.Add('Present:', 'Normal');
          b.Add('Agenda', 'Heading 1');
          b.Add('First item', 'List Bullet');
          b.Add('Second item', 'List Bullet');
          b.Add('Discussion', 'Heading 1');
          b.Add('What was said and decided.', 'Normal');
          b.Add('Action Items', 'Heading 1');
          b.Add('Who will do what, by when', 'List Bullet');
          b.Add('Next Meeting', 'Heading 1');
          b.Add('Date, time and place.', 'Normal');
        end;
    end;
  finally
    b.Free;
  end;
  Doc.ClearUndo;
end;

end.

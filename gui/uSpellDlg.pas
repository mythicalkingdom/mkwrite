unit uSpellDlg;
{$mode objfpc}{$H+}
{ Fetch and install the spell checking pack on Windows: a small window says what is going on while the file comes down in a thread
  of its own, then the pack is unzipped into the settings folder of the user (uSpellPack). Other systems get the library and
  dictionaries from their package manager, so there the function does nothing and says so. }

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, LCLType, Dialogs, uTheme, uFlat, uSpellPack;

{ True when the pack is installed; the reason is shown to the user when it is not (Cancelled: they gave up) }
function InstallSpellPack(Owner: TComponent; out Cancelled: Boolean): Boolean;

implementation

type
  TFetch = class(TThread)
  private
    FFile: string;
  public
    Done: Boolean;
    Error: string;
    Abandoned: Boolean;               { the user gave up: nobody waits for the result }
    constructor Create(const AFile: string);
  protected
    procedure Execute; override;
  end;

constructor TFetch.Create(const AFile: string);
begin
  FFile := AFile;
  FreeOnTerminate := False;
  inherited Create(False);
end;

procedure TFetch.Execute;
begin
  Error := SpellPackDownload(FFile);
  Done := True;
end;

type
  TGiveUp = class
    Pressed: Boolean;
    procedure Click(Sender: TObject);
  end;

procedure TGiveUp.Click(Sender: TObject);
begin
  Pressed := True;
end;

function InstallSpellPack(Owner: TComponent; out Cancelled: Boolean): Boolean;
{$IFDEF WINDOWS}
var
  f: TForm;
  lbl: TLabel;
  give: TGiveUp;
  fetch: TFetch;
  tmp, err: string;
  n: Integer;
begin
  Result := False;
  Cancelled := False;
  tmp := IncludeTrailingPathDelimiter(GetTempDir) + 'mkwrite-spell-win64.zip';
  give := TGiveUp.Create;
  f := TForm.CreateNew(Owner);
  try
    f.Scaled := False;
    f.Caption := 'Spell checking';
    f.BorderStyle := bsDialog;
    f.BorderIcons := [];
    f.Position := poOwnerFormCenter;
    f.ClientWidth := S_(380);
    f.ClientHeight := S_(130);
    ThemeDialog(f);
    lbl := FlatLabel(f, 'Downloading spell checking (about 2 MB)...', S_(20), S_(26));
    FlatButton(f, 'Cancel', S_(274), S_(76), S_(86), False, mrCancel).OnClick := @give.Click;
    f.Show;
    Application.ProcessMessages;
    fetch := TFetch.Create(tmp);
    n := 0;
    while (not fetch.Done) and (not give.Pressed) do
    begin
      Application.ProcessMessages;
      Sleep(40);
      Inc(n);
      if n mod 12 = 0 then lbl.Caption := 'Downloading spell checking (about 2 MB)' + StringOfChar('.', 1 + (n div 12) mod 3);
    end;
    if give.Pressed and not fetch.Done then
    begin
      { the download goes on in the background and is dropped when it ends }
      fetch.FreeOnTerminate := True;
      fetch.Abandoned := True;
      Cancelled := True;
      Exit;
    end;
    err := fetch.Error;
    fetch.Free;
    if err = '' then
    begin
      lbl.Caption := 'Installing...';
      Application.ProcessMessages;
      err := SpellPackInstall(tmp);
    end;
    SysUtils.DeleteFile(tmp);
    if err <> '' then
    begin
      f.Hide;
      MessageDlg('Spell checking', 'Spell checking could not be installed.' + LineEnding + LineEnding + err + LineEnding + LineEnding +
        'You can also download mkwrite-spell-win64.zip from the releases page of mkwrite and unzip it next to mkwrite.exe.', mtError, [mbOK], 0);
      Exit;
    end;
    Result := True;
  finally
    CloseFlatPopups;
    f.Free;
    give.Free;
  end;
end;
{$ELSE}
begin
  Cancelled := False;
  Result := False;
end;
{$ENDIF}

end.

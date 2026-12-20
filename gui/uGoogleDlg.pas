unit uGoogleDlg;
{$mode objfpc}{$H+}
{ Send to Google Docs: the window that asks for the client id and secret (once), and the one that shows what is going on while the
  document goes to Google Drive (uGoogle does the work in a thread; the sign in happens in the browser). }

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, LCLType, LCLIntf, Dialogs, uTheme, uFlat, uRich, uDocxOut, uGoogle;

{ the settings window: client id and secret, and a button to sign out; True when they were changed }
function GoogleSettingsDialog(Owner: TComponent): Boolean;
{ send Doc to Google Docs; LocalFile is the file it came from ('' when it was never saved) and Name the title of the Google document.
  True when it was sent (Link is the address of the Google document); else Err says why, or is '' when the user gave up }
function SendToGoogleDocs(Owner: TComponent; Doc: TRichDoc; const LocalFile, Name: string; out Link, Err: string): Boolean;

implementation

type
  THelper = class
    Pressed: Boolean;
    SignOut: Boolean;
    procedure Click(Sender: TObject);
    procedure SignOutClick(Sender: TObject);
  end;

procedure THelper.Click(Sender: TObject);
begin
  Pressed := True;
end;

procedure THelper.SignOutClick(Sender: TObject);
begin
  SignOut := True;
  (GetParentForm(Sender as TControl)).ModalResult := mrOk;
end;

function GoogleSettingsDialog(Owner: TComponent): Boolean;
var
  f: TForm;
  eId, eSecret: TEdit;
  s: TGoogleSettings;
  h: THelper;
begin
  Result := False;
  GoogleLoad(s);
  h := THelper.Create;
  f := TForm.CreateNew(Owner);
  try
    f.Scaled := False;
    f.Caption := 'Google Docs';
    f.BorderStyle := bsDialog;
    f.Position := poOwnerFormCenter;
    f.ClientWidth := S_(680);
    f.ClientHeight := S_(360);
    ThemeDialog(f);
    FlatLabel(f, 'Sending to Google Docs needs a client id and secret of your own (once):', S_(20), S_(18));
    FlatLabel(f, '1. In the Google Cloud console, make a project and turn on the Google Drive API.', S_(20), S_(48));
    FlatLabel(f, '2. Set up the OAuth consent screen: External, and add yourself as a test user.', S_(20), S_(74));
    FlatLabel(f, '3. Make an OAuth client id of the type "Desktop app"; copy its id and secret here.', S_(20), S_(100));
    FlatLabel(f, 'mkwrite asks only to change the files it makes itself. docs/GOOGLE.md has the details.', S_(20), S_(134));
    FlatLabel(f, 'Client id', S_(20), S_(184));
    eId := FlatField(f, S_(140), S_(178), S_(520));
    eId.Text := s.ClientId;
    FlatLabel(f, 'Client secret', S_(20), S_(228));
    eSecret := FlatField(f, S_(140), S_(222), S_(520));
    eSecret.Text := s.ClientSecret;
    if s.RefreshToken <> '' then
      FlatButton(f, 'Sign out', S_(20), S_(290), S_(100), False).OnClick := @h.SignOutClick;
    FlatButton(f, 'Save', S_(478), S_(290), S_(86), True, mrOk);
    FlatButton(f, 'Cancel', S_(574), S_(290), S_(86), False, mrCancel);
    f.ActiveControl := eId;
    if f.ShowModal = mrOk then
    begin
      CloseFlatPopups;
      if h.SignOut then s.RefreshToken := '';
      if (Trim(eId.Text) <> s.ClientId) or (Trim(eSecret.Text) <> s.ClientSecret) then begin s.RefreshToken := ''; s.FolderId := ''; end;   { another client: sign in again }
      s.ClientId := Trim(eId.Text);
      s.ClientSecret := Trim(eSecret.Text);
      GoogleSave(s);
      Result := True;
    end
    else CloseFlatPopups;
  finally
    f.Free;
    h.Free;
  end;
end;

function SendToGoogleDocs(Owner: TComponent; Doc: TRichDoc; const LocalFile, Name: string; out Link, Err: string): Boolean;
var
  f: TForm;
  lbl: TLabel;
  h: THelper;
  job: TGoogleJob;
  s: TGoogleSettings;
  tmp, u, shown: string;
begin
  Result := False;
  Link := ''; Err := '';
  GoogleLoad(s);
  if (s.ClientId = '') or (s.ClientSecret = '') then
  begin
    if not GoogleSettingsDialog(Owner) then Exit;
    GoogleLoad(s);
    if (s.ClientId = '') or (s.ClientSecret = '') then Exit;
  end;
  tmp := IncludeTrailingPathDelimiter(GetTempDir) + 'mkwrite-google-' + IntToStr(GetProcessID) + '.docx';
  try
    SaveDocx(Doc, tmp);
  except
    on E: Exception do begin Err := 'The document could not be prepared: ' + E.Message; Exit; end;
  end;
  h := THelper.Create;
  f := TForm.CreateNew(Owner);
  job := nil;
  try
    f.Scaled := False;
    f.Caption := 'Google Docs';
    f.BorderStyle := bsDialog;
    f.BorderIcons := [];
    f.Position := poOwnerFormCenter;
    f.ClientWidth := S_(460);
    f.ClientHeight := S_(130);
    ThemeDialog(f);
    lbl := FlatLabel(f, 'Starting...', S_(20), S_(26));
    FlatButton(f, 'Cancel', S_(354), S_(76), S_(86), False, mrCancel).OnClick := @h.Click;
    f.Show;
    Application.ProcessMessages;
    job := TGoogleJob.Create(s, tmp, Name, GoogleFileId(LocalFile));
    shown := '';
    while not job.Done do
    begin
      u := job.TakeBrowserUrl;
      if u <> '' then
        if not OpenURL(u) then
        begin
          { no browser could be started: the address is shown so that it can be copied }
          MessageDlg('Google Docs', 'mkwrite could not open the browser. Open this address in a browser yourself:' + LineEnding + LineEnding + u, mtInformation, [mbOK], 0);
        end;
      if job.Status <> shown then begin shown := job.Status; lbl.Caption := shown; end;
      if h.Pressed then job.Cancelled := True;
      Application.ProcessMessages;
      Sleep(40);
    end;
    job.WaitFor;
    { what the sign in gave (or took away) is kept, with the client id and secret }
    GoogleSave(job.Settings);
    if job.Error = '' then
    begin
      GoogleRememberFile(LocalFile, job.ResultId);
      Link := job.ResultLink;
      Result := True;
    end
    else if not h.Pressed then Err := job.Error;
  finally
    CloseFlatPopups;
    SysUtils.DeleteFile(tmp);
    job.Free;
    f.Free;
    h.Free;
  end;
end;

end.

unit uGoogle;
{$mode objfpc}{$H+}
{ Send a document to Google Docs: the document is uploaded to the user's Google Drive as a Word file and Drive converts it to
  a native Google Docs document. Sending it again updates the same Google Docs document.

  Signing in is the "installed application" flow of Google (OAuth 2, with PKCE): the browser is opened on a Google page, and
  Google sends the browser back to a small web server that listens on this computer only (127.0.0.1) for the one answer. The
  program asks only for the "drive.file" permission: it can see and change the files it made itself, nothing else in the Drive.
  The client id and secret are the user's own (docs/GOOGLE.md says how to get them); the secret of an installed application is
  not really secret, but it is kept in the settings folder all the same.

  The web requests are made by the curl program (on Linux it is installed nearly everywhere, Windows 10 and 11 have curl.exe):
  that spares this program an encryption library. Secrets are given to it in a temporary file, not on the command line. }

interface

uses
  Classes, SysUtils;

type
  TGoogleSettings = record
    ClientId, ClientSecret, RefreshToken: string;
    FolderId: string;          { the folder "mkwrite" in the Drive, made by this program }
  end;

var
  { the places of Google; they are variables so that a test can point them at a pretend server }
  GoogleAuthURL: string = 'https://accounts.google.com/o/oauth2/v2/auth';
  GoogleTokenURL: string = 'https://oauth2.googleapis.com/token';
  GoogleUploadURL: string = 'https://www.googleapis.com/upload/drive/v3/files';
  GoogleFilesURL: string = 'https://www.googleapis.com/drive/v3/files';
  GoogleFolderName: string = 'mkwrite';
  GoogleScope: string = 'https://www.googleapis.com/auth/drive.file';
  GoogleAuthTimeoutMs: Integer = 300000;

{ ---- the settings: a small JSON file in the settings folder ---- }
function GoogleSettingsFile: string;
function GoogleLoad(out S: TGoogleSettings; const FileName: string = ''): Boolean;     { False when there is no file }
procedure GoogleSave(const S: TGoogleSettings; const FileName: string = '');
{ the id of the Google Docs document that a local file was sent to ('' if it was not) }
function GoogleFileId(const LocalFile: string; const FileName: string = ''): string;
procedure GoogleRememberFile(const LocalFile, DriveId: string; const FileName: string = '');

{ ---- pieces that are worth testing on their own ---- }
function Sha256(const S: string): string;                                  { the 32 bytes }
function Sha256Hex(const S: string): string;
function Base64Url(const S: string): string;                                { no padding }
function UrlEncode(const S: string): string;
function GoogleAuthUrlFor(const ClientId: string; Port: Integer; const Challenge, State: string): string;
{ from the first line of the browser's request: the code and state Google sent back, or the error }
function ParseRedirect(const RequestLine: string; out Code, State, Err: string): Boolean;
{ a multipart/related body for the Drive upload: the metadata, then the file }
procedure BuildMultipart(const Boundary, MetaJson, MimeType, DataFile, OutFile: string);
function CurlQuote(const S: string): string;                                { for a line of a curl config file }

type
  { sending a document, done in a thread of its own: the window polls Status, Url and Done }
  TGoogleJob = class(TThread)
  private
    FSettings: TGoogleSettings;
    FFile, FName, FDriveId: string;
    FLock: TRTLCriticalSection;
    FStatus, FUrl: string;
    procedure SetStatus(const s: string);
    function GetStatus: string;
    function TakeUrl: string;
    procedure PutUrl(const s: string);
    function SignIn(var Verifier: string; out AccessToken, Err: string): Boolean;
    function Refresh(out AccessToken, Err: string): Boolean;
    function Upload(const Token: string; out Err: string): Boolean;
    function EnsureFolder(const Token: string; out Err: string): Boolean;
    function Api(const Token, Method, Url, Json: string; out Body: string; out St: Integer; out Err: string): Boolean;
  protected
    procedure Execute; override;
  public
    Cancelled: Boolean;
    Done: Boolean;
    Error: string;                 { '' when it worked }
    ResultId, ResultLink: string;
    constructor Create(const ASettings: TGoogleSettings; const ADocxFile, ADocName, AExistingId: string);
    destructor Destroy; override;
    property Status: string read GetStatus;
    function TakeBrowserUrl: string;         { the address to open in the browser, once; '' when there is none }
    property Settings: TGoogleSettings read FSettings;     { the refresh token is in it after a sign in }
  end;

implementation

uses
  ssockets, fpjson, jsonparser, process {$IFDEF UNIX}, BaseUnix{$ENDIF};

function GoogleSettingsFile: string;
begin
  Result := GetAppConfigDir(False) + 'google.json';
end;

function ReadJson(const FileName: string): TJSONObject;
var
  fs: TFileStream;
  d: TJSONData;
begin
  Result := nil;
  if not FileExists(FileName) then Exit;
  try
    fs := TFileStream.Create(FileName, fmOpenRead or fmShareDenyNone);
    try
      d := GetJSON(fs);
    finally
      fs.Free;
    end;
    if d is TJSONObject then Result := TJSONObject(d) else d.Free;
  except
    Result := nil;
  end;
end;

procedure WriteJson(const FileName: string; O: TJSONObject);
var
  sl: TStringList;
begin
  ForceDirectories(ExtractFilePath(FileName));
  sl := TStringList.Create;
  try
    sl.Text := O.FormatJSON;
    sl.SaveToFile(FileName);
  finally
    sl.Free;
  end;
  {$IFDEF UNIX}
  fpChmod(FileName, &600);        { it holds the secret and the sign in }
  {$ENDIF}
end;

function GoogleLoad(out S: TGoogleSettings; const FileName: string): Boolean;
var
  o: TJSONObject;
  fn: string;
begin
  S.ClientId := ''; S.ClientSecret := ''; S.RefreshToken := ''; S.FolderId := '';
  if FileName = '' then fn := GoogleSettingsFile else fn := FileName;
  o := ReadJson(fn);
  Result := o <> nil;
  if o = nil then Exit;
  try
    S.ClientId := o.Get('client_id', '');
    S.ClientSecret := o.Get('client_secret', '');
    S.RefreshToken := o.Get('refresh_token', '');
    S.FolderId := o.Get('folder_id', '');
  finally
    o.Free;
  end;
end;

procedure GoogleSave(const S: TGoogleSettings; const FileName: string);
var
  o: TJSONObject;
  fn: string;
begin
  if FileName = '' then fn := GoogleSettingsFile else fn := FileName;
  o := ReadJson(fn);            { the list of files that were sent is kept }
  if o = nil then o := TJSONObject.Create;
  try
    o.Strings['client_id'] := S.ClientId;
    o.Strings['client_secret'] := S.ClientSecret;
    o.Strings['refresh_token'] := S.RefreshToken;
    o.Strings['folder_id'] := S.FolderId;
    WriteJson(fn, o);
  finally
    o.Free;
  end;
end;

function GoogleFileId(const LocalFile: string; const FileName: string): string;
var
  o: TJSONObject;
  fn: string;
begin
  Result := '';
  if FileName = '' then fn := GoogleSettingsFile else fn := FileName;
  o := ReadJson(fn);
  if o = nil then Exit;
  try
    if o.Find('files') is TJSONObject then
      Result := TJSONObject(o.Find('files')).Get(LocalFile, '');
  finally
    o.Free;
  end;
end;

procedure GoogleRememberFile(const LocalFile, DriveId: string; const FileName: string);
var
  o: TJSONObject;
  fn: string;
begin
  if (LocalFile = '') or (DriveId = '') then Exit;
  if FileName = '' then fn := GoogleSettingsFile else fn := FileName;
  o := ReadJson(fn);
  if o = nil then o := TJSONObject.Create;
  try
    if not (o.Find('files') is TJSONObject) then o.Objects['files'] := TJSONObject.Create;
    o.Objects['files'].Strings[LocalFile] := DriveId;
    WriteJson(fn, o);
  finally
    o.Free;
  end;
end;

{ ---- SHA-256 ---- }

function Sha256(const S: string): string;
const
  K: array[0..63] of LongWord = (
    $428a2f98, $71374491, $b5c0fbcf, $e9b5dba5, $3956c25b, $59f111f1, $923f82a4, $ab1c5ed5,
    $d807aa98, $12835b01, $243185be, $550c7dc3, $72be5d74, $80deb1fe, $9bdc06a7, $c19bf174,
    $e49b69c1, $efbe4786, $0fc19dc6, $240ca1cc, $2de92c6f, $4a7484aa, $5cb0a9dc, $76f988da,
    $983e5152, $a831c66d, $b00327c8, $bf597fc7, $c6e00bf3, $d5a79147, $06ca6351, $14292967,
    $27b70a85, $2e1b2138, $4d2c6dfc, $53380d13, $650a7354, $766a0abb, $81c2c92e, $92722c85,
    $a2bfe8a1, $a81a664b, $c24b8b70, $c76c51a3, $d192e819, $d6990624, $f40e3585, $106aa070,
    $19a4c116, $1e376c08, $2748774c, $34b0bcb5, $391c0cb3, $4ed8aa4a, $5b9cca4f, $682e6ff3,
    $748f82ee, $78a5636f, $84c87814, $8cc70208, $90befffa, $a4506ceb, $bef9a3f7, $c67178f2);
var
  h: array[0..7] of LongWord;
  w: array[0..63] of LongWord;
  msg: string;
  n, i, j, blk: Integer;
  a, b, c, d, e, f, g, hh, t1, t2, s0, s1: LongWord;
  bits: QWord;

  function Ror(x: LongWord; k: Integer): LongWord; inline;
  begin
    Result := (x shr k) or (x shl (32 - k));
  end;

begin
  h[0] := $6a09e667; h[1] := $bb67ae85; h[2] := $3c6ef372; h[3] := $a54ff53a;
  h[4] := $510e527f; h[5] := $9b05688c; h[6] := $1f83d9ab; h[7] := $5be0cd19;
  bits := QWord(Length(S)) * 8;
  msg := S + #$80;
  while (Length(msg) mod 64) <> 56 do msg := msg + #0;
  for i := 7 downto 0 do msg := msg + Chr((bits shr (i * 8)) and $FF);
  n := Length(msg) div 64;
  for blk := 0 to n - 1 do
  begin
    for i := 0 to 15 do
    begin
      j := blk * 64 + i * 4 + 1;
      w[i] := (LongWord(Ord(msg[j])) shl 24) or (LongWord(Ord(msg[j + 1])) shl 16) or (LongWord(Ord(msg[j + 2])) shl 8) or LongWord(Ord(msg[j + 3]));
    end;
    for i := 16 to 63 do
    begin
      s0 := Ror(w[i - 15], 7) xor Ror(w[i - 15], 18) xor (w[i - 15] shr 3);
      s1 := Ror(w[i - 2], 17) xor Ror(w[i - 2], 19) xor (w[i - 2] shr 10);
      w[i] := w[i - 16] + s0 + w[i - 7] + s1;
    end;
    a := h[0]; b := h[1]; c := h[2]; d := h[3]; e := h[4]; f := h[5]; g := h[6]; hh := h[7];
    for i := 0 to 63 do
    begin
      s1 := Ror(e, 6) xor Ror(e, 11) xor Ror(e, 25);
      t1 := hh + s1 + ((e and f) xor ((not e) and g)) + K[i] + w[i];
      s0 := Ror(a, 2) xor Ror(a, 13) xor Ror(a, 22);
      t2 := s0 + ((a and b) xor (a and c) xor (b and c));
      hh := g; g := f; f := e; e := d + t1; d := c; c := b; b := a; a := t1 + t2;
    end;
    h[0] += a; h[1] += b; h[2] += c; h[3] += d; h[4] += e; h[5] += f; h[6] += g; h[7] += hh;
  end;
  SetLength(Result, 32);
  for i := 0 to 7 do
    for j := 0 to 3 do
      Result[i * 4 + j + 1] := Chr((h[i] shr (24 - j * 8)) and $FF);
end;

function Sha256Hex(const S: string): string;
var
  r: string;
  i: Integer;
begin
  r := Sha256(S);
  Result := '';
  for i := 1 to Length(r) do Result := Result + LowerCase(IntToHex(Ord(r[i]), 2));
end;

function Base64Url(const S: string): string;
const
  Tab = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_';
var
  i, v, k: Integer;
begin
  Result := '';
  i := 1;
  while i <= Length(S) do
  begin
    k := Length(S) - i + 1;
    if k > 3 then k := 3;
    v := Ord(S[i]) shl 16;
    if k > 1 then v := v or (Ord(S[i + 1]) shl 8);
    if k > 2 then v := v or Ord(S[i + 2]);
    Result := Result + Tab[(v shr 18) and 63 + 1] + Tab[(v shr 12) and 63 + 1];
    if k > 1 then Result := Result + Tab[(v shr 6) and 63 + 1];
    if k > 2 then Result := Result + Tab[v and 63 + 1];
    Inc(i, 3);
  end;
end;

function UrlEncode(const S: string): string;
var
  i: Integer;
begin
  Result := '';
  for i := 1 to Length(S) do
    if S[i] in ['A'..'Z', 'a'..'z', '0'..'9', '-', '_', '.', '~'] then Result := Result + S[i]
    else Result := Result + '%' + IntToHex(Ord(S[i]), 2);
end;

function UrlDecode(const S: string): string;
var
  i: Integer;
begin
  Result := '';
  i := 1;
  while i <= Length(S) do
  begin
    if (S[i] = '%') and (i + 2 <= Length(S)) then
    begin
      Result := Result + Chr(StrToIntDef('$' + Copy(S, i + 1, 2), 63));
      Inc(i, 3);
    end
    else
    begin
      if S[i] = '+' then Result := Result + ' ' else Result := Result + S[i];
      Inc(i);
    end;
  end;
end;

function GoogleAuthUrlFor(const ClientId: string; Port: Integer; const Challenge, State: string): string;
begin
  Result := GoogleAuthURL + '?client_id=' + UrlEncode(ClientId) +
    '&redirect_uri=' + UrlEncode('http://127.0.0.1:' + IntToStr(Port)) +
    '&response_type=code&scope=' + UrlEncode(GoogleScope) +
    '&code_challenge=' + Challenge + '&code_challenge_method=S256' +
    '&state=' + State + '&access_type=offline&prompt=consent';
end;

function ParseRedirect(const RequestLine: string; out Code, State, Err: string): Boolean;
var
  p, q: Integer;
  qs, part, k, v: string;
begin
  Code := ''; State := ''; Err := '';
  Result := False;
  { GET /?code=...&state=... HTTP/1.1 }
  p := Pos(' ', RequestLine);
  if (p = 0) or (Copy(RequestLine, 1, p - 1) <> 'GET') then Exit;
  q := Pos(' ', Copy(RequestLine, p + 1, MaxInt));
  if q = 0 then Exit;
  qs := Copy(RequestLine, p + 1, q - 1);
  p := Pos('?', qs);
  if p = 0 then Exit;
  qs := Copy(qs, p + 1, MaxInt) + '&';
  while qs <> '' do
  begin
    p := Pos('&', qs);
    part := Copy(qs, 1, p - 1);
    Delete(qs, 1, p);
    q := Pos('=', part);
    if q = 0 then Continue;
    k := Copy(part, 1, q - 1);
    v := UrlDecode(Copy(part, q + 1, MaxInt));
    if k = 'code' then Code := v
    else if k = 'state' then State := v
    else if k = 'error' then Err := v;
  end;
  Result := (Code <> '') or (Err <> '');
end;

procedure BuildMultipart(const Boundary, MetaJson, MimeType, DataFile, OutFile: string);
var
  fs, ds: TFileStream;
  s: string;
begin
  fs := TFileStream.Create(OutFile, fmCreate);
  try
    s := '--' + Boundary + #13#10 + 'Content-Type: application/json; charset=UTF-8' + #13#10#13#10 + MetaJson + #13#10 +
      '--' + Boundary + #13#10 + 'Content-Type: ' + MimeType + #13#10#13#10;
    fs.WriteBuffer(s[1], Length(s));
    ds := TFileStream.Create(DataFile, fmOpenRead or fmShareDenyNone);
    try
      if ds.Size > 0 then fs.CopyFrom(ds, ds.Size);
    finally
      ds.Free;
    end;
    s := #13#10 + '--' + Boundary + '--' + #13#10;
    fs.WriteBuffer(s[1], Length(s));
  finally
    fs.Free;
  end;
end;

function CurlQuote(const S: string): string;
var
  i: Integer;
begin
  Result := '"';
  for i := 1 to Length(S) do
    case S[i] of
      '\': Result := Result + '\\';
      '"': Result := Result + '\"';
      #13: ;
      #10: Result := Result + '\n';
      #9: Result := Result + '\t';
    else Result := Result + S[i];
    end;
  Result := Result + '"';
end;

{ ---- curl ---- }

{ run curl with the lines as its config file; the answer body and the HTTP status; False when curl could not be run }
function RunCurl(Config: TStrings; out Body: string; out Status: Integer; out Err: string): Boolean;
var
  cfg, exe: string;
  p: TProcess;
  ms: TMemoryStream;
  buf: array[0..4095] of Byte;
  n, k: Integer;
  s: string;
begin
  Result := False;
  Body := ''; Status := 0; Err := '';
  cfg := IncludeTrailingPathDelimiter(GetTempDir) + 'mkwrite-curl-' + IntToStr(GetProcessID) + '-' + IntToStr(Random(1000000)) + '.cfg';
  Config.SaveToFile(cfg);
  {$IFDEF UNIX}
  fpChmod(cfg, &600);
  {$ENDIF}
  p := TProcess.Create(nil);
  ms := TMemoryStream.Create;
  try
    exe := 'curl';
    p.Executable := exe;
    p.Parameters.Add('-sS');
    p.Parameters.Add('-m');
    p.Parameters.Add('600');
    p.Parameters.Add('-w');
    p.Parameters.Add('\n%{http_code}');
    p.Parameters.Add('-K');
    p.Parameters.Add(cfg);
    p.Options := [poUsePipes, poNoConsole, poStderrToOutPut];
    p.ShowWindow := swoHide;
    try
      p.Execute;
    except
      on E: Exception do
      begin
        Err := 'The curl program could not be started (' + E.Message + '). Sending to Google Docs needs curl: ' +
          'it is part of Windows 10 and 11, and on Linux it is a package named curl.';
        Exit;
      end;
    end;
    repeat
      n := p.Output.Read(buf, SizeOf(buf));
      if n > 0 then ms.WriteBuffer(buf, n) else Sleep(10);
    until (n = 0) and (not p.Running);
    repeat
      n := p.Output.Read(buf, SizeOf(buf));
      if n > 0 then ms.WriteBuffer(buf, n);
    until n <= 0;
    SetLength(s, ms.Size);
    if ms.Size > 0 then Move(ms.Memory^, s[1], ms.Size);
    k := LastDelimiter(#10, s);
    if k > 0 then
    begin
      Status := StrToIntDef(Trim(Copy(s, k + 1, MaxInt)), 0);
      Body := Copy(s, 1, k - 1);
    end
    else Body := s;
    if Status = 0 then
      Err := 'The connection to Google failed: ' + Trim(Body);
    Result := Status <> 0;
  finally
    ms.Free;
    p.Free;
    SysUtils.DeleteFile(cfg);
  end;
end;

{ the message of a Google error answer, or the status }
function ErrorText(const Body: string; Status: Integer): string;
var
  d: TJSONData;
  o: TJSONObject;
begin
  Result := 'Google answered with status ' + IntToStr(Status);
  try
    d := GetJSON(Body);
  except
    Exit;
  end;
  try
    if d is TJSONObject then
    begin
      o := TJSONObject(d);
      if o.Find('error_description') <> nil then Result := o.Get('error_description', Result)
      else if o.Find('error') is TJSONObject then Result := TJSONObject(o.Find('error')).Get('message', Result)
      else if o.Find('error') <> nil then Result := o.Get('error', Result);
    end;
  finally
    d.Free;
  end;
end;

function JsonObject(const Body: string): TJSONObject;
var
  d: TJSONData;
begin
  Result := nil;
  try
    d := GetJSON(Body);
  except
    Exit;
  end;
  if d is TJSONObject then Result := TJSONObject(d) else d.Free;
end;

{ ---- the job ---- }

constructor TGoogleJob.Create(const ASettings: TGoogleSettings; const ADocxFile, ADocName, AExistingId: string);
begin
  InitCriticalSection(FLock);
  FSettings := ASettings;
  FFile := ADocxFile;
  FName := ADocName;
  FDriveId := AExistingId;
  FreeOnTerminate := False;
  FStatus := 'Starting...';
  inherited Create(False);
end;

destructor TGoogleJob.Destroy;
begin
  DoneCriticalSection(FLock);
  inherited Destroy;
end;

procedure TGoogleJob.SetStatus(const s: string);
begin
  EnterCriticalSection(FLock);
  FStatus := s;
  LeaveCriticalSection(FLock);
end;

function TGoogleJob.GetStatus: string;
begin
  EnterCriticalSection(FLock);
  Result := FStatus;
  LeaveCriticalSection(FLock);
end;

procedure TGoogleJob.PutUrl(const s: string);
begin
  EnterCriticalSection(FLock);
  FUrl := s;
  LeaveCriticalSection(FLock);
end;

function TGoogleJob.TakeUrl: string;
begin
  EnterCriticalSection(FLock);
  Result := FUrl;
  FUrl := '';
  LeaveCriticalSection(FLock);
end;

function TGoogleJob.TakeBrowserUrl: string;
begin
  Result := TakeUrl;
end;

function RandomToken: string;
var
  g: TGUID;
  i: Integer;
begin
  Result := '';
  for i := 1 to 3 do
  begin
    CreateGUID(g);
    Result := Result + StringReplace(StringReplace(StringReplace(GUIDToString(g), '{', '', []), '}', '', []), '-', '', [rfReplaceAll]);
  end;
end;

type
  TRedirectCatcher = class
    Server: TInetServer;
    Code, State, Err: string;
    Got: Boolean;
    Job: TGoogleJob;
    Started: QWord;
    TimeoutMs: Integer;
    procedure Connect(Sender: TObject; Data: TSocketStream);
    procedure Idle(Sender: TObject);
  end;

procedure TRedirectCatcher.Connect(Sender: TObject; Data: TSocketStream);
var
  req, line, page, head: string;
  buf: array[0..1023] of Byte;
  n: Integer;
  c, s, e: string;
begin
  req := '';
  try
    Data.IOTimeout := 2000;
    while (Pos(#13#10#13#10, req) = 0) and (Length(req) < 8192) do
    begin
      n := Data.Read(buf, SizeOf(buf));
      if n <= 0 then Break;
      SetString(line, PAnsiChar(@buf[0]), n);
      req := req + line;
    end;
  except
  end;
  line := Copy(req, 1, Pos(#13#10, req) - 1);
  if ParseRedirect(line, c, s, e) then
  begin
    Code := c; State := s; Err := e;
    Got := True;
    if e <> '' then page := 'Google said no (' + e + '). You can close this window and go back to mkwrite.'
    else page := 'mkwrite is signed in to Google. You can close this window and go back to mkwrite.';
  end
  else page := '';
  if page = '' then head := 'HTTP/1.1 404 Not Found'#13#10 else head := 'HTTP/1.1 200 OK'#13#10;
  page := '<html><head><meta charset="utf-8"><title>mkwrite</title></head><body style="font-family:sans-serif;margin:3em">' +
    page + '</body></html>';
  try
    line := head + 'Content-Type: text/html; charset=utf-8'#13#10'Connection: close'#13#10'Content-Length: ' + IntToStr(Length(page)) + #13#10#13#10 + page;
    Data.WriteBuffer(line[1], Length(line));
  except
  end;
  if Got then Server.StopAccepting(False);
end;

procedure TRedirectCatcher.Idle(Sender: TObject);
begin
  if Job.Cancelled or (QWord(GetTickCount64) - Started > QWord(TimeoutMs)) then Server.StopAccepting(False);
end;

function TGoogleJob.SignIn(var Verifier: string; out AccessToken, Err: string): Boolean;
var
  catcher: TRedirectCatcher;
  port, tries: Integer;
  state, challenge, code, body: string;
  cfg: TStringList;
  httpst: Integer;
  o: TJSONObject;
begin
  Result := False;
  AccessToken := '';
  Verifier := RandomToken;
  state := RandomToken;
  challenge := Base64Url(Sha256(Verifier));
  catcher := TRedirectCatcher.Create;
  try
    catcher.Job := Self;
    catcher.TimeoutMs := GoogleAuthTimeoutMs;
    catcher.Server := nil;
    port := 0;
    for tries := 1 to 30 do
    begin
      port := 49152 + Random(16000);
      try
        catcher.Server := TInetServer.Create('127.0.0.1', port);
        catcher.Server.AcceptIdleTimeout := 300;
        catcher.Server.OnConnect := @catcher.Connect;
        catcher.Server.OnIdle := @catcher.Idle;
        catcher.Server.Bind;
        catcher.Server.Listen;
        Break;
      except
        FreeAndNil(catcher.Server);
      end;
    end;
    if catcher.Server = nil then
    begin
      Err := 'No free port on this computer to wait for Google''s answer.';
      Exit;
    end;
    SetStatus('Waiting for you to sign in to Google in the browser...');
    PutUrl(GoogleAuthUrlFor(FSettings.ClientId, port, challenge, state));
    catcher.Started := GetTickCount64;
    catcher.Server.StartAccepting;
    if Cancelled then begin Err := 'Cancelled.'; Exit; end;
    if not catcher.Got then begin Err := 'Google did not answer in time.'; Exit; end;
    if catcher.Err <> '' then begin Err := 'Google refused: ' + catcher.Err; Exit; end;
    if catcher.State <> state then begin Err := 'The answer did not belong to this sign in.'; Exit; end;
    code := catcher.Code;
  finally
    catcher.Server.Free;
    catcher.Free;
  end;
  SetStatus('Signing in...');
  cfg := TStringList.Create;
  try
    cfg.Add('url = ' + CurlQuote(GoogleTokenURL));
    cfg.Add('request = "POST"');
    cfg.Add('data-urlencode = ' + CurlQuote('code=' + code));
    cfg.Add('data-urlencode = ' + CurlQuote('client_id=' + FSettings.ClientId));
    cfg.Add('data-urlencode = ' + CurlQuote('client_secret=' + FSettings.ClientSecret));
    cfg.Add('data-urlencode = ' + CurlQuote('code_verifier=' + Verifier));
    cfg.Add('data-urlencode = ' + CurlQuote('redirect_uri=http://127.0.0.1:' + IntToStr(port)));
    cfg.Add('data-urlencode = "grant_type=authorization_code"');
    if not RunCurl(cfg, body, httpst, Err) then Exit;
  finally
    cfg.Free;
  end;
  if httpst <> 200 then begin Err := ErrorText(body, httpst); Exit; end;
  o := JsonObject(body);
  if o = nil then begin Err := 'Google''s answer could not be read.'; Exit; end;
  try
    AccessToken := o.Get('access_token', '');
    if o.Get('refresh_token', '') <> '' then FSettings.RefreshToken := o.Get('refresh_token', '');
  finally
    o.Free;
  end;
  Result := AccessToken <> '';
  if not Result then Err := 'Google did not give an access token.';
end;

function TGoogleJob.Refresh(out AccessToken, Err: string): Boolean;
var
  cfg: TStringList;
  body: string;
  httpst: Integer;
  o: TJSONObject;
begin
  Result := False;
  AccessToken := '';
  cfg := TStringList.Create;
  try
    cfg.Add('url = ' + CurlQuote(GoogleTokenURL));
    cfg.Add('request = "POST"');
    cfg.Add('data-urlencode = ' + CurlQuote('refresh_token=' + FSettings.RefreshToken));
    cfg.Add('data-urlencode = ' + CurlQuote('client_id=' + FSettings.ClientId));
    cfg.Add('data-urlencode = ' + CurlQuote('client_secret=' + FSettings.ClientSecret));
    cfg.Add('data-urlencode = "grant_type=refresh_token"');
    if not RunCurl(cfg, body, httpst, Err) then Exit;
  finally
    cfg.Free;
  end;
  if httpst <> 200 then begin Err := ErrorText(body, httpst); Exit; end;
  o := JsonObject(body);
  if o = nil then begin Err := 'Google''s answer could not be read.'; Exit; end;
  try
    AccessToken := o.Get('access_token', '');
  finally
    o.Free;
  end;
  Result := AccessToken <> '';
  if not Result then Err := 'Google did not give an access token.';
end;

{ one call of the Drive API with a JSON body (or none) }
function TGoogleJob.Api(const Token, Method, Url, Json: string; out Body: string; out St: Integer; out Err: string): Boolean;
var
  cfg: TStringList;
  tmp: string;
  fs: TFileStream;
begin
  cfg := TStringList.Create;
  tmp := '';
  try
    cfg.Add('url = ' + CurlQuote(Url));
    if Method <> 'GET' then cfg.Add('request = ' + CurlQuote(Method));
    cfg.Add('header = ' + CurlQuote('Authorization: Bearer ' + Token));
    if Json <> '' then
    begin
      tmp := IncludeTrailingPathDelimiter(GetTempDir) + 'mkwrite-api-' + IntToStr(GetProcessID) + '.json';
      fs := TFileStream.Create(tmp, fmCreate);
      try
        fs.WriteBuffer(Json[1], Length(Json));
      finally
        fs.Free;
      end;
      cfg.Add('header = "Content-Type: application/json; charset=UTF-8"');
      cfg.Add('data-binary = ' + CurlQuote('@' + tmp));
    end;
    Result := RunCurl(cfg, Body, St, Err);
  finally
    cfg.Free;
    if tmp <> '' then SysUtils.DeleteFile(tmp);
  end;
end;

{ the folder for the documents: the one this program made before, else one with the name that it finds (drive.file shows it
  only the folders it made), else a new one }
function TGoogleJob.EnsureFolder(const Token: string; out Err: string): Boolean;
var
  body: string;
  st: Integer;
  o: TJSONObject;
  arr: TJSONArray;
  m: TJSONObject;
begin
  Result := False;
  if FSettings.FolderId <> '' then
  begin
    if not Api(Token, 'GET', GoogleFilesURL + '/' + UrlEncode(FSettings.FolderId) + '?fields=id,trashed', '', body, st, Err) then Exit;
    if st = 200 then
    begin
      o := JsonObject(body);
      if o <> nil then
      try
        if not o.Get('trashed', False) then Exit(True);
      finally
        o.Free;
      end;
    end
    else if st <> 404 then begin Err := ErrorText(body, st); Exit; end;
    FSettings.FolderId := '';
  end;
  SetStatus('Looking for the folder ' + GoogleFolderName + ' in Google Drive...');
  if not Api(Token, 'GET', GoogleFilesURL + '?fields=files(id)&q=' + UrlEncode('name = ''' + GoogleFolderName +
    ''' and mimeType = ''application/vnd.google-apps.folder'' and trashed = false'), '', body, st, Err) then Exit;
  if st <> 200 then begin Err := ErrorText(body, st); Exit; end;
  o := JsonObject(body);
  if o <> nil then
  try
    arr := o.Find('files') as TJSONArray;
    if (arr <> nil) and (arr.Count > 0) then FSettings.FolderId := (arr[0] as TJSONObject).Get('id', '');
  finally
    o.Free;
  end;
  if FSettings.FolderId <> '' then Exit(True);
  SetStatus('Making the folder ' + GoogleFolderName + ' in Google Drive...');
  m := TJSONObject.Create;
  try
    m.Strings['name'] := GoogleFolderName;
    m.Strings['mimeType'] := 'application/vnd.google-apps.folder';
    if not Api(Token, 'POST', GoogleFilesURL + '?fields=id', m.AsJSON, body, st, Err) then Exit;
  finally
    m.Free;
  end;
  if st <> 200 then begin Err := ErrorText(body, st); Exit; end;
  o := JsonObject(body);
  if o = nil then begin Err := 'Google''s answer could not be read.'; Exit; end;
  try
    FSettings.FolderId := o.Get('id', '');
  finally
    o.Free;
  end;
  Result := FSettings.FolderId <> '';
  if not Result then Err := 'Google did not say where the folder is.';
end;

function TGoogleJob.Upload(const Token: string; out Err: string): Boolean;
var
  cfg: TStringList;
  boundary, tmp, body, url, meta: string;
  httpst: Integer;
  m: TJSONObject;
  o: TJSONObject;
begin
  Result := False;
  boundary := 'mkwrite' + StringReplace(RandomToken, '-', '', [rfReplaceAll]);
  tmp := IncludeTrailingPathDelimiter(GetTempDir) + 'mkwrite-upload-' + IntToStr(GetProcessID) + '.bin';
  m := TJSONObject.Create;
  try
    m.Strings['name'] := FName;
    if FDriveId = '' then
    begin
      m.Strings['mimeType'] := 'application/vnd.google-apps.document';
      if FSettings.FolderId <> '' then m.Arrays['parents'] := TJSONArray.Create([FSettings.FolderId]);
    end;
    meta := m.AsJSON;
  finally
    m.Free;
  end;
  BuildMultipart(boundary, meta, 'application/vnd.openxmlformats-officedocument.wordprocessingml.document', FFile, tmp);
  cfg := TStringList.Create;
  try
    if FDriveId = '' then
    begin
      url := GoogleUploadURL + '?uploadType=multipart&fields=id,webViewLink';
      cfg.Add('request = "POST"');
    end
    else
    begin
      url := GoogleUploadURL + '/' + UrlEncode(FDriveId) + '?uploadType=multipart&fields=id,webViewLink';
      cfg.Add('request = "PATCH"');
    end;
    cfg.Add('url = ' + CurlQuote(url));
    cfg.Add('header = ' + CurlQuote('Authorization: Bearer ' + Token));
    cfg.Add('header = ' + CurlQuote('Content-Type: multipart/related; boundary=' + boundary));
    cfg.Add('data-binary = ' + CurlQuote('@' + tmp));
    SetStatus('Sending the document to Google Drive...');
    if not RunCurl(cfg, body, httpst, Err) then Exit;
  finally
    cfg.Free;
    SysUtils.DeleteFile(tmp);
  end;
  if (httpst = 404) and (FDriveId = '') and (FSettings.FolderId <> '') then
  begin
    { the folder is gone: make it again, once }
    FSettings.FolderId := '';
    if EnsureFolder(Token, Err) then Result := Upload(Token, Err);
    Exit;
  end;
  if (httpst = 404) and (FDriveId <> '') then
  begin
    { the document was deleted in Google Docs: send it as a new one }
    FDriveId := '';
    Result := Upload(Token, Err);
    Exit;
  end;
  if httpst <> 200 then begin Err := ErrorText(body, httpst); Exit; end;
  o := JsonObject(body);
  if o = nil then begin Err := 'Google''s answer could not be read.'; Exit; end;
  try
    ResultId := o.Get('id', '');
    ResultLink := o.Get('webViewLink', '');
  finally
    o.Free;
  end;
  Result := ResultId <> '';
  if not Result then Err := 'Google did not say where the document went.';
end;

procedure TGoogleJob.Execute;
var
  token, err, ver: string;
  haveToken: Boolean;
begin
  try
   try
    haveToken := False;
    if FSettings.RefreshToken <> '' then
    begin
      SetStatus('Signing in...');
      haveToken := Refresh(token, err);
      if (not haveToken) and (not Cancelled) then FSettings.RefreshToken := '';     { it was withdrawn: sign in again }
    end;
    if (not haveToken) and (not Cancelled) then
    begin
      haveToken := SignIn(ver, token, err);
      if not haveToken then begin Error := err; Exit; end;
    end;
    if Cancelled then begin Error := 'Cancelled.'; Exit; end;
    if FDriveId = '' then
      if not EnsureFolder(token, err) then begin Error := err; Exit; end;
    if not Upload(token, err) then Error := err;
   except
    on E: Exception do Error := E.Message;
   end;
  finally
    Done := True;
  end;
end;

initialization
  Randomize;
end.

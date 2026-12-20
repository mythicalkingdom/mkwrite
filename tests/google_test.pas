program google_test;
{$mode objfpc}{$H+}
uses {$IFDEF UNIX}cwstring,{$ENDIF} SysUtils, Classes, uGoogle;

var
  fails: Integer = 0;

procedure Check(c: Boolean; const msg: string);
begin
  if not c then begin Inc(fails); WriteLn('FAIL: ', msg); end;
end;

var
  s, s2: TGoogleSettings;
  code, st, err, tmp, f, o: string;
  fs: TStringList;
begin
  { SHA-256 (the test vectors of the standard) and the PKCE challenge of RFC 7636 }
  Check(Sha256Hex('') = 'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855', 'sha256 of nothing');
  Check(Sha256Hex('abc') = 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad', 'sha256 abc');
  Check(Sha256Hex('abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq') = '248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1', 'sha256 two blocks');
  Check(Base64Url(Sha256('dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk')) = 'E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM', 'the PKCE example of RFC 7636');
  Check(Base64Url('a') = 'YQ', 'base64url one byte');
  Check(Base64Url('ab') = 'YWI', 'base64url two bytes');
  Check(Base64Url('abc') = 'YWJj', 'base64url three bytes');
  Check(UrlEncode('a b&c=d/é') = 'a%20b%26c%3Dd%2F%C3%A9', 'url encode');

  { the address of the sign in page }
  f := GoogleAuthUrlFor('id 1', 50123, 'CHAL', 'ST');
  Check(Pos('client_id=id%201', f) > 0, 'client id in the address');
  Check(Pos('redirect_uri=http%3A%2F%2F127.0.0.1%3A50123', f) > 0, 'loopback redirect');
  Check(Pos('code_challenge=CHAL&code_challenge_method=S256', f) > 0, 'PKCE');
  Check(Pos('scope=https%3A%2F%2Fwww.googleapis.com%2Fauth%2Fdrive.file', f) > 0, 'only the drive.file permission');

  { what the browser sends back }
  Check(ParseRedirect('GET /?code=4%2F0AbC&state=xyz&scope=s HTTP/1.1', code, st, err), 'redirect parsed');
  Check((code = '4/0AbC') and (st = 'xyz') and (err = ''), 'code and state');
  Check(ParseRedirect('GET /?error=access_denied&state=xyz HTTP/1.1', code, st, err) and (err = 'access_denied'), 'an error answer');
  Check(not ParseRedirect('GET /favicon.ico HTTP/1.1', code, st, err), 'other requests are not the answer');
  Check(not ParseRedirect('POST /?code=x HTTP/1.1', code, st, err), 'only GET');

  Check(CurlQuote('a"b\c') = '"a\"b\\c"', 'curl quoting');

  { the multipart body }
  tmp := IncludeTrailingPathDelimiter(GetTempDir) + 'mkwrite-google-test-' + IntToStr(GetProcessID);
  ForceDirectories(tmp);
  fs := TStringList.Create;
  try
    fs.Text := 'DATA';
    fs.SaveToFile(tmp + '/in.bin');
    BuildMultipart('BND', '{"name":"x"}', 'text/plain', tmp + '/in.bin', tmp + '/out.bin');
    fs.LoadFromFile(tmp + '/out.bin');
    o := fs.Text;
    Check(Pos('--BND'#10'Content-Type: application/json; charset=UTF-8'#10#10'{"name":"x"}'#10'--BND'#10'Content-Type: text/plain'#10#10'DATA', o) > 0, 'multipart parts');
    Check(Pos('--BND--', o) > 0, 'multipart end');

    { the settings file: the sign in and the documents that were sent }
    f := tmp + '/google.json';
    Check(not GoogleLoad(s2, f), 'no file yet');
    s.ClientId := 'cid'; s.ClientSecret := 'sec'; s.RefreshToken := ''; s.FolderId := 'FOLD';
    GoogleSave(s, f);
    GoogleRememberFile('/home/x/Lesson 9.odt', 'DRIVE1', f);
    s.RefreshToken := 'refresh';
    GoogleSave(s, f);                       { saving the sign in keeps the list of files }
    Check(GoogleLoad(s2, f) and (s2.ClientId = 'cid') and (s2.ClientSecret = 'sec') and (s2.RefreshToken = 'refresh') and (s2.FolderId = 'FOLD'), 'settings round trip');
    Check(GoogleFileId('/home/x/Lesson 9.odt', f) = 'DRIVE1', 'the sent file is remembered');
    Check(GoogleFileId('/home/x/other.odt', f) = '', 'an unknown file');
  finally
    fs.Free;
  end;
  DeleteFile(tmp + '/in.bin'); DeleteFile(tmp + '/out.bin'); DeleteFile(tmp + '/google.json'); RemoveDir(tmp);

  if fails = 0 then WriteLn('all google tests passed') else Halt(1);
end.

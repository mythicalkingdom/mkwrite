unit uImage;
{$mode objfpc}{$H+}
{ What mkwrite needs to know about a picture file without decoding it: PNG or JPEG, and its size in pixels. }

interface

function ImageInfo(const Data: RawByteString; out Mime: string; out W, H: Integer): Boolean;

implementation

function Be16(const s: RawByteString; i: Integer): Integer;
begin
  Result := (Ord(s[i]) shl 8) or Ord(s[i + 1]);
end;

function Be32(const s: RawByteString; i: Integer): Integer;
begin
  Result := (Ord(s[i]) shl 24) or (Ord(s[i + 1]) shl 16) or (Ord(s[i + 2]) shl 8) or Ord(s[i + 3]);
end;

function ImageInfo(const Data: RawByteString; out Mime: string; out W, H: Integer): Boolean;
var
  i, n, m, len: Integer;
begin
  Result := False;
  Mime := '';
  W := 0;
  H := 0;
  n := Length(Data);
  if (n >= 24) and (Copy(Data, 1, 8) = #$89'PNG'#13#10#26#10) and (Copy(Data, 13, 4) = 'IHDR') then
  begin
    Mime := 'image/png';
    W := Be32(Data, 17);
    H := Be32(Data, 21);
  end
  else if (n >= 4) and (Data[1] = #$FF) and (Data[2] = #$D8) then
  begin
    i := 3;
    while i + 3 <= n do
    begin
      if Data[i] <> #$FF then begin Inc(i); Continue; end;
      m := Ord(Data[i + 1]);
      if (m = $FF) then begin Inc(i); Continue; end;
      if (m = $D8) or (m = $01) or ((m >= $D0) and (m <= $D7)) then begin Inc(i, 2); Continue; end;
      len := Be16(Data, i + 2);
      if (m >= $C0) and (m <= $CF) and (m <> $C4) and (m <> $C8) and (m <> $CC) then
      begin
        if i + 8 > n then Exit;
        Mime := 'image/jpeg';
        H := Be16(Data, i + 5);
        W := Be16(Data, i + 7);
        Break;
      end;
      Inc(i, 2 + len);
    end;
  end;
  Result := (Mime <> '') and (W > 0) and (H > 0) and (W < 30000) and (H < 30000);
  if not Result then Mime := '';
end;

end.

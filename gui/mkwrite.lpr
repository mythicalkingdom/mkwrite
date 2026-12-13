program mkwrite;
{$mode objfpc}{$H+}
{$IFDEF MSWINDOWS}{$APPTYPE GUI}{$ENDIF}
{ mkwrite - a word processor (Lazarus / LCL) }
uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  Interfaces, Forms, uWriteMain;

{$R *.res}

var
  MainForm: TMainForm;

begin
  RequireDerivedFormResource := False;
  Application.Title := 'mkwrite';
  Application.Initialize;
  Application.CreateForm(TMainForm, MainForm);
  Application.Run;
end.

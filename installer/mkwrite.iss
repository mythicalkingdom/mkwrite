; Inno Setup 6 script for mkwrite.
; Build it with `make installer` on Linux (cross compiler and wine, see installer/README.md) or installer\build-installer.bat.

#ifndef MyVersion
  #define MyVersion "0.0.0"
#endif
#define MyName "mkwrite"
#define MyExe "mkwrite.exe"

#if !FileExists(SourcePath + "..\build\" + MyExe)
  #error "..\build\mkwrite.exe is missing: build the 64 bit exe first (make win)."
#endif

[Setup]
; the id marks this program for upgrades and the uninstaller: never change it
AppId={{D3A7C1E4-5B62-4F8A-8E19-7A40C6B2F915}
AppName={#MyName}
AppVersion={#MyVersion}
AppVerName={#MyName} {#MyVersion}
AppPublisher=mkwrite
AppPublisherURL=https://github.com/mythicalkingdom/mkwrite
AppSupportURL=https://github.com/mythicalkingdom/mkwrite/issues
AppUpdatesURL=https://github.com/mythicalkingdom/mkwrite/releases
DefaultDirName={autopf}\{#MyName}
DefaultGroupName={#MyName}
DisableProgramGroupPage=yes
LicenseFile=..\LICENSE
OutputDir=Output
OutputBaseFilename=mkwrite-{#MyVersion}-setup
SetupIconFile=..\gui\mkwrite.ico
UninstallDisplayIcon={app}\{#MyExe}
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
; a per user install by default (no administrator needed); the dialog lets the user choose all users
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "Create a &desktop shortcut"; Flags: unchecked
Name: "odtassoc"; Description: "Open .&odt files with {#MyName}"; Flags: unchecked

[Files]
Source: "..\build\{#MyExe}"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\README.md"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\LICENSE"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{autoprograms}\{#MyName}"; Filename: "{app}\{#MyExe}"
Name: "{autodesktop}\{#MyName}"; Filename: "{app}\{#MyExe}"; Tasks: desktopicon

; offered as an extra way to open .odt files (listed under Open with), not as the default program
[Registry]
Root: HKA; Subkey: "Software\Classes\Applications\{#MyExe}\shell\open\command"; ValueType: string; ValueData: """{app}\{#MyExe}"" ""%1"""; Tasks: odtassoc; Flags: uninsdeletekey
Root: HKA; Subkey: "Software\Classes\.odt\OpenWithList\{#MyExe}"; ValueType: none; Tasks: odtassoc; Flags: uninsdeletekey

[Run]
Filename: "{app}\{#MyExe}"; Description: "Start {#MyName}"; Flags: nowait postinstall skipifsilent

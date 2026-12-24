; Inno Setup script for Minimal Manga Reader Windows Desktop Edition
; Built automatically in GitHub Actions (windows-latest) or locally via ISCC.exe

#ifndef AppVersion
  #define AppVersion "1.5.29"
#endif

#ifndef ReleaseDir
  #define ReleaseDir "..\build\windows\x64\runner\Release"
#endif

#ifndef OutputDir
  #define OutputDir "..\dist-windows"
#endif

[Setup]
AppId={{7E8A1F3C-9B4D-4C2E-A18F-52D7C091E4B2}
AppName=Minimal Manga Reader
AppVersion={#AppVersion}
AppPublisher=Minimal Manga Reader
AppPublisherURL=https://minimalmangareader.vercel.app
DefaultDirName={localappdata}\MinimalMangaReader
DefaultGroupName=Minimal Manga Reader
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
OutputDir={#OutputDir}
OutputBaseFilename=minimal-manga-reader-windows-setup
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
CloseApplications=yes
RestartApplications=no
UninstallDisplayIcon={app}\minimal_manga_reader.exe

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "Create a desktop shortcut"; GroupDescription: "Additional icons:"; Flags: unchecked

[Files]
Source: "{#ReleaseDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\Minimal Manga Reader"; Filename: "{app}\minimal_manga_reader.exe"
Name: "{autodesktop}\Minimal Manga Reader"; Filename: "{app}\minimal_manga_reader.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\minimal_manga_reader.exe"; Description: "Launch Minimal Manga Reader"; Flags: nowait postinstall skipifsilent

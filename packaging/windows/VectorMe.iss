[Setup]
AppId=cybershenyi.VectorMe
AppName=VectorMe
AppVersion={#AppVersion}
AppPublisher=cybershenyi
AppPublisherURL=https://github.com/cybershenyi/VectorMe
DefaultDirName={localappdata}\Programs\VectorMe
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
SetupIconFile=..\..\assets\app-icon\vectorcraft.ico
UninstallDisplayIcon={app}\VectorMe.exe
OutputDir=..\..\dist
OutputBaseFilename=VectorMe-{#AppVersion}-Windows-x64-Setup
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
[Files]
Source: "..\..\VectorMe\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion
[Icons]
Name: "{userprograms}\VectorMe"; Filename: "{app}\VectorMe.exe"
Name: "{userdesktop}\VectorMe"; Filename: "{app}\VectorMe.exe"

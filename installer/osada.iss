; Установщик Windows. Собирает GitHub Actions после экспорта Godot.
; Кодировка UTF-8 с BOM, чтобы «Осада» не побилась.

#define AppExe "Osada.exe"
#ifndef AppVer
#define AppVer "0.1"
#endif

[Setup]
AppName=Осада
AppVersion={#AppVer}
AppPublisher=Osada
; Не {autopf}: у администратора это Program Files, а права установщика низкие.
; Страница выбора папки остаётся, игрок может указать другую.
DefaultDirName={localappdata}\Osada
DisableDirPage=no
DefaultGroupName=Осада
DisableProgramGroupPage=yes
OutputDir=..\build\installer
OutputBaseFilename=Osada-Setup
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
UninstallDisplayName=Осада
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog

[Languages]
Name: "russian"; MessagesFile: "compiler:Languages\Russian.isl"

[Tasks]
Name: "desktopicon"; Description: "Ярлык на рабочем столе"; GroupDescription: "Дополнительно:"; Flags: unchecked

[Files]
Source: "..\build\windows\{#AppExe}"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{autoprograms}\Осада"; Filename: "{app}\{#AppExe}"
Name: "{autodesktop}\Осада"; Filename: "{app}\{#AppExe}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#AppExe}"; Description: "Запустить Осаду"; Flags: nowait postinstall skipifsilent

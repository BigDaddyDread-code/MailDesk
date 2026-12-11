<#
.SYNOPSIS
  Installs MailDesk for the current user: a Release build in %LOCALAPPDATA%\Programs\MailDesk,
  a Start menu entry, an entry in Settings > Apps, registration as a mail (mailto) handler,
  and optionally a desktop shortcut.

.DESCRIPTION
  No administrator rights are needed; nothing is written outside the user profile.
  Mail, settings and API keys stay in %LOCALAPPDATA%\MailDesk, so re-running this script
  (to update) and uninstalling both leave them alone.

  Needs the .NET 10 SDK to build. The installed app runs on the .NET 10 Desktop runtime.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File tools\install.ps1
  powershell -ExecutionPolicy Bypass -File tools\install.ps1 -Desktop
  powershell -ExecutionPolicy Bypass -File tools\install.ps1 -Uninstall
#>
param(
    [string]$Dest = (Join-Path $env:LOCALAPPDATA 'Programs\MailDesk'),
    [switch]$Desktop,
    [switch]$NoLaunch,
    [switch]$NoDefaultPrompt,
    [switch]$Uninstall
)
$ErrorActionPreference = 'Stop'
$startMenu = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\MailDesk.lnk'
$desktopLnk = Join-Path ([Environment]::GetFolderPath('Desktop')) 'MailDesk.lnk'
$uninstallKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\MailDesk'
$exe = Join-Path $Dest 'MailDesk.App.exe'

function Stop-MailDesk {
    $running = Get-Process MailDesk.App -ErrorAction SilentlyContinue
    if ($running) { Write-Host 'Closing the running MailDesk...'; $running | Stop-Process -Force; Start-Sleep -Seconds 1 }
}

# Mail handler registration (per user): makes MailDesk appear in Settings > Default apps for mailto links.
# Windows does not let a program make itself the default; the user picks it there.
$progId = 'HKCU:\Software\Classes\MailDesk.mailto'
$clientKey = 'HKCU:\Software\Clients\Mail\MailDesk'
function Register-MailHandler {
    New-Item -Path "$progId\shell\open\command" -Force | Out-Null
    New-Item -Path "$progId\DefaultIcon" -Force | Out-Null
    Set-ItemProperty $progId '(default)' 'MailDesk mail link'
    Set-ItemProperty $progId 'FriendlyTypeName' 'MailDesk mail link'
    Set-ItemProperty "$progId\DefaultIcon" '(default)' "`"$exe`",0"
    Set-ItemProperty "$progId\shell\open\command" '(default)' "`"$exe`" `"%1`""

    New-Item -Path "$clientKey\Capabilities\URLAssociations" -Force | Out-Null
    New-Item -Path "$clientKey\shell\open\command" -Force | Out-Null
    Set-ItemProperty $clientKey '(default)' 'MailDesk'
    Set-ItemProperty "$clientKey\shell\open\command" '(default)' "`"$exe`""
    Set-ItemProperty "$clientKey\Capabilities" 'ApplicationName' 'MailDesk'
    Set-ItemProperty "$clientKey\Capabilities" 'ApplicationDescription' 'Mail with an agent that proposes and never acts on its own.'
    Set-ItemProperty "$clientKey\Capabilities" 'ApplicationIcon' "`"$exe`",0"
    Set-ItemProperty "$clientKey\Capabilities\URLAssociations" 'mailto' 'MailDesk.mailto'

    New-Item -Path 'HKCU:\Software\RegisteredApplications' -Force | Out-Null
    Set-ItemProperty 'HKCU:\Software\RegisteredApplications' 'MailDesk' 'Software\Clients\Mail\MailDesk\Capabilities'
}
function Unregister-MailHandler {
    foreach ($k in $progId, $clientKey) { if (Test-Path $k) { Remove-Item $k -Recurse -Force } }
    Remove-ItemProperty 'HKCU:\Software\RegisteredApplications' 'MailDesk' -ErrorAction SilentlyContinue
}
function Test-MailtoDefault {
    # Newer Windows 11 builds keep the choice in UserChoiceLatest and can leave a stale UserChoice beside it.
    $root = 'HKCU:\Software\Microsoft\Windows\Shell\Associations\UrlAssociations\mailto'
    $latest = Get-ItemProperty "$root\UserChoiceLatest\ProgId" -ErrorAction SilentlyContinue
    if ($latest) { return $latest.ProgId -eq 'MailDesk.mailto' }
    $choice = Get-ItemProperty "$root\UserChoice" -ErrorAction SilentlyContinue
    return $choice.ProgId -eq 'MailDesk.mailto'
}

if ($Uninstall) {
    Stop-MailDesk
    Unregister-MailHandler
    foreach ($p in $startMenu, $desktopLnk) { if (Test-Path $p) { Remove-Item $p -Force } }
    if (Test-Path $uninstallKey) { Remove-Item $uninstallKey -Recurse -Force }
    if (Test-Path $Dest) { Remove-Item $Dest -Recurse -Force }
    Write-Host "MailDesk removed from $Dest."
    Write-Host "Your mail cache and settings are still in $env:LOCALAPPDATA\MailDesk; delete that folder yourself if you want them gone."
    return
}

$repo = Split-Path $PSScriptRoot -Parent
$project = Join-Path $repo 'src\MailDesk.App\MailDesk.App.csproj'
if (-not (Test-Path $project)) { throw "Cannot find $project; run this script from the MailDesk checkout." }
if (-not (Get-Command dotnet -ErrorAction SilentlyContinue)) { throw 'The .NET SDK is not installed. Get it from https://dotnet.microsoft.com/download' }

Stop-MailDesk

# Fresh publish so files from older builds do not linger.
if (Test-Path $Dest) { Remove-Item $Dest -Recurse -Force }
New-Item -ItemType Directory -Path $Dest | Out-Null
Write-Host "Building a Release copy into $Dest ..."
& dotnet publish $project -c Release -r win-x64 --self-contained false -o $Dest --nologo -v quiet
if ($LASTEXITCODE -ne 0) { throw 'dotnet publish failed; see the output above.' }
if (-not (Test-Path $exe)) { throw "Publish finished but $exe is missing." }
Copy-Item $PSCommandPath (Join-Path $Dest 'install.ps1') -Force   # so uninstall works without the checkout

$version = (Get-Item $exe).VersionInfo.ProductVersion
$version = ("$version" -split '[+]')[0]; if (-not $version) { $version = '1.0' }

$shell = New-Object -ComObject WScript.Shell
function New-Shortcut($path) {
    $lnk = $shell.CreateShortcut($path)
    $lnk.TargetPath = $exe
    $lnk.WorkingDirectory = $Dest
    $lnk.IconLocation = "$exe,0"
    $lnk.Description = 'MailDesk: mail with an agent that proposes, never acts on its own'
    $lnk.Save()
}
New-Shortcut $startMenu
if ($Desktop) { New-Shortcut $desktopLnk }

# Settings > Apps entry (per user), so it can be removed like any other program.
New-Item -Path $uninstallKey -Force | Out-Null
Set-ItemProperty $uninstallKey DisplayName 'MailDesk'
Set-ItemProperty $uninstallKey DisplayVersion $version
Set-ItemProperty $uninstallKey Publisher 'MailDesk (open source, MIT)'
Set-ItemProperty $uninstallKey DisplayIcon "$exe,0"
Set-ItemProperty $uninstallKey InstallLocation $Dest
Set-ItemProperty $uninstallKey UninstallString "powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$Dest\install.ps1`" -Uninstall"
Set-ItemProperty $uninstallKey NoModify 1 -Type DWord
Set-ItemProperty $uninstallKey NoRepair 1 -Type DWord
$size = [int]((Get-ChildItem $Dest -Recurse -File | Measure-Object Length -Sum).Sum / 1KB)
Set-ItemProperty $uninstallKey EstimatedSize $size -Type DWord

Register-MailHandler

Write-Host "Installed MailDesk $version to $Dest ($([math]::Round($size/1KB)) MB)."
Write-Host "Start menu: MailDesk$(if ($Desktop) { '; desktop shortcut added' })."
if (Test-MailtoDefault) { Write-Host "MailDesk opens mailto links." }
elseif (-not $NoDefaultPrompt) {
    Write-Host "To open mail links in MailDesk, choose it for MAILTO on the Default apps page that is opening now."
    Start-Process "ms-settings:defaultapps?registeredAppUser=MailDesk"
}
if (-not $NoLaunch) { Start-Process $exe -WorkingDirectory $Dest }

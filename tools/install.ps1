<#
.SYNOPSIS
  Installs MailDesk for the current user: a Release build in %LOCALAPPDATA%\Programs\MailDesk,
  a Start menu entry, an entry in Settings > Apps, and optionally a desktop shortcut.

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

if ($Uninstall) {
    Stop-MailDesk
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

Write-Host "Installed MailDesk $version to $Dest ($([math]::Round($size/1KB)) MB)."
Write-Host "Start menu: MailDesk$(if ($Desktop) { '; desktop shortcut added' })."
if (-not $NoLaunch) { Start-Process $exe -WorkingDirectory $Dest }

param(
  [ValidateRange(1024,65535)][int]$Port = 9222,
  [string]$Url = 'http://localhost:3000'
)
$ErrorActionPreference = 'Stop'
$projectRoot = (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
$chrome = (Get-Command chrome.exe -ErrorAction SilentlyContinue).Source
if (!$chrome) { $chrome = Join-Path ${env:ProgramFiles} 'Google/Chrome/Application/chrome.exe' }
if (!(Test-Path -LiteralPath $chrome)) { throw 'Installed Google Chrome was not found; nothing downloaded.' }
$localData = [Environment]::GetFolderPath('LocalApplicationData')
if (!$localData) { throw 'Windows LocalApplicationData is unavailable.' }
$profileRoot = [IO.Path]::GetFullPath((Join-Path $localData 'ViFarmAcceptance/Chrome'))
if ($profileRoot.StartsWith($projectRoot, [StringComparison]::OrdinalIgnoreCase)) { throw 'Browser profile must stay outside the source.' }

# Stop only a verified earlier ViFarm headless process. Unknown/personal Chrome is never touched.
$listeners = @(Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction SilentlyContinue)
if ($listeners.Count -gt 0) {
  $ownerIds = @($listeners | Select-Object -ExpandProperty OwningProcess -Unique)
  foreach ($ownerId in $ownerIds) {
    $proc = Get-CimInstance Win32_Process -Filter "ProcessId=$ownerId"
    $cmd = [string]$proc.CommandLine
    if (!$cmd -or $cmd -notlike "*--remote-debugging-port=$Port*" -or $cmd -notlike '*ViFarmAcceptance*Chrome*') {
      throw "Port $Port is occupied by an unverified process ($ownerId). No process was stopped."
    }
    & taskkill.exe /PID $ownerId /T /F | Out-Null
  }
  Start-Sleep -Milliseconds 500
}

$run = (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + [Guid]::NewGuid().ToString('N').Substring(0,6)
$profile = Join-Path $profileRoot $run
New-Item -ItemType Directory -Path $profile -Force | Out-Null
$arguments = @(
  "--remote-debugging-port=$Port",
  '--remote-debugging-address=127.0.0.1',
  "--user-data-dir=$profile",
  '--no-first-run',
  '--no-default-browser-check',
  '--disable-background-networking',
  $Url
)
$browser = Start-Process -FilePath $chrome -ArgumentList $arguments -WindowStyle Normal -PassThru
$ready = $false
$deadline = (Get-Date).AddSeconds(15)
do {
  if ($browser.HasExited) { break }
  try {
    $version = Invoke-RestMethod "http://127.0.0.1:$Port/json/version" -TimeoutSec 1
    if ($version.Browser -like 'Chrome/*') { $ready = $true; break }
  } catch {}
  Start-Sleep -Milliseconds 300
} while ((Get-Date) -lt $deadline)
if (!$ready) { throw "Headed Chrome did not become ready on port $Port." }
$browser.Refresh()
if ($browser.MainWindowHandle -ne 0) {
  Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class VifarmWindow {
  [DllImport("user32.dll")] public static extern bool ShowWindowAsync(IntPtr hWnd, int nCmdShow);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hWnd);
}
'@
  [VifarmWindow]::ShowWindowAsync($browser.MainWindowHandle, 9) | Out-Null
  [VifarmWindow]::SetForegroundWindow($browser.MainWindowHandle) | Out-Null
}
$logRoot = Join-Path $projectRoot '.tooling/report-audit'
New-Item -ItemType Directory -Force -Path $logRoot | Out-Null
$metadata = [ordered]@{ browser=$version.Browser; pid=$browser.Id; port=$Port; profile=$profile; initialUrl=$Url; headed=$true; personalProfileUsed=$false; securitySandboxUnchanged=$true }
$log = Join-Path $logRoot "chrome-headed-$run.json"
$metadata | ConvertTo-Json | Set-Content -LiteralPath $log -Encoding utf8
Write-Output "CHROME_ACCEPTANCE_HEADED_READY port=$Port pid=$($browser.Id) profile=$profile metadata=$log"

param(
  [ValidateRange(1024,65535)][int]$Port=9222,
  [switch]$ValidateOnly
)
$ErrorActionPreference='Stop'
$projectRoot=(Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
$chrome=(Get-Command chrome.exe -ErrorAction SilentlyContinue).Source
if(-not $chrome){$chrome=Join-Path ${env:ProgramFiles} 'Google/Chrome/Application/chrome.exe'}
if(!(Test-Path -LiteralPath $chrome)){throw 'Installed Google Chrome was not found; nothing downloaded.'}
$product=(Get-Item -LiteralPath $chrome).VersionInfo
if($product.ProductName -ne 'Google Chrome'){throw 'Unexpected browser product.'}
if($ValidateOnly){Write-Output 'VALIDATED: no browser started or service changed.';exit 0}

# Use a fresh normal Windows-user profile, never the personal Chrome profile.
# Firebase session storage must stay outside the source/report/Git tree.
$localData=[Environment]::GetFolderPath('LocalApplicationData')
if(!$localData){throw 'Windows LocalApplicationData is unavailable.'}
$profileRoot=[IO.Path]::GetFullPath((Join-Path $localData 'ViFarmAcceptance/Chrome'))
if($profileRoot.StartsWith($projectRoot,[StringComparison]::OrdinalIgnoreCase)){throw 'Open a fresh Windows host shell: browser profile must stay outside the source.'}
$probe=New-Object Net.Sockets.TcpClient
try {
  $connect=$probe.ConnectAsync('127.0.0.1',$Port)
  try {$connected=$connect.Wait(500) -and $probe.Connected}catch{$connected=$false}
  if($connected){throw "Port $Port is already occupied; no process stopped."}
} finally {$probe.Dispose()}
$run=(Get-Date -Format 'yyyyMMdd-HHmmss')+'-'+[Guid]::NewGuid().ToString('N').Substring(0,6)
$profile=Join-Path $profileRoot $run
New-Item -ItemType Directory -Path $profile -Force | Out-Null
$arguments=@('--headless=new',"--remote-debugging-port=$Port",'--remote-debugging-address=127.0.0.1',('"--user-data-dir='+$profile+'"'),'--no-first-run','--no-default-browser-check','--disable-background-networking','about:blank')
$browser=Start-Process -FilePath $chrome -ArgumentList $arguments -WindowStyle Hidden -PassThru -RedirectStandardOutput (Join-Path $profile 'stdout.log') -RedirectStandardError (Join-Path $profile 'stderr.log')
$ready=$false
$deadline=(Get-Date).AddSeconds(12)
do {
  if($browser.HasExited){break}
  try {
    $version=Invoke-RestMethod "http://127.0.0.1:$Port/json/version" -TimeoutSec 1
    if($version.Browser -like 'Chrome/*'){$ready=$true;break}
  } catch {}
  Start-Sleep -Milliseconds 300
} while((Get-Date) -lt $deadline)
if(!$ready){throw "Chrome control did not become ready. Inspect logs locally at $profile. No sandbox/security setting was disabled."}
$logRoot=Join-Path $projectRoot '.tooling/report-audit'
New-Item -ItemType Directory -Force -Path $logRoot | Out-Null
$metadata=[ordered]@{browser=$version.Browser;pid=$browser.Id;port=$Port;profile=$profile;initialUrl='about:blank';personalProfileUsed=$false;firebaseWrites=0;securitySandboxUnchanged=$true}
$log=Join-Path $logRoot "chrome-host-$run.json"
$metadata | ConvertTo-Json | Set-Content -LiteralPath $log -Encoding utf8
Write-Output "CHROME_ACCEPTANCE_READY port=$Port pid=$($browser.Id) metadata=$log"

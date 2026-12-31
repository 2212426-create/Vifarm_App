[CmdletBinding()]
param(
  [ValidateSet('chrome','android')][string]$Target='chrome',
  [ValidateRange(1024,65535)][int]$ApiPort=8081,
  [string]$DeviceId='',
  [switch]$RestartApi,
  [switch]$EnableOutbox,
  [ValidateSet('none','local')][string]$PrivateStorageProvider='none',
  [string]$LocalPrivateStorageDir='',
  [switch]$ApiOnly,
  [switch]$ValidateOnly
)
$ErrorActionPreference='Stop'
$taskRoot=(Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
$serviceRoot=Join-Path $taskRoot 'services/application-api'
$runtime=Get-Content -LiteralPath (Join-Path $serviceRoot 'local-runtime.json') -Raw | ConvertFrom-Json
$api="http://127.0.0.1:$ApiPort"
$stateRoot=Join-Path $taskRoot '.tooling/host-runtime'
$stateFile=Join-Path $stateRoot "api-$ApiPort.json"
. (Join-Path $PSScriptRoot 'host_runtime.ps1')
function Write-LocalJson($file,$data){[IO.File]::WriteAllText($file,($data|ConvertTo-Json -Depth 8),(New-Object Text.UTF8Encoding($false)))}
function Sync-AdminApiUrl {
  $envFile=Join-Path $taskRoot 'apps/admin-web/.env.local'
  $value="VITE_VIFARM_API_URL=http://127.0.0.1:$ApiPort"
  if(Test-Path -LiteralPath $envFile){
    $text=[IO.File]::ReadAllText($envFile)
    if($text -match '(?m)^VITE_VIFARM_API_URL=.*$'){$text=[regex]::Replace($text,'(?m)^VITE_VIFARM_API_URL=.*$', $value)}
    else{$text=$text.TrimEnd()+[Environment]::NewLine+$value+[Environment]::NewLine}
  } else {$text=$value+[Environment]::NewLine}
  [IO.File]::WriteAllText($envFile,$text,(New-Object Text.UTF8Encoding($false)))
}
function Check-Cors {
  foreach($origin in $runtime.origins){
    $response=Invoke-WebRequest "$api/v1/chat/session" -Method Options -UseBasicParsing -Headers @{Origin=$origin;'Access-Control-Request-Method'='POST';'Access-Control-Request-Headers'='authorization,content-type'} -TimeoutSec 5
    if($response.StatusCode -ne 204 -or $response.Headers['Access-Control-Allow-Origin'] -ne $origin){throw 'Exact CORS verification failed.'}
  }
}
function Wait-ApiReady {
  param([int]$TimeoutSeconds = 20)
  $deadline=(Get-Date).AddSeconds($TimeoutSeconds)
  $last=''
  do {
    try {
      $response=Invoke-WebRequest "$api/ready" -UseBasicParsing -TimeoutSec 5
      if($response.StatusCode -eq 200){ return }
      $last="HTTP $($response.StatusCode): $($response.Content)"
    } catch {
      $status=$_.Exception.Response.StatusCode.value__
      $body=''
      try { $reader=New-Object IO.StreamReader($_.Exception.Response.GetResponseStream());$body=$reader.ReadToEnd() } catch {}
      $last=if($status){"HTTP ${status}: $body"}else{$_.Exception.Message}
    }
    Start-Sleep -Milliseconds 500
  } while((Get-Date) -lt $deadline)
  throw "API readiness failed after ${TimeoutSeconds}s: $last"
}
try {
  $node=(Get-Command node.exe -ErrorAction Stop).Source
  if($ApiPort -in @($runtime.flutterWebPort,$runtime.adminWebPort)){throw 'API port conflicts with the fixed Flutter/Admin origin.'}
  if($ValidateOnly){& $node --check (Join-Path $serviceRoot 'src\server.cjs');if($LASTEXITCODE){throw 'Node syntax failed'};Write-Output 'Host launcher validation passed; no process, credential or network action.';return}
  if($PrivateStorageProvider -eq 'local'){
    if(-not $LocalPrivateStorageDir){throw 'Local private storage requires -LocalPrivateStorageDir.'}
    $resolvedLocal=[IO.Path]::GetFullPath($LocalPrivateStorageDir)
    . (Join-Path $taskRoot 'scripts\firebase\private_storage_acl.ps1')
    $storageHostSid=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    $storageLeafSids=@($storageHostSid,'S-1-5-18','S-1-5-32-544')
    $storageInstallerSid=([Security.Principal.NTAccount]'NT SERVICE\TrustedInstaller').Translate([Security.Principal.SecurityIdentifier]).Value
    Assert-PrivateStorageAncestors $resolvedLocal ($storageLeafSids+@($storageInstallerSid))
    Assert-PrivateStorageLeaf $resolvedLocal $storageLeafSids $storageHostSid
    $resolvedRoot=[IO.Path]::GetFullPath($taskRoot)
    if($resolvedLocal -eq $resolvedRoot -or $resolvedLocal.StartsWith($resolvedRoot+[IO.Path]::DirectorySeparatorChar,[StringComparison]::OrdinalIgnoreCase)){throw 'Local private storage must be outside the project workspace.'}
  } elseif($LocalPrivateStorageDir){throw '-LocalPrivateStorageDir requires -PrivateStorageProvider local.'}
  foreach($key in @('FIRESTORE_EMULATOR_HOST','FIREBASE_AUTH_EMULATOR_HOST','FIREBASE_DATABASE_EMULATOR_HOST','FIREBASE_STORAGE_EMULATOR_HOST','FIREBASE_EMULATOR_HUB','FIREBASE_CONFIG','STORAGE_EMULATOR_HOST','NODE_OPTIONS','NODE_DEBUG')){
    if([Environment]::GetEnvironmentVariable($key)){throw "Refusing mixed local/live Firebase setup: $key is set."}
  }
  $adc=Join-Path $env:APPDATA 'gcloud/application_default_credentials.json'
  if(-not(Test-Path -LiteralPath $adc)){throw 'Existing Windows ADC file is not accessible. No login or credential change attempted.'}
  if($env:GOOGLE_APPLICATION_CREDENTIALS -and [IO.Path]::GetFullPath($env:GOOGLE_APPLICATION_CREDENTIALS) -ne [IO.Path]::GetFullPath($adc)){throw 'An unexpected credential override is set.'}
  $adcMetadata=[IO.File]::ReadAllText($adc)|ConvertFrom-Json
  if($adcMetadata.type -ne 'authorized_user' -or ($adcMetadata.quota_project_id -and $adcMetadata.quota_project_id -ne $runtime.projectId)){throw 'Existing ADC identity type or quota project differs; no credential changes attempted.'}
  $adcMetadata=$null
  $revision=(& $node (Join-Path $serviceRoot 'src\runtime.cjs') --revision | Out-String).Trim()
  $existing=$null
  try{$existing=Invoke-RestMethod "$api/health" -TimeoutSec 3}catch{}
  if($existing -and $RestartApi){
    if(-not(Test-Path $stateFile)){throw "Existing API on port $ApiPort is not owned by this launcher; no process was stopped. Choose another port or stop it manually after verifying its owner."}
    $state=Get-Content -LiteralPath $stateFile -Raw | ConvertFrom-Json
    $identity=Test-ManagedApiIdentity -Health $existing -State $state -Revision $revision -ProjectId $runtime.projectId -ExpectedOutbox ([bool]$EnableOutbox) -ServiceRoot $serviceRoot -Port $ApiPort
    if(-not $identity.Valid){
      $legacy=Test-LegacyManagedApiIdentity -Health $existing -State $state -ProjectId $runtime.projectId -Port $ApiPort
      if(-not $legacy.Valid){throw "Refusing to stop API on port ${ApiPort}: $($identity.Reason) $($legacy.Reason)"}
      $identity=$legacy
    }
    $owned=$identity.Process
    Stop-Process -Id $owned.Id -ErrorAction Stop
    $owned.WaitForExit(5000)|Out-Null
    $existing=$null
  }
  if($existing){
    if(-not(Test-Path $stateFile)){throw "Port $ApiPort is serving an API without launcher metadata; refusing reuse or termination. Choose another port or inspect the process manually."}
    $state=Get-Content -LiteralPath $stateFile -Raw | ConvertFrom-Json
    $identity=Test-ManagedApiIdentity -Health $existing -State $state -Revision $revision -ProjectId $runtime.projectId -ExpectedOutbox ([bool]$EnableOutbox) -ServiceRoot $serviceRoot -Port $ApiPort
    if(-not $identity.Valid){throw "Port $ApiPort belongs to an incompatible or stale API; $($identity.Reason) No process was stopped. Use -RestartApi only when the recorded PID/start time and service identity can be verified, or choose another port."}
  } else {
    New-Item -ItemType Directory -Path $stateRoot -Force | Out-Null
    $env:GCLOUD_PROJECT=$runtime.projectId
    $env:GOOGLE_CLOUD_PROJECT=$runtime.projectId
    $env:GOOGLE_APPLICATION_CREDENTIALS=$adc
    $env:FIREBASE_DATABASE_URL="https://$($runtime.projectId)-default-rtdb.firebaseio.com"
    $env:HOST='127.0.0.1';$env:PORT=[string]$ApiPort;$env:NODE_ENV='development'
    $env:ALLOWED_ORIGINS=$runtime.origins -join ','
    $env:VIFARM_LOCAL_RUNTIME='true'
    # Android Studio's Flutter device may choose a dynamic localhost port.
    # Permit only exact loopback HTTP origins in this development runtime;
    # production and non-loopback origins remain on the explicit allowlist.
    $env:VIFARM_ALLOW_DYNAMIC_LOCALHOST='true'
    $env:VIFARM_OUTBOX_ENABLED=if($EnableOutbox){'true'}else{'false'}
    $env:VIFARM_PRIVATE_STORAGE_PROVIDER=$PrivateStorageProvider
    if($PrivateStorageProvider -eq 'local'){$env:VIFARM_LOCAL_PRIVATE_STORAGE_DIR=$resolvedLocal}else{Remove-Item Env:VIFARM_LOCAL_PRIVATE_STORAGE_DIR -ErrorAction SilentlyContinue}
    $env:VIFARM_RUNTIME_ID=[Guid]::NewGuid().ToString('N')
    $process=Start-Process -FilePath $node -ArgumentList ('"'+(Join-Path $serviceRoot 'src\server.cjs')+'"') -WorkingDirectory $serviceRoot -WindowStyle Hidden -PassThru -RedirectStandardOutput (Join-Path $stateRoot "api-$ApiPort.stdout.log") -RedirectStandardError (Join-Path $stateRoot "api-$ApiPort.stderr.log")
    Write-LocalJson $stateFile @{processId=$process.Id;runtimeId=$env:VIFARM_RUNTIME_ID;processStartedAt=$process.StartTime.ToUniversalTime().ToString('o');projectId=$runtime.projectId;port=$ApiPort;sourceRevision=$revision;contractVersion=1;outboxEnabled=[bool]$EnableOutbox;serviceRoot=$serviceRoot;commandLine=($node+' "'+(Join-Path $serviceRoot 'src\server.cjs')+'"')}
    $ready=$false
    for($i=0;$i -lt 12;$i++){
      if($process.HasExited){throw 'API process stopped; review private host-runtime logs locally.'}
      try{$health=Invoke-RestMethod "$api/health" -TimeoutSec 2;if($health.runtimeId -eq $env:VIFARM_RUNTIME_ID){$ready=$true;break}}catch{}
      Start-Sleep -Milliseconds 500
    }
    if(-not $ready){throw 'API did not start at the selected port.'}
  }
  Check-Cors
  Wait-ApiReady -TimeoutSeconds 20
  foreach($platform in @('chrome','android')){
    $hostName=if($platform -eq 'android'){'10.0.2.2'}else{'127.0.0.1'}
    Write-LocalJson (Join-Path $taskRoot "apps/mobile-flutter/config/local-$platform.json") @{VIFARM_API_URL="http://${hostName}:$ApiPort";ALLOW_LOCAL_API='true';USE_FIREBASE_EMULATORS='false'}
  }
  Sync-AdminApiUrl
  Write-Output "Corrected Node API ready at $api. Exact Flutter/Admin origins passed. Outbox enabled: $([bool]$EnableOutbox). No migration was run."
  if($ApiOnly){return}
  if($Target -eq 'android'){
    # Android-specific setup must not alter an ordinary Chrome launch.
    $env:ANDROID_USER_HOME=Join-Path $env:USERPROFILE '.android'
    $env:ANDROID_SDK_HOME=$env:USERPROFILE
    $env:ANDROID_PREFS_ROOT=$env:USERPROFILE
    $env:JAVA_TOOL_OPTIONS=($env:JAVA_TOOL_OPTIONS+' -Duser.home="'+$env:USERPROFILE+'"').Trim()
    New-Item -ItemType Directory -Path $env:ANDROID_USER_HOME -Force | Out-Null
  }
  & (Join-Path $PSScriptRoot 'run_vifarm.ps1') -Target $Target -DeviceId $DeviceId
}catch{
  Write-Error $_.Exception.Message
  exit 2
}

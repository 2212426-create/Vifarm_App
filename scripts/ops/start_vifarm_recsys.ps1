[CmdletBinding()]
param(
  [ValidateRange(1024,65535)][int]$Port=8000,
  [Parameter(Mandatory)][string[]]$AllowedOrigins,
  [string]$PythonPath=''
)
$ErrorActionPreference='Stop'
$repo=(Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
$service=Join-Path $repo 'services/recsys'
$state=Join-Path $repo '.tooling/host-runtime'
$AllowedOrigins=@($AllowedOrigins | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() })
if(-not $PythonPath){$PythonPath=Join-Path $repo '.tooling/recsys-venv/Scripts/python.exe'}
if(-not (Test-Path -LiteralPath $PythonPath)){throw 'Existing RecSys Python environment is missing; no dependency installation was attempted.'}
foreach($origin in $AllowedOrigins){
  $uri=[Uri]$origin
  if($uri.Scheme -ne 'http' -or $uri.Host -notin @('localhost','127.0.0.1') -or $uri.AbsolutePath -ne '/' -or $uri.Query -or $uri.Fragment -or $uri.UserInfo -or $origin.EndsWith('/')){throw 'Use exact existing HTTP loopback origins without a trailing slash.'}
}
foreach($key in @('FIRESTORE_EMULATOR_HOST','FIREBASE_DATABASE_EMULATOR_HOST','FIREBASE_AUTH_EMULATOR_HOST')){
  if([Environment]::GetEnvironmentVariable($key)){throw 'Emulator overrides are not permitted for local application serving.'}
}
$base="http://127.0.0.1:$Port"
$identity=$null
try{$identity=Invoke-RestMethod "$base/" -TimeoutSec 2}catch{}
if($identity -and $identity.service -ne 'ViFarm API Server'){throw 'Port is occupied by another service; no process was stopped.'}
if(-not $identity){
  $env:TOPTOP_FIREBASE_PROJECT='mytiktokclone-f9789'
  $env:TOPTOP_RTDB_URL='https://mytiktokclone-f9789-default-rtdb.firebaseio.com/'
  $env:RECSYS_AUTH_MODE='firebase'
  $env:RECSYS_USE_ADC='true'
  $env:RECSYS_DATA_SOURCE='live'
  $env:RECSYS_ALLOWED_ORIGINS=$AllowedOrigins -join ','
  $env:RECSYS_EXPORT_DIR=Join-Path $state 'no-export'
  if(Test-Path -LiteralPath $env:RECSYS_EXPORT_DIR){throw 'Reserved no-export path exists; refusing to mix live metadata with an export.'}
  $env:RECSYS_INTERACTION_LOG=Join-Path $env:LOCALAPPDATA 'ViFarm/recsys/interactions.csv'
  New-Item -ItemType Directory -Force -Path $state | Out-Null
  $process=Start-Process -FilePath $PythonPath -ArgumentList @('-m','uvicorn','src.api.app:app','--host','127.0.0.1','--port',"$Port",'--no-access-log') -WorkingDirectory $service -WindowStyle Hidden -RedirectStandardOutput (Join-Path $state 'recsys.stdout.log') -RedirectStandardError (Join-Path $state 'recsys.stderr.log') -PassThru
  Write-Output "RecSys started with existing serving algorithms; PID=$($process.Id). Live metadata only, no media download or public tunnel."
}
$health=$null
for($attempt=0;$attempt -lt 18;$attempt++){
  try{$health=Invoke-RestMethod "$base/health" -TimeoutSec 4;if($health){break}}catch{}
  if($process){$process.Refresh();if($process.HasExited){throw 'RecSys exited. Read .tooling/host-runtime/recsys.stderr.log; no automatic restart was attempted.'}}
  Start-Sleep -Milliseconds 500
}
if(-not $health -or $health.service -ne 'vifarm-recsys-api' -or $health.project_id -ne 'mytiktokclone-f9789' -or $health.auth_mode -ne 'firebase' -or $health.status -ne 'ok'){throw 'RecSys identity/readiness not verified; inspect the service log. Fallback is not an online-model acceptance.'}
foreach($origin in $AllowedOrigins){
  $cors=Invoke-WebRequest "$base/api/v1/recommend" -Method Options -UseBasicParsing -TimeoutSec 5 -Headers @{Origin=$origin;'Access-Control-Request-Method'='POST';'Access-Control-Request-Headers'='authorization,content-type'}
  if($cors.Headers['Access-Control-Allow-Origin'] -ne $origin){throw "Exact CORS did not pass for $origin; no configuration or process was replaced."}
}
[pscustomobject]@{status='SERVING_AVAILABLE_MODEL_UNVERIFIED';url=$base;projectId=$health.project_id;authMode=$health.auth_mode;models=$health.models_available;dataSource=$health.data_source;origins=$AllowedOrigins;mediaDownloads=0;productionWrites=0;personalizedAcceptance='Requires a valid authenticated metadata-only recommendation request; no fallback PASS implied.'}|ConvertTo-Json -Depth 5

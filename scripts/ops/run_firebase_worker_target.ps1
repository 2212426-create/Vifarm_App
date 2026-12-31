[CmdletBinding()]
param(
  [ValidatePattern('^[a-f0-9]{64}$')][string]$JobId='',
  [ValidatePattern('^[A-Za-z0-9_-]{1,250}$')][string]$RequestId='',
  [switch]$Apply,
  [string]$ProjectId='mytiktokclone-f9789',
  [string]$StorageBucket='mytiktokclone-f9789.firebasestorage.app',
  [string]$PythonPath='',
  [string]$ModelDir='',
  [string]$CredentialsPath='',
  [string]$RuntimeDir=''
)

$ErrorActionPreference='Stop'
$repo=(Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
$service=Join-Path $repo 'services/video-fingerprint'
$runtime=if($RuntimeDir){[IO.Path]::GetFullPath($RuntimeDir)}else{Join-Path $service 'runtime'}
if($JobId -and $RequestId){throw 'Choose one real request ID or existing job ID.'}
if($Apply -and -not ($JobId -or $RequestId)){throw '-Apply requires one real request/job ID.'}
if(-not (Test-Path -LiteralPath (Join-Path $runtime 'coordinator.db'))){throw "Complete existing gallery/cache is missing under $runtime. Supply -RuntimeDir for the original verified runtime; no database/index was created or rebuilt."}
if(-not $PythonPath){$PythonPath=$env:VIFARM_PYTHON}
if(-not $PythonPath -and (Test-Path (Join-Path $repo '.tooling/research-venv/Scripts/python.exe'))){$PythonPath=Join-Path $repo '.tooling/research-venv/Scripts/python.exe'}
if(-not $PythonPath -or -not (Test-Path $PythonPath)){throw 'Set VIFARM_PYTHON or -PythonPath to a Python environment with worker dependencies.'}
if(-not $ModelDir){$ModelDir=$env:VF_MODEL_DIR}
if(-not $ModelDir){throw 'Set VF_MODEL_DIR or -ModelDir to the locked DINOv2 model directory.'}
if(-not (Test-Path (Join-Path $ModelDir 'checkpoints/dinov2_vits14_pretrain.pth'))){throw "Model checkpoint not found under $ModelDir"}
$adc=Join-Path $env:APPDATA 'gcloud/application_default_credentials.json'
if(-not $CredentialsPath){$CredentialsPath=$env:GOOGLE_APPLICATION_CREDENTIALS}
if(-not $CredentialsPath -and (Test-Path $adc)){$CredentialsPath=$adc}
if(-not $CredentialsPath -or -not (Test-Path $CredentialsPath)){throw 'No readable ADC or service credential path. No login was attempted.'}

New-Item -ItemType Directory -Force -Path (Join-Path $runtime 'logs') | Out-Null
$target=if($RequestId){$RequestId}elseif($JobId){$JobId}else{'preflight'}
$log=Join-Path $runtime ('logs/target-'+$target+'.log')
$workerArgs=@((Join-Path $service 'video_fingerprint_worker.py'),'--runtime-dir',$runtime)
if($Apply){
  $workerArgs+=@('firebase-worker','--once')
  if($RequestId){$workerArgs+=@('--request-id',$RequestId)}else{$workerArgs+=@('--target-job-id',$JobId)}
}else{$workerArgs+=@('firebase-doctor')}
$workerArgs+=@('--project-id',$ProjectId,'--storage-bucket',$StorageBucket,'--model-dir',$ModelDir,'--credentials',$CredentialsPath)
"$(Get-Date -Format o) scoped target=$target project=$ProjectId apply=$Apply references=read-only" | Set-Content $log
& $PythonPath @workerArgs 2>&1 | Tee-Object -FilePath $log -Append
if($LASTEXITCODE -ne 0){throw "Scoped worker exited with code $LASTEXITCODE. See $log"}
Write-Output "Scoped operation completed. Apply=$Apply. No daemon/backlog scan or reference mutation/download was started. Log: $log"

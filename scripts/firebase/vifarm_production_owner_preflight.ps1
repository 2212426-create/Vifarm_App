param([switch]$ValidateOnly)
$ErrorActionPreference='Stop'
$taskRoot=(Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
if($taskRoot -ne 'C:\Users\kaito\Downloads\Vifarm_App-master\Vifarm_App-master'){throw 'Unexpected project directory.'}
$node=(Get-Command node.exe -ErrorAction Stop).Source
$script=Join-Path $PSScriptRoot 'vifarm_production_owner_preflight.cjs'
if($ValidateOnly){& $node --check $script; if($LASTEXITCODE){throw 'Syntax check failed'}; Write-Output 'VALIDATED_READ_ONLY_NO_NETWORK';return}
foreach($key in @('FIRESTORE_EMULATOR_HOST','FIREBASE_AUTH_EMULATOR_HOST','FIREBASE_DATABASE_EMULATOR_HOST','FIREBASE_STORAGE_EMULATOR_HOST','FIREBASE_EMULATOR_HUB','STORAGE_EMULATOR_HOST','NODE_OPTIONS','NODE_DEBUG')){
  if([Environment]::GetEnvironmentVariable($key)){throw "Conflicting environment variable: $key. Use a clean host shell."}
}
$adc=Join-Path ([Environment]::GetFolderPath('ApplicationData')) 'gcloud/application_default_credentials.json'
if(!(Test-Path -LiteralPath $adc)){throw 'Existing Windows ADC not found; no login or credential creation attempted.'}
if($env:GOOGLE_APPLICATION_CREDENTIALS -and [IO.Path]::GetFullPath($env:GOOGLE_APPLICATION_CREDENTIALS) -ne [IO.Path]::GetFullPath($adc)){throw 'Credential override differs from the official host launcher.'}
$oldCredential=$env:GOOGLE_APPLICATION_CREDENTIALS
try {
  # Process-local selection of the same existing ADC used by start_vifarm_host.
  $env:GOOGLE_APPLICATION_CREDENTIALS=$adc
  & $node $script
  if($LASTEXITCODE){throw 'Some read-only checks failed; retain the sanitized output path printed above.'}
} finally { $env:GOOGLE_APPLICATION_CREDENTIALS=$oldCredential }

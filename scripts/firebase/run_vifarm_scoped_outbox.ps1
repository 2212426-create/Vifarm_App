[CmdletBinding()]
param([switch]$Apply)
$ErrorActionPreference='Stop'
$taskRoot=(Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
$adc=Join-Path $env:APPDATA 'gcloud/application_default_credentials.json'
if(!(Test-Path -LiteralPath $adc)){throw 'Existing Windows ADC is not accessible; no login or credentials were changed.'}
if($env:GOOGLE_APPLICATION_CREDENTIALS -and [IO.Path]::GetFullPath($env:GOOGLE_APPLICATION_CREDENTIALS) -ne [IO.Path]::GetFullPath($adc)){throw 'Unexpected credential override refused.'}
$adcMetadata=[IO.File]::ReadAllText($adc)|ConvertFrom-Json
if($adcMetadata.type -ne 'authorized_user' -or ($adcMetadata.quota_project_id -and $adcMetadata.quota_project_id -ne 'mytiktokclone-f9789')){throw 'Existing ADC type/project differs from the approved host configuration.'}
$adcMetadata=$null
$previous=$env:GOOGLE_APPLICATION_CREDENTIALS
try{
  $env:GOOGLE_APPLICATION_CREDENTIALS=$adc
  $arguments=@((Join-Path $PSScriptRoot 'run_vifarm_scoped_outbox.cjs'))
  if($Apply){$arguments+='--apply'}
  & (Get-Command node.exe -ErrorAction Stop).Source @arguments
  if($LASTEXITCODE){throw 'Scoped delivery stopped. Retain output; do not enable Outbox or retry blindly.'}
}finally{$env:GOOGLE_APPLICATION_CREDENTIALS=$previous}

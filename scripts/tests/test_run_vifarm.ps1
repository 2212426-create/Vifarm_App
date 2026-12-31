$ErrorActionPreference='Stop'
$root=(Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
$script=Get-Content (Join-Path (Split-Path -Parent $PSScriptRoot) 'ops\run_vifarm.ps1') -Raw
if($script -match '52680' -or $script -notmatch '--web-port=\$webPort'){throw 'Flutter launcher is not pinned to the canonical web port.'}
if($script -match 'flutter_tools.snapshot|PUB_CACHE=|\.tooling/flutter' -or $script -notmatch 'Get-Command flutter'){
  throw 'Normal launch must use Flutter on PATH without a private SDK or pub-cache dependency.'
}
$ide=[xml](Get-Content (Join-Path $root 'apps/mobile-flutter/.run/ViFarm Chrome.run.xml') -Raw)
$run=$ide.component.configuration
if($run.name -ne 'ViFarm Chrome' -or
  ($run.option|Where-Object name -eq 'filePath').value -ne '$PROJECT_DIR$/lib/main.dart' -or
  ($run.option|Where-Object name -eq 'additionalArgs').value -notmatch '\-\-dart-define-from-file=config/local-chrome.json'){
  throw 'Android Studio Chrome configuration must be named and use the standard entrypoint/config.'
}
$config=Get-Content (Join-Path $root 'apps/mobile-flutter/config/local-chrome.json') -Raw | ConvertFrom-Json
if($config.VIFARM_API_URL -ne 'http://127.0.0.1:8081'){throw 'Chrome API config is not canonical.'}
foreach($launchFile in @('.vscode/launch.json','apps/mobile-flutter/.vscode/launch.json')){
  $launch=Get-Content (Join-Path $root $launchFile) -Raw | ConvertFrom-Json
  $chrome=@($launch.configurations | Where-Object {$_.deviceId -eq 'chrome'})
  if($chrome.Count -ne 1 -or $chrome[0].program -ne 'lib/main.dart' -or
      '--web-port=8082' -notin $chrome[0].args -or
      '--dart-define-from-file=config/local-chrome.json' -notin $chrome[0].args){
    throw "Invalid Chrome IDE configuration: $launchFile"
  }
}
$result=& powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path (Split-Path -Parent $PSScriptRoot) 'ops\run_vifarm.ps1') -Target chrome -CheckOnly 2>&1 | Out-String
if($LASTEXITCODE -ne 0 -or $result -notmatch 'readiness/CORS checks passed'){throw 'Flutter launcher check failed.'}
Write-Output 'run_vifarm regression checks passed.'

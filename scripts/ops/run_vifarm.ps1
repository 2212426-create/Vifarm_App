param(
  [ValidateSet('chrome','android')][string]$Target='chrome',
  [string]$ApiUrl='',
  [string]$DeviceId='',
  [ValidateSet('auto','emulator','usb')][string]$AndroidConnection='auto',
  [string]$InitialRoute='',
  [switch]$CheckOnly
)
$ErrorActionPreference='Stop'
if($InitialRoute -and (-not $InitialRoute.StartsWith('/') -or $InitialRoute.StartsWith('//') -or $InitialRoute.Contains('://'))){throw 'InitialRoute must be a local application path'}
$taskRoot=(Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
$apiWasExplicit=$PSBoundParameters.ContainsKey('ApiUrl') -and -not [string]::IsNullOrWhiteSpace($ApiUrl)
if(-not $ApiUrl){$ApiUrl=([IO.File]::ReadAllText((Join-Path $taskRoot "apps/mobile-flutter/config/local-$Target.json"))|ConvertFrom-Json).VIFARM_API_URL}
$api=[Uri]$ApiUrl
$local=$api.Scheme -eq 'http' -and $api.Host -in @('localhost','127.0.0.1','10.0.2.2')
if(($api.Scheme -ne 'https' -and -not $local)-or $api.UserInfo-or $api.Query-or $api.Fragment){throw 'Expected HTTPS API or explicit debug loopback HTTP API.'}
$probe=New-Object UriBuilder($api)
if($probe.Host -eq '10.0.2.2'){$probe.Host='127.0.0.1'}
$probeBase=$probe.Uri.AbsoluteUri.TrimEnd('/')
try{
  $health=Invoke-RestMethod "$probeBase/health" -TimeoutSec 4
  $ready=Invoke-RestMethod "$probeBase/ready" -TimeoutSec 4
}catch{throw 'API health/readiness unavailable. Start the approved Node service; database mode will not change.'}
if($health.ok -ne $true -or $ready.ready -ne $true){throw 'Backend is not ready.'}
if($health.service -ne 'vifarm-application-api' -or $health.projectId -ne 'mytiktokclone-f9789' -or $health.contractVersion -ne 1 -or $health.outboxEnabled -ne $false){throw 'Unexpected API service/project/contract/Outbox state; application was not launched.'}
if($Target -eq 'chrome'){
  try{
    $cors=Invoke-WebRequest "$probeBase/v1/chat/session" -Method Options -Headers @{Origin='http://127.0.0.1:8082'} -UseBasicParsing -TimeoutSec 4
    if($cors.Headers['Access-Control-Allow-Origin'] -ne 'http://127.0.0.1:8082'){throw 'Origin missing'}
  }catch{throw 'Backend CORS does not allow http://127.0.0.1:8082. Configure ALLOWED_ORIGINS in the approved Node runtime.'}
}
if($CheckOnly){Write-Output 'Backend readiness/CORS checks passed. No app was launched.';return}
$webPort=8082
if($Target -eq 'chrome'){
  $listeners=@(Get-NetTCPConnection -LocalPort $webPort -State Listen -ErrorAction SilentlyContinue)
  if($listeners.Count -eq 0){
    $listeners=@(netstat -ano -p tcp | Select-String (":$webPort\s+.*LISTENING\s+(\d+)$") | ForEach-Object {
      $parts=($_.ToString().Trim() -split '\s+'); [pscustomobject]@{OwningProcess=[int]$parts[-1]}
    })
  }
  if($listeners.Count -gt 0){
    $ownerIds=@($listeners | Select-Object -ExpandProperty OwningProcess -Unique)
    # An SDK path alone cannot establish the working directory, dart defines or
    # app revision of an existing Flutter session. Never adopt it implicitly.
    throw "Flutter Web port $webPort is occupied (PID $($ownerIds -join ',')). Verify its working directory, arguments and start time before reusing or stopping it. No process was stopped."
  }
}
$flutterCommand=Get-Command flutter -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
if(-not $flutterCommand){throw 'Flutter is not on PATH. Use the same installed Flutter SDK as Android Studio; no SDK or dependency changes were attempted.'}
$flutter=$flutterCommand.Source
if($Target -eq 'android'){
  $studioProperties=Join-Path $taskRoot 'apps/mobile-flutter/android/local.properties'
  $sdkLine=Get-Content -LiteralPath $studioProperties | Where-Object {$_ -like 'flutter.sdk=*'} | Select-Object -First 1
  if(-not $sdkLine){throw 'Android Studio Flutter SDK path is missing; no SDK was changed.'}
  $studioSdk=$sdkLine.Substring('flutter.sdk='.Length).Replace('\\','\').Replace('\:',':')
  $studioFlutter=Join-Path $studioSdk 'bin/flutter.bat'
  if(-not(Test-Path -LiteralPath $studioFlutter)){throw 'Configured Android Studio SDK is unavailable; no automatic SDK fallback.'}
  $flutter=$studioFlutter
}
Push-Location (Join-Path $taskRoot 'apps/mobile-flutter')
try{
  if(-not $DeviceId){
    if($Target -eq 'chrome'){$DeviceId='chrome'}else{
      $devices=(& $flutter --suppress-analytics devices --machine | Out-String) | ConvertFrom-Json
      $android=@($devices | Where-Object {$_.targetPlatform -like 'android*'})
      if($android.Count -ne 1){throw 'Connect/select one Android device, or provide -DeviceId. No fallback to Chrome or production configuration.'}
      $DeviceId=$android[0].id
    }
  }
  if($Target -eq 'android' -and $local -and (-not $apiWasExplicit -or $AndroidConnection -eq 'usb')){
    $adbCommand=Get-Command adb.exe -ErrorAction SilentlyContinue | Select-Object -First 1
    $adb=if($adbCommand){$adbCommand.Source}else{Join-Path $env:LOCALAPPDATA 'Android/sdk/platform-tools/adb.exe'}
    if(-not(Test-Path -LiteralPath $adb)){throw 'ADB is required to identify the Android transport. No endpoint was guessed.'}
    $connection=$AndroidConnection
    if($connection -eq 'auto'){
      $isEmulator=(& $adb -s $DeviceId shell getprop ro.kernel.qemu | Out-String).Trim()
      if($LASTEXITCODE -ne 0){throw 'Cannot identify selected Android device. No app was launched.'}
      $connection=if($isEmulator -eq '1'){'emulator'}else{'usb'}
    }
    if($connection -eq 'usb'){
      & $adb -s $DeviceId reverse "tcp:$($api.Port)" "tcp:$($api.Port)"
      if($LASTEXITCODE -ne 0){throw 'USB API port forwarding failed; no fallback to an emulator endpoint.'}
      $ApiUrl="http://127.0.0.1:$($api.Port)"
    }else{$ApiUrl="http://10.0.2.2:$($api.Port)"}
  }
  # Use the developer's normal Flutter SDK and pub cache, as with Android
  # Studio or a direct flutter run. Do not resolve dependencies during launch.
  $runArguments=@('--suppress-analytics','run','--no-pub','--target','lib/main.dart','-d',$DeviceId,"--dart-define=VIFARM_API_URL=$ApiUrl")
  if($InitialRoute){$runArguments+="--route=$InitialRoute"}
  # Public unsigned-upload settings only. Secrets must never enter a Web build.
  foreach($setting in @('CLOUDINARY_CLOUD_NAME','CLOUDINARY_UPLOAD_PRESET','CLOUDINARY_IMAGE_UPLOAD_PRESET','CLOUDINARY_VIDEO_UPLOAD_PRESET')){
    $settingValue=[Environment]::GetEnvironmentVariable($setting)
    if($settingValue){$runArguments+="--dart-define=${setting}=$settingValue"}
  }
  if($local){$runArguments+='--dart-define=ALLOW_LOCAL_API=true'}
  if($Target -eq 'chrome'){
    $webHost='127.0.0.1'
    $runArguments+="--web-hostname=$webHost";$runArguments+="--web-port=$webPort"
  }
  & $flutter @runArguments
  if($LASTEXITCODE -ne 0){throw "Flutter exited with $LASTEXITCODE"}
}finally{Pop-Location}

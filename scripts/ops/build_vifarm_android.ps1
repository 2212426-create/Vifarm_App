[CmdletBinding()]
param([ValidateSet('debug','release')][string]$Mode='debug',[ValidateSet('emulator','usb')][string]$Connection='emulator',[switch]$InspectOnly)
$ErrorActionPreference='Stop'
$taskRoot=(Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
$mobile=Join-Path $taskRoot 'apps/mobile-flutter'
$identity=[Security.Principal.WindowsIdentity]::GetCurrent()
if($identity.Name -ine 'KIN\kaito'){throw 'Use the normal Windows host terminal; the sandbox cannot validate the host SDK/device environment'}
if(([Security.Principal.WindowsPrincipal]::new($identity)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){throw 'Use an unelevated host terminal'}
$report=[ordered]@{status='ANDROID_ENVIRONMENT_INSPECTION';mode=$Mode;connection=$Connection;host=$identity.Name;databaseWrites=0;buildAttempted=$false}
$reportPath=Join-Path $taskRoot '.tooling/chrome-acceptance/android-build-host-result.json'
function Save-AndroidReport { [IO.File]::WriteAllText($reportPath,($report|ConvertTo-Json -Depth 8),[Text.UTF8Encoding]::new($false)) }
try{
  $properties=@{}
  foreach($line in [IO.File]::ReadAllLines((Join-Path $mobile 'android/local.properties'))){if($line -match '^([^#=]+)=(.*)$'){$properties[$matches[1]]=$matches[2].Replace('\\','\').Replace('\:',':')}}
  $flutterRoot=$properties['flutter.sdk'];$androidRoot=$properties['sdk.dir']
  if(-not $flutterRoot -or -not $androidRoot){throw 'Existing Android Studio local.properties is incomplete; no SDK was selected or changed'}
  $flutter=Join-Path $flutterRoot 'bin/flutter.bat';$adb=Join-Path $androidRoot 'platform-tools/adb.exe'
  $version=Get-Content -LiteralPath (Join-Path $flutterRoot 'bin/cache/flutter.version.json') -Raw | ConvertFrom-Json
  $report.flutter=@{path=$flutterRoot;version=$version.frameworkVersion;revision=$version.frameworkRevision;dart=$version.dartSdkVersion}
  $report.androidSdk=@{path=$androidRoot;platforms=@(Get-ChildItem (Join-Path $androidRoot 'platforms') -Directory -Name);ndks=@(Get-ChildItem (Join-Path $androidRoot 'ndk') -Directory -Name)}
  $java=if($env:JAVA_HOME){Join-Path $env:JAVA_HOME 'bin/java.exe'}else{(Get-Command java.exe -ErrorAction Stop).Source}
  $javaVersion=(& $java --version | Out-String).Trim()
  if($LASTEXITCODE -ne 0){throw 'Existing JDK could not report its version'}
  $report.java=@{path=$java;version=$javaVersion}
  $report.gradleWrapper=(Get-Content -LiteralPath (Join-Path $mobile 'android/gradle/wrapper/gradle-wrapper.properties')|Where-Object {$_ -like 'distributionUrl=*'})
  $report.existingDebugKey=Test-Path -LiteralPath (Join-Path $env:USERPROFILE '.android/debug.keystore')
  $report.devices=(& $adb devices -l | Out-String).Trim();if($LASTEXITCODE -ne 0){throw 'ADB inspection failed; no device/profile/cache change attempted'}
  $report.avds=(& (Join-Path $androidRoot 'emulator/emulator.exe') -list-avds | Out-String).Trim()
  Save-AndroidReport
  if($InspectOnly){$report.status='ANDROID_ENVIRONMENT_RECORDED';Save-AndroidReport;$report|ConvertTo-Json -Depth 8;return}
  $cleanup=Get-Content -LiteralPath (Join-Path $taskRoot '.tooling/chrome-acceptance/clean-release-cleanup-receipt.json') -Raw | ConvertFrom-Json
  if($cleanup.status -ne 'DELETED_VERIFIED' -or $cleanup.documentWrites -ne 12 -or $cleanup.packageSha256 -ne '23d29de93db4ea17d5d308e43cc64d9b9f1db91684c316406b42890965645a1b'){throw 'Approved cleanup must first be reconciled; build has not started'}
  $health=Invoke-RestMethod 'http://127.0.0.1:8081/health' -TimeoutSec 5
  if($health.service -ne 'vifarm-application-api' -or $health.projectId -ne 'mytiktokclone-f9789' -or $health.sourceRevision -ne '75d2c301438353a583563bf6a914b6f3c9ec90ac644a3512edaf4a87d860a7b9' -or $health.outboxEnabled -ne $false -or $health.privateStorageProvider -ne 'local'){throw 'Existing API identity/configuration mismatch; no restart attempted'}
  $report.api=@{runtimeId=$health.runtimeId;revision=$health.sourceRevision;outboxEnabled=$false;provider=$health.privateStorageProvider}
  $extension=Get-Content -LiteralPath (Join-Path $flutterRoot 'packages/flutter_tools/gradle/src/main/kotlin/FlutterExtension.kt') -Raw
  if($extension -notmatch 'val ndkVersion: String = "([^"]+)"'){throw 'Cannot verify the existing required NDK'}
  if(-not(Test-Path -LiteralPath (Join-Path $androidRoot ('ndk/'+$matches[1])))){throw 'Required NDK is absent; no SDK installation attempted'}
  if(-not $report.existingDebugKey){throw 'Existing debug signing key not found; no new signing identity created'}
  $report.status='APK_BUILD_RUNNING';$report.buildAttempted=$true;Save-AndroidReport
  Push-Location $mobile
  try{
    $arguments=@('--suppress-analytics','build','apk',"--$Mode",'--no-pub','--target','lib/main.dart')
    if($Mode -eq 'debug'){$config=if($Connection -eq 'usb'){'config/local-android-usb.json'}else{'config/local-android.json'};$arguments+="--dart-define-from-file=$config"}
    & $flutter @arguments
    if($LASTEXITCODE -ne 0){throw "Flutter build exited $LASTEXITCODE; no cache clear, SDK update or automatic retry"}
  }finally{Pop-Location}
  $apk=Join-Path $mobile "build/app/outputs/flutter-apk/app-$Mode.apk"
  $signer=Get-ChildItem (Join-Path $androidRoot 'build-tools') -Directory | Sort-Object {[version]$_.Name} -Descending | Select-Object -First 1
  $signature=& (Join-Path $signer.FullName 'apksigner.bat') verify --print-certs $apk
  if($LASTEXITCODE -ne 0){throw 'APK signature verification failed'}
  $report.signature=($signature|Out-String).Trim()
  & python (Join-Path $PSScriptRoot 'inspect_vifarm_apk.py') $apk $Mode
  if($LASTEXITCODE -ne 0){throw 'Built APK content requires review; do not mark clean release PASS'}
  $report.status='APK_BUILD_AND_CONTENT_VERIFIED';$report.apk=$apk;$report.deliveryEligible=$false;$report.runtimeAcceptance='PENDING';Save-AndroidReport;$report|ConvertTo-Json -Depth 8
}catch{$report.status='ANDROID_BLOCKED';$report.error=$_.Exception.Message;Save-AndroidReport;$report|ConvertTo-Json -Depth 8;exit 1}

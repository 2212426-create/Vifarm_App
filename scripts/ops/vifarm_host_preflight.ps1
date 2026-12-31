param(
  [switch]$BuildAndroid,
  [switch]$QueryPdfMetadata,
  [switch]$HostAcceptance,
  [switch]$ValidateOnly,
  [ValidateSet('Emulator','Usb','Release')][string]$AndroidTarget='Usb',
  [string]$HttpsApiUrl=''
)

$ErrorActionPreference = 'Stop'
# Native tools often write informational diagnostics (for example
# JAVA_TOOL_OPTIONS) to stderr. Preserve those lines in the step log and use
# the native process exit code as the result instead of turning stderr into a
# PowerShell exception.
$PSNativeCommandUseErrorActionPreference = $false
$projectRoot = (Get-Location).Path
$expectedRoot = 'C:\Users\kaito\Downloads\Vifarm_App-master\Vifarm_App-master'
if ($projectRoot -ne $expectedRoot) { throw "Run from the official source root: $expectedRoot" }

# HostAcceptance replaces the legacy shared-cache build below. No services are
# restarted and no install/reverse/write operation runs automatically.
if ($HostAcceptance) {
  $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
  $hostRun = Join-Path $projectRoot ('.tooling/host-build/' + $identity.User.Value + '/' + (Get-Date -Format 'yyyyMMdd-HHmmss-fff'))
  New-Item -ItemType Directory -Path $hostRun -Force | Out-Null
  $hostResults = [ordered]@{ identity=$identity.Name; sid=$identity.User.Value; target=$AndroidTarget; apk=$null; steps=[ordered]@{} }
  function Save-HostResult { $hostResults | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath (Join-Path $hostRun 'summary.json') -Encoding utf8 }
  function Host-Step([string]$name,[scriptblock]$body) {
    try { & $body; $hostResults.steps[$name]=@{status='PASS'} }
    catch { $hostResults.steps[$name]=@{status='BLOCKED';reason=$_.Exception.Message}; Write-Output "$name BLOCKED: $($_.Exception.Message)" }
    Save-HostResult
  }
  function Host-Native([string]$name,[string]$exe,[string[]]$arguments,[string]$directory=$projectRoot) {
    # ProcessStartInfo drains both pipes asynchronously; stderr never decides
    # success. ExitCode is read from this retained process handle, not a reaped
    # Start-Process instance (which returned null in the earlier wrapper).
    foreach($arg in $arguments) { if($arg.Contains('"') -or $arg.Contains("`n")){throw 'Unsafe native argument.'} }
    $quoted=@($arguments | ForEach-Object {'"'+$_+'"'}) -join ' '
    $info=New-Object Diagnostics.ProcessStartInfo
    if($exe.EndsWith('.bat') -or $exe.EndsWith('.cmd')) {
      $info.FileName=$env:ComSpec
      $info.Arguments='/d /s /c ""'+$exe+'" '+$quoted+'"'
    } else { $info.FileName=$exe; $info.Arguments=$quoted }
    $info.WorkingDirectory=$directory; $info.UseShellExecute=$false; $info.CreateNoWindow=$true
    $info.RedirectStandardOutput=$true; $info.RedirectStandardError=$true
    $process=New-Object Diagnostics.Process; $process.StartInfo=$info
    try {
      [void]$process.Start()
      $stdout=$process.StandardOutput.ReadToEndAsync(); $stderr=$process.StandardError.ReadToEndAsync()
      $process.WaitForExit()
      $exitCode=$process.ExitCode
      [IO.File]::WriteAllText((Join-Path $hostRun "$name.stdout.log"),$stdout.Result)
      [IO.File]::WriteAllText((Join-Path $hostRun "$name.stderr.log"),$stderr.Result)
      if($exitCode -ne 0){throw "$name exited $exitCode; inspect its stdout/stderr logs."}
      return $stdout.Result
    } finally { $process.Dispose() }
  }
  if($ValidateOnly) {
    Host-Native 'native-stderr-zero' (Join-Path $PSHOME 'powershell.exe') @('-NoProfile','-Command',"[Console]::Error.WriteLine('stderr-probe'); exit 0") | Out-Null
    $rejected=$false
    try { Host-Native 'native-nonzero' (Join-Path $PSHOME 'powershell.exe') @('-NoProfile','-Command','exit 9') | Out-Null }
    catch { if($_.Exception.Message -match 'exited 9;'){$rejected=$true}else{throw} }
    if(!$rejected){throw 'Native nonzero exit was not rejected.'}
    $batchProbe=Join-Path $hostRun 'stderr-probe.cmd'
    [IO.File]::WriteAllText($batchProbe,"@echo off`r`necho batch-stderr-probe 1>&2`r`nexit /b 0`r`n")
    Host-Native 'batch-stderr-zero' $batchProbe @() | Out-Null
    $hostResults.steps['validation']=@{status='PASS';note='Native stderr with exit 0 accepted; exit 9 rejected. No build, network, ADC or service action.'}
    Save-HostResult; Write-Output "VALIDATED $hostRun"; exit 0
  }
  # Run inventory in a fresh child before changing build-local APPDATA. Existing
  # Windows ADC is used by its own guarded launcher; never print its contents.
  Host-Step 'production-inventory' {
    $text=Host-Native 'inventory' (Join-Path $PSHOME 'powershell.exe') @('-NoProfile','-ExecutionPolicy','Bypass','-File',(Join-Path $projectRoot 'scripts/qa/run_production_inventory.ps1'))
    Write-Output $text
  }
  Host-Step 'sdk' {
    $sdk=Join-Path $projectRoot '.tooling/flutter'
    $git=(Get-Command git.exe -ErrorAction Stop).Source
    $expected=(Get-Content (Join-Path $sdk 'bin/cache/flutter.version.json') -Raw | ConvertFrom-Json).frameworkRevision
    $actual=(Host-Native 'sdk-revision' $git @('-c',"safe.directory=$sdk",'-C',$sdk,'rev-parse','HEAD')).Trim()
    if($actual -ne $expected -or $actual -ne 'f94f4fc76b4d74543ed9b085bbd75341ef65de22'){throw 'Flutter SDK revision differs from the verified SDK; no upgrade performed.'}
    $sdkChanges=Host-Native 'sdk-tracked-changes' $git @('-c',"safe.directory=$sdk",'-C',$sdk,'status','--porcelain','--untracked-files=no')
    if($sdkChanges.Trim()){throw 'Tracked Flutter SDK files were modified; inspect sdk-tracked-changes log before building.'}
    # One exact SDK repository, process scope only. Preserve any inherited Git
    # config entries instead of mutating the user's global configuration.
    $configIndex=0
    if($env:GIT_CONFIG_COUNT){$configIndex=[int]$env:GIT_CONFIG_COUNT}
    [Environment]::SetEnvironmentVariable("GIT_CONFIG_KEY_$configIndex",'safe.directory','Process')
    [Environment]::SetEnvironmentVariable("GIT_CONFIG_VALUE_$configIndex",$sdk,'Process')
    $env:GIT_CONFIG_COUNT=[string]($configIndex+1)
    $env:APPDATA=Join-Path $hostRun 'appdata'; $env:LOCALAPPDATA=Join-Path $hostRun 'localappdata'
    New-Item -ItemType Directory -Force -Path $env:APPDATA,$env:LOCALAPPDATA | Out-Null
    $env:PUB_CACHE=Join-Path $projectRoot '.tooling/pub-cache'
    $env:GRADLE_USER_HOME=Join-Path $hostRun 'gradle'
    $env:ANDROID_USER_HOME=Join-Path $hostRun 'android-user'
    $env:ANDROID_EMULATOR_HOME=Join-Path $hostRun 'android-emulator'
    Remove-Item Env:ANDROID_SDK_HOME,Env:ANDROID_PREFS_ROOT -ErrorAction SilentlyContinue
    New-Item -ItemType Directory -Force -Path $env:GRADLE_USER_HOME,$env:ANDROID_USER_HOME,$env:ANDROID_EMULATOR_HOME | Out-Null
    $cacheOwnerSid=(Get-Acl -LiteralPath $env:GRADLE_USER_HOME).GetOwner([Security.Principal.SecurityIdentifier]).Value
    if($cacheOwnerSid -ne $identity.User.Value){throw 'New Gradle cache is not owned by the current Windows identity.'}
    $hostResults.gradleCacheOwnerSid=$cacheOwnerSid
    if(!$env:JAVA_HOME){throw 'JAVA_HOME must identify the existing JDK; no automatic JDK switch.'}
    $java=Join-Path $env:JAVA_HOME 'bin/java.exe'
    Host-Native 'java-version' $java @('-XshowSettings:properties','-version') | Out-Null
    $hostResults.java=$java; $hostResults.gradleHome=$env:GRADLE_USER_HOME
    $hostResults.sdkOwner=(Get-Acl -LiteralPath $sdk).Owner
    $hostResults.javaToolOptionsPresent=[bool]$env:JAVA_TOOL_OPTIONS
    $hostResults.sdkRevision=$actual
    $flutter=Join-Path $sdk 'bin/flutter.bat'
    $hostResults.flutter=$flutter
    Host-Native 'flutter-version' $flutter @('--suppress-analytics','--version') | Write-Output
  }
  Host-Step 'android-build' {
    if($hostResults.steps.sdk.status -ne 'PASS'){throw 'SDK preflight did not pass.'}
    $flutter=$hostResults.flutter
    $mobile=Join-Path $projectRoot 'apps/mobile-flutter'
    $lock=Join-Path $mobile 'pubspec.lock'; $before=(Get-FileHash $lock -Algorithm SHA256).Hash
    Host-Native 'pub-get' $flutter @('--suppress-analytics','pub','get','--enforce-lockfile') $mobile | Out-Null
    if((Get-FileHash $lock -Algorithm SHA256).Hash -ne $before){throw 'Dependency lock changed; build stopped.'}
    $api=if($AndroidTarget -eq 'Emulator'){'http://10.0.2.2:8081'}else{'http://127.0.0.1:8081'}
    if($AndroidTarget -eq 'Release') {
      $url=[Uri]$HttpsApiUrl
      if(!$url.IsAbsoluteUri -or $url.Scheme -ne 'https' -or $url.UserInfo -or $url.Query -or $url.Fragment){throw 'Release requires an operator-supplied HTTPS API origin.'}
      throw 'Release signing is not approved/configured by this support run. Debug APK only; no production release generated.'
    }
    [xml]$manifest=Get-Content (Join-Path $mobile 'android/app/src/main/AndroidManifest.xml')
    if($manifest.manifest.application.GetAttribute('usesCleartextTraffic','http://schemas.android.com/apk/res/android') -ne 'false'){throw 'Main manifest enables cleartext traffic.'}
    $sdkText=Get-Content (Join-Path $mobile 'lib/firebase_options.dart') -Raw
    if($sdkText -notmatch "projectId: 'mytiktokclone-f9789'"){throw 'Firebase project options mismatch.'}
    $oldApk=Join-Path $mobile 'build/app/outputs/flutter-apk/app-debug.apk'
    $started=[DateTime]::UtcNow
    $dartDefines=@('USE_FIREBASE_EMULATORS=false','ALLOW_LOCAL_API=true',"VIFARM_API_URL=$api") | ForEach-Object {[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($_))}
    $buildArguments=@('--no-daemon','assembleDebug','-Ptarget=lib/main.dart',"-Pdart-defines=$($dartDefines -join ',')")
    # Invoke the locked wrapper directly so the selected JAVA_HOME is the JDK
    # used by Gradle; Flutter CLI must not silently choose an Android Studio JDK.
    Host-Native 'apk-build' (Join-Path $mobile 'android/gradlew.bat') $buildArguments (Join-Path $mobile 'android') | Write-Output
    if(!(Test-Path -LiteralPath $oldApk)){throw 'Build exited zero but APK is missing.'}
    $apk=Get-Item -LiteralPath $oldApk
    if($apk.Length -le 0 -or $apk.LastWriteTimeUtc -lt $started.AddSeconds(-2)){throw 'APK is empty or predates this build.'}
    $copy=Join-Path $hostRun 'vifarm-primary-debug.apk'
    Copy-Item -LiteralPath $apk.FullName -Destination $copy
    $hostResults.apk=@{path=$copy;bytes=$apk.Length;sha256=(Get-FileHash $copy -Algorithm SHA256).Hash;firebase='mytiktokclone-f9789';api=$api;mode='debug';installed=$false}
    $merged=Join-Path $mobile 'build/app/intermediates/merged_manifests/debug/processDebugManifest/AndroidManifest.xml'
    [xml]$mergedXml=Get-Content -LiteralPath $merged
    if($mergedXml.manifest.application.GetAttribute('networkSecurityConfig','http://schemas.android.com/apk/res/android') -ne '@xml/network_security_config'){throw 'Merged debug manifest missing scoped network security config.'}
    Copy-Item -LiteralPath $merged -Destination (Join-Path $hostRun 'merged-debug-manifest.xml')
  }
  Host-Step 'gradle-process-owners' {
    $ownedDaemons=@(Get-CimInstance Win32_Process -Filter "Name='java.exe'" | Where-Object {
      $_.CommandLine -like '*GradleDaemon*' -and $_.CommandLine -like "*$projectRoot*"
    } | ForEach-Object {
      $owner=Invoke-CimMethod -InputObject $_ -MethodName GetOwner
      [pscustomobject]@{pid=$_.ProcessId;java=$_.ExecutablePath;owner=($owner.Domain+'\'+$owner.User);ownerQueryCode=$owner.ReturnValue}
    })
    # No command lines (which may carry unrelated JVM properties) are exported.
    $ownedDaemons | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $hostRun 'gradle-process-owners.json') -Encoding utf8
  }
  Host-Step 'adb-devices' {
    $adb='C:\Users\kaito\AppData\Local\Android\Sdk\platform-tools\adb.exe'
    $devices=Host-Native 'adb-devices' $adb @('devices','-l')
    $hostResults.connectedDevices=@($devices -split "`n" | Where-Object {$_ -match '^\S+\s+device\b'}).Count
    Write-Output $devices
  }
  Save-HostResult
  Write-Output "SUMMARY $(Join-Path $hostRun 'summary.json')"
  if($hostResults.steps['android-build'].status -ne 'PASS' -or !$hostResults.apk){exit 2}
  Write-Output "APK_CREATED $($hostResults.apk.path)"
  exit 0
}

$logRoot = Join-Path $projectRoot '.tooling/report-audit/host-preflight'
New-Item -ItemType Directory -Force -Path $logRoot | Out-Null
$env:APPDATA = Join-Path $projectRoot '.tooling/appdata'
$env:LOCALAPPDATA = Join-Path $projectRoot '.tooling/localappdata'
$env:PUB_CACHE = Join-Path $projectRoot '.tooling/pub-cache'
$env:CI = 'true'
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$summaryPath = Join-Path $logRoot "preflight-$stamp.json"
$results = [ordered]@{}

function Record-Step([string]$Name, [scriptblock]$Action) {
  $path = Join-Path $logRoot "$stamp-$Name.log"
  try {
    $global:LASTEXITCODE = 0
    & $Action *>&1 | Tee-Object -FilePath $path
    $code = $LASTEXITCODE
    if ($null -eq $code) { $code = 0 }
    $stepStatus = if ($Name -eq 'pdf-metadata' -and !$QueryPdfMetadata) { 'SKIPPED' } elseif ($code -eq 0) { 'PASS' } else { 'FAIL' }
    $results[$Name] = [ordered]@{ status = $stepStatus; exitCode = $code; log = $path }
  } catch {
    $_ | Out-File -FilePath $path -Encoding utf8
    $results[$Name] = [ordered]@{ status = 'BLOCKED'; error = $_.Exception.Message; log = $path }
  }
}

Record-Step 'environment' {
  $flutterVersion = & '.tooling/flutter/bin/flutter.bat' --version
  $pythonVersion = & '.tooling/research-venv/Scripts/python.exe' -c "import sys; print(sys.version)"
  [pscustomobject]@{
    projectRoot = $projectRoot
    flutter = ($flutterVersion -join ' ')
    python = ($pythonVersion -join ' ')
    userProfile = $env:USERPROFILE
    home = $env:HOME
    androidUserHome = $env:ANDROID_USER_HOME
    javaHome = $env:JAVA_HOME
  } | ConvertTo-Json
}

Record-Step 'qa-identity' {
  $health = Invoke-RestMethod 'http://127.0.0.1:61603/health' -TimeoutSec 5
  $ready = Invoke-RestMethod 'http://127.0.0.1:61603/ready' -TimeoutSec 5
  $revision = (& node services/application-api/src/runtime.cjs --revision | Out-String).Trim()
  if (!$health.qaOnly -or $health.projectId -ne 'demo-vifarm-recovery' -or $health.outboxEnabled -or $health.sourceRevision -ne $revision -or !$ready.ready) { throw 'QA identity, revision, readiness, or Outbox check failed.' }
  $health | ConvertTo-Json -Depth 5
}

Record-Step 'pdf-metadata' {
  if (!$QueryPdfMetadata) { 'SKIPPED: pass -QueryPdfMetadata to query pub.dev.'; return }
  $metadata = Invoke-RestMethod 'https://pub.dev/api/packages/file_selector' -TimeoutSec 30
  $metadata.latest | Select-Object version, archive_sha256, pubspec | ConvertTo-Json -Depth 12
}

Record-Step 'dataset-and-model' {
  $root = 'D:\ViFarm-Research\vf-data-006'
  $archive = Join-Path $root 'ViFarm_Dataset_v1.0_Gallery.zip'
  $checksums = Join-Path $root 'CHECKSUMS.sha256'
  $checkpoint = Join-Path $root 'models/checkpoints/dinov2_vits14_pretrain.pth'
  if (!(Test-Path -LiteralPath $checkpoint)) { throw "Checkpoint missing: $checkpoint" }
  $hash = (Get-FileHash -LiteralPath $checkpoint -Algorithm SHA256).Hash.ToLowerInvariant()
  if ($hash -ne 'b938bf1bc15cd2ec0feacfe3a1bb553fe8ea9ca46a7e1d8d00217f29aef60cd9') { throw 'Checkpoint SHA256 mismatch.' }
  if (!(Test-Path -LiteralPath $archive) -or !(Test-Path -LiteralPath $checksums)) { throw 'Original gallery archive or CHECKSUMS.sha256 is missing.' }
  $rows = @(Get-Content -LiteralPath $checksums | Where-Object { $_ -match '^[0-9a-fA-F]{64}\s+\*?ViFarm_Dataset_v1\.0_Gallery\.zip$' })
  if ($rows.Count -ne 1) { throw 'Expected exactly one gallery checksum row.' }
  $expected = ($rows[0] -split '\s+')[0].ToLowerInvariant()
  $actual = (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash.ToLowerInvariant()
  if ($expected -ne $actual) { throw 'Gallery checksum mismatch.' }
  [pscustomobject]@{ checkpoint = 'PASS'; gallery = 'PASS'; sha256 = $actual } | ConvertTo-Json
}

Record-Step 'adb' {
  $adb = 'C:\Users\kaito\AppData\Local\Android\Sdk\platform-tools\adb.exe'
  if (!(Test-Path -LiteralPath $adb)) { throw "ADB missing: $adb" }
  & $adb version
  & $adb devices -l
}

Record-Step 'android-cache' {
  $jar = Join-Path $projectRoot '.tooling/gradle/caches/9.1.0/transforms/5d9eefd3ddc92c0b9894c41f43ae9fe4/workspace/transformed/fragment-1.7.1-api.jar'
  if (!(Test-Path -LiteralPath $jar)) { throw "Gradle transformed JAR missing: $jar" }
  Get-Item -LiteralPath $jar | Select-Object FullName,Length,Attributes | Format-List
  Get-Acl -LiteralPath $jar | Select-Object Owner,AccessToString | Format-List
  Get-FileHash -LiteralPath $jar -Algorithm SHA256
}

if ($BuildAndroid) {
  Record-Step 'android-build' {
    $taskHome = Join-Path $projectRoot '.tooling/android-user'
    New-Item -ItemType Directory -Force -Path $taskHome | Out-Null
    $env:ANDROID_USER_HOME = $taskHome
    $env:ANDROID_EMULATOR_HOME = $taskHome
    $env:JAVA_TOOL_OPTIONS = "-Duser.home=$taskHome"
    $env:GRADLE_USER_HOME = Join-Path $projectRoot '.tooling/gradle'
    $env:APPDATA = Join-Path $projectRoot '.tooling/appdata'
    $env:LOCALAPPDATA = Join-Path $projectRoot '.tooling/localappdata'
    $env:PUB_CACHE = Join-Path $projectRoot '.tooling/pub-cache'
    $defines = @('ALLOW_LOCAL_API=true','VIFARM_API_URL=http://10.0.2.2:8081','QA_MEDIA_API_URL=http://10.0.2.2:8081') | ForEach-Object { [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($_)) }
    $args = @('--offline','--no-daemon','assembleDebug','-Ptarget=lib/main.dart',"-Pdart-defines=$($defines -join ',')")
    Push-Location 'apps/mobile-flutter/android'
    try {
      $stdoutPath = Join-Path $logRoot "$stamp-android-build.stdout.log"
      $stderrPath = Join-Path $logRoot "$stamp-android-build.stderr.log"
      $gradle = Join-Path (Get-Location) 'gradlew.bat'
      $process = Start-Process -FilePath $gradle -ArgumentList $args -WorkingDirectory (Get-Location) -WindowStyle Hidden -PassThru -RedirectStandardOutput $stdoutPath -RedirectStandardError $stderrPath
      $process.WaitForExit()
      if (Test-Path -LiteralPath $stdoutPath) { Get-Content -LiteralPath $stdoutPath }
      if (Test-Path -LiteralPath $stderrPath) { Get-Content -LiteralPath $stderrPath }
      if ($process.ExitCode -ne 0) { throw "Gradle exited $($process.ExitCode)" }
    } finally { Pop-Location }
  }
}

$results | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $summaryPath -Encoding utf8
Write-Output "SUMMARY $summaryPath"
if (($results.Values | Where-Object { $_.status -eq 'FAIL' -or $_.status -eq 'BLOCKED' }).Count -gt 0) { exit 2 }

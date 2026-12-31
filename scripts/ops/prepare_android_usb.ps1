param([string]$DeviceId, [switch]$HostOnly, [switch]$RequireLatestApi)

# Host preflight only: no install, build, service restart or business writes.
$ErrorActionPreference = 'Stop'
$workspace = (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
$flutterRoot = Join-Path $workspace '.tooling\flutter'
$adb = Join-Path $env:LOCALAPPDATA 'Android\sdk\platform-tools\adb.exe'
$configPath = Join-Path $workspace 'apps\mobile-flutter\config\local-android-usb.json'
if (!(Test-Path -LiteralPath $adb)) { throw "Android SDK adb not found: $adb" }
if (!(Test-Path -LiteralPath (Join-Path $flutterRoot 'bin\flutter.bat'))) { throw 'Workspace Flutter SDK not found.' }
$config = Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json
[xml]$runConfiguration = Get-Content -LiteralPath (Join-Path $workspace 'apps\mobile-flutter\.run\ViFarm Android USB.run.xml') -Raw
$runArgs = ($runConfiguration.component.configuration.option | Where-Object name -eq 'additionalArgs').value
if ($runArgs -notmatch '(?:^|\s)--dart-define-from-file=config/local-android-usb.json(?:\s|$)') {
    throw 'ViFarm Android USB is missing the reviewed Dart define file.'
}
if ($config.VIFARM_API_URL -ne 'http://127.0.0.1:8081' -or
    "$($config.ALLOW_LOCAL_API)" -ne 'true' -or
    "$($config.USE_FIREBASE_EMULATORS)" -ne 'false') {
    throw 'USB Debug configuration differs from the reviewed configuration.'
}
$api = 'http://127.0.0.1:8081'
$health = Invoke-RestMethod "$api/health" -TimeoutSec 10
$ready = Invoke-RestMethod "$api/ready" -TimeoutSec 15
$revisionFile = Join-Path $workspace 'services\application-api\src/runtime.cjs'
$revision = & node -e 'process.stdout.write(require(process.argv[1]).revision())' $revisionFile
if ($LASTEXITCODE -ne 0) { throw 'Cannot calculate current API source revision.' }
if ($health.ok -ne $true -or $ready.ready -ne $true -or
    $health.service -ne 'vifarm-application-api' -or
    $health.contractVersion -ne 1 -or
    $health.projectId -ne 'mytiktokclone-f9789' -or
    $health.outboxEnabled -ne $false -or
    !$health.runtimeId -or
    $health.capabilities.atomicStoreDraft -ne $true -or
    $health.capabilities.quoteActionPreimages -ne $true) {
    throw 'API readiness, revision, identity or Outbox gate failed. No ADB mapping changed.'
}
if ($health.sourceRevision -ne $revision) {
    # This exact previously verified runtime supports the unchanged checkout V1
    # contract. Do not restart it merely to prepare USB transport for the P0 fix.
    $verifiedCheckoutV1 = 'b743f32bcdc432e4219f3a0dd43ca3fcf8ed8ece2381887b0820400dacea5000'
    if ($RequireLatestApi -or $health.sourceRevision -ne $verifiedCheckoutV1) {
        throw 'API source differs from the current source and is not the verified checkout V1 runtime. No service or mapping changed.'
    }
    Write-Warning 'Using verified checkout V1 runtime. New method-specific shipping source is NOT active; keep ENABLE_METHOD_SHIPPING_V2 off.'
}
if ("$($config.ENABLE_METHOD_SHIPPING_V2)" -eq 'true' -and
    $health.capabilities.methodShippingScopes -ne $true) {
    throw 'USB configuration enables shipping V2 but the API does not support it. No mapping changed.'
}
if ($HostOnly) {
    Write-Host "ANDROID_USB_HOST_READY source=$($health.sourceRevision) runtime=$($health.runtimeId)"
    Write-Host 'Host/config only. Device authorization, ADB reverse and phone HTTP reachability are NOT verified.'
    return
}
$lines = & $adb devices -l
if ($LASTEXITCODE -ne 0) { throw 'ADB failed. Run in a normal host PowerShell and accept the phone USB debugging prompt.' }
$connected = @($lines | Where-Object { $_ -match '^\S+\s+device(?:\s|$)' } | ForEach-Object { ($_ -split '\s+')[0] } | Where-Object { $_ -notmatch '^emulator-' -and $_ -notmatch ':' })
if ($DeviceId) {
    if ($DeviceId -notin $connected) { throw 'Requested physical USB device is not connected and authorized.' }
} elseif ($connected.Count -eq 1) {
    $DeviceId = $connected[0]
} else {
    $lines | Write-Host
    throw 'Connect/authorize one USB phone, or pass -DeviceId from adb devices -l.'
}
$existing = & $adb -s $DeviceId reverse --list
if ($LASTEXITCODE -ne 0) { throw 'Cannot inspect device reverse mappings.' }
$mapping = @($existing | Where-Object { $_ -match '(?:^|\s)tcp:8081\s+' })
if ($mapping.Count -gt 0 -and @($mapping | Where-Object { $_ -notmatch '(?:^|\s)tcp:8081\s+tcp:8081\s*$' }).Count -gt 0) {
    throw 'Port 8081 already has a different reverse mapping. No mapping changed.'
}
if ($mapping.Count -eq 0) {
    & $adb -s $DeviceId reverse --no-rebind tcp:8081 tcp:8081
    if ($LASTEXITCODE -ne 0) { throw 'ADB reverse failed.' }
}
$verified = & $adb -s $DeviceId reverse --list
if ($LASTEXITCODE -ne 0 -or !($verified -match '(?:^|\s)tcp:8081\s+tcp:8081\s*$')) { throw 'ADB reverse verification failed.' }
Write-Host "ANDROID_USB_READY device=$DeviceId"
Write-Host "API source=$($health.sourceRevision) runtime=$($health.runtimeId) Outbox=OFF"
Write-Host "Flutter SDK: $flutterRoot"
Write-Host 'Open apps/mobile-flutter in Android Studio; choose ViFarm Android USB and this phone; Run Debug.'
Write-Host 'Use Stop then Run (not Hot Reload). Console must show [ViFarm API] endpoint=http://127.0.0.1:8081 debug=true localHttp=true.'
Write-Host 'Re-run this script after reconnecting/rebooting the phone. Open http://127.0.0.1:8081/health in the PHONE browser to verify USB transport.'
Write-Host 'Device login, HTTP reachability, media and business workflows still require on-device verification.'

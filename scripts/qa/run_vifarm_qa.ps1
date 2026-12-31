param(
  [ValidateSet('Emulators','Api','Flutter','Admin','Acceptance','BuildFlutter','BuildAdmin','Browser','Delivery','StorageEmulator','PrivateAcceptance','MediaAcceptance')][string]$Action='Emulators',
  [int]$CdpPort=0
)
$ErrorActionPreference='Stop'
$qaRoot=(Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
Push-Location $qaRoot
try {
  $env:XDG_CONFIG_HOME=Join-Path $qaRoot '.tooling/firebase-config'
  $env:FIREBASE_CLI_DISABLE_UPDATE_CHECK='true'
  $env:CI='true'
  foreach($key in @('GOOGLE_APPLICATION_CREDENTIALS','VF_FIREBASE_CREDENTIALS','VIFARM_STORE_DOCUMENT_BUCKET')){
    if([Environment]::GetEnvironmentVariable($key)){throw "Start a fresh QA shell without $key. No credential override is accepted."}
  }
  $env:GCLOUD_PROJECT='demo-vifarm-recovery'
  $env:FIRESTORE_EMULATOR_HOST='127.0.0.1:8187'
  $env:FIREBASE_AUTH_EMULATOR_HOST='127.0.0.1:9097'
  $env:FIREBASE_DATABASE_EMULATOR_HOST='127.0.0.1:9007'
  $env:VIFARM_OUTBOX_ENABLED='false'
  if($Action -eq 'StorageEmulator') {
    # Add storage independently; do not restart the existing three emulators.
    $storageConfig=Join-Path $qaRoot '.tooling/qa-environment/storage-emulator.json'
    @{storage=@{rules=(Join-Path $qaRoot 'firebase/storage.rules')};emulators=@{storage=@{host='127.0.0.1';port=9197};hub=@{host='127.0.0.1';port=4418};logging=@{host='127.0.0.1';port=4518};ui=@{enabled=$false};singleProjectMode=$true}} | ConvertTo-Json -Depth 6 | Set-Content -Encoding utf8 $storageConfig
    & firebase.cmd emulators:start --project demo-vifarm-recovery --only storage --config $storageConfig --non-interactive
  } elseif($Action -eq 'Emulators') {
    & firebase.cmd emulators:start --project demo-vifarm-recovery --only auth,firestore,database,storage --non-interactive
  } elseif($Action -eq 'Api') {
    # Fail at runtime if storage is absent; never fall through to a live bucket.
    $env:FIREBASE_STORAGE_EMULATOR_HOST='127.0.0.1:9197'
    & node services/application-api/test/qa-environment.cjs
  } else {
    $state=Get-Content .tooling/qa-environment/runtime.json -Raw | ConvertFrom-Json
    $api=[Uri]$state.apiBase
    if($api.Scheme -ne 'http' -or $api.Host -ne '127.0.0.1' -or $api.Port -eq 8081){throw 'Invalid isolated QA API address.'}
    $health=Invoke-RestMethod "$($state.apiBase)/health" -TimeoutSec 4
    $revision=(& node services/application-api/src/runtime.cjs --revision | Out-String).Trim()
    if(-not $health.qaOnly -or $health.projectId -ne $env:GCLOUD_PROJECT -or $health.outboxEnabled -or $health.runtimeId -ne $state.runtimeId -or $health.sourceRevision -ne $revision){throw 'QA identity/revision mismatch.'}
    if($Action -eq 'Acceptance') { & node services/application-api/test/qa-acceptance.cjs }
    elseif($Action -eq 'Delivery') { & node services/application-api/test/qa-delivery.cjs }
    elseif($Action -eq 'MediaAcceptance') {
      if($CdpPort -lt 1024 -or $CdpPort -gt 65535){throw 'Specify the verified Chrome CDP port.'}
      $env:VIFARM_QA_CDP_PORT=[string]$CdpPort
      & node services/application-api/test/qa-media-acceptance.cjs
    }
    elseif($Action -eq 'PrivateAcceptance') {
      $env:FIREBASE_STORAGE_EMULATOR_HOST='127.0.0.1:9197'
      & node services/application-api/test/store-registration-emulator.cjs
    }
    elseif($Action -eq 'Browser') {
      if($CdpPort -lt 1024 -or $CdpPort -gt 65535){throw 'Specify the verified Chrome CDP port with -CdpPort; no browser is started or stopped automatically.'}
      $env:VIFARM_QA_CDP_PORT=[string]$CdpPort
      & node scripts/qa/qa_isolated_browser.cjs
    }
    elseif($Action -in @('Flutter','BuildFlutter')) {
      $env:APPDATA=Join-Path $qaRoot '.tooling/appdata'
      $env:LOCALAPPDATA=Join-Path $qaRoot '.tooling/localappdata'
      $env:PUB_CACHE=Join-Path $qaRoot '.tooling/pub-cache'
      if($Action -eq 'Flutter') {
        & powershell -NoProfile -ExecutionPolicy Bypass -File .tooling/development/run_vifarm_emulator.ps1 -Target chrome -UseEmulators -ApiUrl $state.apiBase
      } else {
        Push-Location apps/mobile-flutter
        try {
          & "$qaRoot/.tooling/flutter/bin/flutter.bat" build web --no-pub --target lib/main.dart --output build/isolated-qa --no-web-resources-cdn --dart-define=USE_FIREBASE_EMULATORS=true --dart-define=ALLOW_LOCAL_API=true "--dart-define=VIFARM_API_URL=$($state.apiBase)" "--dart-define=QA_MEDIA_API_URL=$($state.apiBase)" --dart-define=QA_MEDIA_DELIVERY_ORIGIN=https://media.vifarm-qa.test
        } finally { Pop-Location }
        if($LASTEXITCODE -ne 0){throw 'Flutter QA build failed.'}
        & node scripts/qa/qa-client-manifest.cjs flutter $state.apiBase
      }
    } elseif($Action -in @('Admin','BuildAdmin')) {
      # Process variables take precedence over .env.local; never modify live config.
      $env:VITE_USE_FIREBASE_EMULATORS='true'
      $env:VITE_FIREBASE_PROJECT_ID=$env:GCLOUD_PROJECT
      $env:VITE_FIREBASE_API_KEY='demo-emulator-key'
      $env:VITE_FIREBASE_AUTH_DOMAIN='localhost'
      $env:VITE_FIREBASE_DATABASE_URL='http://127.0.0.1:9007/?ns=demo-vifarm-recovery-default-rtdb'
      $env:VITE_FIREBASE_STORAGE_BUCKET='demo-vifarm-recovery.appspot.com'
      $env:VITE_FIREBASE_APP_ID='1:1234567890:web:vifarm-qa'
      $env:VITE_FIREBASE_MESSAGING_SENDER_ID='1234567890'
      $env:VITE_FIREBASE_MEASUREMENT_ID=''
      $env:VITE_VIFARM_API_URL=$state.apiBase
      if($Action -eq 'Admin') {
        & npm.cmd --prefix apps/admin-web run dev -- --mode qa --host 127.0.0.1
      } else {
        & npm.cmd --prefix apps/admin-web run build -- --mode qa --outDir dist-isolated-qa
        if($LASTEXITCODE -ne 0){throw 'Admin QA build failed.'}
        & node scripts/qa/qa-client-manifest.cjs admin $state.apiBase
      }
    }
  }
  if($LASTEXITCODE -ne 0){throw "QA $Action exited with $LASTEXITCODE"}
} finally { Pop-Location }

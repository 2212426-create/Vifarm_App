param(
    [string]$ProjectId = "mytiktokclone-f9789",
    [string]$StorageBucket = "mytiktokclone-f9789.firebasestorage.app",
    [switch]$RunDoctor
)

$ErrorActionPreference = "Stop"

$RepoRoot = (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
$ServiceDir = Join-Path $RepoRoot "services\video-fingerprint"
$RuntimeDir = Join-Path $ServiceDir "runtime"
$PidFile = Join-Path $RuntimeDir "firebase_worker_pid.json"
$StatusFile = Join-Path $RuntimeDir "firebase_worker_status.json"
$ModelDir = if ($env:VF_MODEL_DIR) { $env:VF_MODEL_DIR } else { Join-Path $RepoRoot ".tooling\research-models" }
$WeightsPath = Join-Path $ModelDir "checkpoints\dinov2_vits14_pretrain.pth"
$ExpectedWeightsSha = "b938bf1bc15cd2ec0feacfe3a1bb553fe8ea9ca46a7e1d8d00217f29aef60cd9"

Write-Host "=== ViFarm Firebase Copyright Worker Health Check ===" -ForegroundColor Cyan

# 1. Credentials
$AdcPath = Join-Path $env:APPDATA "gcloud\application_default_credentials.json"
$CredsEnv = if ($env:VF_FIREBASE_CREDENTIALS) { $env:VF_FIREBASE_CREDENTIALS } else { $env:GOOGLE_APPLICATION_CREDENTIALS }
if ($CredsEnv -and (Test-Path $CredsEnv)) {
    Write-Host "[OK] Credentials       : Service Account ($CredsEnv)" -ForegroundColor Green
} elseif (Test-Path $AdcPath) {
    Write-Host "[OK] Credentials       : Google Cloud ADC ($AdcPath)" -ForegroundColor Green
} else {
    Write-Host "[FAIL] Credentials     : Missing (run gcloud auth application-default login)" -ForegroundColor Red
}

# 2. Model weights
if (Test-Path $WeightsPath) {
    $sha = (Get-FileHash -Path $WeightsPath -Algorithm SHA256).Hash.ToLower()
    if ($sha -eq $ExpectedWeightsSha) {
        Write-Host "[OK] DINOv2 Weights    : Verified ($sha)" -ForegroundColor Green
    } else {
        Write-Host "[FAIL] DINOv2 Weights  : SHA-256 mismatch ($sha)" -ForegroundColor Red
    }
} else {
    Write-Host "[FAIL] DINOv2 Weights  : Missing at $WeightsPath" -ForegroundColor Red
}

# 3. Running process & status file
$running = $false
if (Test-Path $PidFile) {
    $meta = Get-Content $PidFile -Raw | ConvertFrom-Json
    $pinfo = Get-CimInstance Win32_Process -Filter "ProcessId=$([int]$meta.pid)" -ErrorAction SilentlyContinue
    if ($pinfo -and ([string]$pinfo.CommandLine -like "*firebase-worker*")) {
        $running = $true
        Write-Host "[OK] Worker Process    : RUNNING (PID=$($meta.pid), started=$($meta.startedAt))" -ForegroundColor Green
    } else {
        Write-Host "[WARN] Worker Process  : NOT RUNNING (stale PID $($meta.pid))" -ForegroundColor Yellow
    }
} else {
    Write-Host "[WARN] Worker Process  : STOPPED (no PID file)" -ForegroundColor Yellow
}

if (Test-Path $StatusFile) {
    $st = Get-Content $StatusFile -Raw | ConvertFrom-Json
    Write-Host "     Status            : $($st.status) | Project=$($st.projectId) | Auth=$($st.credentialMode)"
    Write-Host "     Index             : Gallery=$($st.galleryCount) | DynamicProtected=$($st.dynamicProtectedCount)"
    Write-Host "     Last Heartbeat    : $($st.updatedAtIso)"
    if ($st.lastError) {
        Write-Host "     Last Error        : $($st.lastError)" -ForegroundColor Yellow
    }
}

if ($RunDoctor) {
    $py = if ($env:VIFARM_PYTHON -and (Test-Path $env:VIFARM_PYTHON)) { $env:VIFARM_PYTHON } elseif (Test-Path (Join-Path $RepoRoot ".tooling\research-venv\Scripts\python.exe")) { Join-Path $RepoRoot ".tooling\research-venv\Scripts\python.exe" } else { throw 'Set VIFARM_PYTHON to a Python environment containing the worker dependencies.' }
    Write-Host "`nRunning live Firestore connectivity check..." -ForegroundColor Cyan
    $env:VF_MODEL_DIR=$ModelDir
    & $py (Join-Path $ServiceDir "video_fingerprint_worker.py") --runtime-dir $RuntimeDir firebase-doctor --project-id $ProjectId --storage-bucket $StorageBucket --model-dir $ModelDir
}

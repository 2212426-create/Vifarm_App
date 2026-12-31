param(
    [string]$ProjectId = "mytiktokclone-f9789",
    [string]$StorageBucket = "mytiktokclone-f9789.firebasestorage.app",
    [string]$CredentialsPath = "",
    [int]$WaitReadySeconds = 60
)

$ErrorActionPreference = "Stop"

$RepoRoot = (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
$ServiceDir = Join-Path $RepoRoot "services\video-fingerprint"
$RuntimeDir = Join-Path $ServiceDir "runtime"
$LogDir = Join-Path $RuntimeDir "logs"
$PidFile = Join-Path $RuntimeDir "firebase_worker_pid.json"
$StatusFile = Join-Path $RuntimeDir "firebase_worker_status.json"
$ExpectedWeightsSha = "b938bf1bc15cd2ec0feacfe3a1bb553fe8ea9ca46a7e1d8d00217f29aef60cd9"
$ModelDir = if ($env:VF_MODEL_DIR) { $env:VF_MODEL_DIR } else { Join-Path $RepoRoot ".tooling\research-models" }
$WeightsPath = Join-Path $ModelDir "checkpoints\dinov2_vits14_pretrain.pth"

function Resolve-PythonExe {
    $candidates = @(
        $env:VIFARM_PYTHON,
        (Join-Path $ServiceDir ".venv\Scripts\python.exe"),
        (Get-Command python -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source)
    )
    foreach ($cand in $candidates) {
        if ($cand -and (Test-Path $cand)) {
            $prevEap = $ErrorActionPreference
            $ErrorActionPreference = "Continue"
            & $cand -c "import torch, cv2, numpy, PIL, firebase_admin, requests" 2>$null
            $code = $LASTEXITCODE
            $ErrorActionPreference = $prevEap
            if ($code -eq 0) {
                return $cand
            }
        }
    }
    throw "No Python environment with torch/cv2/numpy/PIL/firebase_admin/requests found. Set `$env:VIFARM_PYTHON."
}

function Get-ProcInfo([int]$ProcessId) {
    if ($ProcessId -le 0) { return $null }
    try {
        return Get-CimInstance Win32_Process -Filter "ProcessId=$ProcessId" -ErrorAction SilentlyContinue
    } catch {
        return $null
    }
}

$RuntimeDir | ForEach-Object { New-Item -ItemType Directory -Force -Path $_ | Out-Null }
$LogDir | ForEach-Object { New-Item -ItemType Directory -Force -Path $_ | Out-Null }

Write-Host "=== ViFarm Firebase Copyright Worker Startup ===" -ForegroundColor Cyan
Write-Host "Target Project : $ProjectId"

# 1. Check credentials (Service Account or ADC)
$ResolvedCreds = $CredentialsPath
if (-not $ResolvedCreds) { $ResolvedCreds = $env:VF_FIREBASE_CREDENTIALS }
if (-not $ResolvedCreds) { $ResolvedCreds = $env:GOOGLE_APPLICATION_CREDENTIALS }

$AdcPath = Join-Path $env:APPDATA "gcloud\application_default_credentials.json"
if ($ResolvedCreds) {
    if (-not (Test-Path $ResolvedCreds)) {
        throw "Credentials file not found: $ResolvedCreds"
    }
    Write-Host "Credentials    : Service Account ($ResolvedCreds)" -ForegroundColor Green
} elseif (Test-Path $AdcPath) {
    Write-Host "Credentials    : Google Cloud ADC ($AdcPath)" -ForegroundColor Green
} else {
    throw "No Firebase credentials found. Run 'gcloud auth application-default login' or set GOOGLE_APPLICATION_CREDENTIALS."
}

# 2. Check DINOv2 weights SHA-256
if (-not (Test-Path $WeightsPath)) {
    throw "DINOv2 weights missing at: $WeightsPath"
}
$actualSha = (Get-FileHash -Path $WeightsPath -Algorithm SHA256).Hash.ToLower()
if ($actualSha -ne $ExpectedWeightsSha) {
    throw "DINOv2 weights SHA-256 mismatch! Expected $ExpectedWeightsSha, got $actualSha"
}
Write-Host "DINOv2 Weights : VERIFIED ($actualSha)" -ForegroundColor Green

# 3. Check Python + firebase-doctor
$PythonExe = Resolve-PythonExe
Write-Host "Python Venv    : $PythonExe" -ForegroundColor Green

if (Test-Path $PidFile) {
    try {
        $old = Get-Content $PidFile -Raw | ConvertFrom-Json
        $pinfo = Get-ProcInfo -ProcessId ([int]$old.pid)
        if ($pinfo -and ([string]$pinfo.CommandLine -like "*firebase-worker*")) {
            Write-Host "Firebase Worker is already running (PID=$($old.pid)). Use check_firebase_worker.ps1 or stop_firebase_worker.ps1." -ForegroundColor Yellow
            exit 0
        }
    } catch {}
    Remove-Item $PidFile -Force -ErrorAction SilentlyContinue
}

Write-Host "Running firebase-doctor (verifying Firestore, Gallery v1.0 & model)..." -ForegroundColor Cyan
$docArgs = @(
    (Join-Path $ServiceDir "video_fingerprint_worker.py"),
    "--runtime-dir", $RuntimeDir,
    "firebase-doctor",
    "--project-id", $ProjectId,
        "--storage-bucket", $StorageBucket, "--model-dir", $ModelDir
)
if ($ResolvedCreds) {
    $docArgs += @("--credentials", $ResolvedCreds)
}
$prevEap = $ErrorActionPreference
$ErrorActionPreference = "Continue"
$docOutput = & $PythonExe @docArgs 2>&1
$docCode = $LASTEXITCODE
$ErrorActionPreference = $prevEap
if ($docCode -ne 0) {
    Write-Host $docOutput -ForegroundColor Red
    throw "firebase-doctor failed! Fix the issue above before starting the worker."
}
Write-Host "firebase-doctor: PASS" -ForegroundColor Green

# 4. Launch firebase-worker daemon
$stdoutLog = Join-Path $LogDir "firebase_worker.stdout.log"
$stderrLog = Join-Path $LogDir "firebase_worker.stderr.log"
$wrkArgs = @(
    (Join-Path $ServiceDir "video_fingerprint_worker.py"),
    "--runtime-dir", $RuntimeDir,
    "firebase-worker",
    "--project-id", $ProjectId,
    "--storage-bucket", $StorageBucket, "--model-dir", $ModelDir
)
if ($ResolvedCreds) {
    $wrkArgs += @("--credentials", $ResolvedCreds)
}

$startEpoch = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() - 1.0
$proc = Start-Process -FilePath $PythonExe -ArgumentList $wrkArgs -WorkingDirectory $ServiceDir -RedirectStandardOutput $stdoutLog -RedirectStandardError $stderrLog -WindowStyle Hidden -PassThru
Start-Sleep -Milliseconds 700
$pinfo = Get-ProcInfo -ProcessId $proc.Id
$creationIso = if ($pinfo -and $pinfo.CreationDate) { $pinfo.CreationDate.ToUniversalTime().ToString("o") } else { "" }

# 5. Wait for readiness (supports uv Python trampoline where child PID != launcher PID)
$deadline = (Get-Date).AddSeconds($WaitReadySeconds)
$ready = $false
$realPid = $proc.Id
while ((Get-Date) -lt $deadline) {
    if ($proc.HasExited) {
        Write-Host (Get-Content $stderrLog -Raw -ErrorAction SilentlyContinue) -ForegroundColor Red
        throw "Firebase Worker exited prematurely with code $($proc.ExitCode)."
    }
    if (Test-Path $StatusFile) {
        try {
            $st = Get-Content $StatusFile -Raw | ConvertFrom-Json
            if ($st.status -eq "ready" -and $st.modelVerified -eq $true -and ([double]$st.updatedAtEpoch -ge $startEpoch)) {
                $candPid = [int]$st.pid
                $candInfo = Get-ProcInfo -ProcessId $candPid
                if ($candInfo -and ([string]$candInfo.CommandLine -like "*firebase-worker*")) {
                    $realPid = $candPid
                    $pinfo = $candInfo
                    $creationIso = if ($candInfo.CreationDate) { $candInfo.CreationDate.ToUniversalTime().ToString("o") } else { "" }
                    $ready = $true
                    break
                }
            }
        } catch {}
    }
    Start-Sleep -Milliseconds 600
}

if (-not $ready) {
    Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue
    throw "Timed out waiting for Firebase Worker readiness after ${WaitReadySeconds}s. Check $stderrLog"
}

@{
    pid = $realPid
    launcherPid = $proc.Id
    creationDate = $creationIso
    projectId = $ProjectId
    startedAt = (Get-Date).ToUniversalTime().ToString("o")
} | ConvertTo-Json | Set-Content -Path $PidFile -Encoding UTF8

$finalStatus = Get-Content $StatusFile -Raw | ConvertFrom-Json
Write-Host ""
Write-Host "FIREBASE WORKER READY!" -ForegroundColor Green
Write-Host "  PID              : $($finalStatus.pid)"
Write-Host "  Project ID       : $($finalStatus.projectId)"
Write-Host "  Auth Mode        : $($finalStatus.credentialMode)"
Write-Host "  Storage Bucket   : $(if ($finalStatus.storageAvailable) { $StorageBucket } else { 'Firestore+Cloudinary fallback (Storage API disabled on Spark)' })"
Write-Host "  Gallery v1.0     : $($finalStatus.galleryCount) sources"
Write-Host "  Dynamic Protected: $($finalStatus.dynamicProtectedCount) sources"
Write-Host "  Logs             : $stdoutLog"

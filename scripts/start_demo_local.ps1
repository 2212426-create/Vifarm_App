param(
    [ValidateSet("start", "stop", "status", "doctor")]
    [string]$Action = "start",
    [int]$CoordinatorPort = 8010,
    [int]$AdminPort = 3000,
    [string]$CoordinatorBindHost = "0.0.0.0"
)

$ErrorActionPreference = "Stop"

$RepoRoot = Split-Path -Parent $PSScriptRoot
$ServiceDir = Join-Path $RepoRoot "services\video-fingerprint"
$AdminDir = Join-Path $RepoRoot "apps\admin-web"
$RuntimeDir = Join-Path $ServiceDir "runtime"
$LogDir = Join-Path $RuntimeDir "logs"
$PidFile = Join-Path $RuntimeDir "demo_pids.json"
$FlutterExe = "D:\Tools\flutter\bin\flutter.bat"
$WorkerSecret = if ($env:VF_WORKER_SECRET) { $env:VF_WORKER_SECRET } else { "vf-local-worker-secret" }

function Resolve-PythonExe {
    $candidates = @(
        $env:VIFARM_PYTHON,
        (Join-Path $ServiceDir ".venv\Scripts\python.exe"),
        "D:\ViFarm-Research\VF-AI-001\.venv\Scripts\python.exe",
        (Get-Command python -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source)
    )
    foreach ($cand in $candidates) {
        if ($cand -and (Test-Path $cand)) {
            try {
                & $cand -c "import torch, cv2, numpy, PIL" 2>$null
                if ($LASTEXITCODE -eq 0) {
                    return $cand
                }
            } catch {}
        }
    }
    throw "No Python environment with torch/cv2/numpy found. Set `$env:VIFARM_PYTHON to your venv python.exe."
}

$PythonExe = Resolve-PythonExe
New-Item -ItemType Directory -Force -Path $RuntimeDir, $LogDir | Out-Null

function Get-ListenerPid([int]$Port) {
    $conn = Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($conn) { return $conn.OwningProcess }
    return $null
}

function Stop-DemoServices {
    Write-Host "[ViFarm Demo] Stopping Local Demo services..." -ForegroundColor Cyan
    if (Test-Path $PidFile) {
        try {
            $pids = Get-Content $PidFile -Raw | ConvertFrom-Json
            foreach ($prop in @("coordinatorPid", "workerPid", "adminWebPid")) {
                $pidVal = $pids.$prop
                if ($pidVal -and (Get-Process -Id $pidVal -ErrorAction SilentlyContinue)) {
                    Stop-Process -Id $pidVal -Force -ErrorAction SilentlyContinue
                    Write-Host "  Stopped $prop ($pidVal)"
                }
            }
        } catch {
            Write-Warning "Could not parse $PidFile : $_"
        }
        Remove-Item $PidFile -Force -ErrorAction SilentlyContinue
    }

    foreach ($p in @($CoordinatorPort, $AdminPort)) {
        $existingPid = Get-ListenerPid -Port $p
        if ($existingPid) {
            Stop-Process -Id $existingPid -Force -ErrorAction SilentlyContinue
            Write-Host "  Freed port $p (PID $existingPid)"
        }
    }
}

function Show-DemoStatus {
    Write-Host "=== ViFarm Local Demo Status ===" -ForegroundColor Cyan
    try {
        $health = Invoke-RestMethod -Uri "http://127.0.0.1:$CoordinatorPort/health" -TimeoutSec 4
        Write-Host ("Coordinator : UP  (http://127.0.0.1:{0}, mode={1}, weightsVerified={2}, activeIndex={3}, dynamicIndex={4})" -f `
            $CoordinatorPort, $health.mode, $health.weightsVerified, $health.activeIndexVersion, $health.dynamicIndexVersion) -ForegroundColor Green
    } catch {
        Write-Host ("Coordinator : DOWN (http://127.0.0.1:{0})" -f $CoordinatorPort) -ForegroundColor Red
    }

    $adminPid = Get-ListenerPid -Port $AdminPort
    if ($adminPid) {
        Write-Host ("Admin Web   : UP   (http://127.0.0.1:{0}, PID={1})" -f $AdminPort, $adminPid) -ForegroundColor Green
    } else {
        Write-Host ("Admin Web   : DOWN (http://127.0.0.1:{0})" -f $AdminPort) -ForegroundColor Red
    }

    if (Test-Path $PidFile) {
        $pids = Get-Content $PidFile -Raw | ConvertFrom-Json
        $wAlive = $pids.workerPid -and (Get-Process -Id $pids.workerPid -ErrorAction SilentlyContinue)
        Write-Host ("Worker      : {0} (PID={1})" -f $(if ($wAlive) { "UP" } else { "DOWN" }), $pids.workerPid) -ForegroundColor $(if ($wAlive) { "Green" } else { "Red" })
    } else {
        Write-Host "Worker      : UNKNOWN (no demo_pids.json)" -ForegroundColor Yellow
    }
}

function Invoke-Doctor {
    Write-Host "=== ViFarm Local Demo Environment Check ===" -ForegroundColor Cyan
    Write-Host "Python Exe  : $PythonExe" -ForegroundColor Green
    & $PythonExe -c "import torch, cv2, numpy, PIL; print('Python stack OK: torch=', torch.__version__, 'cv2=', cv2.__version__)"
    if (Test-Path $FlutterExe) {
        Write-Host "Flutter SDK : $FlutterExe" -ForegroundColor Green
    } else {
        Write-Warning "Flutter SDK not found at $FlutterExe"
    }
    $dbPath = Join-Path $RuntimeDir "coordinator.db"
    if (Test-Path $dbPath) {
        $pyCheck = "import sqlite3; c=sqlite3.connect(r'$dbPath'); print('DB gallery rows:', c.execute('SELECT COUNT(*) FROM gallery_index WHERE status=?', ('active',)).fetchone()[0]); print('DB dynamic rows:', c.execute('SELECT COUNT(*) FROM dynamic_protected_sources WHERE status=?', ('active',)).fetchone()[0])"
        & $PythonExe -c $pyCheck
    } else {
        Write-Warning "coordinator.db not initialized yet."
    }
    if (-not (Test-Path (Join-Path $AdminDir "node_modules"))) {
        Write-Warning "apps/admin-web/node_modules missing. Run npm install in apps/admin-web."
    } else {
        Write-Host "Admin Web node_modules OK" -ForegroundColor Green
    }
}

if ($Action -eq "stop") {
    Stop-DemoServices
    exit 0
}
if ($Action -eq "status") {
    Show-DemoStatus
    exit 0
}
if ($Action -eq "doctor") {
    Invoke-Doctor
    exit 0
}

# Start cleanly
Stop-DemoServices

$env:VF_WORKER_SECRET = $WorkerSecret

Write-Host "[1/3] Starting Copyright Coordinator on http://${CoordinatorBindHost}:$CoordinatorPort ..." -ForegroundColor Cyan
$coordOut = Join-Path $LogDir "coordinator.out.log"
$coordErr = Join-Path $LogDir "coordinator.err.log"
$coordProc = Start-Process -FilePath $PythonExe `
    -ArgumentList "video_fingerprint_worker.py", "--runtime-dir", $RuntimeDir, "serve", "--host", $CoordinatorBindHost, "--port", "$CoordinatorPort" `
    -WorkingDirectory $ServiceDir `
    -RedirectStandardOutput $coordOut `
    -RedirectStandardError $coordErr `
    -PassThru -WindowStyle Hidden

$ready = $false
for ($i = 0; $i -lt 30; $i++) {
    Start-Sleep -Milliseconds 500
    try {
        $null = Invoke-RestMethod -Uri "http://127.0.0.1:$CoordinatorPort/health" -TimeoutSec 2
        $ready = $true
        break
    } catch {}
}
if (-not $ready) {
    Write-Error "Coordinator failed to start. Check $coordErr"
}

Write-Host "[2/3] Starting Copyright Worker (SHA-256 + pHash + DINOv2)..." -ForegroundColor Cyan
$workerOut = Join-Path $LogDir "worker.out.log"
$workerErr = Join-Path $LogDir "worker.err.log"
$workerProc = Start-Process -FilePath $PythonExe `
    -ArgumentList "video_fingerprint_worker.py", "--runtime-dir", $RuntimeDir, "worker" `
    -WorkingDirectory $ServiceDir `
    -RedirectStandardOutput $workerOut `
    -RedirectStandardError $workerErr `
    -PassThru -WindowStyle Hidden

Write-Host "[3/3] Starting Admin Web on http://127.0.0.1:$AdminPort ..." -ForegroundColor Cyan
$adminOut = Join-Path $LogDir "admin_web.out.log"
$adminErr = Join-Path $LogDir "admin_web.err.log"
$adminCmd = if (Test-Path (Join-Path $AdminDir "dist\index.html")) {
    "npm.cmd run preview -- --host 127.0.0.1 --port $AdminPort"
} else {
    "npm.cmd run dev -- --host 127.0.0.1 --port $AdminPort"
}
$adminProc = Start-Process -FilePath "cmd.exe" `
    -ArgumentList "/c", $adminCmd `
    -WorkingDirectory $AdminDir `
    -RedirectStandardOutput $adminOut `
    -RedirectStandardError $adminErr `
    -PassThru -WindowStyle Hidden

Start-Sleep -Seconds 2

$pidPayload = @{
    coordinatorPid = $coordProc.Id
    workerPid      = $workerProc.Id
    adminWebPid    = $adminProc.Id
    pythonExe      = $PythonExe
    startedAt      = (Get-Date).ToString("o")
} | ConvertTo-Json
Set-Content -Path $PidFile -Value $pidPayload -Encoding UTF8

Show-DemoStatus
Write-Host ""
Write-Host "=== Tai khoan Local Demo ===" -ForegroundColor Yellow
Write-Host "  Admin / Moderator : admin_demo / vf_admin_pass_1  (hoac mod_demo / vf_mod_pass_1)"
Write-Host "  Creator A (Goc)   : creator_a  / vf_demo_pass_a"
Write-Host "  Creator B (Reup)  : creator_b  / vf_demo_pass_b"
Write-Host "  Viewer            : viewer_demo / vf_viewer_pass_1"
Write-Host ""
Write-Host "Admin Web URL : http://127.0.0.1:$AdminPort"
Write-Host "Flutter Cmd   : cd apps/mobile-flutter && $FlutterExe run --dart-define=LOCAL_DEMO_MODE=true --dart-define=COPYRIGHT_API_URL=http://10.0.2.2:$CoordinatorPort"

param(
    [ValidateSet("start", "stop", "status", "doctor", "reset")]
    [string]$Action = "start",
    [int]$CoordinatorPort = 8010,
    [int]$AdminPort = 3000,
    [string]$CoordinatorBindHost = "127.0.0.1",
    [switch]$AllowUnsafeLanBind,
    [switch]$RebuildAdmin
)

$ErrorActionPreference = "Stop"

$RepoRoot = (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
$ServiceDir = Join-Path $RepoRoot "services\video-fingerprint"
$AdminDir = Join-Path $RepoRoot "apps\admin-web"
$AdminDistDir = Join-Path $AdminDir "dist"
$AdminBuildMarker = Join-Path $AdminDistDir ".vf_build_commit"
$RuntimeDir = Join-Path $ServiceDir "runtime"
$LogDir = Join-Path $RuntimeDir "logs"
$PidFile = Join-Path $RuntimeDir "demo_pids.json"
$WorkerStatusFile = Join-Path $RuntimeDir "worker_status.json"
$FlutterExe = "D:\Tools\flutter\bin\flutter.bat"
$AdbExe = "C:\Users\Phamm\AppData\Local\Android\Sdk\platform-tools\adb.exe"
$ExpectedWeightsSha = "b938bf1bc15cd2ec0feacfe3a1bb553fe8ea9ca46a7e1d8d00217f29aef60cd9"

$IsLoopbackBind = $CoordinatorBindHost -in @("127.0.0.1", "localhost", "::1")
if (-not $IsLoopbackBind -and -not $AllowUnsafeLanBind) {
    throw "Refusing non-loopback Coordinator bind ($CoordinatorBindHost) for unhardened HTTP demo. Use 127.0.0.1 (or pass -AllowUnsafeLanBind explicitly)."
}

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
    throw "No Python environment with torch/cv2/numpy/PIL found. Set `$env:VIFARM_PYTHON to your venv python.exe."
}

function Get-GitHead {
    try {
        $head = & git -C $RepoRoot rev-parse HEAD 2>$null
        if ($LASTEXITCODE -eq 0 -and $head) { return $head.Trim() }
    } catch {}
    return "unknown"
}

function Get-ProcInfo([int]$ProcessId) {
    if ($ProcessId -le 0) { return $null }
    try {
        return Get-CimInstance Win32_Process -Filter "ProcessId=$ProcessId" -ErrorAction SilentlyContinue
    } catch {
        return $null
    }
}

function Test-IsViFarmProcess($ProcInfo, [string]$ExpectedTag) {
    if (-not $ProcInfo) { return $false }
    $cmd = [string]$ProcInfo.CommandLine
    if (-not $cmd) { return $false }
    switch ($ExpectedTag) {
        "coordinator" {
            return ($cmd -like "*video_fingerprint_worker.py*" -and $cmd -like "*serve*")
        }
        "worker" {
            return ($cmd -like "*video_fingerprint_worker.py*" -and $cmd -like "*worker*")
        }
        "adminWeb" {
            return (($cmd -like "*vite.js*" -or $cmd -like "*vite*") -and $cmd -like "*preview*")
        }
        default { return $false }
    }
}

function Get-ListenerPid([int]$Port) {
    $conn = Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($conn) { return [int]$conn.OwningProcess }
    return $null
}

function Assert-PortFreeOrOwned([int]$Port, [string]$RoleTag) {
    $existingPid = Get-ListenerPid -Port $Port
    if (-not $existingPid) { return }
    $pinfo = Get-ProcInfo -ProcessId $existingPid
    if (Test-IsViFarmProcess -ProcInfo $pinfo -ExpectedTag $RoleTag) {
        throw "Port $Port is already used by an existing ViFarm $RoleTag instance (PID=$existingPid). Run -Action stop first."
    }
    $pname = if ($pinfo) { $pinfo.Name } else { "unknown" }
    throw "Port $Port is occupied by unrelated process '$pname' (PID=$existingPid). Refusing to terminate non-ViFarm process; free port $Port or specify a different port."
}

function Stop-OwnedProcess([int]$ProcessId, [string]$ExpectedCreationDate, [string]$ExpectedTag, [string]$Label) {
    $pinfo = Get-ProcInfo -ProcessId $ProcessId
    if (-not $pinfo) {
        Write-Host "  $Label PID=$ProcessId already exited (stale PID cleaned)." -ForegroundColor DarkGray
        return
    }
    $actualCreation = if ($pinfo.CreationDate) { $pinfo.CreationDate.ToUniversalTime().ToString("o") } else { "" }
    if ($ExpectedCreationDate -and $actualCreation -and ($ExpectedCreationDate -ne $actualCreation)) {
        Write-Warning "  Skipping PID=$ProcessId ($Label): CreationDate mismatch (PID was reused by '$($pinfo.Name)')."
        return
    }
    if (-not (Test-IsViFarmProcess -ProcInfo $pinfo -ExpectedTag $ExpectedTag)) {
        Write-Warning "  Skipping PID=$ProcessId ($Label): CommandLine does not belong to ViFarm '$ExpectedTag' ('$($pinfo.Name)')."
        return
    }
    Stop-Process -Id $ProcessId -Force -ErrorAction SilentlyContinue
    Write-Host "  Stopped $Label (PID=$ProcessId)"
}

function Stop-DemoServices {
    Write-Host "[ViFarm Demo] Stopping ViFarm-owned Local Demo services..." -ForegroundColor Cyan
    if (-not (Test-Path $PidFile)) {
        Write-Host "  No demo_pids.json present; nothing owned to stop." -ForegroundColor DarkGray
        return
    }
    try {
        $records = Get-Content $PidFile -Raw | ConvertFrom-Json
        foreach ($entry in @(
            @{ prop = "coordinator"; tag = "coordinator"; label = "Coordinator" },
            @{ prop = "worker"; tag = "worker"; label = "Worker" },
            @{ prop = "adminWeb"; tag = "adminWeb"; label = "AdminWeb" }
        )) {
            $rec = $records.($entry.prop)
            if ($rec -and $rec.pid) {
                Stop-OwnedProcess -ProcessId ([int]$rec.pid) -ExpectedCreationDate ([string]$rec.creationDate) -ExpectedTag $entry.tag -Label $entry.label
            }
        }
    } catch {
        Write-Warning "Could not parse $PidFile : $_"
    }
    Remove-Item $PidFile -Force -ErrorAction SilentlyContinue
    Remove-Item $WorkerStatusFile -Force -ErrorAction SilentlyContinue
}

function Test-AdminDistFresh {
    $indexFile = Join-Path $AdminDistDir "index.html"
    if (-not (Test-Path $indexFile)) {
        return @{ fresh = $false; reason = "dist/index.html missing" }
    }
    $distTime = (Get-Item $indexFile).LastWriteTimeUtc
    $srcFiles = @()
    $srcDir = Join-Path $AdminDir "src"
    if (Test-Path $srcDir) {
        $srcFiles += Get-ChildItem -Path $srcDir -Recurse -File
    }
    foreach ($f in @("package.json", "index.html", "vite.config.ts")) {
        $p = Join-Path $AdminDir $f
        if (Test-Path $p) { $srcFiles += Get-Item $p }
    }
    $newestSrc = $srcFiles | Sort-Object LastWriteTimeUtc -Descending | Select-Object -First 1
    if ($newestSrc -and ($newestSrc.LastWriteTimeUtc -gt $distTime)) {
        return @{ fresh = $false; reason = "source '$($newestSrc.Name)' newer than dist/index.html" }
    }
    $head = Get-GitHead
    if ($head -ne "unknown") {
        if (-not (Test-Path $AdminBuildMarker)) {
            return @{ fresh = $false; reason = "build commit marker .vf_build_commit missing" }
        }
        $builtHead = (Get-Content $AdminBuildMarker -Raw).Trim()
        if ($builtHead -ne $head) {
            return @{ fresh = $false; reason = "dist built at $builtHead != current HEAD $head" }
        }
    }
    return @{ fresh = $true; reason = "up to date ($distTime UTC)" }
}

function Build-AdminWebIfNeeded([switch]$Force) {
    $check = Test-AdminDistFresh
    if ($Force -or -not $check.fresh) {
        Write-Host "[AdminWeb] Rebuilding dist ($($check.reason))..." -ForegroundColor Yellow
        Push-Location $AdminDir
        try {
            & npm.cmd run build
            if ($LASTEXITCODE -ne 0) {
                throw "Admin Web build failed with exit code $LASTEXITCODE"
            }
            Set-Content -Path $AdminBuildMarker -Value (Get-GitHead) -NoNewline -Encoding UTF8
        } finally {
            Pop-Location
        }
    } else {
        Write-Host "[AdminWeb] dist verified fresh ($($check.reason))" -ForegroundColor Green
    }
}

function Show-DemoStatus {
    Write-Host "=== ViFarm Local Demo Status ===" -ForegroundColor Cyan
    try {
        $health = Invoke-RestMethod -Uri "http://127.0.0.1:$CoordinatorPort/health" -TimeoutSec 3
        Write-Host ("Coordinator : UP  (http://127.0.0.1:{0}, mode={1}, weightsVerified={2}, activeIndex={3}, dynamicIndex={4})" -f `
            $CoordinatorPort, $health.mode, $health.weightsVerified, $health.activeIndexVersion, $health.dynamicIndexVersion) -ForegroundColor Green
    } catch {
        Write-Host ("Coordinator : DOWN (http://127.0.0.1:{0})" -f $CoordinatorPort) -ForegroundColor Red
    }

    $adminPid = Get-ListenerPid -Port $AdminPort
    $adminInfo = if ($adminPid) { Get-ProcInfo -ProcessId $adminPid } else { $null }
    if ($adminPid -and (Test-IsViFarmProcess -ProcInfo $adminInfo -ExpectedTag "adminWeb")) {
        Write-Host ("Admin Web   : UP   (http://127.0.0.1:{0}, PID={1})" -f $AdminPort, $adminPid) -ForegroundColor Green
    } elseif ($adminPid) {
        Write-Host ("Admin Web   : PORT OCCUPIED BY OTHER PROCESS ($($adminInfo.Name) PID=$adminPid)" -f $AdminPort) -ForegroundColor Yellow
    } else {
        Write-Host ("Admin Web   : DOWN (http://127.0.0.1:{0})" -f $AdminPort) -ForegroundColor Red
    }

    if (Test-Path $PidFile) {
        $recs = Get-Content $PidFile -Raw | ConvertFrom-Json
        $wPid = [int]($recs.worker.pid)
        $wInfo = Get-ProcInfo -ProcessId $wPid
        $wAlive = (Test-IsViFarmProcess -ProcInfo $wInfo -ExpectedTag "worker")
        $wReady = $false
        $wStatus = "not_ready"
        $wUpdated = ""
        if (Test-Path $WorkerStatusFile) {
            try {
                $ws = Get-Content $WorkerStatusFile -Raw | ConvertFrom-Json
                if ([int]$ws.pid -eq $wPid -and $ws.modelVerified -eq $true) {
                    $wReady = $true
                    $wStatus = $ws.status
                    $wUpdated = $ws.updatedAtIso
                }
            } catch {}
        }
        if ($wAlive -and $wReady) {
            Write-Host ("Worker      : UP & READY (PID={0}, status={1}, heartbeat={2})" -f $wPid, $wStatus, $wUpdated) -ForegroundColor Green
        } elseif ($wAlive) {
            Write-Host ("Worker      : STARTING (PID={0}, waiting for model preload/heartbeat)" -f $wPid) -ForegroundColor Yellow
        } else {
            Write-Host ("Worker      : DOWN (last PID={0})" -f $wPid) -ForegroundColor Red
        }
    } else {
        Write-Host "Worker      : DOWN (no demo_pids.json)" -ForegroundColor Red
    }
}

function Invoke-Doctor {
    Write-Host "=== ViFarm Local Demo Environment Doctor ===" -ForegroundColor Cyan
    $failures = 0

    # 1. Disk space & write permissions
    try {
        $drive = Get-PSDrive -Name ($RuntimeDir.Substring(0, 1))
        $freeGb = [math]::Round($drive.Free / 1GB, 2)
        if ($freeGb -lt 1.0) {
            Write-Host "[FAIL] Disk free space on $($drive.Name): ${freeGb}GB (< 1.0GB required)" -ForegroundColor Red
            $failures++
        } else {
            Write-Host "[PASS] Disk free space on $($drive.Name): ${freeGb}GB" -ForegroundColor Green
        }
        New-Item -ItemType Directory -Force -Path $RuntimeDir, $LogDir | Out-Null
        $probeFile = Join-Path $LogDir ".write_probe.tmp"
        Set-Content -Path $probeFile -Value "ok" -Encoding ASCII
        Remove-Item $probeFile -Force
        Write-Host "[PASS] Runtime & log directory writable ($RuntimeDir)" -ForegroundColor Green
    } catch {
        Write-Host "[FAIL] Runtime write/disk check error: $_" -ForegroundColor Red
        $failures++
    }

    # 2. Python & Locked Model Checksum
    try {
        $pyExe = Resolve-PythonExe
        Write-Host "[PASS] Python executable: $pyExe" -ForegroundColor Green
        $pyOut = & $pyExe -c "import sys; sys.path.insert(0, r'$ServiceDir'); from pipeline import LockedDinov2Loader, sha256_file; l=LockedDinov2Loader(); _, wp=l.verify_artifacts(); print('MODEL_SHA_OK', sha256_file(wp))" 2>&1
        if ($LASTEXITCODE -ne 0 -or ($pyOut -notmatch $ExpectedWeightsSha)) {
            Write-Host "[FAIL] DINOv2 model checksum verification failed: $pyOut" -ForegroundColor Red
            $failures++
        } else {
            Write-Host "[PASS] DINOv2 model artifacts & SHA-256 verified ($ExpectedWeightsSha)" -ForegroundColor Green
        }
    } catch {
        Write-Host "[FAIL] Python / Model check failed: $_" -ForegroundColor Red
        $failures++
    }

    # 3. Gallery 100/100 DB Check
    $dbPath = Join-Path $RuntimeDir "coordinator.db"
    if (Test-Path $dbPath) {
        try {
            $pyDb = "import sqlite3; c=sqlite3.connect(r'$dbPath'); g=c.execute('SELECT COUNT(*) FROM gallery_index WHERE status=?', ('active',)).fetchone()[0]; u=c.execute('SELECT COUNT(*) FROM test_users WHERE status=?', ('active',)).fetchone()[0]; print(f'{g},{u}')"
            $counts = (& $pyExe -c $pyDb).Trim().Split(",")
            $gCount = [int]$counts[0]
            $uCount = [int]$counts[1]
            if ($gCount -eq 100 -and $uCount -ge 4) {
                Write-Host "[PASS] SQLite DB ready: gallery_index=$gCount/100, test_users=$uCount" -ForegroundColor Green
            } else {
                Write-Host "[FAIL] SQLite DB unexpected counts: gallery_index=$gCount (expected 100), test_users=$uCount" -ForegroundColor Red
                $failures++
            }
        } catch {
            Write-Host "[FAIL] SQLite DB check error: $_" -ForegroundColor Red
            $failures++
        }
    } else {
        Write-Host "[FAIL] Missing $dbPath. Index Gallery v1.0 first." -ForegroundColor Red
        $failures++
    }

    # 4. Admin Web node_modules & dist freshness
    if (-not (Test-Path (Join-Path $AdminDir "node_modules\vite\bin\vite.js"))) {
        Write-Host "[FAIL] Admin Web node_modules/vite missing. Run npm install in apps/admin-web." -ForegroundColor Red
        $failures++
    } else {
        $distStatus = Test-AdminDistFresh
        if ($distStatus.fresh) {
            Write-Host "[PASS] Admin Web dist fresh ($($distStatus.reason))" -ForegroundColor Green
        } else {
            Write-Host "[WARN] Admin Web dist stale/missing: $($distStatus.reason) (start will auto-rebuild)" -ForegroundColor Yellow
        }
    }

    # 5. Flutter SDK & Emulator ADB status
    if (Test-Path $FlutterExe) {
        Write-Host "[PASS] Flutter SDK: $FlutterExe" -ForegroundColor Green
    } else {
        Write-Host "[FAIL] Flutter SDK missing at $FlutterExe" -ForegroundColor Red
        $failures++
    }

    if (Test-Path $AdbExe) {
        $devs = (& $AdbExe devices 2>$null | Select-String "device$")
        if ($devs) {
            Write-Host "[PASS] Online Android device(s): $($devs -join '; ')" -ForegroundColor Green
        } else {
            Write-Host "[INFO] No online Android Emulator currently attached (start AVD before Flutter demo)." -ForegroundColor Yellow
        }
    }

    if ($failures -gt 0) {
        throw "Doctor found $failures failing prerequisite check(s)."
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
if ($Action -eq "reset") {
    Stop-DemoServices
    $pyExe = Resolve-PythonExe
    New-Item -ItemType Directory -Force -Path $RuntimeDir, $LogDir | Out-Null
    Write-Host "[ViFarm Demo] Resetting demo database, uploads, and logs..." -ForegroundColor Cyan
    & $pyExe (Join-Path $ServiceDir "video_fingerprint_worker.py") --runtime-dir $RuntimeDir reset-demo
    if ($LASTEXITCODE -ne 0) { throw "reset-demo failed with exit code $LASTEXITCODE" }
    Get-ChildItem -Path $LogDir -File -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
    Write-Host "[ViFarm Demo] Clean demo runtime restored (100 Gallery sources + 5 demo accounts preserved)." -ForegroundColor Green
    exit 0
}

# ------------------------- Action: start -------------------------
$PythonExe = Resolve-PythonExe
$NodeExe = (Get-Command node.exe -ErrorAction Stop).Source
$ViteCli = Join-Path $AdminDir "node_modules\vite\bin\vite.js"
if (-not (Test-Path $ViteCli)) {
    throw "Vite CLI missing at $ViteCli. Run npm install in apps/admin-web."
}

New-Item -ItemType Directory -Force -Path $RuntimeDir, $LogDir | Out-Null

# Only clean up our own previously owned demo processes if pidfile exists
if (Test-Path $PidFile) {
    Stop-DemoServices
}

# Never kill unrelated processes occupying target ports
Assert-PortFreeOrOwned -Port $CoordinatorPort -RoleTag "coordinator"
Assert-PortFreeOrOwned -Port $AdminPort -RoleTag "adminWeb"

Build-AdminWebIfNeeded -Force:$RebuildAdmin

if (-not $env:VF_WORKER_SECRET) {
    $env:VF_WORKER_SECRET = "vf-local-worker-secret"
}

$spawned = @()
try {
    $launchId = [guid]::NewGuid().ToString("N").Substring(0, 8)
    $expectedWorkerId = "vf-worker-$launchId"

    Write-Host "[1/3] Starting Copyright Coordinator on http://${CoordinatorBindHost}:$CoordinatorPort ..." -ForegroundColor Cyan
    $coordOut = Join-Path $LogDir "coordinator.out.log"
    $coordErr = Join-Path $LogDir "coordinator.err.log"
    $coordProc = Start-Process -FilePath $PythonExe `
        -ArgumentList "video_fingerprint_worker.py", "--runtime-dir", $RuntimeDir, "serve", "--host", $CoordinatorBindHost, "--port", "$CoordinatorPort" `
        -WorkingDirectory $ServiceDir `
        -RedirectStandardOutput $coordOut `
        -RedirectStandardError $coordErr `
        -PassThru -WindowStyle Hidden
    $spawned += $coordProc

    $coordReady = $false
    $healthData = $null
    for ($i = 0; $i -lt 30; $i++) {
        Start-Sleep -Milliseconds 500
        if ($coordProc.HasExited) {
            throw "Coordinator exited prematurely (code=$($coordProc.ExitCode)). Check $coordErr"
        }
        try {
            $healthData = Invoke-RestMethod -Uri "http://127.0.0.1:$CoordinatorPort/health" -TimeoutSec 2
            $coordReady = $true
            break
        } catch {}
    }
    if (-not $coordReady -or -not $healthData.weightsVerified) {
        throw "Coordinator failed /health or weightsVerified check on http://127.0.0.1:$CoordinatorPort. Check $coordErr"
    }
    $actualCoordPid = Get-ListenerPid -Port $CoordinatorPort
    if (-not $actualCoordPid) { $actualCoordPid = $coordProc.Id }

    Write-Host "[2/3] Starting Copyright Worker ($expectedWorkerId, SHA-256 + pHash + DINOv2) & waiting for WORKER_READY..." -ForegroundColor Cyan
    Remove-Item $WorkerStatusFile -Force -ErrorAction SilentlyContinue
    $workerOut = Join-Path $LogDir "worker.out.log"
    $workerErr = Join-Path $LogDir "worker.err.log"
    $workerProc = Start-Process -FilePath $PythonExe `
        -ArgumentList "video_fingerprint_worker.py", "--runtime-dir", $RuntimeDir, "worker", "--worker-id", $expectedWorkerId `
        -WorkingDirectory $ServiceDir `
        -RedirectStandardOutput $workerOut `
        -RedirectStandardError $workerErr `
        -PassThru -WindowStyle Hidden
    $spawned += $workerProc

    $workerReady = $false
    $actualWorkerPid = $workerProc.Id
    for ($i = 0; $i -lt 60; $i++) {
        Start-Sleep -Milliseconds 500
        if ($workerProc.HasExited) {
            throw "Worker exited prematurely (code=$($workerProc.ExitCode)). Check $workerErr"
        }
        if (Test-Path $WorkerStatusFile) {
            try {
                $ws = Get-Content $WorkerStatusFile -Raw | ConvertFrom-Json
                if ($ws.workerId -eq $expectedWorkerId -and $ws.modelVerified -eq $true -and $ws.dinov2WeightsSha256 -eq $ExpectedWeightsSha) {
                    $actualWorkerPid = [int]$ws.pid
                    $workerReady = $true
                    break
                }
            } catch {}
        }
    }
    if (-not $workerReady) {
        throw "Worker ($expectedWorkerId) did not report ready/modelVerified within 30s. Check $workerErr"
    }

    Write-Host "[3/3] Starting Admin Web preview on http://127.0.0.1:$AdminPort ..." -ForegroundColor Cyan
    $adminOut = Join-Path $LogDir "admin_web.out.log"
    $adminErr = Join-Path $LogDir "admin_web.err.log"
    $adminProc = Start-Process -FilePath $NodeExe `
        -ArgumentList $ViteCli, "preview", "--host", "127.0.0.1", "--port", "$AdminPort", "--strictPort" `
        -WorkingDirectory $AdminDir `
        -RedirectStandardOutput $adminOut `
        -RedirectStandardError $adminErr `
        -PassThru -WindowStyle Hidden
    $spawned += $adminProc

    $adminReady = $false
    for ($i = 0; $i -lt 20; $i++) {
        Start-Sleep -Milliseconds 400
        if ($adminProc.HasExited) {
            throw "Admin Web exited prematurely (code=$($adminProc.ExitCode)). Check $adminErr"
        }
        try {
            $resp = Invoke-WebRequest -Uri "http://127.0.0.1:$AdminPort/" -UseBasicParsing -TimeoutSec 2
            if ($resp.StatusCode -eq 200) {
                $adminReady = $true
                break
            }
        } catch {}
    }
    if (-not $adminReady) {
        throw "Admin Web did not respond HTTP 200 on http://127.0.0.1:$AdminPort"
    }

    $cInfo = Get-ProcInfo -ProcessId $actualCoordPid
    $wInfo = Get-ProcInfo -ProcessId $actualWorkerPid
    $aInfo = Get-ProcInfo -ProcessId $adminProc.Id
    $pidPayload = @{
        gitHead         = (Get-GitHead)
        coordinatorBind = $CoordinatorBindHost
        coordinatorPort = $CoordinatorPort
        adminPort       = $AdminPort
        startedAt       = (Get-Date).ToUniversalTime().ToString("o")
        coordinator     = @{
            pid          = $actualCoordPid
            launcherPid  = $coordProc.Id
            creationDate = if ($cInfo.CreationDate) { $cInfo.CreationDate.ToUniversalTime().ToString("o") } else { "" }
        }
        worker          = @{
            pid          = $actualWorkerPid
            launcherPid  = $workerProc.Id
            workerId     = $expectedWorkerId
            creationDate = if ($wInfo.CreationDate) { $wInfo.CreationDate.ToUniversalTime().ToString("o") } else { "" }
        }
        adminWeb        = @{
            pid          = $adminProc.Id
            creationDate = if ($aInfo.CreationDate) { $aInfo.CreationDate.ToUniversalTime().ToString("o") } else { "" }
        }
    } | ConvertTo-Json -Depth 4
    Set-Content -Path $PidFile -Value $pidPayload -Encoding UTF8

    # Ensure online Android emulators can reach 127.0.0.1:$CoordinatorPort seamlessly via adb reverse as backup alongside 10.0.2.2
    if (Test-Path $AdbExe) {
        $emuSerials = (& $AdbExe devices 2>$null | Select-String "^(emulator-\d+)\s+device" | ForEach-Object { $_.Matches[0].Groups[1].Value })
        foreach ($ser in $emuSerials) {
            & $AdbExe -s $ser reverse "tcp:$CoordinatorPort" "tcp:$CoordinatorPort" 2>$null | Out-Null
        }
    }
} catch {
    Write-Warning "Startup aborted: $_"
    Write-Host "Cleaning up spawned processes from failed startup..." -ForegroundColor Yellow
    foreach ($p in $spawned) {
        if ($p) {
            Get-CimInstance Win32_Process -Filter "ParentProcessId=$($p.Id)" -ErrorAction SilentlyContinue | ForEach-Object {
                Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue
            }
            if (-not $p.HasExited) {
                Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
            }
        }
    }
    throw
}

Show-DemoStatus
Write-Host ""
Write-Host "Admin Web URL : http://127.0.0.1:$AdminPort"
Write-Host "Coordinator   : http://${CoordinatorBindHost}:$CoordinatorPort (Android Emulator: http://10.0.2.2:$CoordinatorPort)"
Write-Host "Demo Accounts : admin_demo, mod_demo, creator_a, creator_b, viewer_demo (see docs/operations/DEMO_RUNBOOK.md)"
Write-Host "Flutter Cmd   : cd apps/mobile-flutter && $FlutterExe run --dart-define=LOCAL_DEMO_MODE=true --dart-define=COPYRIGHT_API_URL=http://10.0.2.2:$CoordinatorPort"

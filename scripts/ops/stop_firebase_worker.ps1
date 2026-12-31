$ErrorActionPreference = "Stop"

$RepoRoot = (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
$RuntimeDir = Join-Path $RepoRoot "services\video-fingerprint\runtime"
$PidFile = Join-Path $RuntimeDir "firebase_worker_pid.json"
$StatusFile = Join-Path $RuntimeDir "firebase_worker_status.json"

function Get-ProcInfo([int]$ProcessId) {
    if ($ProcessId -le 0) { return $null }
    try {
        return Get-CimInstance Win32_Process -Filter "ProcessId=$ProcessId" -ErrorAction SilentlyContinue
    } catch {
        return $null
    }
}

Write-Host "=== Stopping ViFarm Firebase Copyright Worker ===" -ForegroundColor Cyan

if (-not (Test-Path $PidFile)) {
    Write-Host "No PID file found ($PidFile). Checking status file..." -ForegroundColor Yellow
    if (Test-Path $StatusFile) {
        $st = Get-Content $StatusFile -Raw | ConvertFrom-Json
        $pinfo = Get-ProcInfo -ProcessId ([int]$st.pid)
        if ($pinfo -and ([string]$pinfo.CommandLine -like "*firebase-worker*")) {
            Stop-Process -Id ([int]$st.pid) -Force
            Write-Host "Stopped Firebase Worker PID=$($st.pid)" -ForegroundColor Green
        }
    } else {
        Write-Host "Firebase Worker is not running." -ForegroundColor DarkGray
    }
    exit 0
}

$meta = Get-Content $PidFile -Raw | ConvertFrom-Json
$targetPid = [int]$meta.pid
$launcherPid = if ($meta.launcherPid) { [int]$meta.launcherPid } else { 0 }
$expectedCreation = [string]$meta.creationDate

$pinfo = Get-ProcInfo -ProcessId $targetPid
if (-not $pinfo) {
    Write-Host "Worker PID=$targetPid already exited. Cleaning stale PID file." -ForegroundColor DarkGray
} else {
    $actualCreation = if ($pinfo.CreationDate) { $pinfo.CreationDate.ToUniversalTime().ToString("o") } else { "" }
    if ($expectedCreation -and $actualCreation -and ($expectedCreation -ne $actualCreation)) {
        Write-Warning "Skipping PID=${targetPid}: CreationDate mismatch (PID reused by '$($pinfo.Name)')."
    } elseif (-not ([string]$pinfo.CommandLine -like "*firebase-worker*")) {
        Write-Warning "Skipping PID=${targetPid}: CommandLine does not match firebase-worker ('$($pinfo.Name)')."
    } else {
        Stop-Process -Id $targetPid -Force -ErrorAction SilentlyContinue
        Write-Host "Stopped Firebase Worker (PID=$targetPid)" -ForegroundColor Green
    }
}

if ($launcherPid -gt 0 -and $launcherPid -ne $targetPid) {
    $linfo = Get-ProcInfo -ProcessId $launcherPid
    if ($linfo -and ([string]$linfo.CommandLine -like "*firebase-worker*")) {
        Stop-Process -Id $launcherPid -Force -ErrorAction SilentlyContinue
    }
}

Remove-Item $PidFile -Force -ErrorAction SilentlyContinue
if (Test-Path $StatusFile) {
    try {
        $st = Get-Content $StatusFile -Raw | ConvertFrom-Json
        $st.status = "stopped"
        $st | ConvertTo-Json | Set-Content -Path $StatusFile -Encoding UTF8
    } catch {}
}

<#
.SYNOPSIS
  ViFarm Copyright V2 — Hardened One-Command Windows Operations & Defense Demo Helper (VF-V2-009-CLOSEOUT-HOTFIX).
.DESCRIPTION
  Zero hardcoded credentials. Implements P0 Hotfix Fixes #10 & #11:
    - Fix #10: `start-worker-demo` records exact PID + CreationDate + CommandLine in `logs/defense_demo/demo_worker.pid.json`;
               `stop-worker` verifies PID + CreationDate + CommandLine and stops ONLY that exact demo Worker PID.
    - Fix #11: `doctor` FAILS with non-zero exit code on missing or mismatched RC APK SHA-256 (NEVER prints OK for DIFFERS).
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidateSet("doctor", "start-admin", "start-worker-demo", "stop-worker", "rollback-v1", "seed-demo", "cleanup-demo")]
    [string]$Action,

    [string]$AllowlistFile = "",
    [string]$RunId = "",
    [string]$ApkPath = "d:\Vifarm_App\apps\mobile-flutter\build\app\outputs\flutter-apk\app-release-rc-vf-v2-009-r1.apk",
    [string]$PidFile = "d:\Vifarm_App\logs\defense_demo\demo_worker.pid.json",
    [switch]$ConfirmLiveDemo,
    [switch]$SkipFirebaseDoctor
)

$ErrorActionPreference = "Stop"

$RepoRoot      = "d:\Vifarm_App"
$RcRoot        = "d:\Vifarm_App\.worktrees\rc-copyright-v2"
$ActiveRoot    = if (Test-Path $RcRoot) { $RcRoot } else { $RepoRoot }
$RuntimeDir    = Join-Path $RepoRoot "services\video-fingerprint\runtime"
if (Test-Path $RuntimeDir) { $env:VF_RUNTIME_DIR = $RuntimeDir }
$PythonExe     = "D:\ViFarm-Research\VF-AI-001\.venv\Scripts\python.exe"
$WorkerCli     = Join-Path $ActiveRoot "services\video-fingerprint\video_fingerprint_worker.py"
$AdminDir      = Join-Path $ActiveRoot "apps\admin-web"
$WeightsPath   = "D:\ViFarm-Research\vf-data-006\models\checkpoints\dinov2_vits14_pretrain.pth"
$RollbackRules = Join-Path $RepoRoot "logs\vf_v2_009_r2\rollback_pre_deploy_vf_v2_009_r2_deploy_20261218T170311Z.rules"
$LatestRunJson = Join-Path $RepoRoot "logs\defense_demo\latest_run.json"

$ExpectedWeightsSha = "b938bf1bc15cd2ec0feacfe3a1bb553fe8ea9ca46a7e1d8d00217f29aef60cd9"
$ExpectedApkSha     = "99a2ab743cd7a5e5f27a44aab3f643ec4ce0e17cb4d7beade1e6a6545ccee71a"
$ExpectedRollbackLf = "8167d19e4fa27fbe03d607ca6e9092963f99ca1e6b8eeb08c098383985c42dc6"

function Get-FileSha256Lower([string]$Path) {
    return (Get-FileHash -Path $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Resolve-DemoAllowlist([string]$ExplicitPath, [string]$ExplicitRunId) {
    if ($ExplicitPath -and $ExplicitPath.Trim().Length -gt 0) { return $ExplicitPath }
    if ($ExplicitRunId -and $ExplicitRunId.Trim().Length -gt 0) {
        return Join-Path $RepoRoot "logs\defense_demo\runs\$ExplicitRunId\allowlist.json"
    }
    if (Test-Path $LatestRunJson) {
        $latest = Get-Content $LatestRunJson -Raw | ConvertFrom-Json
        if ($latest.allowlist_file) { return [string]$latest.allowlist_file }
    }
    return ""
}

switch ($Action) {
    "doctor" {
        Write-Host "=== ViFarm Copyright V2 Environment & Firebase Preflight (READ-ONLY) ===" -ForegroundColor Cyan
        Write-Host "Active Code Root : $ActiveRoot"
        if (-not (Test-Path $PythonExe)) {
            Write-Host "[ERROR] Python venv not found: $PythonExe" -ForegroundColor Red
            exit 1
        }
        Write-Host "[OK] Python venv : $PythonExe"

        if (-not (Test-Path $WeightsPath)) {
            Write-Host "[ERROR] DINOv2 weights missing: $WeightsPath" -ForegroundColor Red
            exit 1
        }
        $wSha = Get-FileSha256Lower $WeightsPath
        if ($wSha -ne $ExpectedWeightsSha) {
            Write-Host "[ERROR] DINOv2 weights SHA-256 MISMATCH! expected=$ExpectedWeightsSha actual=$wSha" -ForegroundColor Red
            exit 1
        }
        Write-Host "[OK] DINOv2 ViT-S/14 weights SHA-256 verified ($($wSha.Substring(0,16))...)"

        # Fix #11: Fail loudly if RC APK is missing OR checksum does NOT match expected RC SHA-256
        if (-not (Test-Path $ApkPath)) {
            Write-Host "[ERROR] RC APK NOT FOUND at: $ApkPath" -ForegroundColor Red
            exit 1
        }
        $aSha = Get-FileSha256Lower $ApkPath
        if ($aSha -ne $ExpectedApkSha) {
            Write-Host "[ERROR] RC APK SHA-256 MISMATCH! expected=$ExpectedApkSha actual=$aSha path=$ApkPath" -ForegroundColor Red
            exit 1
        }
        Write-Host "[OK] RC APK SHA-256 MATCH : $ApkPath ($($aSha.Substring(0,16))...)"

        if (-not $SkipFirebaseDoctor) {
            Write-Host "--- Running read-only firebase-doctor (0 Firestore writes) ---"
            & $PythonExe $WorkerCli firebase-doctor --mode V2_SHADOW
            if ($LASTEXITCODE -ne 0) {
                Write-Host "[ERROR] firebase-doctor exited with code $LASTEXITCODE" -ForegroundColor Red
                exit $LASTEXITCODE
            }
        }
        Write-Host "[OK] Preflight doctor completed cleanly." -ForegroundColor Green
    }

    "start-admin" {
        Write-Host "=== Starting ViFarm Admin Web (Real Firebase, NO ?demo=1) ===" -ForegroundColor Cyan
        Write-Host "Directory: $AdminDir"
        Write-Host "URL      : http://127.0.0.1:5173"
        Set-Location $AdminDir
        npm run dev -- --host 127.0.0.1 --port 5173
    }

    "start-worker-demo" {
        $resolvedAllowlist = Resolve-DemoAllowlist $AllowlistFile $RunId
        if (-not $resolvedAllowlist -or -not (Test-Path $resolvedAllowlist)) {
            Write-Host "[ERROR] REFUSED (WP2 Isolation Gate): Allowlist file missing ('$resolvedAllowlist'). NEVER run an unrestricted worker on production!" -ForegroundColor Red
            exit 1
        }
        # Refuse starting a second tracked demo worker if one is already live
        if (Test-Path $PidFile) {
            $prev = Get-Content $PidFile -Raw | ConvertFrom-Json
            $existing = Get-CimInstance Win32_Process -Filter "ProcessId = $($prev.pid)" -ErrorAction SilentlyContinue
            if ($existing -and ($existing.CommandLine -match "video_fingerprint_worker\.py")) {
                Write-Host "[ERROR] Demo worker already running (PID=$($prev.pid)). Run -Action stop-worker first." -ForegroundColor Red
                exit 1
            }
        }
        $pidDir = Split-Path -Parent $PidFile
        if (-not (Test-Path $pidDir)) { New-Item -ItemType Directory -Path $pidDir -Force | Out-Null }

        Write-Host "=== Starting Isolated Copyright Worker (V2_SHADOW + Exact-ID Allowlist) ===" -ForegroundColor Cyan
        Write-Host "Allowlist: $resolvedAllowlist"
        $argList = @($WorkerCli, "firebase-worker", "--mode", "V2_SHADOW", "--allowlist-file", $resolvedAllowlist)
        $proc = Start-Process -FilePath $PythonExe -ArgumentList $argList -PassThru -NoNewWindow
        Start-Sleep -Milliseconds 300
        $wmi = Get-CimInstance Win32_Process -Filter "ProcessId = $($proc.Id)" -ErrorAction SilentlyContinue
        $creationIso = if ($wmi -and $wmi.CreationDate) { $wmi.CreationDate.ToUniversalTime().ToString("o") } else { $proc.StartTime.ToUniversalTime().ToString("o") }
        $cmdLine = if ($wmi) { [string]$wmi.CommandLine } else { ($argList -join " ") }

        $pidMeta = [ordered]@{
            pid             = $proc.Id
            creation_utc    = $creationIso
            command_line    = $cmdLine
            allowlist_file  = $resolvedAllowlist
            run_id          = $RunId
            started_by      = "vifarm_demo_ops.ps1"
        }
        $pidMeta | ConvertTo-Json -Depth 4 | Set-Content -Path $PidFile -Encoding UTF8
        Write-Host "[OK] Demo Worker started (PID=$($proc.Id)); tracked in $PidFile" -ForegroundColor Green
    }

    "stop-worker" {
        Write-Host "=== Stopping Tracked Demo Copyright Worker (Fix #10: Exact PID Only) ===" -ForegroundColor Cyan
        if (-not (Test-Path $PidFile)) {
            Write-Host "[OK] No tracked demo worker PID file found at $PidFile. Refusing to scan/kill unrelated processes."
            exit 0
        }
        $meta = Get-Content $PidFile -Raw | ConvertFrom-Json
        $targetPid = [int]$meta.pid
        $wmi = Get-CimInstance Win32_Process -Filter "ProcessId = $targetPid" -ErrorAction SilentlyContinue
        if (-not $wmi) {
            Write-Host "[OK] Tracked demo worker PID=$targetPid is already stopped. Removing stale PID file."
            Remove-Item -Path $PidFile -Force
            exit 0
        }
        $liveCreation = if ($wmi.CreationDate) { $wmi.CreationDate.ToUniversalTime().ToString("o") } else { "" }
        $cmdOk = ([string]$wmi.CommandLine -match "video_fingerprint_worker\.py")
        $timeOk = (-not $meta.creation_utc) -or ($liveCreation -eq [string]$meta.creation_utc)
        if (-not ($cmdOk -and $timeOk)) {
            Write-Host "[ERROR] REFUSED (Fix #10 PID-reuse guard): PID=$targetPid does NOT match tracked demo worker metadata (cmdOk=$cmdOk, timeOk=$timeOk). Leaving process untouched." -ForegroundColor Red
            Remove-Item -Path $PidFile -Force
            exit 1
        }
        Stop-Process -Id $targetPid -Force
        Remove-Item -Path $PidFile -Force
        Write-Host "[OK] Stopped exact tracked Demo Worker PID=$targetPid and removed $PidFile." -ForegroundColor Green
    }

    "rollback-v1" {
        Write-Host "=== ViFarm Copyright V2 -> V1 Emergency Rollback Verification ===" -ForegroundColor Yellow
        Write-Host "1. Zero-Code Mode Rollback (Admin Web UI — immediate from next job):"
        Write-Host "   Moderation -> Worker Mode -> V1_ONLY  (writes system_config/copyright_worker.processingMode = 'V1_ONLY')"
        Write-Host ""
        Write-Host "2. CLI Rollback (forces local Worker V1_ONLY with allowlist):"
        $resolvedAllowlist = Resolve-DemoAllowlist $AllowlistFile $RunId
        if (-not $resolvedAllowlist) { $resolvedAllowlist = "<path-to-run-allowlist.json>" }
        Write-Host "   `$env:VF_COPYRIGHT_MODE = 'V1_ONLY'"
        Write-Host "   & `"$PythonExe`" `"$WorkerCli`" firebase-worker --mode V1_ONLY --allowlist-file `"$resolvedAllowlist`""
        Write-Host ""
        Write-Host "3. Firestore Rules Rollback Pointer (Pre-deploy Ruleset 80fef021-3324-4059-ae3d-5fa910467960):"
        if (Test-Path $RollbackRules) {
            $raw = [System.IO.File]::ReadAllText($RollbackRules) -replace "`r`n", "`n"
            $shaObj = [System.Security.Cryptography.SHA256]::Create()
            $hashHex = ([BitConverter]::ToString($shaObj.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($raw))) -replace "-", "").ToLowerInvariant()
            if ($hashHex -ne $ExpectedRollbackLf) {
                Write-Host "   [ERROR] Rollback rules LF SHA-256 MISMATCH: $hashHex" -ForegroundColor Red
                exit 1
            }
            Write-Host "   [OK] Backup File : $RollbackRules"
            Write-Host "   [OK] LF SHA-256  : $hashHex (Verified=True)"
        } else {
            Write-Host "   [ERROR] Rollback rules backup not found at $RollbackRules" -ForegroundColor Red
            exit 1
        }
    }

    "seed-demo" {
        if (-not $ConfirmLiveDemo) {
            Write-Host "[ERROR] Pass -ConfirmLiveDemo explicitly to seed isolated demo data on mytiktokclone-f9789." -ForegroundColor Red
            exit 2
        }
        $seedArgs = @((Join-Path $RepoRoot "scripts\defense_demo_seed.py"), "--action", "seed", "--confirm-live-demo")
        if ($RunId) { $seedArgs += @("--run-id", $RunId) }
        & $PythonExe @seedArgs
        exit $LASTEXITCODE
    }

    "cleanup-demo" {
        if (-not $ConfirmLiveDemo) {
            Write-Host "[ERROR] Pass -ConfirmLiveDemo explicitly to clean up isolated demo data on mytiktokclone-f9789." -ForegroundColor Red
            exit 2
        }
        $cleanArgs = @((Join-Path $RepoRoot "scripts\defense_demo_seed.py"), "--action", "cleanup", "--confirm-live-demo")
        if ($RunId) { $cleanArgs += @("--run-id", $RunId) }
        & $PythonExe @cleanArgs
        exit $LASTEXITCODE
    }
}

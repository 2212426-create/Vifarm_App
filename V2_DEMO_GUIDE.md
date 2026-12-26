# ViFarm Copyright V2 — Operational & Defense Demo Guide (VF-V2-009-R2)

> **Release Candidate Branch:** `rc/copyright-v2-release` @ `9eac795d030fd25a033d84006f190a723df6c9bb` (pushed to `origin/rc/copyright-v2-release`)
> **PR Creation URL (Do NOT auto-merge `master`):** `https://github.com/2212426-create/Vifarm_App/pull/new/rc/copyright-v2-release`
> **Deployed Live Firestore Ruleset:** `projects/mytiktokclone-f9789/rulesets/64d1c281-bc86-4f9e-88ec-34e078cbc57a` (`1,246` lines, LF SHA-256 `632d18ea4bcf10797c6128cdb73056ad454b7e61af96b03b5548392d65f034b4`)
> **Rollback Ruleset (Preserved):** `projects/mytiktokclone-f9789/rulesets/80fef021-3324-4059-ae3d-5fa910467960` (`1,217` lines, LF SHA-256 `8167d19e4fa27fbe03d607ca6e9092963f99ca1e6b8eeb08c098383985c42dc6`)
> **Frozen Algorithm Version:** `vf-hybrid-local-v2.0-frozen-rc1` (`configHash: 0f999393581233f14a80b1192c9692d12dcd5535dd102befde37ef7e3b516f90`)
> **Default Safe Processing Mode:** **`V2_SHADOW`** (V1 decides all business statuses; V2 records localized `candidate_only` evidence for Admin review; ZERO Auto-Hold from V2 similarity)

---

## 1. Prerequisites (Local Machine)

| Component | Verified Path / Requirement |
|---|---|
| Python Environment | `D:\ViFarm-Research\VF-AI-001\.venv\Scripts\python.exe` |
| DINOv2 ViT-S/14 Weights | `D:\ViFarm-Research\vf-data-006\models\checkpoints\dinov2_vits14_pretrain.pth` (SHA-256 `b938bf1bc15cd2ec0feacfe3a1bb553fe8ea9ca46a7e1d8d00217f29aef60cd9`) |
| Google Cloud ADC | Active credentials for Firebase project `mytiktokclone-f9789` |
| Node.js (Admin Web) | Node v24+ (`apps/admin-web`) |
| Release Candidate APK | `apps/mobile-flutter/build/app/outputs/flutter-apk/app-release-rc-vf-v2-009-r1.apk` (`70,115,302` bytes, SHA-256 `99a2ab743cd7a5e5f27a44aab3f643ec4ce0e17cb4d7beade1e6a6545ccee71a`) |
| Java 21 (Emulator Tests Only) | `D:\java21\jdk-21.0.8+9\bin` + `npx --yes firebase-tools@13.35.1` |

---

## 2. Preflight Health Check (Read-Only, Zero Firestore Writes)

```powershell
& "D:\ViFarm-Research\VF-AI-001\.venv\Scripts\python.exe" `
  services\video-fingerprint\video_fingerprint_worker.py `
  firebase-doctor --mode V2_SHADOW
```

Confirm JSON output contains:
- `"ok": true`
- `"v2AlgorithmVersion": "vf-hybrid-local-v2.0-frozen-rc1"`
- `"v2ConfigHash": "0f999393581233f14a80b1192c9692d12dcd5535dd102befde37ef7e3b516f90"`
- `"dynamicProtectedCoverage"` listing exact counts of `indexed`, `unsupported` (>60s), and `indexing_failed` sources.

---

## 3. Running Copyright Worker V2 Safely

### A. Isolated Demo / QA Batch (Recommended — Exact-ID Allowlist, Zero Touch on Real User Data)
```powershell
& "D:\ViFarm-Research\VF-AI-001\.venv\Scripts\python.exe" `
  services\video-fingerprint\video_fingerprint_worker.py `
  firebase-worker --mode V2_SHADOW --once --allowlist-file path\to\demo_allowlist.json
```

### B. Full Continuous Worker in Safe `V2_SHADOW` Mode (Only when all queue items are approved for processing)
```powershell
& "D:\ViFarm-Research\VF-AI-001\.venv\Scripts\python.exe" `
  services\video-fingerprint\video_fingerprint_worker.py `
  firebase-worker --mode V2_SHADOW
```

---

## 4. Zero-Code Emergency Rollback (`V1_ONLY` & Rules Rollback)

1. **Instant Mode Rollback via Admin Web UI (verified live in `SMK-11`, effective from next job without restarting Worker):**
   - Sign in as an **Admin** (`role == "admin"`).
   - Open **Kiểm duyệt (Moderation)** -> Worker Mode selector -> choose **`V1_ONLY`** -> save (`system_config/copyright_worker.processingMode = "V1_ONLY"`).
2. **Instant Mode Rollback via CLI / Environment Variable:**
   ```powershell
   $env:VF_COPYRIGHT_MODE = "V1_ONLY"
   & "D:\ViFarm-Research\VF-AI-001\.venv\Scripts\python.exe" `
     services\video-fingerprint\video_fingerprint_worker.py `
     firebase-worker --mode V1_ONLY
   ```
3. **Instant Firestore Rules Rollback (0-downtime pointer revert to pre-deploy Ruleset `80fef021`):**
   - Backup source archived at: `logs/vf_v2_009_r2/rollback_pre_deploy_vf_v2_009_r2_deploy_20261218T170311Z.rules` (LF SHA-256 `8167d19e4fa27fbe03d607ca6e9092963f99ca1e6b8eeb08c098383985c42dc6`).
   - Restore release pointer via Firebase Rules REST API:
     `PATCH https://firebaserules.googleapis.com/v1/projects/mytiktokclone-f9789/releases/cloud.firestore` -> `rulesetName: projects/mytiktokclone-f9789/rulesets/80fef021-3324-4059-ae3d-5fa910467960`.

---

## 5. Launching Admin Web Copyright Inspector V2 (Live Firebase, NO `?demo=1`)

```powershell
Set-Location d:\Vifarm_App\.worktrees\rc-copyright-v2\apps\admin-web
npm run dev
```

- Open `http://localhost:5173` (NEVER use `?demo=1` during live acceptance or defense demo).
- Sign in with an authorized Firebase Admin/Moderator account via **Google OAuth** OR **Email / Password** (supported since commit `9eac795`).
- Demo walkthrough sequence:
  1. **Nguồn bảo vệ (Protected Sources):** Point out WP4 **Protected Source Coverage Warning Banner** distinguishing `indexed` vs `unsupported` (>60s) vs `registered`.
  2. **Short Insert 5s / 2s:** Open *"Đối chiếu cạnh nhau & Nhật ký"* -> show `V2 phát hiện mới (V1: 0 → V2: 3)`, `vf-hybrid-local-v2.0-frozen-rc1`, `V2_SHADOW`, `candidate_only` disclaimer, Dual Query/Reference Timeline, and click *"Nhảy tới mốc đoạn #1"* or evidence frame pair (`Q: 7.0s ↔ R: 3.0s`) to prove synchronized Cloudinary playback seek. *(Note: allow 1–2s for remote Cloudinary video metadata to load before seeking on slow networks.)*
  3. **Multi-Source Compilation:** Switch between multiple detected candidate sources and verify each source highlights only its localized timestamp segment (never full-bar fill).
  4. **Exact SHA-256 Copy:** Show V1 Auto-Hold policy (`copyright_restricted`, `backend_auto_hold`), Appeal history panel, and manual Admin override controls.
  5. **Worker Offline & Rollback:** Stop Worker to show offline heartbeat alert; switch `V2_SHADOW -> V1_ONLY` to prove zero-code rollback.

---

## 6. Reproducing Automated Verification Suites

```powershell
# 1. WP2 Production Isolation Gate + WP4 Protected Source Coverage (4/4 PASS)
Set-Location d:\Vifarm_App\.worktrees\rc-copyright-v2
& "D:\ViFarm-Research\VF-AI-001\.venv\Scripts\python.exe" -m unittest discover -s services\video-fingerprint\tests -p "test_prod*.py" -v
& "D:\ViFarm-Research\VF-AI-001\.venv\Scripts\python.exe" -m unittest discover -s services\video-fingerprint\tests -p "test_protected*.py" -v

# 2. Full 1,246-line Production Firestore Rules Security Suite (42/42 PASS)
$env:PATH = "D:\java21\jdk-21.0.8+9\bin;$env:PATH"
npx --yes firebase-tools@13.35.1 emulators:exec `
  --config logs/vf_v2_009_r1/firebase.prod_rules_test.json `
  --only auth,firestore --project mytiktokclone-f9789 `
  "D:\ViFarm-Research\VF-AI-001\.venv\Scripts\python.exe firebase/tests/test_production_rules_v2.py"
```

---

## 7. Mandatory Disclosed Limitations (State Explicitly During Defense)

1. **Similarity != Legal Copyright Infringement:** V2 scores and localized segments are strictly `candidate_only` decision-support signals for human review; Auto-Hold remains exclusively Exact SHA-256.
2. **60-Second Source Duration Cap:** Two pre-existing production `protected_sources` exceed 60s (`1796719243583` = 72.40s, `1796726846775` = 135.23s) and are transparently marked `unsupported` (`protectedInMatcher = false`) with Admin Web warning banners rather than silently truncated.
3. **Media Binary Privacy on Spark Plan:** Firestore metadata for `pending_review` / `rejected` / `copyright_restricted` videos is strictly isolated (HTTP 403), but raw Cloudinary `type=upload` URLs remain publicly readable (HTTP 206) if the exact URL is known (`V2_MEDIA_PRIVACY_SPIKE_REPORT.md`).
4. **Physical Phone QA Status:** RC APK `app-release-rc-vf-v2-009-r1.apk` was installed and verified against live Rules `64d1c281` on **LDPlayer Emulator (`emulator-5554`, Android 14)**; physical Android handset testing remains `DEVICE_TEST_PENDING` until a real phone is connected via ADB.
5. **Algorithmic Boundaries:** 1 FPS sampling has boundary sensitivity on ultra-short ~2s inserts; audio tracks are not fingerprinted; severe portrait letterbox/pillarbox padding can reduce DINOv2 similarity.

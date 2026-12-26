# V2 Production Firestore Rules Deployment Verification (VF-V2-009-R2 — WP3)

> **Deployment Run ID:** `vf_v2_009_r2_deploy_20261218T170311Z`
> **Target Firebase Project:** `mytiktokclone-f9789` (Spark Plan)
> **Scope Deployed:** **Firestore Rules ONLY** (ZERO changes to Indexes, Hosting, Auth, Storage, or any other Firebase configuration)
> **Deployment Proof Log:** `logs/vf_v2_009_r2/deploy_verification_vf_v2_009_r2_deploy_20261218T170311Z.json`

---

## 1. Pre-Deploy Drift Verification & Rollback Backup

| Property | Verified Value | Status |
|---|---|---|
| Pre-Deploy Active Release | `projects/mytiktokclone-f9789/releases/cloud.firestore` | VERIFIED |
| Pre-Deploy Ruleset ID | `projects/mytiktokclone-f9789/rulesets/80fef021-3324-4059-ae3d-5fa910467960` | **EXACT MATCH (ZERO DRIFT)** |
| Pre-Deploy Line Count | `1,217` lines | MATCH |
| Pre-Deploy LF SHA-256 | `8167d19e4fa27fbe03d607ca6e9092963f99ca1e6b8eeb08c098383985c42dc6` | **EXACT MATCH** |
| Pre-Deploy Rollback Backup Artifact | `logs/vf_v2_009_r2/rollback_pre_deploy_vf_v2_009_r2_deploy_20261218T170311Z.rules` | SAVED & VERIFIED |

---

## 2. Deployed Minimal Additive Rules Verification

Deployed exact reviewed R1 artifact `logs/vf_v2_009_r1/proposed_production_firestore_r1.rules` (+29 narrowed lines, 0 base lines modified or deleted) via Firebase Rules API (`POST /rulesets` + `PATCH /releases/cloud.firestore`):

| Property | Post-Deploy Fetched Value | Expected R1 Reviewed Value | Match |
|---|---|---|---|
| New Active Ruleset ID | `projects/mytiktokclone-f9789/rulesets/64d1c281-bc86-4f9e-88ec-34e078cbc57a` | New server-validated Ruleset | **VERIFIED** |
| Deploy Timestamp (UTC) | `2026-12-18T17:03:21.682316Z` | — | RECORDED |
| Fetched Line Count | `1,246` lines (`1,217` base + `29` narrowed V2) | `1,246` lines | **EXACT** |
| Fetched LF SHA-256 | `632d18ea4bcf10797c6128cdb73056ad454b7e61af96b03b5548392d65f034b4` | `632d18ea4bcf10797c6128cdb73056ad454b7e61af96b03b5548392d65f034b4` | **BYTE-EXACT** |
| Post-Deploy Verification Dump | `logs/vf_v2_009_r2/deployed_post_verify_vf_v2_009_r2_deploy_20261218T170311Z.rules` | — | ARCHIVED |

---

## 3. Post-Deploy Live Production Verification

- **Existing Mobile Functionality Verified Live (LDPlayer RC APK):**
  - Public 3-filter Feed (`approved + isPublic + active`): loaded `14` public videos (`result=read-complete`), smooth playback & swipe.
  - Following, Hashtag (`#nongsan` -> `1` video), Search (`nong` -> `2` products, `10` videos, `1` technique), Profile: **ZERO `PERMISSION_DENIED`** errors on any public or owner query.
- **New Copyright V2 Rules Verified Live (`SMK-11` & `SMK-12`, real Firebase Auth client ID tokens):**
  - Guest GET `copyright_evidence_v2/{jobId}` -> **HTTP 403**
  - Uploader GET `copyright_evidence_v2/{jobId}` -> **HTTP 403**
  - Admin GET `copyright_evidence_v2/{jobId}` -> **HTTP 200**
  - Admin PATCH `copyright_evidence_v2/{jobId}` -> **HTTP 403** (Worker Admin SDK write-only enforced)
  - Uploader PATCH `system_config/copyright_worker` -> **HTTP 403**
  - Admin PATCH `system_config/copyright_worker` with invalid mode (`AUTO_DELETE`) -> **HTTP 403**
  - Admin PATCH `system_config/copyright_worker` with valid `V1_ONLY` / `V2_SHADOW` -> **HTTP 200**
  - Admin PATCH `system_config/copyright_worker_status` -> **HTTP 403** (Worker heartbeat protected)
  - Admin GET `system_config/arbitrary_other_doc` -> **HTTP 403** (Zero wildcard leakage)

---

## 4. Instant Rollback Procedure (Preserved Artifact)

To instantly restore the exact pre-deploy Ruleset (`80fef021`) without re-uploading source:
```http
PATCH https://firebaserules.googleapis.com/v1/projects/mytiktokclone-f9789/releases/cloud.firestore
{
  "release": {
    "name": "projects/mytiktokclone-f9789/releases/cloud.firestore",
    "rulesetName": "projects/mytiktokclone-f9789/rulesets/80fef021-3324-4059-ae3d-5fa910467960"
  }
}
```
Backup source file: `logs/vf_v2_009_r2/rollback_pre_deploy_vf_v2_009_r2_deploy_20261218T170311Z.rules` (`8167d19e4fa27fbe03d607ca6e9092963f99ca1e6b8eeb08c098383985c42dc6`).

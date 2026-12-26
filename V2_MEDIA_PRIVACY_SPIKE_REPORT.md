# V2 Media Privacy Research Spike — Cloudinary Authenticated Delivery (VF-V2-009-R1 — WP3)

> **Date (UTC):** `2026-12-18`
> **Current Production Media Architecture:** Cloudinary Free Plan (`cloud_name = dbxinpidm`, unsigned upload preset `toptopclone`, `mediaAccessMode = "legacy_public"`, `AppConstants.useFirebaseStorage = false`)
> **Spike Status:** **LIMITATION / PROTOTYPE BLOCKED (NO LOCAL CLOUDINARY API SECRET & NO SERVERLESS TOKEN BROKER ON SPARK PLAN)**

---

## 1. Honest Disclosure of Current Media Privacy Reality

Phase 1 direct HTTP verification (`V2_MEDIA_PRIVACY_RESULTS.csv`, `run_id = vf_v2_009_20261218T160805Z`) proved:
- **Firestore Metadata Layer (`videos/{videoId}`): PROTECTED.** Unauthenticated requests to `pending_review` (`1796133218763`) and `rejected` (`vid_1796440188038_3645`) documents return **HTTP 403**.
- **Cloudinary Media & Thumbnail Layer (`res.cloudinary.com/dbxinpidm/...`): EXPOSED IF URL KNOWN.** Unauthenticated `HTTP GET` (`Range: bytes=0-1023`) to raw `videoUri`, `sourceVideoUri`, and `thumbnailUrl` of `pending_review` and `rejected` videos returns **HTTP 206 (`video/mp4`, `image/jpeg`)**.

**Explicit Non-Claim:** We do **NOT** claim that `pending_review`, `copyright_restricted`, or `rejected` video media binaries are cryptographically private today. Only Firestore metadata discovery is isolated; anyone who already possesses or intercepts the raw Cloudinary `upload` URL can still fetch the video or thumbnail.

---

## 2. Technical Evaluation of Cloudinary Authenticated Delivery (Free Plan)

| Capability | Verified Behavior on Cloudinary Free Plan (Official Docs & Repo Audit) | Feasibility & Constraint for ViFarm |
|---|---|---|
| **1. Signed Upload** | Supported on Free plan via backend-generated signature (`SHA-1`/`SHA-256` of `timestamp`, `folder`, `type=authenticated`, signed with `CLOUDINARY_API_SECRET`). | Requires a trusted backend endpoint (Flutter / Admin Web **MUST NEVER** contain `CLOUDINARY_API_SECRET`). |
| **2. Authenticated Delivery (`type="authenticated"`)** | Supported on Free plan. Assets uploaded with `type="authenticated"` return **HTTP 401 Unauthorized** for unsigned requests (both video and derived thumbnails). | Solves unauthorized direct URL access (`pending_review`, `copyright_restricted`, `rejected`) without upgrading to a paid Cloudinary tier. |
| **3. Plan Cost & Limits (Free Plan)** | Free plan uses shared monthly credit pool (25 credits/month covering storage, bandwidth, transformations). Authenticated uploads & standard URL signing (`sign_url=True`) incur **\$0 extra plan upgrade cost**. | **CRITICAL LIMITATION:** Time-limited **Token-Based / Cookie-Based Access Control (`auth_token` with short TTL + CDN edge validation)** is an **Advanced/Enterprise paid feature** (requires custom CNAME & paid tier). |
| **4. Signed Access URLs & Expiration** | Two distinct mechanisms exist:<br>• **Standard Signed Delivery URL (`s--<8-char-sig>--`)**: works on Free plan, proves backend signed the exact asset+transform, **does NOT natively expire on CDN**.<br>• **Private Download API (`private_download_url` with `expires_at`)**: works on Free plan with default 1-hour expiry, redirects/downloads raw asset (less suited for adaptive streaming thumbnails/seeking, counts against API/delivery quotas). | On Free plan, standard signed delivery URLs prevent unauthenticated guessing/scraping (HTTP 401 without signature), but **true short-TTL streaming URL expiration (5–15 min) requires either Paid Cloudinary `auth_token`, a backend proxy, or Firebase Storage (Blaze) / Cloudflare R2 presigned URLs**. |
| **5. Authorization by Firebase UID & Role** | Cloudinary has no awareness of Firebase Auth UIDs or Firestore `users/{uid}.role`. A trusted **Media Access Broker** must verify the caller's Firebase ID Token (`auth.verify_id_token`), read `videos/{videoId}` + `users/{uid}`, enforce `(isPublic && approved && active) || isOwner || isAdminOrModerator`, and ONLY THEN mint/sign the media URL. | **Spark Plan Constraint:** Firebase Cloud Functions require the paid Blaze plan. On Spark (\$0 cost), the broker would need to run on the Python Copyright Worker host (or a free-tier Cloudflare Worker) with `CLOUDINARY_API_SECRET` stored exclusively in server environment variables. |
| **6. Worker Download Access** | The Python Copyright Worker holds `CLOUDINARY_API_SECRET` server-side (or receives a short-lived `private_download_url`) and downloads raw `type="authenticated"` bytes directly for SHA-256 / pHash / DINOv2 extraction. | Fully compatible with Worker architecture without exposing credentials to clients. |
| **7. Video & Thumbnail Playback** | Both `f_mp4,vc_h264...` playback URLs and `so_0,f_jpg...` thumbnail URLs must be signed individually when `type="authenticated"`. Flutter (`video_player`) and Admin Web (`<video>`) play signed HTTPS URLs seamlessly. | Requires updating Flutter & Admin Web to fetch signed playback/thumbnail URLs from the broker instead of reading static public `videoUri` strings from Firestore. |
| **8. Revocation Mechanics** | Because Cloudinary URL signatures are stateless, individual standard signed URLs cannot be individually blacklisted. Revocation requires: (a) **deleting** the asset via Admin API (HTTP 404), (b) **renaming/changing `public_id` or `type`** (`upload` <-> `authenticated` via `explicit`/`rename` API + `invalidate=true`), or (c) using `private_download_url` with short `expires_at`. | When a video is approved (`isPublic=true`), backend can promote `type=authenticated` -> `type=upload` (or keep public CDN). When rejected/replaced/deleted, backend deletes or invalidates the old `public_id` via Admin API. |

---

## 3. Prototype Feasibility Audit (Zero Secret Fabrication)

We audited the workspace and local environment variables (`apps/`, `services/`, `Env:`):
- **Found:** Only public Cloudinary cloud name (`dbxinpidm`) and unsigned upload preset (`toptopclone`) in `apps/mobile-flutter`, `apps/admin-web/.env.example`, and `services/video-fingerprint/run_firebase_e2e_wp8.py`.
- **Not Found:** `CLOUDINARY_API_KEY` and `CLOUDINARY_API_SECRET` are **NOT provisioned** in the local environment or workspace (correctly absent from Git!).
- **Constraints Observed:**
  - Did **NOT** place any secret into Flutter or Admin Web frontend.
  - Did **NOT** upgrade any paid plan.
  - Did **NOT** modify any existing production Cloudinary assets.

### Prototype Execution Matrix (Honest Status)

| Test Case | Expected Behavior (Target Architecture) | Current Status |
|---|---|---|
| Owner views own pending/restricted video via signed URL | HTTP 200 / 206 | **BLOCKED** — `CLOUDINARY_API_KEY` / `CLOUDINARY_API_SECRET` not provisioned locally & no Media Access Broker deployed on Spark |
| Admin views pending/restricted video via signed URL | HTTP 200 / 206 | **BLOCKED** — same as above |
| Other authenticated user requests media URL | HTTP 403 from Broker; HTTP 401 from Cloudinary without sig | **BLOCKED** — same as above |
| Unauthenticated guest requests raw asset URL | HTTP 401 from Cloudinary (`type=authenticated`) | **BLOCKED** — current production assets use `type=upload` (`legacy_public`), returning HTTP 206 if URL is known |
| Worker downloads authenticated source for SHA-256/AI | HTTP 200 via server-side signed download | **BLOCKED** — same as above |
| Expired / revoked URL no longer accessible | HTTP 401 / 404 after `expires_at` or `destroy/rename` | **BLOCKED** — requires `private_download_url` or Blaze/R2 presigned URLs |

---

## 4. Recommended Post-Sprint Implementation Path (Zero-Cost vs Paid)

1. **Zero-Cost Path (Recommended for ViFarm Academic / Free Tier — Cloudflare R2 or Cloudinary Authenticated + Python Broker):**
   - Store `CLOUDINARY_API_KEY` + `CLOUDINARY_API_SECRET` **server-side only** on the Python Copyright Worker / lightweight FastAPI broker.
   - Add two authenticated endpoints verifying Firebase ID Tokens:
     - `POST /api/v1/media/sign-upload` -> returns signed upload params forcing `type="authenticated"` for new pending uploads.
     - `GET /api/v1/media/access/{videoId}` -> checks Firestore role/ownership and returns `private_download_url(..., expires_at=now+900)` (15-min TTL) for pending/restricted videos, or promotes `type="authenticated"` -> `type="upload"` only upon Admin approval (`isPublic=true`).
2. **Production Scale Path (Firebase Blaze Plan):**
   - Enable `USE_FIREBASE_STORAGE=true` in Flutter (`app_constants.dart:61`); upload pending videos to `videos/pending/{uid}/` (already governed by `firebase/storage.rules`, verified `SEC-23..25 PASS`), and publish to `videos/public/` exclusively via Admin SDK upon approval.

**Verdict for VF-V2-009-R1:** **`LIMITATION_DISCLOSED / MEDIA_PRIVACY_PROTOTYPE_BLOCKED`** — Does not block `V2_SHADOW` Release Candidate verification, **provided** all release documentation transparently states that media binaries remain `legacy_public` if URL is known until a server-side signed delivery broker or Blaze Storage is provisioned.

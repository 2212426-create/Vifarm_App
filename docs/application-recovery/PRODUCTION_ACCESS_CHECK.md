# Production access check — 19/12/2026

Target project: `mytiktokclone-f9789`.

The check was run without changing Firebase data, Rules, indexes, IAM or billing. Results:

| Capability | Result | Evidence |
|---|---|---|
| Firebase CLI account | BLOCKED in this Codex environment: `firebase login:list` reports no authorized accounts; the default config path is also protected by sandbox permissions | `docs/report-evidence/production-access-check.json` |
| gcloud account | Codex writable profile has no account; the Windows profile contains `AppData/Roaming/gcloud/credentials.db` but sandbox denies opening it for gcloud writes | same JSON |
| ADC access token | ADC JSON exists and is readable at `AppData/Roaming/gcloud/application_default_credentials.json`, but refresh fails because outbound OAuth is blocked (`WinError 10013`) | same JSON |
| Firestore/RTDB/Auth inventory | NOT RUN because no authenticated read token is visible | same JSON |
| Published Rules/indexes | NOT RUN; local canonical and `production-reference` remain the only reviewed copies | existing Rules/index evidence |
| Production writes/migrations | NONE | no write command executed |

This is a sandbox/profile boundary, not a conclusion that the user account lacks project permission. Firebase CLI has no visible token/config in the Codex profile; the Windows ADC file is present but token refresh cannot reach Google and gcloud cannot write its DB. Do not ask the user to repeat login blindly. A host-side run with network/ACL access, or a short-lived read-only access token injected into this workspace, is required. Then use a read-only inventory script with explicit collection/path allowlists, omit PII/message bodies, and save only counts/types/hashes.

The prepared inventory command is documented in `DATABASE_COMPATIBILITY.md`; it does not run automatically while authentication is unavailable.

No credential, token or service-account JSON is copied into the repository. Do not paste secrets into source or reports.

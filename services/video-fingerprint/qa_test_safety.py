"""Fail closed before destructive Firebase adapter tests; no SDK dependency."""

def require_adapter_test_environment(env):
    project = "demo-vifarm-research-contract"
    host = "127.0.0.1:8187"
    if env.get("GCLOUD_PROJECT") != project or env.get("FIRESTORE_EMULATOR_HOST") != host:
        raise RuntimeError("Adapter reset tests require GCLOUD_PROJECT=" + project + " and FIRESTORE_EMULATOR_HOST=" + host)
    if any(env.get(key) for key in ("GOOGLE_APPLICATION_CREDENTIALS", "VF_FIREBASE_CREDENTIALS")):
        raise RuntimeError("Adapter reset tests refuse credential overrides")
    return project, host

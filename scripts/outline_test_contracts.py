from pathlib import Path
p=Path('apps/mobile-flutter/test/features/video_upload/copyright_coordinator_integration_test.dart');s=p.read_text(encoding='utf-8')
# Demo tests must explicitly enable the isolated mode, never infer it from a stored token.
s=s.replace('allowDemoSessionRestoreProvider.overrideWithValue(true),','isLocalDemoModeProvider.overrideWithValue(true),\n          allowDemoSessionRestoreProvider.overrideWithValue(true),')
s=s.replace("'vf_local_demo_token'", "'local_demo_token'").replace("'vf_local_demo_user'", "'local_demo_user'").replace("'vf_copyright_api_url'", "'copyright_api_url'")
p.write_text(s,encoding='utf-8')
p=Path('apps/mobile-flutter/test/features/video_upload/wp2_wp4_wp8_upload_appeal_test.dart');s=p.read_text(encoding='utf-8')
for method in ['loadDraft','clearDraft','loadPendingRecovery','clearPendingRecovery']:
 s=s.replace(f'UploadDraftPersistence.{method}()',f"UploadDraftPersistence.{method}(ownerUid: 'creator_a')")
s=s.replace('UploadDraftPersistence.saveDraft(draft)',"UploadDraftPersistence.saveDraft(draft, ownerUid: 'creator_a')")
s=s.replace("          const PendingUploadRecovery(", "          const PendingUploadRecovery(")
needle="updatedAtMs: 1700000001000,\n          ),"
s=s.replace(needle,needle+"\n          ownerUid: 'creator_a',")
s=s.replace('        storage: _FakeStorage(),\n      );\n\n      final publicList', "        currentUid: () => 'creator_a',\n      );\n\n      final publicList")
# Visibility fixtures must meet the same explicit status gate as canonical Rules.
s=s.replace("'moderationStatus': 'approved',\n        'isPublic': true,", "'moderationStatus': 'approved',\n        'status': 'active',\n        'isPublic': true,")
# Client must not write worker-owned playback projections when enqueueing analysis.
s=s.replace("expect(videoDoc['playbackUrl'], isNotEmpty);", "expect(videoDoc.containsKey('playbackUrl'), isFalse);")
p.write_text(s,encoding='utf-8')

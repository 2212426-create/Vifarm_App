# Approved ownership acceptance — CLOSED PASS E2E 3/3

Policy verified; feature ON. Group TkSKNZo8nyrYY83APCdW is closed, owner Buyer, creator Seller, revision1, exactly two members, zero messages. All three approved operations used; no further group creation/transfer/message/compensation authorized. See approved-owner3-results.json and the current closure in VIFARM_FINAL_TEST_RESULTS.md.

## Historical conditional scope (superseded status)

# Approved conditional production ownership acceptance — 2026-12-25

The user approved exactly the three operations below and feature enablement, conditional on a verified deployment receipt and active approved policy. Current policy publication STOPPED at ownership-metadata-drift with zero policy writes; no receipt exists. Therefore feature remains OFF and actual usage is0/3. No publisher retry, group creation or transfer has occurred in this checkpoint. Use existing Chrome Seller and Edge Buyer sessions; verify actual UIDs. Do not reopen the existing closed group.

| # | Actor | One business operation | Expected result |
|---|---|---|---|
| 1 | Seller occwZFk0lCSeTt2EjHOOrG8E4vG2 | Create one clearly named TEST ownership group containing Seller and Buyer n0tpxji7SQb6Bq6Lla3LyGAnO9N2 | Exactly two members, Seller initial creator/current owner, effective ownership revision0, no messages |
| 2 | Seller | Transfer ownership once to Buyer through the main app transaction | ownerId=Buyer, ownershipRevision=1; createdBy remains Seller; memberIds and history unchanged |
| 3 | Buyer | Close that exact new group | closed=true, Buyer remains owner, creator remains Seller, two members, zero messages |

Between steps2–3, inspect both UIs and reload: Buyer gets owner controls; Seller loses management controls and retains only participant rights. Negative authorization checks use existing focused offline security evidence or non-writing UI inspection, not additional denied production writes. Buyer closing the group verifies the new owner's management capability. A transfer back is unnecessary for this minimum scope.

Allowed automatic metadata is limited to the existing create/transfer/close contract: group identity/name, createdAt, membership and owner/revision/closed fields, together with ordinary app session presence. A zero-message group has no message/read-receipt mutation to authorize. No manual or automatic test message, share, membership change, pin, additional group, order, inventory, payment or Outbox-worker action. Any unexpected auto-event must be inspected before continuing.

Exactly3 business operations, no preapproved compensation. If an ACK is missing, inspect the exact group ID, owner/revision and closed state before deciding whether any retry is safe; do not create a replacement group or repeat a transfer blindly. Keep the final closed group and its metadata. Existing group l3NMqG0pMaeDsME60zY3 and all old Chat remain untouched.

The separate live acceptance authorization is now recorded, but its policy prerequisite is unmet. No group or transfer has been performed under this scope. Created group ID, createdBy, ownerId and revision before/after are all not applicable until operation1 can safely start.

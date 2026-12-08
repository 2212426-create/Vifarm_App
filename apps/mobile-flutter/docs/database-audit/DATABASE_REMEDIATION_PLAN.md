# DATABASE REMEDIATION PLAN — VIFARM ECOSYSTEM

**Document Version**: 1.0  
**Phase**: Action Plan for Remediation & Pre-Feature Readiness  

---

## 1. Remediation Action Items Matrix

| Item ID | Category | Target Component | Remediation Description | Priority | Status |
|---|---|---|---|---|---|
| **REM-01** | Security | Git Version Control | Created `firestore.rules`, `database.rules.json`, and `storage.rules` in repository root. | **P0 (Critical)** | **COMPLETED** |
| **REM-02** | Data Types | `OrderModel.fromMap` | Wrapped `items` map deserialization in `Map<String, dynamic>.from(...)` to eliminate `_Map` cast risks. | **P1 (High)** | **COMPLETED** |
| **REM-03** | Data Types | `StoreModel.fromMap` | Wrapped `auditHistory` map deserialization in `Map<String, dynamic>.from(...)` to eliminate `_Map` cast risks. | **P1 (High)** | **COMPLETED** |
| **REM-04** | Indexing | Firebase Console | Register composite indexes for multi-field queries in Search and Marketplace. | **P2 (Medium)** | **RECOMMENDED** |
| **REM-05** | Cleanup | Legacy Collections | Create read-only script to audit legacy collections (`public_profiles`, `comment_likes`). | **P3 (Low)** | **RECOMMENDED** |

---

## 2. Implementation Guidelines & Verification Criteria

- **REM-01 (Security Rules)**: Rules are committed to version control and ready for deployment via Firebase CLI (`firebase deploy --only firestore:rules,database,storage`).
- **REM-02 & REM-03 (Safe Map Casting)**: Applied to `OrderModel` and `StoreModel`. Verified via `flutter analyze` and `flutter test`.
- **REM-04 (Composite Index Registration)**: Prevents `failed-precondition` errors on compound Firestore queries.

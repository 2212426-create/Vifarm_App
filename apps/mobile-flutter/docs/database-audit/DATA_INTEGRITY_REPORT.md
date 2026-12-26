# DATA INTEGRITY REPORT — VIFARM ECOSYSTEM

**Document Version**: 1.0  
**Scope**: Data Type Safety, Serialization, Model Casting, Cross-Database Referencing  

---

## 1. Data Integrity & Serialization Findings

| Finding ID | Category | Affected Entity | Vulnerability Description | Status |
|---|---|---|---|---|
| **INT-01** | Strict Map Casting | `OrderModel.fromMap` | `OrderItemSnapshot.fromMap(e as Map<String, dynamic>)` failed when nested maps were returned as `_Map<dynamic, dynamic>`. | **FIXED** |
| **INT-02** | Strict Map Casting | `StoreModel.fromMap` | `StoreAuditLog.fromMap(e as Map<String, dynamic>)` failed when `auditHistory` elements were returned as `_Map<dynamic, dynamic>`. | **FIXED** |
| **INT-03** | Parallel Data Duplication | `users` vs `profiles` | Display name & avatar exist in both `users` and `profiles` collections. | **MONITORED** |
| **INT-04** | Legacy Node Redundancy | `public_profiles` / `comment_likes` | Legacy Firestore collections from older Android version coexist in DB. | **LEGACY READ-ONLY** |
| **INT-05** | Shared Video Ref Integrity | `VideoShareCard` | Resolved premature "Video không còn tồn tại" by providing fallback metadata from message payload. | **REMEDIATED (TASK-04)** |
| **INT-06** | Product Variant Map Casting | `ProductModel.fromMap` | Resolved product detail parse failure for products with variants (e.g. Dâu sấy) by safe map casting. | **REMEDIATED (TASK-05)** |

---

## 2. Integrity Verification Details

1. **OrderModel & StoreModel Safe Map Deserialization**:
   - Refactored `OrderModel.fromMap` and `StoreModel.fromMap` using `Map<String, dynamic>.from(e as Map)`.
   - Guaranteed that nested lists containing maps (e.g., order items, audit history) parse without throwing `TypeError`.

2. **Store Chat Recipient Resolving**:
   - Confirmed `ChatScreen` resolves chat recipient using `StoreModel.ownerId` (User UID) instead of `StoreModel.storeId`.
   - Prevented message delivery to non-existent user IDs.

3. **Shared Video Messages**:
   - Verified that `VideoShareCard` uses fallback metadata (`videoUri`, `thumbnailUri`, `description`, `authorUsername`) embedded in message payload when video document fetch is delayed or pending moderation.

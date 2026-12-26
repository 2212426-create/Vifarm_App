# DATABASE RELATIONSHIPS & ERD — VIFARM ECOSYSTEM

**Document Version**: 1.0  
**Scope**: Entity-Relationship Diagram across Firebase Auth, Firestore, Realtime DB, Storage, and Cloudinary  

---

## 1. System Entity Relationship Diagram (Mermaid)

```mermaid
erDiagram
    FIREBASE_AUTH ||--|| USERS : "auth.uid = users.uid"
    USERS ||--|| PROFILES : "users.uid = profiles.userId"
    PROFILES ||--o{ PRODUCTS : "profiles.userId = products.sellerId"
    PROFILES ||--o{ STORES : "profiles.userId = stores.ownerId"
    STORES ||--o{ PRODUCTS : "stores.storeId = products.storeId"
    PROFILES ||--o{ ORDERS_BUYER : "profiles.userId = orders.buyerId"
    PROFILES ||--o{ ORDERS_SELLER : "profiles.userId = orders.sellerId"
    PRODUCTS ||--o{ ORDERS : "products.id = order_item.productId"
    
    PROFILES ||--o{ VIDEOS : "profiles.userId = videos.authorId"
    VIDEOS ||--o{ COMMENTS : "videos.videoId = comments.videoId"
    PROFILES ||--o{ COMMENTS : "profiles.userId = comments.authorId"
    
    PROFILES ||--o{ RTDB_CHATS : "profiles.userId = chats.senderId/receiverId"
    PROFILES ||--o{ GROUP_CHATS : "profiles.userId = chats.memberIds"
    GROUP_CHATS ||--o{ GROUP_MESSAGES : "chats.groupId = messages.groupId"

    VIDEOS ||--o{ GROUP_MESSAGES : "videos.videoId = metadata.videoId"
    VIDEOS ||--o{ RTDB_CHATS : "videos.videoId = metadata.videoId"
    
    VIDEOS }|..|| CLOUDINARY : "videos.videoUri = cloudinary.url"
    PROFILES }|..|| FIREBASE_STORAGE : "profiles.avatarUrl = storage.path"
    PRODUCTS }|..|| FIREBASE_STORAGE : "products.images = storage.path"
    STORES }|..|| FIREBASE_STORAGE : "stores.avatarUrl/coverUrl = storage.path"
```

---

## 2. Key Foreign & Reference Key Links

| Source Collection/Node | Source Field | Target Collection/Node | Target Field | Link Type |
|---|---|---|---|---|
| `users` | `uid` | Firebase Auth | `uid` | 1-to-1 |
| `profiles` | `userId` | `users` | `uid` | 1-to-1 |
| `stores` | `ownerId` | `users` | `uid` | 1-to-1 (per merchant) |
| `products` | `sellerId` | `users` | `uid` | Many-to-1 |
| `products` | `storeId` | `stores` | `storeId` | Many-to-1 |
| `orders` | `buyerId` / `sellerId` | `users` | `uid` | Many-to-1 |
| `videos` | `authorId` | `users` | `uid` | Many-to-1 |
| `comments` | `videoId` | `videos` | `videoId` | Many-to-1 |
| `comments` | `authorId` | `users` | `uid` | Many-to-1 |
| `chats` (group) | `createdBy` | `users` | `uid` | Many-to-1 |
| `Chats/{roomId}` (RTDB) | `senderId` / `receiverId` | `users` | `uid` | Foreign UID Ref |
| `Chats/{roomId}` (RTDB) | `metadata.videoId` | `videos` | `videoId` | Optional Shared Ref |

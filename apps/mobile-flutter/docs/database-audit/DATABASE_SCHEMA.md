# DATABASE SCHEMA & DATA DICTIONARY — VIFARM ECOSYSTEM

**Document Version**: 1.0  
**Scope**: Cloud Firestore, Realtime Database, Firebase Storage, and Cloudinary  

---

## 1. Cloud Firestore Collections

### 1.1 Collection: `users`
- **Primary Key**: `uid` (Firebase Authentication User ID)
- **Role**: Credentials, email, and security role.

| Field Name | Type | Required | Description |
|---|---|---|---|
| `uid` | String | Yes | User Document ID |
| `username` | String | Yes | Unique handle |
| `email` | String | Yes | Account email address |
| `fullname` | String | No | Display name |
| `avatar` / `avatarUrl` | String | No | Avatar image URL |
| `birthdate` | String | No | Birthdate formatted string |
| `role` | String | No | Account role (`user`, `seller`, `admin`) |

---

### 1.2 Collection: `profiles`
- **Primary Key**: `uid` (Firebase Authentication User ID)
- **Role**: Public social profile and follow statistics.

| Field Name | Type | Required | Description |
|---|---|---|---|
| `userId` | String | Yes | Profile Owner User ID |
| `username` | String | Yes | Public handle |
| `fullname` | String | No | Display name |
| `bio` | String | No | User biography |
| `avatar` / `avatarUrl` | String | No | Avatar HTTPS URL |
| `followers` | Integer | Yes | Count of followers |
| `following` | Integer | Yes | Count of following |
| `likes` | Integer | Yes | Total received likes |

#### Subcollection: `profiles/{uid}/followers/{followerUid}`
- **Document ID**: `followerUid`
- **Fields**: `userID: String`

#### Subcollection: `profiles/{uid}/following/{followingUid}`
- **Document ID**: `followingUid`
- **Fields**: `userID: String`

---

### 1.3 Collection: `products`
- **Primary Key**: `id` (Document ID)
- **Role**: Marketplace product listings.

| Field Name | Type | Required | Description |
|---|---|---|---|
| `id` | String | Yes | Product Document ID |
| `storeId` | String | Yes | Merchant Store Document ID |
| `sellerId` | String | Yes | Seller Account User ID |
| `sellerName` | String | No | Seller Display Name |
| `name` | String | Yes | Product Title |
| `description` | String | Yes | Detailed Description |
| `images` | List<String> | Yes | List of HTTPS image URLs |
| `category` | String | Yes | Agricultural category |
| `variants` | List<Map> | No | Product variants (`variantId`, `name`, `price`, `stock`, `weightKg`) |
| `saleType` | String | Yes | Pricing mode (`fixed_price` or `quote_required`) |
| `listedPrice` | Integer | Yes | Listed Price in VND |
| `referencePrice` | Integer | Yes | Reference Price in VND |
| `stock` | Integer | Yes | Inventory quantity |
| `unit` | String | Yes | Unit of measure (`kg`, `bao`, `chai`) |
| `region` | String | Yes | Geographic location/region |
| `status` | String | Yes | Visibility status (`active`, `hidden`) |
| `moderationStatus` | String | Yes | Moderation status (`pending`, `approved`, `rejected`) |
| `createdAt` | Integer | Yes | Timestamp in ms |

---

### 1.4 Collection: `stores`
- **Primary Key**: `storeId`
- **Role**: Merchant store profile and business verification.

| Field Name | Type | Required | Description |
|---|---|---|---|
| `storeId` | String | Yes | Store Document ID |
| `ownerId` | String | Yes | Store Owner User ID |
| `storeName` | String | Yes | Business Title |
| `avatarUrl` | String | No | Store Logo HTTPS URL |
| `coverUrl` | String | No | Cover Banner HTTPS URL |
| `description` | String | No | Store Description |
| `region` | String | Yes | Region |
| `address` | String | Yes | Physical Address |
| `latitude` | Double | No | GPS Latitude |
| `longitude` | Double | No | GPS Longitude |
| `status` | String | Yes | Moderation state (`draft`, `pending`, `needs_changes`, `approved`, `rejected`) |
| `operatingStatus` | String | Yes | Operational state (`active`, `suspended`, `closed`) |
| `auditHistory` | List<Map> | No | Historical review log snapshots |
| `version` | Integer | Yes | Review submission version |

---

### 1.5 Collection: `orders`
- **Primary Key**: `id`
- **Role**: Product purchase orders.

| Field Name | Type | Required | Description |
|---|---|---|---|
| `id` | String | Yes | Order Document ID |
| `buyerId` | String | Yes | Buyer User ID |
| `sellerId` | String | Yes | Seller User ID |
| `storeId` | String | No | Merchant Store Document ID |
| `items` | List<Map> | Yes | Order item snapshots (`productId`, `productName`, `price`, `quantity`, `itemTotal`) |
| `itemTotal` | Integer | Yes | Item sum in VND |
| `shippingFee` | Integer | Yes | Shipping cost in VND |
| `grandTotal` | Integer | Yes | Grand Total in VND |
| `fulfillmentType` | String | Yes | Delivery method (`pickup`, `agreed_delivery`) |
| `paymentMethod` | String | Yes | Payment method (`cod`, `pickup_pay`) |
| `status` | String | Yes | Order status |

---

## 2. Realtime Database Nodes

1. **`Chats/{roomId}/{messageId}`**: 1-to-1 Direct Messages (`senderId`, `receiverId`, `message`, `timestamp`, `type`, `metadata`).
2. **`ChatList/{userId}/{otherUserId}`**: Conversation inbox previews (`lastMessage`, `timestamp`, `unreadCount`).
3. **`presence/{userId}`**: Realtime online state (`isOnline`, `lastSeen`).
4. **`typing/{roomId}_{userId}`**: Realtime typing state boolean.

---

## 3. Storage Paths & Cloudinary Integration

- **Firebase Storage**:
  - `avatars/{userId}.jpg`
  - `products/{sellerId}/{timestamp}.jpg`
  - `stores/{ownerId}/avatar_{timestamp}.jpg`
  - `stores/{ownerId}/cover_{timestamp}.jpg`
  - `stores/{ownerId}/docs/{timestamp}_{fileName}`
  - `group_avatars/{timestamp}.jpg`
- **Cloudinary**:
  - Video stream URLs (`videoUri`) and generated thumbnails (`thumbnailUri`).

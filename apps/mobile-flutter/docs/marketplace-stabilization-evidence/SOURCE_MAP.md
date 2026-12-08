# Marketplace source map (mã thực tế)

Đọc trực tiếp từ repository; không suy ra dữ liệu production hoặc quyền Rules đang deploy.

## products

| Nhóm | File thực tế |
|---|---|
| layouts | `lib/features/products/layouts/edit_product_screen.dart`<br>`lib/features/products/layouts/marketplace_screen.dart`<br>`lib/features/products/layouts/product_detail_screen.dart` |
| models | `lib/features/products/models/product_model.dart` |
| repositories | `lib/features/products/repositories/product_repository.dart` |
| widgets | `lib/features/products/widgets/product_bottom_sheet.dart` |

## store

| Nhóm | File thực tế |
|---|---|
| layouts | `lib/features/store/layouts/admin_store_review_screen.dart`<br>`lib/features/store/layouts/public_store_screen.dart`<br>`lib/features/store/layouts/seller_orders_screen.dart`<br>`lib/features/store/layouts/seller_overview_screen.dart`<br>`lib/features/store/layouts/seller_products_screen.dart`<br>`lib/features/store/layouts/seller_store_settings_screen.dart`<br>`lib/features/store/layouts/store_registration_screen.dart` |
| models | `lib/features/store/models/store_model.dart` |
| repositories | `lib/features/store/repositories/store_repository.dart` |
| providers | `lib/features/store/providers/app_mode_provider.dart` |

## cart

| Nhóm | File thực tế |
|---|---|
| layouts | `lib/features/cart/layouts/cart_screen.dart` |
| models | `lib/features/cart/models/cart_model.dart`<br>`lib/features/cart/models/cart_validation.dart` |
| repositories | `lib/features/cart/repositories/cart_repository.dart` |
| providers | `lib/features/cart/providers/cart_provider.dart` |

## orders

| Nhóm | File thực tế |
|---|---|
| layouts | `lib/features/orders/layouts/checkout_screen.dart`<br>`lib/features/orders/layouts/order_detail_screen.dart`<br>`lib/features/orders/layouts/orders_screen.dart` |
| models | `lib/features/orders/models/order_model.dart`<br>`lib/features/orders/models/order_policy.dart` |
| repositories | `lib/features/orders/repositories/order_repository.dart` |

## quote_requests

| Nhóm | File thực tế |
|---|---|
| layouts | `lib/features/quote_requests/layouts/quote_requests_screen.dart` |
| models | `lib/features/quote_requests/models/quote_model.dart` |
| repositories | `lib/features/quote_requests/repositories/quote_repository.dart` |
| widgets | `lib/features/quote_requests/widgets/quote_card_widget.dart` |

## search

| Nhóm | File thực tế |
|---|---|
| layouts | `lib/features/search/layouts/search_screen.dart` |
| repositories | `lib/features/search/repositories/search_repository.dart` |
| providers | `lib/features/search/providers/search_provider.dart` |
| widgets | `lib/features/search/widgets/trending_tags.dart` |

## chat

| Nhóm | File thực tế |
|---|---|
| layouts | `lib/features/chat/layouts/chat_screen.dart`<br>`lib/features/chat/layouts/group_chat_screen.dart`<br>`lib/features/chat/layouts/group_management_screen.dart`<br>`lib/features/chat/layouts/group_settings_screen.dart`<br>`lib/features/chat/layouts/inbox_placeholder.dart`<br>`lib/features/chat/layouts/inbox_screen.dart`<br>`lib/features/chat/layouts/notifications_screen.dart`<br>`lib/features/chat/layouts/shared_video_player_screen.dart` |
| models | `lib/features/chat/models/chat_message_model.dart`<br>`lib/features/chat/models/chat_preview_model.dart`<br>`lib/features/chat/models/chat_read_state.dart`<br>`lib/features/chat/models/notification_model.dart` |
| repositories | `lib/features/chat/repositories/chat_repository.dart`<br>`lib/features/chat/repositories/group_chat_repository.dart` |
| providers | `lib/features/chat/providers/chat_provider.dart` |
| widgets | `lib/features/chat/widgets/active_users_row.dart`<br>`lib/features/chat/widgets/add_members_sheet.dart`<br>`lib/features/chat/widgets/chat_bubble.dart`<br>`lib/features/chat/widgets/chat_connection_banner.dart`<br>`lib/features/chat/widgets/chat_list_tile.dart`<br>`lib/features/chat/widgets/chat_options_popup.dart`<br>`lib/features/chat/widgets/create_group_bottom_sheet.dart`<br>`lib/features/chat/widgets/member_management_sheet.dart`<br>`lib/features/chat/widgets/notification_tile.dart`<br>`lib/features/chat/widgets/typing_indicator.dart`<br>`lib/features/chat/widgets/video_share_bottom_sheet.dart`<br>`lib/features/chat/widgets/video_share_card.dart` |

## profile

| Nhóm | File thực tế |
|---|---|
| layouts | `lib/features/profile/layouts/edit_field_screen.dart`<br>`lib/features/profile/layouts/edit_profile_screen.dart`<br>`lib/features/profile/layouts/follow_list_screen.dart`<br>`lib/features/profile/layouts/profile_placeholder.dart`<br>`lib/features/profile/layouts/profile_screen.dart` |
| repositories | `lib/features/profile/repositories/profile_repository.dart` |
| providers | `lib/features/profile/providers/profile_provider.dart` |
| widgets | `lib/features/profile/widgets/avatar_preview_dialog.dart` |

## video_feed

| Nhóm | File thực tế |
|---|---|
| layouts | `lib/features/video_feed/layouts/single_video_screen.dart`<br>`lib/features/video_feed/layouts/video_feed_placeholder.dart`<br>`lib/features/video_feed/layouts/video_feed_screen.dart` |
| models | `lib/features/video_feed/models/ad_booking_model.dart`<br>`lib/features/video_feed/models/ad_model.dart`<br>`lib/features/video_feed/models/advertiser_model.dart`<br>`lib/features/video_feed/models/feed_item.dart`<br>`lib/features/video_feed/models/video_access.dart`<br>`lib/features/video_feed/models/video_model.dart`<br>`lib/features/video_feed/models/video_summary_model.dart` |
| repositories | `lib/features/video_feed/repositories/video_repository.dart` |
| providers | `lib/features/video_feed/providers/video_provider.dart` |
| widgets | `lib/features/video_feed/widgets/ad_player_widget.dart`<br>`lib/features/video_feed/widgets/feed_author_avatar.dart`<br>`lib/features/video_feed/widgets/video_action_bar.dart`<br>`lib/features/video_feed/widgets/video_overlay.dart`<br>`lib/features/video_feed/widgets/video_playback_overlay.dart`<br>`lib/features/video_feed/widgets/video_player_widget.dart` |

## video_upload

| Nhóm | File thực tế |
|---|---|
| layouts | `lib/features/video_upload/layouts/camera_screen.dart`<br>`lib/features/video_upload/layouts/video_description_screen.dart` |
| repositories | `lib/features/video_upload/repositories/legacy_hashtag_fixer.dart`<br>`lib/features/video_upload/repositories/upload_repository.dart` |
| providers | `lib/features/video_upload/providers/upload_provider.dart` |

## Route liên quan

- `/marketplace`
- `/seller/overview`
- `/seller/products`
- `/seller/orders`
- `/seller/messages`
- `/seller/store`
- `/store/register`
- `/store/:storeId`
- `/search`
- `/profile`
- `/admin/stores`
- `/admin/store/:storeId/review`
- `/marketplace/products/create`
- `/marketplace/products/edit/:productId`
- `/marketplace/products/:productId`
- `/cart`
- `/checkout`
- `/orders`
- `/orders/:orderId`
- `/quote-requests`
- `/video/description`
- `/video/:videoId`
- `/user/:userId`
- `/user/:userId/followers`
- `/user/:userId/following`
- `/profile/edit`
- `/profile/edit/:field`
- `/chat/:receiverId`
- `/groupchat/:groupId`

## Collection/node tham chiếu trong source liên quan

- `ChatList`: `lib/features/chat/repositories/chat_repository.dart`, `lib/features/chat/widgets/chat_list_tile.dart`
- `ChatList/$currentUid/$other/isRead`: `lib/features/chat/widgets/chat_list_tile.dart`
- `ChatList/$viewerId/$otherUserId`: `lib/features/chat/repositories/chat_repository.dart`
- `ChatMembers/$roomId`: `lib/features/chat/repositories/chat_repository.dart`
- `Chats`: `lib/features/chat/repositories/chat_repository.dart`
- `Chats/$roomId`: `lib/features/chat/repositories/chat_repository.dart`
- `carts`: `lib/features/cart/repositories/cart_repository.dart`, `lib/features/orders/repositories/order_repository.dart`
- `chats`: `lib/features/chat/layouts/group_chat_screen.dart`, `lib/features/chat/layouts/group_management_screen.dart`, `lib/features/chat/layouts/group_settings_screen.dart`, `lib/features/chat/providers/chat_provider.dart`, `lib/features/chat/repositories/chat_repository.dart`, `lib/features/chat/repositories/group_chat_repository.dart`, `lib/features/chat/widgets/chat_list_tile.dart`, `lib/features/chat/widgets/create_group_bottom_sheet.dart`
- `orders`: `lib/features/orders/repositories/order_repository.dart`
- `products`: `lib/features/cart/repositories/cart_repository.dart`, `lib/features/orders/repositories/order_repository.dart`, `lib/features/products/repositories/product_repository.dart`, `lib/features/quote_requests/repositories/quote_repository.dart`, `lib/features/search/repositories/search_repository.dart`
- `profiles`: `lib/features/chat/widgets/chat_list_tile.dart`, `lib/features/search/repositories/search_repository.dart`, `lib/features/video_upload/layouts/video_description_screen.dart`
- `quote_requests`: `lib/features/orders/repositories/order_repository.dart`, `lib/features/quote_requests/repositories/quote_repository.dart`
- `stores`: `lib/features/cart/repositories/cart_repository.dart`, `lib/features/orders/repositories/order_repository.dart`, `lib/features/products/repositories/product_repository.dart`, `lib/features/search/repositories/search_repository.dart`, `lib/features/store/repositories/store_repository.dart`
- `videos`: `lib/features/chat/repositories/chat_repository.dart`, `lib/features/chat/widgets/video_share_card.dart`, `lib/features/search/repositories/search_repository.dart`, `lib/features/video_upload/layouts/video_description_screen.dart`, `lib/features/video_upload/repositories/upload_repository.dart`

## Admin Web (chỉ đọc, không chỉnh sửa)

- `apps/admin-web/src/pages/Products.tsx`: đọc `products`, cập nhật moderationStatus/status/rejectionReason.
- `apps/admin-web/src/pages/StoreModeration.tsx`: đọc `stores`, xét duyệt trạng thái cửa hàng.
- Không có bằng chứng phiên này đã đăng nhập Admin, deploy Rules hoặc chạy nghiệp vụ duyệt trên server.

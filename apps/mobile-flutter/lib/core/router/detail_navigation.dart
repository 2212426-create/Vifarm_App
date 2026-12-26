import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// Safe destinations for a detail page opened without an in-app history stack.
String detailFallback(String location) {
  final parts = Uri.parse(location).pathSegments;
  if (parts.isEmpty) return '/home';
  final section = parts.first;
  final id = parts.length > 1 ? Uri.encodeComponent(parts[1]) : '';
  return switch (section) {
    'settings' => parts.length > 1 ? '/settings' : '/my-farm',
    'chat' || 'groupchat' || 'notifications' || 'shared-videos' => '/inbox',
    'group-settings' => id.isNotEmpty ? '/groupchat/$id' : '/inbox',
    'group-management' => id.isNotEmpty ? '/group-settings/$id' : '/inbox',
    'checkout' => '/cart',
    'cart' => '/marketplace',
    'addresses' => parts.length > 1 ? '/addresses' : '/my-farm',
    'orders' => parts.length > 1 ? '/orders' : '/my-farm',
    'quote-requests' ||
    'saved-techniques' ||
    'my-copyright-videos' => '/my-farm',
    'journal' => parts.length > 2 ? '/journal/$id' : '/my-farm',
    'profile' => parts.length > 2 ? '/profile/edit' : '/my-farm',
    'user' => parts.length > 2 ? '/user/$id' : '/home',
    'marketplace' =>
      parts.contains('edit') || parts.contains('create')
          ? '/seller/products'
          : '/marketplace',
    'store' => id == 'register' ? '/my-farm' : '/marketplace',
    'seller' => '/seller/overview',
    'admin' => parts.length > 2 ? '/admin/stores' : '/my-farm',
    _ => '/home',
  };
}

Future<void> leaveDetail(BuildContext context, {String? fallback}) async {
  // maybePop consults PopScope even for a direct-link first route. A blocked
  // form owns its discard confirmation; only an unhandled root Back falls back.
  final handled = await Navigator.of(context).maybePop();
  if (!handled && context.mounted) {
    context.go(
      fallback ?? detailFallback(GoRouterState.of(context).uri.toString()),
    );
  }
}

class DetailBackButton extends StatelessWidget {
  const DetailBackButton({super.key, this.fallback});
  final String? fallback;
  @override
  Widget build(BuildContext context) =>
      BackButton(onPressed: () => leaveDetail(context, fallback: fallback));
}

/// Shared detail header: regular push/pop is preserved, direct links can exit.
class DetailAppBar extends AppBar {
  DetailAppBar({
    super.key,
    super.title,
    super.actions,
    super.bottom,
    super.backgroundColor,
    super.foregroundColor,
    super.elevation,
    super.centerTitle,
    super.titleSpacing,
    super.iconTheme,
    super.actionsIconTheme,
    super.toolbarHeight,
    Widget? leading,
    String? fallback,
    super.automaticallyImplyLeading = false,
  }) : super(leading: leading ?? DetailBackButton(fallback: fallback));
}

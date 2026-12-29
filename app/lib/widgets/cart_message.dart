import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../core/theme/app_colors.dart';

/// Says what went into the cart, then goes away by itself. A new message
/// replaces the one on screen, so quick taps never queue up behind each other.
void showAddedToCart(BuildContext context, String what) {
  ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(SnackBar(
      content: Text('$what added to cart'),
      duration: const Duration(seconds: 2),
      persist: false, // Flutter otherwise keeps a message with a button until it is closed
      action: SnackBarAction(label: 'View cart', textColor: AppColors.primaryOrange, onPressed: () => context.go('/cart')),
    ));
}

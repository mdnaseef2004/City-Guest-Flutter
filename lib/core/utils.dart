import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

class AppUtils {
  /// Rewrites public Supabase Storage object URLs to lightweight rendered thumbnails
  /// to avoid downloading multi-megabyte originals for cards and avatars.
  static String optimizePhotoUrl(String url, {int width = 280, int quality = 65}) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return trimmed;
    if (!trimmed.contains('.supabase.co/storage/v1/object/public/')) {
      return trimmed;
    }
    final transformed = trimmed.replaceFirst(
      '/storage/v1/object/public/',
      '/storage/v1/render/image/public/',
    );
    final sep = transformed.contains('?') ? '&' : '?';
    return '$transformed${sep}width=$width&quality=$quality';
  }

  static String formatDate(DateTime? date) {
    if (date == null) return '-';
    return DateFormat('dd MMM yyyy').format(date);
  }

  static String formatDateTime(DateTime? date) {
    if (date == null) return '-';
    return DateFormat('dd MMM yyyy, hh:mm a').format(date);
  }

  static String formatCurrency(num? amount) {
    if (amount == null || amount == 0) return '₹0';
    final formatter = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);
    return formatter.format(amount);
  }

  static void showSnackBar(
    BuildContext context,
    String message, {
    bool isError = false,
    IconData? icon,
    Duration duration = const Duration(seconds: 4),
  }) {
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        duration: duration,
        content: Row(
          children: [
            Icon(
              icon ?? (isError ? Icons.error_outline_rounded : Icons.check_circle_outline_rounded),
              color: Colors.white,
              size: 20,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13, color: Colors.white),
              ),
            ),
          ],
        ),
        backgroundColor: isError ? const Color(0xFFDC2626) : const Color(0xFF18181B),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        margin: const EdgeInsets.all(16),
      ),
    );
  }
}

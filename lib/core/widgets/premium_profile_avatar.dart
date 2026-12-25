import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../config/constants.dart';
import 'optimized_network_image.dart';

/// Sleek, high-DPI circular profile avatar with subtle dual-tone rim,
/// face-centered portrait framing, soft ambient shadow, and neatly seated
/// online status indicator.
class PremiumProfileAvatar extends StatefulWidget {
  final String? imageUrl;
  final String name;
  final double size;
  final Color? ringGapColor;
  final VoidCallback? onTap;
  final String tooltip;
  final bool showOnlineDot;

  const PremiumProfileAvatar({
    super.key,
    required this.imageUrl,
    required this.name,
    this.size = 44,
    this.ringGapColor,
    this.onTap,
    this.tooltip = 'Profile Settings',
    this.showOnlineDot = true,
  });

  @override
  State<PremiumProfileAvatar> createState() => _PremiumProfileAvatarState();
}

class _PremiumProfileAvatarState extends State<PremiumProfileAvatar> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final gapBg = widget.ringGapColor ?? (isDark ? const Color(0xFF16171A) : const Color(0xFFFAF8F5));
    final initial = widget.name.trim().isNotEmpty ? widget.name.trim()[0].toUpperCase() : 'U';
    final hasPic = widget.imageUrl != null && widget.imageUrl!.trim().isNotEmpty;
    final dotSize = (widget.size * 0.22).clamp(8.5, 11.5);

    final Widget fallbackAvatar = Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: isDark
              ? [const Color(0xFF27272A), const Color(0xFF18181B)]
              : [const Color(0xFF18181B), const Color(0xFF27272A)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      alignment: Alignment.center,
      child: Text(
        initial,
        style: GoogleFonts.plusJakartaSans(
          color: Colors.white,
          fontWeight: FontWeight.w800,
          fontSize: widget.size * 0.38,
        ),
      ),
    );

    final avatarBody = MouseRegion(
      cursor: widget.onTap != null ? SystemMouseCursors.click : MouseCursor.defer,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _hovered && widget.onTap != null ? 1.05 : 1.0,
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          child: SizedBox(
            width: widget.size,
            height: widget.size,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  width: widget.size,
                  height: widget.size,
                  padding: const EdgeInsets.all(1.9),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      colors: isDark
                          ? [const Color(0xFF34D399), const Color(0xFF52525B)]
                          : [const Color(0xFF18181B), const Color(0xFF10B981)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.10),
                        blurRadius: 10,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: Container(
                    padding: const EdgeInsets.all(1.6),
                    decoration: BoxDecoration(
                      color: gapBg,
                      shape: BoxShape.circle,
                    ),
                    child: ClipOval(
                      child: hasPic
                          ? OptimizedNetworkImage(
                              imageUrl: widget.imageUrl!,
                              fit: BoxFit.cover,
                              alignment: const Alignment(0, -0.22),
                              filterQuality: FilterQuality.high,
                              transformWidth: 320,
                              transformQuality: 85,
                              cacheWidth: 260,
                              cacheHeight: 260,
                              fallback: fallbackAvatar,
                            )
                          : fallbackAvatar,
                    ),
                  ),
                ),
                if (widget.showOnlineDot)
                  Positioned(
                    right: 0,
                    bottom: 0,
                    child: Container(
                      width: dotSize,
                      height: dotSize,
                      decoration: BoxDecoration(
                        color: AppColors.accent,
                        shape: BoxShape.circle,
                        border: Border.all(color: gapBg, width: 1.8),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );

    if (widget.onTap == null) return avatarBody;
    return Tooltip(
      message: widget.tooltip,
      child: avatarBody,
    );
  }
}

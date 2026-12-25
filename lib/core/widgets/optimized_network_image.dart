import 'package:flutter/material.dart';
import '../utils.dart';

/// Displays a network image using Supabase Storage thumbnail transformations
/// with smooth fade-in, lightweight placeholder, and automatic fallback to the
/// original URL if the transformed URL fails.
class OptimizedNetworkImage extends StatefulWidget {
  final String imageUrl;
  final BoxFit fit;
  final AlignmentGeometry alignment;
  final FilterQuality filterQuality;
  final double? width;
  final double? height;
  final int transformWidth;
  final int transformQuality;
  final int? cacheWidth;
  final int? cacheHeight;
  final Widget? placeholder;
  final Widget? fallback;

  const OptimizedNetworkImage({
    super.key,
    required this.imageUrl,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
    this.filterQuality = FilterQuality.medium,
    this.width,
    this.height,
    this.transformWidth = 280,
    this.transformQuality = 65,
    this.cacheWidth,
    this.cacheHeight,
    this.placeholder,
    this.fallback,
  });

  @override
  State<OptimizedNetworkImage> createState() => _OptimizedNetworkImageState();
}

class _OptimizedNetworkImageState extends State<OptimizedNetworkImage> {
  bool _useOriginalFallback = false;

  @override
  void didUpdateWidget(covariant OptimizedNetworkImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.imageUrl != widget.imageUrl) {
      _useOriginalFallback = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final rawUrl = widget.imageUrl.trim();
    if (rawUrl.isEmpty) {
      return widget.fallback ?? const SizedBox.shrink();
    }

    final optimizedUrl = AppUtils.optimizePhotoUrl(
      rawUrl,
      width: widget.transformWidth,
      quality: widget.transformQuality,
    );
    final activeUrl = _useOriginalFallback ? rawUrl : optimizedUrl;

    return Image.network(
      activeUrl,
      fit: widget.fit,
      alignment: widget.alignment,
      width: widget.width,
      height: widget.height,
      cacheWidth: widget.cacheWidth,
      cacheHeight: widget.cacheHeight,
      filterQuality: widget.filterQuality,
      frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
        final bool isLoaded = wasSynchronouslyLoaded || frame != null;
        if (wasSynchronouslyLoaded) return child;
        return Stack(
          fit: StackFit.expand,
          children: [
            if (!isLoaded && widget.placeholder != null) widget.placeholder!,
            AnimatedOpacity(
              opacity: isLoaded ? 1.0 : 0.0,
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOut,
              child: child,
            ),
          ],
        );
      },
      errorBuilder: (context, error, stackTrace) {
        if (!_useOriginalFallback && optimizedUrl != rawUrl) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              setState(() => _useOriginalFallback = true);
            }
          });
          return widget.placeholder ?? const SizedBox.shrink();
        }
        return widget.fallback ?? const SizedBox.shrink();
      },
    );
  }
}

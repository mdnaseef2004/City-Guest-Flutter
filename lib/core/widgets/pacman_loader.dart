import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Native Flutter recreation of the Framer `PacmanLoader` component:
/// five colorful dots (`#F2D75C`, `#FF5A5F`, `#4C9AFF`, `#FF9B42`, `#F58BCB`)
/// consumed sequentially as Pac-Man steps across and adopts each eaten dot's color.
class PacmanLoader extends StatefulWidget {
  final double width;
  final double height;
  final double speed;
  final Color? monochromeColor;
  final String? label;

  const PacmanLoader({
    super.key,
    this.width = 168,
    this.height = 46,
    this.speed = 1.0,
    this.monochromeColor,
    this.label,
  });

  const PacmanLoader.mini({
    super.key,
    this.width = 48,
    this.height = 18,
    this.speed = 1.15,
    Color color = Colors.white,
  })  : monochromeColor = color,
        label = null;

  @override
  State<PacmanLoader> createState() => _PacmanLoaderState();
}

class _PacmanLoaderState extends State<PacmanLoader> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  static const List<Color> _defaultDotColors = [
    Color(0xFFF2D75C), // dot1: yellow
    Color(0xFFFF5A5F), // dot2: red
    Color(0xFF4C9AFF), // dot3: blue
    Color(0xFFFF9B42), // dot4: orange
    Color(0xFFF58BCB), // dot5: pink
  ];

  @override
  void initState() {
    super.initState();
    final ms = (2500 / math.max(0.25, widget.speed)).round();
    _controller = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: ms),
    )..repeat();
  }

  @override
  void didUpdateWidget(covariant PacmanLoader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.speed != widget.speed) {
      final ms = (2500 / math.max(0.25, widget.speed)).round();
      _controller
        ..duration = Duration(milliseconds: ms)
        ..repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final body = SizedBox(
      width: widget.width,
      height: widget.height,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          return CustomPaint(
            painter: _PacmanPainter(
              progress: _controller.value,
              dotColors: _defaultDotColors,
              monochromeColor: widget.monochromeColor,
              isDark: isDark,
            ),
          );
        },
      ),
    );

    if (widget.label == null || widget.label!.isEmpty) {
      return body;
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        body,
        const SizedBox(height: 10),
        Text(
          widget.label!,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: isDark ? const Color(0xFFA1A1AA) : const Color(0xFF71717A),
          ),
        ),
      ],
    );
  }
}

class _PacmanPainter extends CustomPainter {
  final double progress;
  final List<Color> dotColors;
  final Color? monochromeColor;
  final bool isDark;

  const _PacmanPainter({
    required this.progress,
    required this.dotColors,
    required this.monochromeColor,
    required this.isDark,
  });

  static const List<double> _dotNormX = [0.27, 0.43, 0.59, 0.75, 0.91];
  static const double _startNormX = 0.11;

  @override
  void paint(Canvas canvas, Size size) {
    final t = (progress * 150.0).clamp(0.0, 150.0);
    final cy = size.height / 2;
    final pacRadius = (size.height * 0.36).clamp(5.0, size.width * 0.12);
    final dotRadius = (pacRadius * 0.32).clamp(1.8, 7.5);

    // 1. Determine Pac-Man X position & mouth opening across 5 stepped eats (30 frames each)
    double pacNormX;
    double mouthAngleDeg;
    double pacOpacity = 1.0;

    if (t >= 144.0) {
      // Smooth loop reset glide back to start
      final u = Curves.easeInOut.transform((t - 144.0) / 6.0);
      pacNormX = _lerp(_dotNormX[4], _startNormX, u);
      mouthAngleDeg = 34.0;
      pacOpacity = u < 0.5 ? (1.0 - u * 0.8) : (0.6 + (u - 0.5) * 0.8);
    } else {
      final stepIdx = (t ~/ 30.0).clamp(0, 4);
      final localT = t - stepIdx * 30.0;
      final prevX = stepIdx == 0 ? _startNormX : _dotNormX[stepIdx - 1];
      final targetX = _dotNormX[stepIdx];

      if (localT < 9.0) {
        // Hold before lunging with mouth opening
        final u = localT / 9.0;
        pacNormX = prevX;
        mouthAngleDeg = _lerp(14.0, 42.0, u);
      } else if (localT < 15.0) {
        // Lunge onto dot and snap mouth shut
        final u = Curves.easeOut.transform((localT - 9.0) / 6.0);
        pacNormX = _lerp(prevX, targetX, u);
        mouthAngleDeg = _lerp(42.0, 4.0, u);
      } else if (localT < 24.0) {
        // Brief chomp bounce on dot
        final u = (localT - 15.0) / 9.0;
        pacNormX = targetX;
        mouthAngleDeg = _lerp(4.0, 26.0, math.sin(u * math.pi));
      } else {
        // Prep open for next step
        final u = (localT - 24.0) / 6.0;
        pacNormX = targetX;
        mouthAngleDeg = _lerp(10.0, 18.0, u);
      }
    }

    // 2. Draw remaining uneaten dots ahead of Pac-Man
    final dotPaint = Paint()..style = PaintingStyle.fill;
    for (int i = 0; i < 5; i++) {
      final eatStart = 9.0 + i * 30.0;
      final eatEnd = 15.0 + i * 30.0;
      double alpha;
      double scale = 1.0;

      if (t >= 145.0) {
        // Fade dots back in before next loop
        alpha = Curves.easeOut.transform((t - 145.0) / 5.0);
        scale = 0.65 + 0.35 * alpha;
      } else if (t < eatStart) {
        alpha = 1.0;
      } else if (t <= eatEnd) {
        alpha = 1.0 - (t - eatStart) / (eatEnd - eatStart);
        scale = 1.0 - 0.3 * (1.0 - alpha);
      } else {
        alpha = 0.0;
      }

      if (alpha > 0.01) {
        final baseColor = monochromeColor ?? dotColors[i];
        dotPaint.color = baseColor.withValues(alpha: (alpha * baseColor.a).clamp(0.0, 1.0));
        canvas.drawCircle(
          Offset(_dotNormX[i] * size.width, cy),
          dotRadius * scale,
          dotPaint,
        );
      }
    }

    // 3. Determine Pac-Man body color (transitions upon eating dots at frames 45, 75, 105, 135)
    Color pacColor;
    if (monochromeColor != null) {
      pacColor = monochromeColor!;
    } else if (t < 43.0) {
      pacColor = dotColors[0];
    } else if (t < 47.0) {
      pacColor = Color.lerp(dotColors[0], dotColors[1], (t - 43.0) / 4.0)!;
    } else if (t < 73.0) {
      pacColor = dotColors[1];
    } else if (t < 77.0) {
      pacColor = Color.lerp(dotColors[1], dotColors[2], (t - 73.0) / 4.0)!;
    } else if (t < 103.0) {
      pacColor = dotColors[2];
    } else if (t < 107.0) {
      pacColor = Color.lerp(dotColors[2], dotColors[3], (t - 103.0) / 4.0)!;
    } else if (t < 133.0) {
      pacColor = dotColors[3];
    } else if (t < 137.0) {
      pacColor = Color.lerp(dotColors[3], dotColors[4], (t - 133.0) / 4.0)!;
    } else if (t < 146.0) {
      pacColor = dotColors[4];
    } else {
      pacColor = Color.lerp(dotColors[4], dotColors[0], (t - 146.0) / 4.0)!;
    }

    final pacCenter = Offset(pacNormX * size.width, cy);
    final mouthRad = mouthAngleDeg * math.pi / 180.0;
    final bodyPaint = Paint()
      ..color = pacColor.withValues(alpha: (pacOpacity * pacColor.a).clamp(0.0, 1.0))
      ..style = PaintingStyle.fill;

    canvas.drawArc(
      Rect.fromCircle(center: pacCenter, radius: pacRadius),
      mouthRad,
      (2 * math.pi) - (2 * mouthRad),
      true,
      bodyPaint,
    );

    // 4. Draw Pac-Man's eye (`Ellipse 20`)
    final eyeColor = monochromeColor != null
        ? (monochromeColor!.computeLuminance() > 0.5 ? const Color(0xFF18181B) : Colors.white)
        : (isDark ? const Color(0xFF111214) : const Color(0xFF18181B));
    final eyePaint = Paint()
      ..color = eyeColor.withValues(alpha: pacOpacity.clamp(0.0, 1.0))
      ..style = PaintingStyle.fill;
    canvas.drawCircle(
      Offset(pacCenter.dx + pacRadius * 0.14, pacCenter.dy - pacRadius * 0.44),
      (pacRadius * 0.14).clamp(1.2, 4.5),
      eyePaint,
    );
  }

  double _lerp(double a, double b, double t) => a + (b - a) * t;

  @override
  bool shouldRepaint(covariant _PacmanPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.monochromeColor != monochromeColor ||
        oldDelegate.isDark != isDark;
  }
}

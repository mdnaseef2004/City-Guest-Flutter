import 'package:flutter/material.dart';

class ResponsiveLayout extends StatelessWidget {
  final Widget mobile;
  final Widget? tablet;
  final Widget desktop;

  const ResponsiveLayout({
    super.key,
    required this.mobile,
    this.tablet,
    required this.desktop,
  });

  static bool isMobile(BuildContext context) =>
      MediaQuery.of(context).size.width < 600;

  static bool isTablet(BuildContext context) =>
      MediaQuery.of(context).size.width >= 600 &&
      MediaQuery.of(context).size.width < 1100;

  static bool isDesktop(BuildContext context) =>
      MediaQuery.of(context).size.width >= 1100;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 1100) {
          return desktop;
        } else if (constraints.maxWidth >= 600) {
          return tablet ?? desktop;
        } else {
          return mobile;
        }
      },
    );
  }
}

class QuickActionScope extends InheritedWidget {
  final VoidCallback onOpenQuickActions;

  const QuickActionScope({
    super.key,
    required this.onOpenQuickActions,
    required super.child,
  });

  static VoidCallback? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<QuickActionScope>()?.onOpenQuickActions;
  }

  @override
  bool updateShouldNotify(QuickActionScope oldWidget) =>
      onOpenQuickActions != oldWidget.onOpenQuickActions;
}

class QuickActionSquircleButton extends StatelessWidget {
  final VoidCallback onTap;
  final double size;

  const QuickActionSquircleButton({
    super.key,
    required this.onTap,
    this.size = 42,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final tileBg = isDark ? const Color(0xFF26282E) : const Color(0xFFF1EDE6);
    final activeDot = isDark ? const Color(0xFFF4F4F5) : const Color(0xFF1E2321);
    final mutedDot = isDark ? const Color(0xFF71717A) : const Color(0xFFA1A1AA);
    final dotSize = size <= 40 ? 6.5 : 7.0;
    final gridSize = size <= 40 ? 16.5 : 18.0;

    return Tooltip(
      message: 'Quick Actions',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: tileBg,
              borderRadius: BorderRadius.circular(14),
            ),
            alignment: Alignment.center,
            child: SizedBox(
              width: gridSize,
              height: gridSize,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Container(
                        width: dotSize,
                        height: dotSize,
                        decoration: BoxDecoration(color: activeDot, borderRadius: BorderRadius.circular(2.2)),
                      ),
                      Container(
                        width: dotSize,
                        height: dotSize,
                        decoration: BoxDecoration(color: mutedDot, borderRadius: BorderRadius.circular(2.2)),
                      ),
                    ],
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Container(
                        width: dotSize,
                        height: dotSize,
                        decoration: BoxDecoration(color: mutedDot, borderRadius: BorderRadius.circular(2.2)),
                      ),
                      Container(
                        width: dotSize,
                        height: dotSize,
                        decoration: BoxDecoration(color: activeDot, borderRadius: BorderRadius.circular(2.2)),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Widget? buildQuickActionLeading(BuildContext context) {
  if (ResponsiveLayout.isDesktop(context) || Navigator.canPop(context)) {
    return null;
  }
  final onOpen = QuickActionScope.maybeOf(context);
  if (onOpen == null) return null;
  return Padding(
    padding: const EdgeInsets.only(left: 12),
    child: Center(
      child: QuickActionSquircleButton(onTap: onOpen, size: 40),
    ),
  );
}

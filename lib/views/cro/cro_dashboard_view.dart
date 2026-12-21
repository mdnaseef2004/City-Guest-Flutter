import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../config/constants.dart';
import '../../core/responsive_layout.dart';
import '../../core/utils.dart';
import '../../core/widgets/optimized_network_image.dart';
import '../../core/widgets/pacman_loader.dart';
import '../../providers/auth_provider.dart';
import '../../providers/theme_provider.dart';
import '../../services/guest_service.dart';
import '../../services/supabase_service.dart';
import '../guests/add_guest_view.dart';

class CroDashboardView extends StatefulWidget {
  final VoidCallback? onOpenDrawer;
  final VoidCallback? onOpenNotifications;
  final VoidCallback? onOpenCroReports;
  final void Function(Map<String, dynamic> guest)? onOpenGuestRecord;
  final void Function({String? startDate, String? endDate, String? donationFilter})? onOpenFilteredRecords;

  const CroDashboardView({
    super.key,
    this.onOpenDrawer,
    this.onOpenNotifications,
    this.onOpenCroReports,
    this.onOpenGuestRecord,
    this.onOpenFilteredRecords,
  });

  @override
  State<CroDashboardView> createState() => _CroDashboardViewState();
}

class _CroDashboardViewState extends State<CroDashboardView> {
  static String? _sessionCacheUserId;
  static Map<String, dynamic>? _sessionStatsCache;

  bool _isLoading = true;
  int _reloadSeq = 0;
  Map<String, dynamic> _stats = {};

  @override
  void initState() {
    super.initState();
    final uid = SupabaseService.currentUser?.id;
    if (uid != null && _sessionCacheUserId == uid && _sessionStatsCache != null) {
      _stats = _sessionStatsCache!;
      _isLoading = false;
      _loadStats(silent: true);
    } else {
      _loadStats();
    }
  }

  Future<void> _loadStats({bool silent = false}) async {
    final isSuperAdmin = Provider.of<AuthProvider>(context, listen: false).isSuperAdmin;
    try {
      final data = await GuestService.getCroDashboardStats(isSuperAdmin);
      if (mounted) {
        _sessionCacheUserId = SupabaseService.currentUser?.id;
        _sessionStatsCache = data;
        setState(() {
          _stats = data;
          _isLoading = false;
          if (!silent) _reloadSeq++;
        });
      }
    } catch (_) {
      if (mounted && _isLoading) setState(() => _isLoading = false);
    }
  }

  Color _canvasBg(BuildContext ctx) =>
      Theme.of(ctx).brightness == Brightness.dark ? const Color(0xFF0F1012) : const Color(0xFFFDFBF7);
  Color _cardBg(BuildContext ctx) =>
      Theme.of(ctx).brightness == Brightness.dark ? const Color(0xFF18191C) : Colors.white;
  Color _borderCol(BuildContext ctx) =>
      Theme.of(ctx).brightness == Brightness.dark ? const Color(0xFF2D2F36) : const Color(0xFFEDE9E1);
  Color _softTileBg(BuildContext ctx) =>
      Theme.of(ctx).brightness == Brightness.dark ? const Color(0xFF23252B) : const Color(0xFFF3EFEA);
  Color _charcoalText(BuildContext ctx) =>
      Theme.of(ctx).brightness == Brightness.dark ? const Color(0xFFF4F4F5) : const Color(0xFF18181B);
  Color _mutedText(BuildContext ctx) =>
      Theme.of(ctx).brightness == Brightness.dark ? const Color(0xFFA1A1AA) : const Color(0xFF71717A);

  BoxDecoration _warmCardDecoration(BuildContext ctx, {double radius = 20}) {
    final isDark = Theme.of(ctx).brightness == Brightness.dark;
    return BoxDecoration(
      color: _cardBg(ctx),
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: _borderCol(ctx), width: 1),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: isDark ? 0.28 : 0.03),
          blurRadius: 14,
          offset: const Offset(0, 4),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final authProvider = Provider.of<AuthProvider>(context);
    final profile = authProvider.profile;
    final isSuperAdmin = authProvider.isSuperAdmin;
    final isDesktop = ResponsiveLayout.isDesktop(context);
    final isMobile = ResponsiveLayout.isMobile(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final int totalGuests = ((_stats['totalGuests'] ?? 0) as num).toInt();
    final int todayGuests = ((_stats['todayGuests'] ?? 0) as num).toInt();
    final double totalDonations = ((_stats['totalDonations'] ?? 0) as num).toDouble();
    final double monthlyDonations = ((_stats['monthlyDonations'] ?? 0) as num).toDouble();
    final int monthlyGuests = ((_stats['monthlyGuestsCount'] ?? 0) as num).toInt();
    final List<Map<String, dynamic>> croPerf = List<Map<String, dynamic>>.from(_stats['croPerf'] ?? []);
    final List<Map<String, dynamic>> places = List<Map<String, dynamic>>.from(_stats['guestsByPlace'] ?? []);
    final List<Map<String, dynamic>> recentPhotos = List<Map<String, dynamic>>.from(_stats['recentPhotos'] ?? []);
    final List<Map<String, dynamic>> todayList = List<Map<String, dynamic>>.from(_stats['todayGuestsList'] ?? []);

    final now = DateTime.now();
    final currentMonthName = DateFormat('MMMM yyyy').format(now);
    final todayFormatted = DateFormat('d MMMM yyyy').format(now);

    return Scaffold(
      backgroundColor: _canvasBg(context),
      body: RefreshIndicator(
        onRefresh: _loadStats,
        child: _isLoading
            ? Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const PacmanLoader(),
                    const SizedBox(height: 16),
                    Text(
                      'Loading CRO Dashboard...',
                      style: GoogleFonts.plusJakartaSans(
                        color: _mutedText(context),
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              )
            : SingleChildScrollView(
                physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
                padding: EdgeInsets.fromLTRB(
                  isMobile ? 14 : 24,
                  isMobile ? 14 : 20,
                  isMobile ? 14 : 24,
                  100,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Top Bar
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            if (!isDesktop) ...[
                              QuickActionSquircleButton(
                                onTap: widget.onOpenDrawer ?? () {},
                                size: 40,
                              ),
                              const SizedBox(width: 12),
                            ],
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'CRO Dashboard',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: isMobile ? 20 : 22,
                                    fontWeight: FontWeight.w800,
                                    color: _charcoalText(context),
                                  ),
                                ),
                                Text(
                                  DateFormat('EEEE, MMM d').format(now),
                                  style: TextStyle(fontSize: 12, color: _mutedText(context)),
                                ),
                              ],
                            ),
                          ],
                        ),
                        Row(
                          children: [
                            Tooltip(
                              message: 'Add CRO Guest',
                              child: InkWell(
                                onTap: () async {
                                  await Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => AddGuestView(
                                        isCroMode: true,
                                        onGuestSaved: _loadStats,
                                      ),
                                    ),
                                  );
                                  _loadStats();
                                },
                                borderRadius: BorderRadius.circular(12),
                                child: Container(
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: isDark ? Colors.white : const Color(0xFF09090B),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Icon(
                                    Icons.person_add_alt_1_rounded,
                                    size: 18,
                                    color: isDark ? const Color(0xFF09090B) : Colors.white,
                                  ),
                                ),
                              ),
                            ),
                            if (isSuperAdmin && widget.onOpenCroReports != null) ...[
                              const SizedBox(width: 8),
                              Tooltip(
                                message: 'CRO Reports',
                                child: InkWell(
                                  onTap: widget.onOpenCroReports,
                                  borderRadius: BorderRadius.circular(12),
                                  child: Container(
                                    padding: const EdgeInsets.all(10),
                                    decoration: BoxDecoration(
                                      color: AppColors.accent,
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: const Icon(Icons.assessment_outlined, size: 18, color: Colors.white),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    // Greeting & Utility Strip
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      decoration: _warmCardDecoration(context, radius: 18),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      isSuperAdmin ? 'CRO Overview' : 'Welcome back',
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: _mutedText(context),
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF2563EB).withValues(alpha: 0.14),
                                        borderRadius: BorderRadius.circular(999),
                                      ),
                                      child: Text(
                                        isSuperAdmin ? 'Customer Relation Officers' : 'Customer Relation Officer',
                                        style: const TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w700,
                                          color: Color(0xFF2563EB),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  isSuperAdmin
                                      ? '${croPerf.length} Active CRO Officer(s)'
                                      : (profile?.name ?? 'CRO'),
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w800,
                                    color: _charcoalText(context),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Consumer<ThemeProvider>(
                            builder: (context, themeProvider, _) {
                              final icon = themeProvider.themeMode == ThemeMode.dark
                                  ? Icons.dark_mode_rounded
                                  : (themeProvider.themeMode == ThemeMode.light
                                      ? Icons.light_mode_rounded
                                      : Icons.brightness_auto_rounded);
                              return Tooltip(
                                message: 'Theme',
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(10),
                                  onTap: () {
                                    if (themeProvider.themeMode == ThemeMode.system) {
                                      themeProvider.setThemeMode(ThemeMode.light);
                                    } else if (themeProvider.themeMode == ThemeMode.light) {
                                      themeProvider.setThemeMode(ThemeMode.dark);
                                    } else {
                                      themeProvider.setThemeMode(ThemeMode.system);
                                    }
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.all(8),
                                    decoration: BoxDecoration(
                                      color: _softTileBg(context),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Icon(icon, size: 18, color: _charcoalText(context)),
                                  ),
                                ),
                              );
                            },
                          ),
                          const SizedBox(width: 8),
                          Tooltip(
                            message: 'Notifications',
                            child: InkWell(
                              borderRadius: BorderRadius.circular(10),
                              onTap: widget.onOpenNotifications,
                              child: Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: _softTileBg(context),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Stack(
                                  clipBehavior: Clip.none,
                                  children: [
                                    Icon(Icons.notifications_outlined, size: 18, color: _charcoalText(context)),
                                    Positioned(
                                      top: -2,
                                      right: -2,
                                      child: Container(
                                        width: 7,
                                        height: 7,
                                        decoration: const BoxDecoration(
                                          color: AppColors.accent,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Tooltip(
                            message: 'Refresh',
                            child: InkWell(
                              borderRadius: BorderRadius.circular(10),
                              onTap: _loadStats,
                              child: Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: _softTileBg(context),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Icon(Icons.refresh_rounded, size: 18, color: _charcoalText(context)),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),

                    // 4 Monochrome KPI Cards
                    LayoutBuilder(
                      builder: (context, gridConstraints) {
                        final todayStr = DateFormat('yyyy-MM-dd').format(now);
                        final monthStartStr = DateFormat('yyyy-MM-dd').format(DateTime(now.year, now.month, 1));
                        final cards = [
                          _CroKpiCard(
                            tag: '01 / CRO GUESTS',
                            title: 'Total Guests',
                            value: '$totalGuests',
                            subtitle: isSuperAdmin ? 'All CRO guest entries' : 'Your CRO entries',
                            icon: Icons.support_agent_rounded,
                            reloadSeq: _reloadSeq,
                            staggerIndex: 0,
                            onTap: () => widget.onOpenFilteredRecords?.call(),
                          ),
                          _CroKpiCard(
                            tag: '02 / TODAY',
                            title: "Today's Guests",
                            value: '$todayGuests',
                            subtitle: 'Today ($todayFormatted)',
                            icon: Icons.today_rounded,
                            reloadSeq: _reloadSeq,
                            staggerIndex: 1,
                            onTap: () => widget.onOpenFilteredRecords?.call(
                              startDate: todayStr,
                              endDate: todayStr,
                            ),
                          ),
                          _CroKpiCard(
                            tag: '03 / DONATIONS',
                            title: 'Total Donations',
                            value: AppUtils.formatCurrency(totalDonations),
                            subtitle: 'CRO collected sum',
                            icon: Icons.currency_rupee_rounded,
                            reloadSeq: _reloadSeq,
                            staggerIndex: 2,
                            onTap: () => widget.onOpenFilteredRecords?.call(
                              donationFilter: 'donations_only',
                            ),
                          ),
                          _CroKpiCard(
                            tag: '04 / MONTHLY',
                            title: 'Monthly Donations',
                            value: AppUtils.formatCurrency(monthlyDonations),
                            subtitle: '$currentMonthName ($monthlyGuests guests)',
                            icon: Icons.calendar_month_rounded,
                            reloadSeq: _reloadSeq,
                            staggerIndex: 3,
                            onTap: () => widget.onOpenFilteredRecords?.call(
                              startDate: monthStartStr,
                              endDate: todayStr,
                              donationFilter: 'donations_only',
                            ),
                          ),
                        ];

                        if (gridConstraints.maxWidth > 900) {
                          return IntrinsicHeight(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                for (int i = 0; i < cards.length; i++) ...[
                                  if (i > 0) const SizedBox(width: 12),
                                  Expanded(child: cards[i]),
                                ],
                              ],
                            ),
                          );
                        }
                        return Column(
                          children: [
                            IntrinsicHeight(
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Expanded(child: cards[0]),
                                  const SizedBox(width: 12),
                                  Expanded(child: cards[1]),
                                ],
                              ),
                            ),
                            const SizedBox(height: 12),
                            IntrinsicHeight(
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Expanded(child: cards[2]),
                                  const SizedBox(width: 12),
                                  Expanded(child: cards[3]),
                                ],
                              ),
                            ),
                          ],
                        );
                      },
                    ),

                    if (recentPhotos.isNotEmpty) ...[
                      const SizedBox(height: 20),
                      Container(
                        decoration: _warmCardDecoration(context, radius: 22),
                        padding: const EdgeInsets.all(18),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Recent CRO Guest Photos',
                              style: GoogleFonts.plusJakartaSans(
                                fontWeight: FontWeight.w700,
                                fontSize: 16,
                                color: _charcoalText(context),
                              ),
                            ),
                            const SizedBox(height: 12),
                            SizedBox(
                              height: 126,
                              child: ListView.separated(
                                scrollDirection: Axis.horizontal,
                                itemCount: recentPhotos.length,
                                separatorBuilder: (_, __) => const SizedBox(width: 10),
                                itemBuilder: (context, idx) {
                                  final g = recentPhotos[idx];
                                  final photoUrl = g['photo_url']?.toString() ?? '';
                                  final name = g['guest_name']?.toString() ?? 'Guest';
                                  return GestureDetector(
                                    onTap: () => widget.onOpenGuestRecord?.call(g),
                                    child: Container(
                                      width: 104,
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(14),
                                        color: _softTileBg(context),
                                      ),
                                      clipBehavior: Clip.antiAlias,
                                      child: Stack(
                                        fit: StackFit.expand,
                                        children: [
                                          OptimizedNetworkImage(
                                            imageUrl: photoUrl,
                                            fit: BoxFit.cover,
                                            transformWidth: 240,
                                            transformQuality: 65,
                                            cacheWidth: 220,
                                            cacheHeight: 260,
                                          ),
                                          Positioned(
                                            left: 0,
                                            right: 0,
                                            bottom: 0,
                                            child: Container(
                                              padding: const EdgeInsets.fromLTRB(6, 16, 6, 6),
                                              decoration: BoxDecoration(
                                                gradient: LinearGradient(
                                                  begin: Alignment.topCenter,
                                                  end: Alignment.bottomCenter,
                                                  colors: [
                                                    Colors.transparent,
                                                    Colors.black.withValues(alpha: 0.85),
                                                  ],
                                                ),
                                              ),
                                              child: Text(
                                                name,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 10.5,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],

                    if (isSuperAdmin) ...[
                      const SizedBox(height: 20),
                      Container(
                        decoration: _warmCardDecoration(context, radius: 22),
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'Customer Relation Officers Performance',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 16,
                                    color: _charcoalText(context),
                                  ),
                                ),
                                if (widget.onOpenCroReports != null)
                                  TextButton.icon(
                                    onPressed: widget.onOpenCroReports,
                                    icon: const Icon(Icons.open_in_new_rounded, size: 15),
                                    label: const Text('CRO Reports'),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            if (croPerf.isEmpty)
                              Padding(
                                padding: const EdgeInsets.symmetric(vertical: 18),
                                child: Center(
                                  child: Text(
                                    'No Customer Relation Officer accounts created yet. Create one in Users → Create CRO ID.',
                                    style: TextStyle(color: _mutedText(context), fontSize: 13),
                                  ),
                                ),
                              )
                            else
                              SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: DataTable(
                                  headingRowColor: WidgetStateProperty.all(_softTileBg(context)),
                                  columns: const [
                                    DataColumn(label: Text('CRO Name', style: TextStyle(fontWeight: FontWeight.bold))),
                                    DataColumn(label: Text('Status', style: TextStyle(fontWeight: FontWeight.bold))),
                                    DataColumn(label: Text('Guests', style: TextStyle(fontWeight: FontWeight.bold))),
                                    DataColumn(label: Text('Donations', style: TextStyle(fontWeight: FontWeight.bold))),
                                    DataColumn(label: Text('Last Entry', style: TextStyle(fontWeight: FontWeight.bold))),
                                  ],
                                  rows: croPerf.map((c) {
                                    final active = c['is_active'] != false;
                                    final lastRaw = c['lastEntry']?.toString() ?? '';
                                    final lastStr = lastRaw.isNotEmpty
                                        ? AppUtils.formatDate(DateTime.tryParse(lastRaw)?.toLocal())
                                        : '—';
                                    return DataRow(
                                      cells: [
                                        DataCell(
                                          Row(
                                            children: [
                                              CircleAvatar(
                                                radius: 14,
                                                backgroundColor: const Color(0xFF2563EB),
                                                child: Text(
                                                  (c['name']?.toString() ?? 'C').substring(0, 1).toUpperCase(),
                                                  style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                                                ),
                                              ),
                                              const SizedBox(width: 8),
                                              Text(c['name']?.toString() ?? 'CRO', style: const TextStyle(fontWeight: FontWeight.w600)),
                                            ],
                                          ),
                                        ),
                                        DataCell(
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                            decoration: BoxDecoration(
                                              color: (active ? AppColors.accent : AppColors.danger).withValues(alpha: 0.14),
                                              borderRadius: BorderRadius.circular(999),
                                            ),
                                            child: Text(
                                              active ? 'ACTIVE' : 'DISABLED',
                                              style: TextStyle(
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w700,
                                                color: active ? AppColors.accent : AppColors.danger,
                                              ),
                                            ),
                                          ),
                                        ),
                                        DataCell(Text('${c['totalEntries'] ?? 0}', style: const TextStyle(fontWeight: FontWeight.bold))),
                                        DataCell(Text(AppUtils.formatCurrency(c['totalDonations'] ?? 0))),
                                        DataCell(Text(lastStr)),
                                      ],
                                    );
                                  }).toList(),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],

                    const SizedBox(height: 20),
                    // Top Places + Today's CRO Guests
                    Container(
                      decoration: _warmCardDecoration(context, radius: 22),
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            "Today's CRO Guests (${todayList.length})",
                            style: GoogleFonts.plusJakartaSans(
                              fontWeight: FontWeight.w700,
                              fontSize: 16,
                              color: _charcoalText(context),
                            ),
                          ),
                          const SizedBox(height: 12),
                          if (todayList.isEmpty)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 16),
                              child: Center(
                                child: Text(
                                  'No CRO guest entries recorded today yet.',
                                  style: TextStyle(color: _mutedText(context), fontSize: 13),
                                ),
                              ),
                            )
                          else
                            ListView.separated(
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              itemCount: todayList.length,
                              separatorBuilder: (_, __) => Divider(color: _borderCol(context), height: 14),
                              itemBuilder: (context, idx) {
                                final g = todayList[idx];
                                final double don = ((g['donation_amount'] ?? 0) as num).toDouble();
                                return ListTile(
                                  dense: true,
                                  contentPadding: EdgeInsets.zero,
                                  onTap: () => widget.onOpenGuestRecord?.call(g),
                                  leading: CircleAvatar(
                                    backgroundColor: _softTileBg(context),
                                    child: Text(
                                      (g['guest_name']?.toString() ?? 'G').substring(0, 1).toUpperCase(),
                                      style: TextStyle(fontWeight: FontWeight.bold, color: _charcoalText(context)),
                                    ),
                                  ),
                                  title: Text(
                                    g['guest_name']?.toString() ?? 'Guest',
                                    style: TextStyle(fontWeight: FontWeight.w700, color: _charcoalText(context)),
                                  ),
                                  subtitle: Text(
                                    '${g['place'] ?? ''} • Handled by: ${g['handled_by'] ?? '-'}',
                                    style: TextStyle(fontSize: 12, color: _mutedText(context)),
                                  ),
                                  trailing: don > 0
                                      ? Text(
                                          AppUtils.formatCurrency(don),
                                          style: const TextStyle(color: AppColors.accent, fontWeight: FontWeight.bold),
                                        )
                                      : const Icon(Icons.chevron_right_rounded, size: 18),
                                );
                              },
                            ),
                          if (places.isNotEmpty) ...[
                            const SizedBox(height: 18),
                            Text(
                              'Top CRO Guest Places',
                              style: GoogleFonts.plusJakartaSans(
                                fontWeight: FontWeight.w700,
                                fontSize: 14,
                                color: _charcoalText(context),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: places.map((p) {
                                return Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: _softTileBg(context),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    '${p['place']} (${p['count']})',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: _charcoalText(context),
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}

class _CroKpiCard extends StatefulWidget {
  final String tag;
  final String title;
  final String value;
  final String subtitle;
  final IconData icon;
  final int reloadSeq;
  final int staggerIndex;
  final VoidCallback? onTap;

  const _CroKpiCard({
    required this.tag,
    required this.title,
    required this.value,
    required this.subtitle,
    required this.icon,
    required this.reloadSeq,
    required this.staggerIndex,
    this.onTap,
  });

  @override
  State<_CroKpiCard> createState() => _CroKpiCardState();
}

class _CroKpiCardState extends State<_CroKpiCard> with SingleTickerProviderStateMixin {
  late final AnimationController _pulseCtrl;
  Timer? _delayTimer;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
      reverseDuration: const Duration(milliseconds: 420),
    );
    _playOnce();
  }

  @override
  void didUpdateWidget(covariant _CroKpiCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.reloadSeq != widget.reloadSeq) {
      _playOnce();
    }
  }

  void _playOnce() {
    _delayTimer?.cancel();
    _delayTimer = Timer(Duration(milliseconds: 120 + widget.staggerIndex * 100), () {
      if (!mounted) return;
      _pulseCtrl.forward().then((_) {
        if (mounted) {
          Future.delayed(const Duration(milliseconds: 450), () {
            if (mounted) _pulseCtrl.reverse();
          });
        }
      });
    });
  }

  @override
  void dispose() {
    _delayTimer?.cancel();
    _pulseCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF18191C) : Colors.white;
    final borderCol = isDark ? const Color(0xFF2D2F36) : const Color(0xFFE4E4E7);
    final baseInk = isDark ? const Color(0xFFFAFAFA) : const Color(0xFF09090B);
    final subInk = isDark ? const Color(0xFFA1A1AA) : const Color(0xFF52525B);

    return AnimatedBuilder(
      animation: _pulseCtrl,
      builder: (context, _) {
        final t = Curves.easeOutCubic.transform(_pulseCtrl.value);
        final bg = Color.lerp(cardBg, baseInk, t)!;
        final fg = Color.lerp(baseInk, cardBg, t)!;
        final sub = Color.lerp(subInk, cardBg.withValues(alpha: 0.78), t)!;

        return MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTap,
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: borderCol),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        widget.tag,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.6,
                          color: sub,
                        ),
                      ),
                      Icon(widget.icon, size: 18, color: fg),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    widget.value,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      color: fg,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    widget.subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, color: sub),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

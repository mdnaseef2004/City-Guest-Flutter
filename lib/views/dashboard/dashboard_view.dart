import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../config/constants.dart';
import '../../core/responsive_layout.dart';
import '../../core/utils.dart';
import '../../core/widgets/optimized_network_image.dart';
import '../../core/widgets/pacman_loader.dart';
import '../../models/guest_visit.dart';
import '../../models/profile.dart';
import '../../providers/auth_provider.dart';
import '../../providers/theme_provider.dart';
import '../../services/export_service.dart';
import '../../services/guest_service.dart';
import '../../services/supabase_service.dart';
import '../../services/thank_you_message_service.dart';

class DashboardView extends StatefulWidget {
  final VoidCallback? onOpenDrawer;
  final VoidCallback? onOpenNotifications;
  final void Function(Map<String, dynamic> guest)? onOpenGuestRecord;
  final void Function({String? startDate, String? endDate, String? donationFilter})? onOpenFilteredRecords;

  const DashboardView({
    super.key,
    this.onOpenDrawer,
    this.onOpenNotifications,
    this.onOpenGuestRecord,
    this.onOpenFilteredRecords,
  });

  @override
  State<DashboardView> createState() => _DashboardViewState();
}

class _DashboardViewState extends State<DashboardView> {
  static String? _sessionCacheUserId;
  static Map<String, dynamic>? _sessionStatsCache;
  static List<GuestVisit>? _sessionTodayCache;

  bool _isLoading = true;
  int _liquidReloadSeq = 0;
  Map<String, dynamic> _stats = {};
  List<GuestVisit> _todayGuestsList = [];
  RealtimeChannel? _subscription;
  Timer? _autoRefreshTimer;

  // Performance Section State (0: Sub Admin, 1: Super Admin, 2: All Admins)
  int _selectedPerfTab = 0; 
  String _dateFilter = 'all'; // all, week, month, custom
  DateTime? _customStartDate;
  DateTime? _customEndDate;
  bool _isPerfFiltersExpanded = false;

  // Event Graph State (all, today, yesterday, month, custom)
  String _eventDateFilter = 'all';
  DateTime? _eventCustomStartDate;
  DateTime? _eventCustomEndDate;
  bool _isEventFiltersExpanded = false;

  List<Map<String, dynamic>> _cachedFilteredGuests = [];
  List<Map<String, dynamic>> _cachedFilteredEvents = [];
  List<Map<String, dynamic>> _cachedAdminPerformance = [];

  @override
  void initState() {
    super.initState();
    final uid = SupabaseService.currentUser?.id;
    if (uid != null && _sessionCacheUserId == uid && _sessionStatsCache != null) {
      _stats = _sessionStatsCache!;
      _todayGuestsList = _sessionTodayCache ?? [];
      _isLoading = false;
      _updateCachedCalculations();
      _loadStatsSilent();
    } else {
      _loadStats();
    }
    _subscribeRealtime();
    _autoRefreshTimer = Timer.periodic(const Duration(seconds: 45), (_) => _loadStatsSilent());
  }

  @override
  void dispose() {
    _autoRefreshTimer?.cancel();
    if (_subscription != null) {
      SupabaseService.client.removeChannel(_subscription!);
    }
    super.dispose();
  }

  void _subscribeRealtime() {
    final channelName = 'public:guest_visits_${DateTime.now().millisecondsSinceEpoch}';
    _subscription = SupabaseService.client
        .channel(channelName)
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'guest_visits',
          callback: (payload) => _loadStatsSilent(),
        )
        .subscribe();
  }

  Future<void> _loadStats() async {
    final isSuperAdmin = Provider.of<AuthProvider>(context, listen: false).isSuperAdmin;
    try {
      final stats = await GuestService.getDashboardStats(isSuperAdmin);

      if (mounted) {
        final todayList = List<GuestVisit>.from(stats['todayGuestsList'] ?? const <GuestVisit>[]);
        final recent = List<Map<String, dynamic>>.from(stats['recentPhotos'] ?? []);
        _sessionCacheUserId = SupabaseService.currentUser?.id;
        _sessionStatsCache = stats;
        _sessionTodayCache = todayList;
        setState(() {
          _stats = stats;
          _todayGuestsList = todayList;
          _isLoading = false;
          _liquidReloadSeq++;
          _updateCachedCalculations();
        });
        _precacheRecentPhotos(recent);
      }
    } catch (_) {
      if (mounted && _isLoading) {
        setState(() => _isLoading = false);
      }
    }
  }

  void _precacheRecentPhotos(List<Map<String, dynamic>> photos) {
    if (!mounted) return;
    for (final p in photos.take(10)) {
      final url = p['photo_url']?.toString().trim() ?? '';
      if (url.isNotEmpty) {
        final opt = AppUtils.optimizePhotoUrl(url, width: 280, quality: 65);
        unawaited(precacheImage(NetworkImage(opt), context).catchError((_) {}));
      }
    }
  }

  Future<void> _loadStatsSilent() async {
    if (!mounted) return;
    final isSuperAdmin = Provider.of<AuthProvider>(context, listen: false).isSuperAdmin;
    try {
      final stats = await GuestService.getDashboardStats(isSuperAdmin);

      if (mounted) {
        final todayList = List<GuestVisit>.from(stats['todayGuestsList'] ?? const <GuestVisit>[]);
        _sessionCacheUserId = SupabaseService.currentUser?.id;
        _sessionStatsCache = stats;
        _sessionTodayCache = todayList;
        final bool hasChanges = _stats.isEmpty ||
            stats['totalGuests'] != _stats['totalGuests'] ||
            stats['todayGuests'] != _stats['todayGuests'] ||
            stats['totalDonations'] != _stats['totalDonations'] ||
            stats['monthlyDonations'] != _stats['monthlyDonations'] ||
            stats['monthlyGuestsCount'] != _stats['monthlyGuestsCount'] ||
            todayList.length != _todayGuestsList.length ||
            (stats['rawGuests'] as List?)?.length != (_stats['rawGuests'] as List?)?.length ||
            (stats['recentPhotos'] as List?)?.length != (_stats['recentPhotos'] as List?)?.length;
        if (hasChanges) {
          setState(() {
            _stats = stats;
            _todayGuestsList = todayList;
            _updateCachedCalculations();
          });
        }
      }
    } catch (_) {
      // Keep cached dashboard visible on silent refresh failures
    }
  }

  void _updateCachedCalculations() {
    _cachedFilteredGuests = _calculateFilteredGuests();
    _cachedFilteredEvents = _calculateFilteredEvents();
    _cachedAdminPerformance = _calculateAdminPerformanceList();
  }

  List<Map<String, dynamic>> _getFilteredGuests() => _cachedFilteredGuests;
  List<Map<String, dynamic>> _getFilteredEvents() => _cachedFilteredEvents;
  List<Map<String, dynamic>> _calculateAdminPerformance() => _cachedAdminPerformance;

  // Filter raw guests based on selected time period dropdown
  List<Map<String, dynamic>> _calculateFilteredGuests() {
    final List<Map<String, dynamic>> raw = List<Map<String, dynamic>>.from(_stats['rawGuests'] ?? []);
    if (_dateFilter == 'all') return raw;

    final now = DateTime.now();
    if (_dateFilter == 'week') {
      final startOfWeek = now.subtract(Duration(days: now.weekday - 1));
      final weekStart = DateTime(startOfWeek.year, startOfWeek.month, startOfWeek.day);
      return raw.where((x) {
        final dt = DateTime.tryParse(x['created_at']?.toString() ?? '')?.toLocal();
        return dt != null && dt.isAfter(weekStart.subtract(const Duration(seconds: 1)));
      }).toList();
    }

    if (_dateFilter == 'month') {
      final monthStart = DateTime(now.year, now.month, 1);
      return raw.where((x) {
        final dt = DateTime.tryParse(x['created_at']?.toString() ?? '')?.toLocal();
        return dt != null && dt.isAfter(monthStart.subtract(const Duration(seconds: 1)));
      }).toList();
    }

    if (_dateFilter == 'custom') {
      if (_customStartDate == null || _customEndDate == null) return raw;
      final start = DateTime(_customStartDate!.year, _customStartDate!.month, _customStartDate!.day);
      final end = DateTime(_customEndDate!.year, _customEndDate!.month, _customEndDate!.day, 23, 59, 59);
      return raw.where((x) {
        final dt = DateTime.tryParse(x['created_at']?.toString() ?? '')?.toLocal();
        return dt != null && dt.isAfter(start.subtract(const Duration(seconds: 1))) && dt.isBefore(end.add(const Duration(seconds: 1)));
      }).toList();
    }

    return raw;
  }

  // Filter raw events based on selected event date filter
  List<Map<String, dynamic>> _calculateFilteredEvents() {
    final List<Map<String, dynamic>> raw = List<Map<String, dynamic>>.from(_stats['rawEvents'] ?? []);
    if (_eventDateFilter == 'all') return raw;

    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    final yesterdayStart = todayStart.subtract(const Duration(days: 1));
    final yesterdayEnd = DateTime(yesterdayStart.year, yesterdayStart.month, yesterdayStart.day, 23, 59, 59);

    if (_eventDateFilter == 'today') {
      return raw.where((x) {
        final dt = DateTime.tryParse(x['event_date']?.toString() ?? x['created_at']?.toString() ?? '')?.toLocal();
        return dt != null && dt.year == now.year && dt.month == now.month && dt.day == now.day;
      }).toList();
    }

    if (_eventDateFilter == 'yesterday') {
      return raw.where((x) {
        final dt = DateTime.tryParse(x['event_date']?.toString() ?? x['created_at']?.toString() ?? '')?.toLocal();
        return dt != null && dt.isAfter(yesterdayStart.subtract(const Duration(seconds: 1))) && dt.isBefore(yesterdayEnd.add(const Duration(seconds: 1)));
      }).toList();
    }

    if (_eventDateFilter == 'month') {
      final monthStart = DateTime(now.year, now.month, 1);
      return raw.where((x) {
        final dt = DateTime.tryParse(x['event_date']?.toString() ?? x['created_at']?.toString() ?? '')?.toLocal();
        return dt != null && dt.isAfter(monthStart.subtract(const Duration(seconds: 1)));
      }).toList();
    }

    if (_eventDateFilter == 'custom') {
      if (_eventCustomStartDate == null || _eventCustomEndDate == null) return raw;
      final start = DateTime(_eventCustomStartDate!.year, _eventCustomStartDate!.month, _eventCustomStartDate!.day);
      final end = DateTime(_eventCustomEndDate!.year, _eventCustomEndDate!.month, _eventCustomEndDate!.day, 23, 59, 59);
      return raw.where((x) {
        final dt = DateTime.tryParse(x['event_date']?.toString() ?? x['created_at']?.toString() ?? '')?.toLocal();
        return dt != null && dt.isAfter(start.subtract(const Duration(seconds: 1))) && dt.isBefore(end.add(const Duration(seconds: 1)));
      }).toList();
    }

    return raw;
  }

  // Calculate local admin performance for Sub Admin (0), Super Admin (1), CRO (3), or All Admins (2)
  // Non-super-admins strictly see only their own personal performance.
  List<Map<String, dynamic>> _calculateAdminPerformanceList() {
    final profile = Provider.of<AuthProvider>(context, listen: false).profile;
    final bool isSuperAdmin = _isSuperAdminUser(profile);
    final String? currentUserId = profile?.id ?? SupabaseService.currentUser?.id;

    List<Map<String, dynamic>> allUsers = List<Map<String, dynamic>>.from(_stats['allUsers'] ?? []);
    if (!isSuperAdmin) {
      allUsers = allUsers.where((u) => u['id']?.toString() == currentUserId).toList();
      if (allUsers.isEmpty && profile != null) {
        allUsers = [
          {
            'id': profile.id,
            'name': profile.name,
            'role': profile.role,
            'profile_picture': profile.profilePicture,
          },
        ];
      }
    }
    if (allUsers.isEmpty) return [];

    final List<Map<String, dynamic>> filteredGuests = _cachedFilteredGuests;
    final Map<String, int> counts = {};
    final Map<String, double> sums = {};
    final Map<String, String> lastDates = {};
    for (final r in filteredGuests) {
      final uid = r['created_by']?.toString() ?? '';
      if (uid.isEmpty) continue;
      counts[uid] = (counts[uid] ?? 0) + 1;
      sums[uid] = (sums[uid] ?? 0.0) + ((r['donation_amount'] ?? 0) as num).toDouble();
      final dt = r['created_at']?.toString();
      if (dt != null && (lastDates[uid] == null || dt.compareTo(lastDates[uid]!) > 0)) {
        lastDates[uid] = dt;
      }
    }

    List<Map<String, dynamic>> roleUsers = [];
    if (!isSuperAdmin) {
      roleUsers = allUsers;
    } else if (_selectedPerfTab == 0) {
      roleUsers = allUsers.where((u) => u['role'] == 'sub_admin').toList();
    } else if (_selectedPerfTab == 1) {
      roleUsers = allUsers.where((u) => u['role'] == 'super_admin').toList();
    } else if (_selectedPerfTab == 3) {
      roleUsers = allUsers.where((u) => u['role'] == 'cro').toList();
    } else {
      roleUsers = allUsers;
    }

    final List<Map<String, dynamic>> perfList = roleUsers.map((u) {
      final String uid = u['id'].toString();
      final String name = u['name'] ?? 'User';
      final String role = u['role'] ?? 'sub_admin';
      return {
        'name': name,
        'role': role == 'super_admin' ? 'Super Admin' : (role == 'cro' ? 'CRO' : 'Sub Admin'),
        'profile_picture': u['profile_picture']?.toString(),
        'totalEntries': counts[uid] ?? 0,
        'totalDonations': sums[uid] ?? 0.0,
        'lastEntry': lastDates[uid],
      };
    }).toList();

    perfList.sort((a, b) => (b['totalEntries'] as int).compareTo(a['totalEntries'] as int));
    return perfList;
  }

  bool _isSuperAdminUser(Profile? profile) {
    if (profile == null) return false;
    return profile.isSuperAdmin;
  }

  Color _canvasBg(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? const Color(0xFF111214) : const Color(0xFFFAF8F5);

  Color _cardBg(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? const Color(0xFF1B1C20) : Colors.white;

  Color _softTileBg(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? const Color(0xFF26282E) : const Color(0xFFF1EDE6);

  Color _cardBorder(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? const Color(0xFF2D2F36) : const Color(0xFFEDE9E1);

  Color _charcoalText(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? const Color(0xFFF4F4F5) : const Color(0xFF18181B);

  Color _mutedText(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? const Color(0xFFA1A1AA) : const Color(0xFF71717A);

  BoxDecoration _warmCardDecoration(BuildContext context, {double radius = 22}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return BoxDecoration(
      color: _cardBg(context),
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: _cardBorder(context), width: 1),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: isDark ? 0.22 : 0.03),
          blurRadius: 16,
          offset: const Offset(0, 6),
        ),
      ],
    );
  }

  Widget _buildWarmMinimalHeader(
    BuildContext context, {
    required AuthProvider authProvider,
    required Profile? profile,
    required bool isDesktop,
  }) {
    final headerDate = DateFormat('EEEE, MMM d').format(DateTime.now());
    final hasPic = profile?.profilePicture != null && profile!.profilePicture!.trim().isNotEmpty;
    final canvas = _canvasBg(context);
    final tileBg = _softTileBg(context);
    final primaryText = _charcoalText(context);
    final secondaryText = _mutedText(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    Widget buildGridSquircleIcon() {
      final activeDot = isDark ? const Color(0xFFF4F4F5) : const Color(0xFF1E2321);
      final mutedDot = isDark ? const Color(0xFF71717A) : const Color(0xFFA1A1AA);
      return SizedBox(
        width: 18,
        height: 18,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(width: 7, height: 7, decoration: BoxDecoration(color: activeDot, borderRadius: BorderRadius.circular(2.2))),
                Container(width: 7, height: 7, decoration: BoxDecoration(color: mutedDot, borderRadius: BorderRadius.circular(2.2))),
              ],
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(width: 7, height: 7, decoration: BoxDecoration(color: mutedDot, borderRadius: BorderRadius.circular(2.2))),
                Container(width: 7, height: 7, decoration: BoxDecoration(color: activeDot, borderRadius: BorderRadius.circular(2.2))),
              ],
            ),
          ],
        ),
      );
    }

    Widget leftGridButton() {
      if (!isDesktop && widget.onOpenDrawer != null) {
        return Tooltip(
          message: 'Open Menu',
          child: Material(
            color: tileBg,
            borderRadius: BorderRadius.circular(15),
            child: InkWell(
              borderRadius: BorderRadius.circular(15),
              onTap: widget.onOpenDrawer,
              child: SizedBox(
                width: 46,
                height: 46,
                child: Center(child: buildGridSquircleIcon()),
              ),
            ),
          ),
        );
      }

      return Consumer<ThemeProvider>(
        builder: (context, themeProvider, _) {
          return PopupMenuButton<String>(
            tooltip: 'Quick Actions',
            offset: const Offset(0, 52),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            onSelected: (val) {
              if (val == 'refresh') {
                _loadStats();
              } else if (val == 'profile') {
                _showProfileSettingsModal(context, authProvider);
              } else if (val == 'notifications') {
                widget.onOpenNotifications?.call();
              } else if (val == 'theme') {
                if (themeProvider.themeMode == ThemeMode.system) {
                  themeProvider.setThemeMode(ThemeMode.light);
                } else if (themeProvider.themeMode == ThemeMode.light) {
                  themeProvider.setThemeMode(ThemeMode.dark);
                } else {
                  themeProvider.setThemeMode(ThemeMode.system);
                }
              }
            },
            itemBuilder: (ctx) => [
              const PopupMenuItem(
                value: 'refresh',
                child: Row(
                  children: [
                    Icon(Icons.refresh_rounded, size: 18),
                    SizedBox(width: 10),
                    Text('Refresh Dashboard'),
                  ],
                ),
              ),
              const PopupMenuItem(
                value: 'profile',
                child: Row(
                  children: [
                    Icon(Icons.manage_accounts_outlined, size: 18),
                    SizedBox(width: 10),
                    Text('Profile Settings'),
                  ],
                ),
              ),
              if (widget.onOpenNotifications != null)
                const PopupMenuItem(
                  value: 'notifications',
                  child: Row(
                    children: [
                      Icon(Icons.notifications_outlined, size: 18),
                      SizedBox(width: 10),
                      Text('Notifications'),
                    ],
                  ),
                ),
              PopupMenuItem(
                value: 'theme',
                child: Row(
                  children: [
                    Icon(
                      themeProvider.themeMode == ThemeMode.dark
                          ? Icons.dark_mode_rounded
                          : (themeProvider.themeMode == ThemeMode.light ? Icons.light_mode_rounded : Icons.brightness_auto_rounded),
                      size: 18,
                    ),
                    const SizedBox(width: 10),
                    Text('Theme: ${themeProvider.themeMode.name.toUpperCase()}'),
                  ],
                ),
              ),
            ],
            child: Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: tileBg,
                borderRadius: BorderRadius.circular(15),
              ),
              child: Center(child: buildGridSquircleIcon()),
            ),
          );
        },
      );
    }

    Widget rightSquircleAvatar() {
      return Tooltip(
        message: 'Profile Settings',
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => _showProfileSettingsModal(context, authProvider),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                width: 46,
                height: 46,
                padding: const EdgeInsets.all(2.3),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  gradient: const LinearGradient(
                    colors: [Color(0xFFA3E635), Color(0xFF22C55E)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                ),
                child: Container(
                  padding: const EdgeInsets.all(1.5),
                  decoration: BoxDecoration(
                    color: canvas,
                    borderRadius: BorderRadius.circular(13.5),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: hasPic
                        ? OptimizedNetworkImage(
                            imageUrl: profile.profilePicture!,
                            fit: BoxFit.cover,
                            transformWidth: 120,
                            transformQuality: 70,
                            cacheWidth: 120,
                            cacheHeight: 120,
                            fallback: Container(
                              decoration: const BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [Color(0xFFD9F99D), Color(0xFF86EFAC)],
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                ),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                profile.name.isNotEmpty ? profile.name[0].toUpperCase() : 'U',
                                style: const TextStyle(color: Color(0xFF14532D), fontWeight: FontWeight.w800, fontSize: 17),
                              ),
                            ),
                          )
                        : Container(
                            decoration: const BoxDecoration(
                              gradient: LinearGradient(
                                colors: [Color(0xFFD9F99D), Color(0xFF86EFAC)],
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                              ),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              profile?.name.isNotEmpty == true ? profile!.name[0].toUpperCase() : 'U',
                              style: const TextStyle(color: Color(0xFF14532D), fontWeight: FontWeight.w800, fontSize: 17),
                            ),
                          ),
                  ),
                ),
              ),
              Positioned(
                top: -2,
                right: -2,
                child: Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                    color: const Color(0xFF10B981),
                    shape: BoxShape.circle,
                    border: Border.all(color: canvas, width: 2),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 10),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          leftGridButton(),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  AppConstants.appName,
                  textAlign: TextAlign.center,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                    color: primaryText,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  headerDate,
                  textAlign: TextAlign.center,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: secondaryText,
                  ),
                ),
              ],
            ),
          ),
          rightSquircleAvatar(),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final authProvider = Provider.of<AuthProvider>(context);
    final profile = authProvider.profile;
    final isDesktop = ResponsiveLayout.isDesktop(context);
    final currentMonthName = DateFormat('MMMM yyyy').format(DateTime.now());
    final todayFormatted = DateFormat('dd MMMM yyyy').format(DateTime.now());
    final monthlyGuestsCount = _stats['monthlyGuestsCount'] ?? 0;
    final List<Map<String, dynamic>> recentPhotos = List<Map<String, dynamic>>.from(_stats['recentPhotos'] ?? []);
    final List<Map<String, dynamic>> allPhotos = List<Map<String, dynamic>>.from(_stats['allPhotos'] ?? recentPhotos);
    final List<Map<String, dynamic>> guestsByPlace = List<Map<String, dynamic>>.from(_stats['guestsByPlace'] ?? []);
    final List<Map<String, dynamic>> guestsByPurpose = List<Map<String, dynamic>>.from(_stats['guestsByPurpose'] ?? []);
    final isSuperAdmin = _isSuperAdminUser(profile);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: _canvasBg(context),
      body: SafeArea(
        bottom: false,
        child: _isLoading
            ? const Center(child: PacmanLoader())
            : RefreshIndicator(
                onRefresh: _loadStats,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final isMobile = constraints.maxWidth < 600;

                    return SingleChildScrollView(
                      physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
                      padding: EdgeInsets.fromLTRB(
                        isMobile ? 16 : 28,
                        isMobile ? 12 : 20,
                        isMobile ? 16 : 28,
                        isMobile ? 104 : 28,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Warm Minimalist Header matching screenshot
                          _buildWarmMinimalHeader(
                            context,
                            authProvider: authProvider,
                            profile: profile,
                            isDesktop: isDesktop,
                          ),
                          const SizedBox(height: 10),

                          // Subtle Greeting & Utility Strip
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                            decoration: _warmCardDecoration(context, radius: 18),
                            child: Row(
                              children: [
                                Expanded(
                                  child: isMobile
                                      ? Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Row(
                                              children: [
                                                Text(
                                                  'Welcome back',
                                                  style: GoogleFonts.plusJakartaSans(
                                                    fontSize: 11.5,
                                                    fontWeight: FontWeight.w600,
                                                    color: _mutedText(context),
                                                  ),
                                                ),
                                                const SizedBox(width: 8),
                                                Container(
                                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
                                                  decoration: BoxDecoration(
                                                    color: isDark ? const Color(0xFF14532D).withValues(alpha: 0.4) : const Color(0xFFECFDF5),
                                                    borderRadius: BorderRadius.circular(999),
                                                  ),
                                                  child: Text(
                                                    isSuperAdmin ? 'Super Admin' : 'Sub Admin',
                                                    style: TextStyle(
                                                      fontSize: 10,
                                                      fontWeight: FontWeight.w700,
                                                      color: isDark ? const Color(0xFF86EFAC) : const Color(0xFF047857),
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 3),
                                            FittedBox(
                                              fit: BoxFit.scaleDown,
                                              alignment: Alignment.centerLeft,
                                              child: Text(
                                                profile?.name ?? 'User',
                                                maxLines: 1,
                                                style: GoogleFonts.plusJakartaSans(
                                                  fontSize: 16,
                                                  fontWeight: FontWeight.w800,
                                                  color: _charcoalText(context),
                                                ),
                                              ),
                                            ),
                                          ],
                                        )
                                      : Wrap(
                                          spacing: 10,
                                          runSpacing: 6,
                                          crossAxisAlignment: WrapCrossAlignment.center,
                                          children: [
                                            Text(
                                              'Welcome back, ${profile?.name ?? 'User'}',
                                              style: GoogleFonts.plusJakartaSans(
                                                fontSize: 14,
                                                fontWeight: FontWeight.w700,
                                                color: _charcoalText(context),
                                              ),
                                            ),
                                            Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                              decoration: BoxDecoration(
                                                color: isDark ? const Color(0xFF14532D).withValues(alpha: 0.4) : const Color(0xFFECFDF5),
                                                borderRadius: BorderRadius.circular(999),
                                              ),
                                              child: Text(
                                                isSuperAdmin ? 'Super Admin' : 'Sub Admin',
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w700,
                                                  color: isDark ? const Color(0xFF86EFAC) : const Color(0xFF047857),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                ),
                                const SizedBox(width: 10),
                                Consumer<ThemeProvider>(
                                  builder: (context, themeProvider, _) {
                                    final icon = themeProvider.themeMode == ThemeMode.dark
                                        ? Icons.dark_mode_rounded
                                        : (themeProvider.themeMode == ThemeMode.light ? Icons.light_mode_rounded : Icons.brightness_auto_rounded);
                                    return InkWell(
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

                          // Grid Stats Cards (Black & White Editorial Cards: 2x2 on mobile/tablet, 4-up on desktop)
                          LayoutBuilder(
                            builder: (context, gridConstraints) {
                              final nowDate = DateTime.now();
                              final todayStr = DateFormat('yyyy-MM-dd').format(nowDate);
                              final monthStartStr = DateFormat('yyyy-MM-dd').format(DateTime(nowDate.year, nowDate.month, 1));
                              final cards = [
                                _buildStatCard(
                                  tag: '01 / GUESTS',
                                  title: 'Total Guests',
                                  value: '${_stats['totalGuests'] ?? 0}',
                                  subtitle: isSuperAdmin ? 'All time records' : 'Your total guests recorded',
                                  artType: 0,
                                  onTap: () => widget.onOpenFilteredRecords?.call(),
                                ),
                                _buildStatCard(
                                  tag: '02 / TODAY',
                                  title: "Today's Guests",
                                  value: '${_stats['todayGuests'] ?? _todayGuestsList.length}',
                                  subtitle: isSuperAdmin ? 'Today ($todayFormatted)' : 'Recorded today',
                                  artType: 1,
                                  onTap: () => widget.onOpenFilteredRecords?.call(
                                    startDate: todayStr,
                                    endDate: todayStr,
                                  ),
                                ),
                                _buildStatCard(
                                  tag: '03 / DONATIONS',
                                  title: 'Total Donations',
                                  value: AppUtils.formatCurrency(_stats['totalDonations'] ?? 0),
                                  subtitle: isSuperAdmin ? 'All guests donation sum' : 'Your total donations',
                                  artType: 2,
                                  onTap: () => widget.onOpenFilteredRecords?.call(
                                    donationFilter: 'donations_only',
                                  ),
                                ),
                                _buildStatCard(
                                  tag: '04 / MONTHLY',
                                  title: 'Monthly Donations',
                                  value: AppUtils.formatCurrency(_stats['monthlyDonations'] ?? 0),
                                  subtitle: isSuperAdmin ? '$currentMonthName ($monthlyGuestsCount guests)' : 'Collected this month',
                                  artType: 3,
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

                          const SizedBox(height: 22),

                          // Scoped Analytics & Performance Sections (Super Admin sees global; Sub Admin sees their own entered data)
                          if (recentPhotos.isNotEmpty) _buildRecentPhotosSection(recentPhotos, allPhotos),

                          if (recentPhotos.isNotEmpty) const SizedBox(height: 22),

                          if (guestsByPlace.isNotEmpty || guestsByPurpose.isNotEmpty)
                            _buildAnalyticsChartsGrid(guestsByPlace, guestsByPurpose),

                          if (guestsByPlace.isNotEmpty || guestsByPurpose.isNotEmpty) const SizedBox(height: 24),

                          _buildEventAnalyticsGraph(),

                          const SizedBox(height: 24),

                          _buildPerformanceSection(),

                          const SizedBox(height: 24),

                          // Dedicated Today's Guests Section Card
                          Container(
                            decoration: _warmCardDecoration(context, radius: 22),
                            padding: const EdgeInsets.all(20),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                LayoutBuilder(
                                  builder: (context, headerConstraints) {
                                    final isHeaderMobile = headerConstraints.maxWidth < 500;
                                    if (isHeaderMobile) {
                                      return Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Container(
                                                padding: const EdgeInsets.all(9),
                                                decoration: BoxDecoration(
                                                  color: _softTileBg(context),
                                                  borderRadius: BorderRadius.circular(12),
                                                ),
                                                child: Icon(Icons.people_alt_outlined, color: _charcoalText(context), size: 20),
                                              ),
                                              const SizedBox(width: 10),
                                              Expanded(
                                                child: Text(
                                                  isSuperAdmin ? "Today's Guests ($todayFormatted)" : "Your Today's Guests ($todayFormatted)",
                                                  style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700, fontSize: 16, color: _charcoalText(context)),
                                                  overflow: TextOverflow.ellipsis,
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 10),
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                                            decoration: BoxDecoration(
                                              color: isDark ? const Color(0xFF14532D).withValues(alpha: 0.35) : const Color(0xFFECFDF5),
                                              borderRadius: BorderRadius.circular(20),
                                            ),
                                            child: Text(
                                              isSuperAdmin ? '${_todayGuestsList.length} Guests Today' : '${_todayGuestsList.length} Guests Recorded by You Today',
                                              style: TextStyle(
                                                color: isDark ? const Color(0xFF86EFAC) : const Color(0xFF047857),
                                                fontWeight: FontWeight.bold,
                                                fontSize: 12,
                                              ),
                                            ),
                                          ),
                                        ],
                                      );
                                    }
                                    return Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        Row(
                                          children: [
                                            Container(
                                              padding: const EdgeInsets.all(9),
                                              decoration: BoxDecoration(
                                                color: _softTileBg(context),
                                                borderRadius: BorderRadius.circular(12),
                                              ),
                                              child: Icon(Icons.people_alt_outlined, color: _charcoalText(context), size: 20),
                                            ),
                                            const SizedBox(width: 12),
                                            Text(
                                              isSuperAdmin ? "Today's Guests ($todayFormatted)" : "Your Today's Guests ($todayFormatted)",
                                              style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700, fontSize: 17, color: _charcoalText(context)),
                                            ),
                                          ],
                                        ),
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                                          decoration: BoxDecoration(
                                            color: isDark ? const Color(0xFF14532D).withValues(alpha: 0.35) : const Color(0xFFECFDF5),
                                            borderRadius: BorderRadius.circular(20),
                                          ),
                                          child: Text(
                                            isSuperAdmin ? '${_todayGuestsList.length} Guests Today' : '${_todayGuestsList.length} Guests Recorded by You Today',
                                            style: TextStyle(
                                              color: isDark ? const Color(0xFF86EFAC) : const Color(0xFF047857),
                                              fontWeight: FontWeight.bold,
                                              fontSize: 12,
                                            ),
                                          ),
                                        ),
                                      ],
                                    );
                                  },
                                ),
                                const SizedBox(height: 16),
                                Divider(height: 1, color: _cardBorder(context)),

                                if (_todayGuestsList.isEmpty)
                                  Container(
                                    padding: const EdgeInsets.symmetric(vertical: 32),
                                    alignment: Alignment.center,
                                    child: Column(
                                      children: [
                                        Icon(Icons.event_available_outlined, size: 40, color: _mutedText(context)),
                                        const SizedBox(height: 8),
                                        Text(
                                          'No guest visits recorded today yet.',
                                          style: TextStyle(color: _mutedText(context), fontSize: 13),
                                        ),
                                      ],
                                    ),
                                  )
                                else
                                  ListView.separated(
                                    shrinkWrap: true,
                                    physics: const NeverScrollableScrollPhysics(),
                                    itemCount: _todayGuestsList.length,
                                    separatorBuilder: (context, index) => Divider(height: 1, color: _cardBorder(context)),
                                    itemBuilder: (context, index) {
                                      final guest = _todayGuestsList[index];
                                      final timeStr = DateFormat('hh:mm a').format(guest.createdAt.toLocal());
                                      final handledStr = (guest.handledBy != null && guest.handledBy!.isNotEmpty)
                                          ? " • Handled by: ${guest.handledBy}"
                                          : "";

                                      return ListTile(
                                        onTap: () => ThankYouMessageService.showThankYouDialog(
                                          context,
                                          guestName: guest.guestName,
                                          phoneNumber: guest.phoneNumber,
                                        ),
                                        contentPadding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                                        leading: Container(
                                          width: 42,
                                          height: 42,
                                          decoration: BoxDecoration(
                                            color: _softTileBg(context),
                                            borderRadius: BorderRadius.circular(13),
                                          ),
                                          alignment: Alignment.center,
                                          child: Text(
                                            guest.guestName.isNotEmpty ? guest.guestName[0].toUpperCase() : 'G',
                                            style: TextStyle(color: _charcoalText(context), fontWeight: FontWeight.w800, fontSize: 15),
                                          ),
                                        ),
                                        title: Text(
                                          guest.guestName,
                                          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: _charcoalText(context)),
                                        ),
                                        subtitle: Text(
                                          '${guest.place} • ${guest.purpose}$handledStr',
                                          style: TextStyle(fontSize: 12, color: _mutedText(context)),
                                        ),
                                        trailing: Column(
                                          mainAxisAlignment: MainAxisAlignment.center,
                                          crossAxisAlignment: CrossAxisAlignment.end,
                                          children: [
                                            if (guest.donationAmount > 0)
                                              Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                                decoration: BoxDecoration(
                                                  color: const Color(0xFFECFDF5),
                                                  borderRadius: BorderRadius.circular(8),
                                                ),
                                                child: Text(
                                                  AppUtils.formatCurrency(guest.donationAmount),
                                                  style: const TextStyle(
                                                    color: Color(0xFF047857),
                                                    fontWeight: FontWeight.bold,
                                                    fontSize: 12,
                                                  ),
                                                ),
                                              ),
                                            const SizedBox(height: 2),
                                            Text(
                                              timeStr,
                                              style: TextStyle(fontSize: 11, color: _mutedText(context)),
                                            ),
                                          ],
                                        ),
                                      );
                                    },
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
      ),
    );
  }

  // Profile Settings Modal Dialog (Premium Monochrome Black & White Design)
  void _showProfileSettingsModal(BuildContext context, AuthProvider authProvider) {
    final profile = authProvider.profile;
    final nameController = TextEditingController(text: profile?.name ?? '');
    final photoUrlController = TextEditingController(text: profile?.profilePicture ?? '');
    final dobController = TextEditingController(text: profile?.dateOfBirth ?? '');
    final phoneController = TextEditingController(text: profile?.phoneNumber ?? '');

    bool isUploadingPhoto = false;
    bool isSaving = false;

    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            final hasPic = photoUrlController.text.trim().isNotEmpty;
            final isDark = Theme.of(context).brightness == Brightness.dark;
            final surfaceBg = isDark ? const Color(0xFF121316) : Colors.white;
            final headerBg = isDark ? const Color(0xFF1C1D22) : const Color(0xFF09090B);
            final inkPrimary = isDark ? const Color(0xFFFAFAFA) : const Color(0xFF09090B);
            final inkMuted = isDark ? const Color(0xFFA1A1AA) : const Color(0xFF52525B);
            final fieldFill = isDark ? const Color(0xFF1A1B20) : const Color(0xFFF8F8FA);
            final fieldBorder = isDark ? const Color(0xFF2D2F36) : const Color(0xFFE4E4E7);
            final primaryBtnBg = isDark ? const Color(0xFFFAFAFA) : const Color(0xFF09090B);
            final primaryBtnFg = isDark ? const Color(0xFF09090B) : Colors.white;

            InputDecoration monoInputDecoration({
              required String label,
              required IconData icon,
              Widget? suffixIcon,
            }) {
              return InputDecoration(
                labelText: label,
                labelStyle: TextStyle(color: inkMuted, fontSize: 13, fontWeight: FontWeight.w600),
                floatingLabelStyle: TextStyle(color: inkPrimary, fontSize: 13, fontWeight: FontWeight.w700),
                prefixIcon: Icon(icon, color: inkPrimary, size: 19),
                suffixIcon: suffixIcon,
                filled: true,
                fillColor: fieldFill,
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: fieldBorder, width: 1.1),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: inkPrimary, width: 1.6),
                ),
              );
            }

            return Dialog(
              backgroundColor: Colors.transparent,
              elevation: 0,
              insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
              child: Container(
                width: 460,
                decoration: BoxDecoration(
                  color: surfaceBg,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: fieldBorder, width: 1.1),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: isDark ? 0.55 : 0.18),
                      blurRadius: 32,
                      offset: const Offset(0, 14),
                    ),
                  ],
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Monochrome Obsidian Header
                    Container(
                      padding: const EdgeInsets.fromLTRB(22, 18, 16, 18),
                      decoration: BoxDecoration(
                        color: headerBg,
                        border: Border(bottom: BorderSide(color: fieldBorder.withValues(alpha: 0.35))),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.10),
                              borderRadius: BorderRadius.circular(11),
                              border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
                            ),
                            child: const Icon(Icons.manage_accounts_rounded, color: Colors.white, size: 20),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Admin Profile Settings',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 16.5,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                    letterSpacing: -0.2,
                                  ),
                                ),
                                const SizedBox(height: 1),
                                Text(
                                  profile?.email ?? 'Manage your admin details',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: Colors.white.withValues(alpha: 0.65),
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          InkWell(
                            onTap: () => Navigator.pop(context),
                            borderRadius: BorderRadius.circular(999),
                            child: Container(
                              width: 32,
                              height: 32,
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.10),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(Icons.close_rounded, color: Colors.white, size: 18),
                            ),
                          ),
                        ],
                      ),
                    ),

                    SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(24, 22, 24, 22),
                      child: Column(
                        children: [
                          // Monochrome Precision Avatar Ring
                          Container(
                            padding: const EdgeInsets.all(3),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(color: inkPrimary, width: 2),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.12),
                                  blurRadius: 16,
                                  offset: const Offset(0, 6),
                                ),
                              ],
                            ),
                            child: Container(
                              padding: const EdgeInsets.all(2.5),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: surfaceBg,
                              ),
                              child: Stack(
                                alignment: Alignment.center,
                                children: [
                                  CircleAvatar(
                                    radius: 44,
                                    backgroundColor: fieldFill,
                                    backgroundImage: hasPic
                                        ? NetworkImage(
                                            AppUtils.optimizePhotoUrl(
                                              photoUrlController.text.trim(),
                                              width: 200,
                                              quality: 75,
                                            ),
                                          )
                                        : null,
                                    child: !hasPic
                                        ? Text(
                                            nameController.text.isNotEmpty ? nameController.text[0].toUpperCase() : 'A',
                                            style: GoogleFonts.plusJakartaSans(
                                              fontSize: 32,
                                              fontWeight: FontWeight.w800,
                                              color: inkPrimary,
                                            ),
                                          )
                                        : null,
                                  ),
                                  if (isUploadingPhoto)
                                    const CircleAvatar(
                                      radius: 44,
                                      backgroundColor: Colors.black54,
                                      child: PacmanLoader.mini(width: 54, height: 22),
                                    ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),

                          // Monochrome Upload Photo Pill
                          ElevatedButton.icon(
                            onPressed: isUploadingPhoto
                                ? null
                                : () async {
                                    final result = await FilePicker.platform.pickFiles(type: FileType.image);
                                    if (result != null && result.files.single.bytes != null) {
                                      setModalState(() => isUploadingPhoto = true);
                                      try {
                                        final user = SupabaseService.currentUser;
                                        if (user != null) {
                                          final publicUrl = await SupabaseService.uploadProfilePicture(result.files.single.bytes!, user.id);
                                          photoUrlController.text = publicUrl;
                                          setModalState(() {});
                                        }
                                      } catch (e) {
                                        if (mounted) AppUtils.showSnackBar(context, 'Error uploading photo: $e', isError: true);
                                      } finally {
                                        setModalState(() => isUploadingPhoto = false);
                                      }
                                    }
                                  },
                            icon: Icon(Icons.photo_camera_outlined, size: 16, color: primaryBtnFg),
                            label: Text(
                              isUploadingPhoto ? 'Uploading...' : 'Change Photo',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: primaryBtnFg,
                              ),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: primaryBtnBg,
                              foregroundColor: primaryBtnFg,
                              elevation: 0,
                              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
                            ),
                          ),
                          const SizedBox(height: 22),

                          // Input 1: Admin Name
                          TextField(
                            controller: nameController,
                            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: inkPrimary),
                            decoration: monoInputDecoration(
                              label: 'Admin Name',
                              icon: Icons.person_outline_rounded,
                            ),
                          ),
                          const SizedBox(height: 14),

                          // Input 2: Date of Birth
                          TextField(
                            controller: dobController,
                            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: inkPrimary),
                            decoration: monoInputDecoration(
                              label: 'Date of Birth (YYYY-MM-DD)',
                              icon: Icons.cake_outlined,
                              suffixIcon: IconButton(
                                icon: Icon(Icons.calendar_today_rounded, color: inkMuted, size: 18),
                                onPressed: () async {
                                  final picked = await showDatePicker(
                                    context: context,
                                    initialDate: DateTime(1995),
                                    firstDate: DateTime(1940),
                                    lastDate: DateTime.now(),
                                  );
                                  if (picked != null) {
                                    dobController.text = DateFormat('yyyy-MM-dd').format(picked);
                                    setModalState(() {});
                                  }
                                },
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),

                          // Input 3: Phone Number
                          TextField(
                            controller: phoneController,
                            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: inkPrimary),
                            decoration: monoInputDecoration(
                              label: 'Phone Number',
                              icon: Icons.phone_outlined,
                            ),
                            keyboardType: TextInputType.phone,
                          ),
                          const SizedBox(height: 24),

                          // Monochrome Action Buttons Bar
                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton(
                                  onPressed: isSaving ? null : () => Navigator.pop(context),
                                  style: OutlinedButton.styleFrom(
                                    side: BorderSide(color: fieldBorder, width: 1.2),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                    padding: const EdgeInsets.symmetric(vertical: 13),
                                  ),
                                  child: Text(
                                    'Cancel',
                                    style: GoogleFonts.plusJakartaSans(
                                      color: inkMuted,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13.5,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                flex: 2,
                                child: ElevatedButton.icon(
                                  onPressed: isSaving
                                      ? null
                                      : () async {
                                          setModalState(() => isSaving = true);
                                          try {
                                            await authProvider.updateProfile(
                                              name: nameController.text,
                                              profilePicture: photoUrlController.text,
                                              dateOfBirth: dobController.text,
                                              phoneNumber: phoneController.text,
                                            );
                                            if (mounted) {
                                              Navigator.pop(context);
                                              AppUtils.showSnackBar(context, 'Profile settings successfully saved!');
                                              _loadStats();
                                            }
                                          } catch (e) {
                                            if (mounted) {
                                              AppUtils.showSnackBar(context, 'Error updating profile: $e', isError: true);
                                            }
                                          } finally {
                                            if (mounted) setModalState(() => isSaving = false);
                                          }
                                        },
                                  icon: isSaving
                                      ? const PacmanLoader.mini(width: 40, height: 16)
                                      : Icon(Icons.check_rounded, color: primaryBtnFg, size: 18),
                                  label: Text(
                                    isSaving ? 'Saving...' : 'Save Profile',
                                    style: GoogleFonts.plusJakartaSans(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13.5,
                                      color: primaryBtnFg,
                                    ),
                                  ),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: primaryBtnBg,
                                    foregroundColor: primaryBtnFg,
                                    elevation: 0,
                                    padding: const EdgeInsets.symmetric(vertical: 13),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _openGuestRecord(Map<String, dynamic> guest) {
    if (widget.onOpenGuestRecord != null) {
      widget.onOpenGuestRecord!(guest);
    } else {
      _showGuestDetailsModal(guest);
    }
  }

  Widget _buildRecentPhotosSection(
    List<Map<String, dynamic>> recentPhotos,
    List<Map<String, dynamic>> allPhotos,
  ) {
    final displayGuests = recentPhotos;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final outerBg = isDark ? const Color(0xFF1D1E22) : const Color(0xFFF3EEF0);

    return Container(
      decoration: _warmCardDecoration(context, radius: 22).copyWith(color: outerBg),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Recent Guest Photos',
                      style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700, fontSize: 17, color: _charcoalText(context)),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Hover or tap any card to flip for guest details',
                      style: TextStyle(fontSize: 12, color: _mutedText(context)),
                    ),
                  ],
                ),
              ),
              TextButton.icon(
                onPressed: () => _showAllPhotosGalleryDialog(allPhotos),
                icon: const Icon(Icons.collections_outlined, size: 16),
                label: Text('View All (${allPhotos.length})', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                style: TextButton.styleFrom(
                  foregroundColor: const Color(0xFF059669),
                  backgroundColor: _cardBg(context),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, rowConstraints) {
              final bool isDesktopView = ResponsiveLayout.isDesktop(context);
              final bool isTabletView = ResponsiveLayout.isTablet(context);
              final bool isLandscape = MediaQuery.orientationOf(context) == Orientation.landscape;

              if (isDesktopView || isTabletView) {
                // Full desktop (>= 960px photo row width): 10 cards;
                // Tablet landscape (either no-sidebar tablet in landscape OR compact desktop/tablet landscape with sidebar): 9 cards;
                // Tablet portrait: 6 cards.
                final int targetCount = isDesktopView
                    ? (rowConstraints.maxWidth >= 960 ? 10 : 9)
                    : (isLandscape ? 9 : 6);
                final List<Map<String, dynamic>> rowGuests = displayGuests.take(targetCount).toList();
                const double gap = 10.0;
                final double maxFitWidth =
                    ((rowConstraints.maxWidth - gap * (targetCount - 1)) / targetCount);
                final double cardWidth = maxFitWidth.clamp(56.0, 180.0);
                final double cardHeight = (cardWidth * 1.22).clamp(112.0, 152.0);

                return SizedBox(
                  height: cardHeight,
                  child: Row(
                    children: List.generate(rowGuests.length, (index) {
                      final guest = rowGuests[index];
                      return Container(
                        width: cardWidth,
                        margin: EdgeInsets.only(right: index == rowGuests.length - 1 ? 0 : gap),
                        child: TeamFlipGuestCard(
                          guest: guest,
                          paletteIndex: index,
                          onOpenDetails: () => _openGuestRecord(guest),
                        ),
                      );
                    }),
                  ),
                );
              }

              const double gap = 8.0;
              final double cardWidth = ((rowConstraints.maxWidth - gap * 2) / 3).clamp(80.0, 120.0);
              const double cardHeight = 118.0;

              return SizedBox(
                height: cardHeight,
                child: ListView.builder(
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  itemCount: displayGuests.length,
                  itemBuilder: (context, index) {
                    final guest = displayGuests[index];
                    return Container(
                      width: cardWidth,
                      margin: EdgeInsets.only(right: index == displayGuests.length - 1 ? 0 : gap),
                      child: TeamFlipGuestCard(
                        guest: guest,
                        paletteIndex: index,
                        onOpenDetails: () => _openGuestRecord(guest),
                      ),
                    );
                  },
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  // View All Photos Responsive Gallery Modal Dialog
  void _showAllPhotosGalleryDialog(List<Map<String, dynamic>> photos) {
    showDialog(
      context: context,
      builder: (context) {
        String searchQuery = '';
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final filteredPhotos = photos.where((p) {
              final name = p['guest_name']?.toString().toLowerCase() ?? '';
              final place = p['place']?.toString().toLowerCase() ?? '';
              final q = searchQuery.toLowerCase().trim();
              return q.isEmpty || name.contains(q) || place.contains(q);
            }).toList();

            return Dialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              insetPadding: const EdgeInsets.all(20),
              child: Container(
                width: 900,
                height: 650,
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              Icon(Icons.photo_library_outlined, color: AppColors.adaptiveAccent(context), size: 22),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Guest Photo Gallery (${filteredPhotos.length} Photos)',
                                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close),
                          onPressed: () => Navigator.pop(context),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    // Search Input
                    TextField(
                      decoration: InputDecoration(
                        hintText: 'Search guests by name or place...',
                        prefixIcon: const Icon(Icons.search, size: 20),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      onChanged: (val) => setDialogState(() => searchQuery = val),
                    ),
                    const SizedBox(height: 20),

                      // Photo Flip Cards Grid View (3 per row on mobile, compact grid on tablet/desktop)
                      Expanded(
                        child: filteredPhotos.isEmpty
                            ? const Center(
                                child: Text('No photos matching search.', style: TextStyle(color: AppColors.textSecondary)),
                              )
                            : LayoutBuilder(
                                builder: (context, gridConstraints) {
                                  final bool isCompactGrid = gridConstraints.maxWidth < 560;
                                  return GridView.builder(
                                    cacheExtent: 360,
                                    gridDelegate: isCompactGrid
                                        ? const SliverGridDelegateWithFixedCrossAxisCount(
                                            crossAxisCount: 3,
                                            mainAxisSpacing: 8,
                                            crossAxisSpacing: 8,
                                            childAspectRatio: 0.78,
                                          )
                                        : const SliverGridDelegateWithMaxCrossAxisExtent(
                                            maxCrossAxisExtent: 120,
                                            mainAxisSpacing: 10,
                                            crossAxisSpacing: 10,
                                            childAspectRatio: 0.78,
                                          ),
                                    itemCount: filteredPhotos.length,
                                    itemBuilder: (context, index) {
                                      final guest = filteredPhotos[index];
                                      return TeamFlipGuestCard(
                                        guest: guest,
                                        paletteIndex: index,
                                        onOpenDetails: () {
                                          Navigator.pop(context);
                                          _openGuestRecord(guest);
                                        },
                                      );
                                    },
                                  );
                                },
                              ),
                      ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  // Event Analytics & Attendance Graph Section
  Widget _buildEventAnalyticsGraph() {
    final List<Map<String, dynamic>> filteredEvents = _getFilteredEvents();

    final Map<String, int> eventPlaceMap = {};
    int totalEventMembers = 0;
    for (final ev in filteredEvents) {
      final String place = ev['event_place']?.toString() ?? ev['event_name']?.toString() ?? 'Main Campus';
      final int count = ((ev['members_count'] ?? 1) as num).toInt();
      totalEventMembers += count;
      eventPlaceMap[place] = (eventPlaceMap[place] ?? 0) + (count > 0 ? count : 1);
    }

    final List<Map<String, dynamic>> eventsGraphData = eventPlaceMap.entries
        .map((e) => {'label': e.key, 'count': e.value})
        .toList()
      ..sort((a, b) => (b['count'] as int).compareTo(a['count'] as int));

    double maxY = 0;
    for (final e in eventsGraphData) {
      final double c = ((e['count'] ?? 0) as num).toDouble();
      if (c > maxY) maxY = c;
    }
    if (maxY == 0) maxY = 10;

    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      decoration: _warmCardDecoration(context, radius: 22),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header + Right-Aligned Filter & Download Buttons
          SizedBox(
            width: double.infinity,
            child: Wrap(
              spacing: 12,
              runSpacing: 12,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Event Attendance Analytics',
                      style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700, fontSize: 17, color: _charcoalText(context)),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Total Events: ${filteredEvents.length}  •  Total Event Attendees: $totalEventMembers',
                      style: TextStyle(color: _mutedText(context), fontSize: 13, fontWeight: FontWeight.w500),
                    ),
                  ],
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Builder(
                      builder: (context) {
                        final int activeCount = _eventDateFilter != 'all' ? 1 : 0;
                        return ElevatedButton.icon(
                          onPressed: () => setState(() => _isEventFiltersExpanded = !_isEventFiltersExpanded),
                          icon: const Icon(Icons.tune_rounded, size: 18),
                          label: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Text('Filter', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                              if (activeCount > 0) ...[
                                const SizedBox(width: 7),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: AppColors.accent,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    '$activeCount',
                                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Colors.white),
                                  ),
                                ),
                              ],
                              const SizedBox(width: 4),
                              Icon(
                                _isEventFiltersExpanded ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded,
                                size: 18,
                              ),
                            ],
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _isEventFiltersExpanded
                                ? (isDark ? AppColors.accent : AppColors.primary)
                                : (isDark ? AppColors.darkSoftTile : AppColors.softTile),
                            foregroundColor: _isEventFiltersExpanded
                                ? Colors.white
                                : (isDark ? AppColors.darkTextPrimary : AppColors.textPrimary),
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                        );
                      },
                    ),
                    PopupMenuButton<String>(
                      onSelected: (val) => _exportEventsData(val, filteredEvents),
                      tooltip: 'Download',
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      elevation: 4,
                      itemBuilder: (ctx) => [
                        const PopupMenuItem(
                          value: 'Excel',
                          child: Row(
                            children: [
                              Icon(Icons.table_chart_rounded, color: Colors.green, size: 18),
                              SizedBox(width: 10),
                              Text('Excel', style: TextStyle(fontWeight: FontWeight.w600)),
                            ],
                          ),
                        ),
                        const PopupMenuItem(
                          value: 'CSV',
                          child: Row(
                            children: [
                              Icon(Icons.file_download_rounded, color: Colors.blue, size: 18),
                              SizedBox(width: 10),
                              Text('CSV', style: TextStyle(fontWeight: FontWeight.w600)),
                            ],
                          ),
                        ),
                        const PopupMenuItem(
                          value: 'PDF',
                          child: Row(
                            children: [
                              Icon(Icons.picture_as_pdf_rounded, color: Colors.red, size: 18),
                              SizedBox(width: 10),
                              Text('PDF', style: TextStyle(fontWeight: FontWeight.w600)),
                            ],
                          ),
                        ),
                      ],
                      child: Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: AppColors.accent,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(Icons.download_rounded, color: Colors.white, size: 20),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          // Collapsible Date Filter Bar
          AnimatedSize(
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: !_isEventFiltersExpanded
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.only(top: 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Divider(height: 1, color: isDark ? AppColors.darkBorder : AppColors.border),
                        const SizedBox(height: 14),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          decoration: BoxDecoration(
                            color: Theme.of(context).colorScheme.surface,
                            border: Border.all(color: isDark ? AppColors.darkBorder : AppColors.border),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: DropdownButtonHideUnderline(
                            child: DropdownButton<String>(
                              value: _eventDateFilter,
                              dropdownColor: Theme.of(context).colorScheme.surface,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.onSurface,
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                              ),
                              items: [
                                DropdownMenuItem(value: 'all', child: Text('All Time', style: TextStyle(color: Theme.of(context).colorScheme.onSurface))),
                                DropdownMenuItem(value: 'today', child: Text('Today', style: TextStyle(color: Theme.of(context).colorScheme.onSurface))),
                                DropdownMenuItem(value: 'yesterday', child: Text('Yesterday', style: TextStyle(color: Theme.of(context).colorScheme.onSurface))),
                                DropdownMenuItem(value: 'month', child: Text('This Month', style: TextStyle(color: Theme.of(context).colorScheme.onSurface))),
                                DropdownMenuItem(value: 'custom', child: Text('Custom Range', style: TextStyle(color: Theme.of(context).colorScheme.onSurface))),
                              ],
                              onChanged: (val) {
                                if (val != null) {
                                  setState(() {
                                    _eventDateFilter = val;
                                    _updateCachedCalculations();
                                  });
                                  if (val == 'custom') _selectEventCustomDateRange();
                                }
                              },
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
          const SizedBox(height: 20),

          if (eventsGraphData.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 36),
              alignment: Alignment.center,
              child: const Column(
                children: [
                  Icon(Icons.bar_chart_outlined, size: 40, color: AppColors.textSecondary),
                  SizedBox(height: 8),
                  Text('No event attendance records for this date selection.', style: TextStyle(color: AppColors.textSecondary, fontSize: 13)),
                ],
              ),
            )
          else
            LayoutBuilder(
              builder: (context, constraints) {
                final isMobile = constraints.maxWidth < 600;
                final displayData = isMobile
                    ? eventsGraphData.take(4).toList()
                    : eventsGraphData.take(6).toList();

                return SizedBox(
                  height: 250,
                  child: EventAttendanceFunnelChart(
                    stages: displayData,
                    reloadTrigger: _liquidReloadSeq,
                  ),
                );
              },
            ),
        ],
      ),
    );
  }

  Future<void> _selectEventCustomDateRange() async {
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
    );

    if (range != null) {
      setState(() {
        _eventCustomStartDate = range.start;
        _eventCustomEndDate = range.end;
        _updateCachedCalculations();
      });
    }
  }

  void _exportEventsData(String format, List<Map<String, dynamic>> events) async {
    final headers = ['Event Name', 'Location / Place', 'Attendees', 'Event Date', 'Handled By'];
    final rows = events.map((ev) {
      final String dateRaw = ev['event_date']?.toString() ?? ev['created_at']?.toString() ?? '';
      final String dateStr = dateRaw.isNotEmpty
          ? DateFormat('dd/MM/yyyy').format(DateTime.parse(dateRaw).toLocal())
          : '—';
      return [
        ev['event_name'] ?? 'Event',
        ev['event_place'] ?? 'Main Campus',
        '${ev['members_count'] ?? 1} members',
        dateStr,
        ev['handled_by'] ?? '—',
      ];
    }).toList();

    if (format == 'PDF') {
      await ExportService.exportEventReportPdf(
        reportTitle: 'Event Attendance Analytics Report',
        events: events,
      );
    } else if (format == 'CSV') {
      await ExportService.exportToCSV(
        filename: 'events-analytics',
        headers: headers,
        rows: rows,
      );
    } else if (format == 'Excel') {
      await ExportService.exportToExcel(
        filename: 'events-analytics',
        headers: headers,
        rows: rows,
      );
    }
  }

  // Guest Details Modal Dialog when clicking a photo
  void _showGuestDetailsModal(Map<String, dynamic> guest) {
    showDialog(
      context: context,
      builder: (context) {
        final photoUrl = guest['photo_url']?.toString();
        final name = guest['guest_name']?.toString() ?? 'Guest';
        final occupation = guest['occupation']?.toString();
        final phone = guest['phone_number']?.toString() ?? '—';
        final place = guest['place']?.toString() ?? '';
        final district = guest['district']?.toString() ?? '';
        final locationStr = [place, district].where((s) => s.isNotEmpty).join(', ');
        final purpose = guest['purpose']?.toString() ?? 'Visit';
        final donation = ((guest['donation_amount'] ?? 0) as num).toDouble();
        final handledBy = guest['handled_by']?.toString() ?? '—';
        final remarks = guest['remarks']?.toString();

        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
          contentPadding: const EdgeInsets.all(20),
          content: SizedBox(
            width: 380,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (photoUrl != null && photoUrl.isNotEmpty)
                    CircleAvatar(
                      radius: 46,
                      backgroundImage: NetworkImage(
                        AppUtils.optimizePhotoUrl(photoUrl, width: 200, quality: 75),
                      ),
                    )
                  else
                    CircleAvatar(
                      radius: 46,
                      backgroundColor: AppColors.adaptiveAccent(context),
                      child: const Icon(Icons.person, size: 46, color: Colors.white),
                    ),
                  const SizedBox(height: 10),
                  Text(
                    name,
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    textAlign: TextAlign.center,
                  ),
                  if (occupation != null && occupation.isNotEmpty)
                    Text(
                      occupation,
                      style: const TextStyle(color: AppColors.textSecondary, fontSize: 13),
                      textAlign: TextAlign.center,
                    ),
                  const SizedBox(height: 14),
                  const Divider(),
                  const SizedBox(height: 6),

                  _buildModalDetailRow('Phone', phone),
                  _buildModalDetailRow('Location', locationStr.isNotEmpty ? locationStr : '—'),
                  _buildModalDetailRow('Purpose', purpose),
                  _buildModalDetailRow('Donation', AppUtils.formatCurrency(donation), isSuccess: true),
                  _buildModalDetailRow('Handled By', handledBy),
                  if (remarks != null && remarks.isNotEmpty) _buildModalDetailRow('Remarks', remarks),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        );
      },
    );
  }

  Widget _buildModalDetailRow(String label, String value, {bool isSuccess = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 90,
            child: Text(label, style: const TextStyle(color: AppColors.textSecondary, fontSize: 13)),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 13,
                color: isSuccess ? Colors.green.shade700 : Theme.of(context).colorScheme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // Analytics Charts Grid (Guests by Place Bar Chart & Guests by Purpose Pie Chart)
  Widget _buildAnalyticsChartsGrid(List<Map<String, dynamic>> places, List<Map<String, dynamic>> purposes) {
    return LayoutBuilder(
      builder: (context, constraints) {
        bool isWide = constraints.maxWidth > 800;
        if (isWide) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _buildGuestsByPlaceCard(places)),
              const SizedBox(width: 16),
              Expanded(child: _buildGuestsByPurposeCard(purposes)),
            ],
          );
        } else {
          return Column(
            children: [
              _buildGuestsByPlaceCard(places),
              const SizedBox(height: 16),
              _buildGuestsByPurposeCard(purposes),
            ],
          );
        }
      },
    );
  }

  // Guests by Place Interactive Insight Donut Card
  Widget _buildGuestsByPlaceCard(List<Map<String, dynamic>> places) {
    final mappedPlaces = places
        .map((p) => {
              'purpose': p['place']?.toString() ?? 'Unknown',
              'count': p['count'] ?? 0,
            })
        .toList();

    return _buildInsightDonutSectionCard(
      title: 'Guests by Place',
      badgeText: '${places.length} Places',
      items: mappedPlaces,
    );
  }

  // Guests by Purpose Interactive Insight Donut Card
  Widget _buildGuestsByPurposeCard(List<Map<String, dynamic>> purposes) {
    return _buildInsightDonutSectionCard(
      title: 'Guests by Purpose',
      badgeText: '${purposes.length} Types',
      items: purposes,
    );
  }

  Widget _buildInsightDonutSectionCard({
    required String title,
    required String badgeText,
    required List<Map<String, dynamic>> items,
  }) {
    return Container(
      decoration: _warmCardDecoration(context, radius: 22),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700, fontSize: 16, color: _charcoalText(context)),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Hover slices or tap pills to filter & inspect',
                      style: TextStyle(fontSize: 11.5, color: _mutedText(context)),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: _softTileBg(context),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  badgeText,
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: _charcoalText(context)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 245,
            child: GuestsByPurposeInsightDonut(
              purposes: items,
              reloadTrigger: _liquidReloadSeq,
            ),
          ),
        ],
      ),
    );
  }

  // Performance Analytics Section
  Widget _buildPerformanceSection() {
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    final profile = authProvider.profile;
    final bool isSuperAdmin = _isSuperAdminUser(profile);

    final List<Map<String, dynamic>> activeList = _calculateAdminPerformance();

    final isDark = Theme.of(context).brightness == Brightness.dark;
    String roleLabel = isSuperAdmin ? 'Sub Admin' : (profile?.name ?? 'Your Performance');
    Color barColor = isDark ? const Color(0xFFA1A1AA) : const Color(0xFF18181B);

    if (isSuperAdmin) {
      if (_selectedPerfTab == 1) {
        roleLabel = 'Super Admin';
        barColor = const Color(0xFF10B981);
      } else if (_selectedPerfTab == 2) {
        roleLabel = 'Admin';
        barColor = const Color(0xFF65A30D);
      } else if (_selectedPerfTab == 3) {
        roleLabel = 'CRO';
        barColor = const Color(0xFF2563EB);
      }
    }

    return Container(
      decoration: _warmCardDecoration(context, radius: 22),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Section Header & Right-Aligned Filter + Download Action Buttons
          SizedBox(
            width: double.infinity,
            child: Wrap(
              spacing: 12,
              runSpacing: 12,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isSuperAdmin ? 'Admin Performance Analytics' : 'Your Performance Dashboard',
                      style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700, fontSize: 17, color: _charcoalText(context)),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      isSuperAdmin
                          ? 'Performance graphs & comparison table for administrators'
                          : 'Your recorded guests, donations & personal activity',
                      style: TextStyle(color: _mutedText(context), fontSize: 13),
                    ),
                  ],
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Builder(
                      builder: (context) {
                        int activePerfFilters = 0;
                        if (isSuperAdmin && _selectedPerfTab != 0) activePerfFilters++;
                        if (_dateFilter != 'all') activePerfFilters++;
                        return ElevatedButton.icon(
                          onPressed: () => setState(() => _isPerfFiltersExpanded = !_isPerfFiltersExpanded),
                          icon: const Icon(Icons.tune_rounded, size: 18),
                          label: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Text('Filter', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                              if (activePerfFilters > 0) ...[
                                const SizedBox(width: 7),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: AppColors.accent,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    '$activePerfFilters',
                                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Colors.white),
                                  ),
                                ),
                              ],
                              const SizedBox(width: 4),
                              Icon(
                                _isPerfFiltersExpanded ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded,
                                size: 18,
                              ),
                            ],
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _isPerfFiltersExpanded
                                ? (isDark ? AppColors.accent : AppColors.primary)
                                : (isDark ? AppColors.darkSoftTile : AppColors.softTile),
                            foregroundColor: _isPerfFiltersExpanded
                                ? Colors.white
                                : (isDark ? AppColors.darkTextPrimary : AppColors.textPrimary),
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                        );
                      },
                    ),
                    PopupMenuButton<String>(
                      onSelected: (val) => _exportData(val, activeList, roleLabel),
                      tooltip: 'Download',
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      elevation: 4,
                      itemBuilder: (ctx) => [
                        const PopupMenuItem(
                          value: 'Excel',
                          child: Row(
                            children: [
                              Icon(Icons.table_chart_rounded, color: Colors.green, size: 18),
                              SizedBox(width: 10),
                              Text('Excel', style: TextStyle(fontWeight: FontWeight.w600)),
                            ],
                          ),
                        ),
                        const PopupMenuItem(
                          value: 'CSV',
                          child: Row(
                            children: [
                              Icon(Icons.file_download_rounded, color: Colors.blue, size: 18),
                              SizedBox(width: 10),
                              Text('CSV', style: TextStyle(fontWeight: FontWeight.w600)),
                            ],
                          ),
                        ),
                        const PopupMenuItem(
                          value: 'PDF',
                          child: Row(
                            children: [
                              Icon(Icons.picture_as_pdf_rounded, color: Colors.red, size: 18),
                              SizedBox(width: 10),
                              Text('PDF', style: TextStyle(fontWeight: FontWeight.w600)),
                            ],
                          ),
                        ),
                      ],
                      child: Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: AppColors.accent,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(Icons.download_rounded, color: Colors.white, size: 20),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          // Collapsible Filters: 3 Role Tabs (Sub Admin, Super Admin, All Admins) & Date Filter
          AnimatedSize(
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: !_isPerfFiltersExpanded
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.only(top: 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Divider(height: 1, color: isDark ? AppColors.darkBorder : AppColors.border),
                        const SizedBox(height: 14),
                        Wrap(
                          spacing: 12,
                          runSpacing: 12,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            // 4 Role Tabs (Super Admin only)
                            if (isSuperAdmin)
                              SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: Container(
                                  padding: const EdgeInsets.all(4),
                                  decoration: BoxDecoration(
                                    color: _softTileBg(context),
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      _buildTabButton('👤 Sub Admin', _selectedPerfTab == 0, () {
                                        setState(() {
                                          _selectedPerfTab = 0;
                                          _updateCachedCalculations();
                                        });
                                      }),
                                      _buildTabButton('👑 Super Admin', _selectedPerfTab == 1, () {
                                        setState(() {
                                          _selectedPerfTab = 1;
                                          _updateCachedCalculations();
                                        });
                                      }),
                                      _buildTabButton('📊 All Admins', _selectedPerfTab == 2, () {
                                        setState(() {
                                          _selectedPerfTab = 2;
                                          _updateCachedCalculations();
                                        });
                                      }),
                                      _buildTabButton('🎧 CRO', _selectedPerfTab == 3, () {
                                        setState(() {
                                          _selectedPerfTab = 3;
                                          _updateCachedCalculations();
                                        });
                                      }),
                                    ],
                                  ),
                                ),
                              ),

                            // Date Filter Dropdown
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12),
                              decoration: BoxDecoration(
                                color: Theme.of(context).colorScheme.surface,
                                border: Border.all(color: isDark ? AppColors.darkBorder : AppColors.border),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: DropdownButtonHideUnderline(
                                child: DropdownButton<String>(
                                  value: _dateFilter,
                                  dropdownColor: Theme.of(context).colorScheme.surface,
                                  style: TextStyle(color: Theme.of(context).colorScheme.onSurface, fontSize: 13, fontWeight: FontWeight.w500),
                                  items: [
                                    DropdownMenuItem(value: 'all', child: Text('All Time', style: TextStyle(color: Theme.of(context).colorScheme.onSurface))),
                                    DropdownMenuItem(value: 'week', child: Text('This Week', style: TextStyle(color: Theme.of(context).colorScheme.onSurface))),
                                    DropdownMenuItem(value: 'month', child: Text('This Month', style: TextStyle(color: Theme.of(context).colorScheme.onSurface))),
                                    DropdownMenuItem(value: 'custom', child: Text('Custom Range', style: TextStyle(color: Theme.of(context).colorScheme.onSurface))),
                                  ],
                                  onChanged: (val) {
                                    if (val != null) {
                                      setState(() {
                                        _dateFilter = val;
                                        _updateCachedCalculations();
                                      });
                                      if (val == 'custom') _selectCustomDateRange();
                                    }
                                  },
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
          ),

            const SizedBox(height: 24),

            if (activeList.isEmpty)
              Container(
                padding: const EdgeInsets.symmetric(vertical: 40),
                alignment: Alignment.center,
                child: Text('No admin activity data recorded for this selection.', style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
              )
            else ...[
              // Side-by-Side Bar Charts Grid
              LayoutBuilder(
                builder: (context, constraints) {
                  bool isWide = constraints.maxWidth > 800;
                  if (isWide) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: _buildBarChartCard('Guests Handled – $roleLabel', activeList, isDonation: false, color: barColor)),
                        const SizedBox(width: 16),
                        Expanded(child: _buildBarChartCard('Donations Collected – $roleLabel', activeList, isDonation: true, color: AppColors.accent)),
                      ],
                    );
                  } else {
                    return Column(
                      children: [
                        _buildBarChartCard('Guests Handled – $roleLabel', activeList, isDonation: false, color: barColor),
                        const SizedBox(height: 16),
                        _buildBarChartCard('Donations Collected – $roleLabel', activeList, isDonation: true, color: AppColors.accent),
                      ],
                    );
                  }
                },
              ),

              const SizedBox(height: 24),
              const Divider(),
              const SizedBox(height: 12),

              // Leaderboard Table with Admin Profile Picture Avatars (Horizontal Scroll for Mobile)
              LayoutBuilder(
                builder: (context, tableConstraints) {
                  final double minTableWidth = math.max(tableConstraints.maxWidth, 500.0);

                  return ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: SizedBox(
                        width: minTableWidth,
                        child: Table(
                          border: TableBorder.all(color: _cardBorder(context), width: 0.8),
                          columnWidths: const {
                            0: FlexColumnWidth(2.2),
                            1: FlexColumnWidth(1.2),
                            2: FlexColumnWidth(1.8),
                            3: FlexColumnWidth(1.4),
                          },
                          children: [
                            TableRow(
                              decoration: BoxDecoration(color: _softTileBg(context)),
                              children: [
                                Padding(padding: const EdgeInsets.all(12), child: Text('Admin Name', style: TextStyle(fontWeight: FontWeight.bold, color: _charcoalText(context)))),
                                Padding(padding: const EdgeInsets.all(12), child: Text('Total Entries', style: TextStyle(fontWeight: FontWeight.bold, color: _charcoalText(context)))),
                                Padding(padding: const EdgeInsets.all(12), child: Text('Total Donations', style: TextStyle(fontWeight: FontWeight.bold, color: _charcoalText(context)))),
                                Padding(padding: const EdgeInsets.all(12), child: Text('Last Entry', style: TextStyle(fontWeight: FontWeight.bold, color: _charcoalText(context)))),
                              ],
                            ),
                            ...activeList.map((item) {
                              final String name = item['name'] ?? 'User';
                              final String? profilePic = item['profile_picture']?.toString();
                              final hasPic = profilePic != null && profilePic.trim().isNotEmpty;
                              final String? lastDateRaw = item['lastEntry']?.toString();
                              final DateTime? lastDt = lastDateRaw != null && lastDateRaw.isNotEmpty
                                  ? DateTime.tryParse(lastDateRaw)?.toLocal()
                                  : null;
                              final String lastDateStr = lastDt != null
                                  ? DateFormat('dd/MM/yyyy').format(lastDt)
                                  : '—';

                              return TableRow(
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.all(12),
                                    child: Row(
                                      children: [
                                        CircleAvatar(
                                          radius: 16,
                                          backgroundColor: AppColors.adaptiveAccent(context).withValues(alpha: 0.12),
                                          backgroundImage: hasPic
                                              ? NetworkImage(
                                                  AppUtils.optimizePhotoUrl(profilePic, width: 96, quality: 65),
                                                )
                                              : null,
                                          child: !hasPic
                                              ? Text(
                                                  name.isNotEmpty ? name[0].toUpperCase() : 'A',
                                                  style: TextStyle(color: AppColors.adaptiveAccent(context), fontWeight: FontWeight.bold, fontSize: 12),
                                                )
                                              : null,
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(name, style: const TextStyle(fontWeight: FontWeight.w600)),
                                              if (_selectedPerfTab == 2)
                                                Text(item['role'] ?? '', style: const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.all(12),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: AppColors.adaptiveAccent(context).withValues(alpha: 0.12),
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: Text(
                                        '${item['totalEntries']}',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(color: AppColors.adaptiveAccent(context), fontWeight: FontWeight.bold, fontSize: 13),
                                      ),
                                    ),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.all(12),
                                    child: Text(
                                      AppUtils.formatCurrency(item['totalDonations'] ?? 0),
                                      style: TextStyle(color: isDark ? const Color(0xFF34D399) : Colors.green.shade700, fontWeight: FontWeight.bold),
                                    ),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.all(12),
                                    child: Text(
                                      lastDateStr,
                                      style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 12),
                                    ),
                                  ),
                                ],
                              );
                            }),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ],
          ],
        ),
      );
  }

  Widget _buildTabButton(String label, bool isSelected, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected ? _charcoalText(context) : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: isSelected ? _cardBg(context) : _mutedText(context),
            fontWeight: FontWeight.bold,
            fontSize: 12,
          ),
        ),
      ),
    );
  }

  Future<void> _selectCustomDateRange() async {
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
    );

    if (range != null) {
      setState(() {
        _customStartDate = range.start;
        _customEndDate = range.end;
      });
    }
  }

  void _exportData(String format, List<Map<String, dynamic>> list, String roleLabel) async {
    final headers = ['$roleLabel Name', 'Total Entries', 'Total Donations (INR)', 'Last Entry'];
    final rows = list.map((item) {
      final String? lastDateRaw = item['lastEntry']?.toString();
      final String lastDateStr = lastDateRaw != null && lastDateRaw.isNotEmpty
          ? DateFormat('dd/MM/yyyy').format(DateTime.parse(lastDateRaw).toLocal())
          : '—';
      return [
        item['name'] ?? '',
        item['totalEntries'] ?? 0,
        AppUtils.formatCurrency(item['totalDonations'] ?? 0),
        lastDateStr,
      ];
    }).toList();

    if (format == 'PDF') {
      await ExportService.exportAdminPerformancePdf(
        reportTitle: '$roleLabel Performance Report',
        rows: list,
        roleLabel: roleLabel,
      );
    } else if (format == 'CSV') {
      await ExportService.exportToCSV(
        filename: '${roleLabel.toLowerCase()}-performance',
        headers: headers,
        rows: rows,
      );
    } else if (format == 'Excel') {
      await ExportService.exportToExcel(
        filename: '${roleLabel.toLowerCase()}-performance',
        headers: headers,
        rows: rows,
      );
    }
  }

  // Interactive EmotionWheel Chart Builder modeled after emotion-wheel-v2.tsx
  Widget _buildBarChartCard(String title, List<Map<String, dynamic>> data, {required bool isDonation, required Color color}) {
    return AdminEmotionWheelCard(
      title: title,
      data: data,
      isDonation: isDonation,
      accentColor: color,
      reloadTrigger: _liquidReloadSeq,
    );
  }

  Widget _buildStatCard({
    required String tag,
    required String title,
    required String value,
    required String subtitle,
    required int artType,
    VoidCallback? onTap,
  }) {
    return _LiquidStatCard(
      tag: tag,
      title: title,
      value: value,
      subtitle: subtitle,
      artType: artType,
      reloadTrigger: _liquidReloadSeq,
      onTap: onTap,
    );
  }
}

class _LiquidStatCard extends StatefulWidget {
  final String tag;
  final String title;
  final String value;
  final String subtitle;
  final int artType;
  final int reloadTrigger;
  final VoidCallback? onTap;

  const _LiquidStatCard({
    required this.tag,
    required this.title,
    required this.value,
    required this.subtitle,
    required this.artType,
    this.reloadTrigger = 0,
    this.onTap,
  });

  @override
  State<_LiquidStatCard> createState() => _LiquidStatCardState();
}

class _LiquidStatCardState extends State<_LiquidStatCard> with TickerProviderStateMixin {
  late final AnimationController _fillController;
  late final AnimationController _waveController;
  Timer? _autoDrainTimer;
  Timer? _autoPlayDelayTimer;
  bool _isHovered = false;
  bool _isPressed = false;

  @override
  void initState() {
    super.initState();
    _fillController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 620),
      reverseDuration: const Duration(milliseconds: 480),
    )..addStatusListener((status) {
        if (status == AnimationStatus.dismissed) {
          _waveController.stop();
        } else if (!_waveController.isAnimating) {
          _waveController.repeat();
        }
      });

    _waveController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );

    _scheduleAutoPlayOnce();
  }

  @override
  void didUpdateWidget(covariant _LiquidStatCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.reloadTrigger != widget.reloadTrigger) {
      _scheduleAutoPlayOnce();
    }
  }

  void _scheduleAutoPlayOnce() {
    _autoPlayDelayTimer?.cancel();
    _autoPlayDelayTimer = Timer(
      Duration(milliseconds: 160 + (widget.artType * 120)),
      () {
        if (mounted && !_isHovered && !_isPressed) {
          _startFill(autoDrainAfterTap: true);
        }
      },
    );
  }

  @override
  void dispose() {
    _autoPlayDelayTimer?.cancel();
    _autoDrainTimer?.cancel();
    _fillController.dispose();
    _waveController.dispose();
    super.dispose();
  }

  void _startFill({bool autoDrainAfterTap = false}) {
    _autoDrainTimer?.cancel();
    if (!_waveController.isAnimating) {
      _waveController.repeat();
    }
    _fillController.forward();
    if (autoDrainAfterTap && !_isHovered) {
      _autoDrainTimer = Timer(const Duration(milliseconds: 1250), () {
        if (mounted && !_isHovered && !_isPressed) {
          _fillController.reverse();
        }
      });
    }
  }

  void _drainIfIdle() {
    _autoDrainTimer?.cancel();
    if (!_isHovered && !_isPressed) {
      _fillController.reverse();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF18191C) : Colors.white;
    final borderCol = isDark ? const Color(0xFF2D2F36) : const Color(0xFFE4E4E7);

    final baseInk = isDark ? const Color(0xFFFAFAFA) : const Color(0xFF09090B);
    final baseSubInk = isDark ? const Color(0xFFA1A1AA) : const Color(0xFF52525B);
    final baseInverse = isDark ? const Color(0xFF09090B) : Colors.white;

    final filledInk = isDark ? const Color(0xFF09090B) : const Color(0xFFFAFAFA);
    final filledSubInk = isDark ? const Color(0xFF52525B) : const Color(0xFFD4D4D8);
    final filledInverse = isDark ? const Color(0xFFFAFAFA) : const Color(0xFF09090B);

    final liquidMain = isDark ? const Color(0xFFFAFAFA) : const Color(0xFF09090B);
    final liquidCrest = isDark ? const Color(0xFFD4D4D8) : const Color(0xFF27272A);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) {
        _isHovered = true;
        _startFill();
      },
      onExit: (_) {
        _isHovered = false;
        _drainIfIdle();
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) {
          _isPressed = true;
          _startFill(autoDrainAfterTap: true);
        },
        onTapUp: (_) {
          _isPressed = false;
        },
        onTapCancel: () {
          _isPressed = false;
          _drainIfIdle();
        },
        onTap: () {
          if (_fillController.value > 0.85 && _isHovered) {
            // Allow clicking when hovered to pulse a fresh wave or toggle
            _fillController.forward(from: 0.25);
          } else {
            _startFill(autoDrainAfterTap: true);
          }
          widget.onTap?.call();
        },
        child: AnimatedBuilder(
          animation: Listenable.merge([_fillController, _waveController]),
          builder: (context, _) {
            final fill = Curves.easeOutCubic.transform(_fillController.value);
            final colorT = Curves.easeInOut.transform((fill * 1.15).clamp(0.0, 1.0));
            final inkColor = Color.lerp(baseInk, filledInk, colorT)!;
            final subColor = Color.lerp(baseSubInk, filledSubInk, colorT)!;
            final badgeBg = Color.lerp(baseInk, filledInk, colorT)!;
            final badgeFg = Color.lerp(baseInverse, filledInverse, colorT)!;

            return Container(
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(
                  color: Color.lerp(borderCol, inkColor.withValues(alpha: 0.35), colorT)!,
                  width: 1.2,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: (isDark ? 0.24 : 0.04) + fill * 0.08),
                    blurRadius: 16 + fill * 8,
                    offset: Offset(0, 6 - fill * 2),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(23),
                child: Stack(
                  children: [
                    if (fill > 0.002)
                      Positioned.fill(
                        child: CustomPaint(
                          painter: _LiquidWavePainter(
                            fillLevel: fill,
                            wavePhase: _waveController.value,
                            primaryColor: liquidMain,
                            crestColor: liquidCrest,
                          ),
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          // Top Tag + Circular Arrow Icon
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  widget.tag,
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.7,
                                    color: inkColor,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              Container(
                                width: 28,
                                height: 28,
                                decoration: BoxDecoration(
                                  color: badgeBg,
                                  shape: BoxShape.circle,
                                ),
                                alignment: Alignment.center,
                                child: Icon(Icons.north_east_rounded, size: 15, color: badgeFg),
                              ),
                            ],
                          ),

                          // Centered Monochrome Geometric Illustration
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: Center(
                              child: SizedBox(
                                width: 78,
                                height: 78,
                                child: CustomPaint(
                                  painter: _MonochromeStatArtPainter(
                                    artType: widget.artType,
                                    isDark: isDark,
                                    fillProgress: colorT,
                                  ),
                                ),
                              ),
                            ),
                          ),

                          // Value, Subtitle & Monochrome Action Pill
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  widget.value,
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 25,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.6,
                                    color: inkColor,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                widget.subtitle,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w500,
                                  color: subColor,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 12),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                                decoration: BoxDecoration(
                                  color: badgeBg,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Flexible(
                                      child: Text(
                                        widget.title,
                                        style: GoogleFonts.plusJakartaSans(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: badgeFg,
                                        ),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    const SizedBox(width: 5),
                                    Icon(Icons.north_east_rounded, size: 12, color: badgeFg),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _LiquidWavePainter extends CustomPainter {
  final double fillLevel;
  final double wavePhase;
  final Color primaryColor;
  final Color crestColor;

  const _LiquidWavePainter({
    required this.fillLevel,
    required this.wavePhase,
    required this.primaryColor,
    required this.crestColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    if (fillLevel >= 0.995) {
      canvas.drawRect(Rect.fromLTWH(0, 0, w, h), Paint()..color = primaryColor);
      return;
    }

    // Taper wave amplitude smoothly at bottom/top edges so corners fill cleanly
    final double edgeFactor = math.sin(fillLevel.clamp(0.0, 1.0) * math.pi);
    final double amplitude = 11.0 * edgeFactor;
    final double baseY = h * (1.0 - fillLevel);

    Path buildWavePath(double phaseOffset, double yOffset, double ampScale) {
      final path = Path()..moveTo(0, h);
      final steps = math.max(24, (w / 6).round());
      for (int i = 0; i <= steps; i++) {
        final x = (i / steps) * w;
        final waveY = baseY +
            yOffset +
            math.sin((x / w * 2.2 * math.pi) + (wavePhase * 2 * math.pi) + phaseOffset) *
                (amplitude * ampScale);
        path.lineTo(x, waveY.clamp(-20.0, h + 20.0));
      }
      path.lineTo(w, h);
      path.close();
      return path;
    }

    // Back translucent crest wave
    canvas.drawPath(
      buildWavePath(math.pi * 0.75, -5.0 * edgeFactor, 1.1),
      Paint()..color = crestColor.withValues(alpha: 0.45),
    );
    // Front solid liquid wave
    canvas.drawPath(
      buildWavePath(0.0, 0.0, 1.0),
      Paint()..color = primaryColor,
    );
  }

  @override
  bool shouldRepaint(covariant _LiquidWavePainter oldDelegate) {
    return oldDelegate.fillLevel != fillLevel ||
        oldDelegate.wavePhase != wavePhase ||
        oldDelegate.primaryColor != primaryColor ||
        oldDelegate.crestColor != crestColor;
  }
}

class _MonochromeStatArtPainter extends CustomPainter {
  final int artType;
  final bool isDark;
  final double fillProgress;

  const _MonochromeStatArtPainter({
    required this.artType,
    required this.isDark,
    this.fillProgress = 0.0,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final cx = w / 2;
    final cy = h / 2;

    final blobColor = Color.lerp(
      isDark ? const Color(0xFF27272A) : const Color(0xFFF4F4F5),
      isDark ? const Color(0xFFE4E4E7) : const Color(0xFF1F1F23),
      fillProgress,
    )!;
    final strongInk = Color.lerp(
      isDark ? const Color(0xFFFAFAFA) : const Color(0xFF111113),
      isDark ? const Color(0xFF111113) : const Color(0xFFFAFAFA),
      fillProgress,
    )!;
    final mutedInk = Color.lerp(
      isDark ? const Color(0xFF71717A) : const Color(0xFFA1A1AA),
      isDark ? const Color(0xFF71717A) : const Color(0xFFA1A1AA),
      fillProgress,
    )!;
    final innerFill = Color.lerp(
      isDark ? const Color(0xFF18191C) : Colors.white,
      isDark ? const Color(0xFFFAFAFA) : const Color(0xFF09090B),
      fillProgress,
    )!;

    // Soft organic rounded backdrop blob
    final blobPaint = Paint()..color = blobColor;
    canvas.save();
    canvas.translate(cx, cy);
    canvas.rotate(artType.isEven ? -0.18 : 0.2);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset.zero, width: w * 0.86, height: h * 0.80),
        Radius.circular(w * 0.34),
      ),
      blobPaint,
    );
    canvas.restore();

    if (artType == 0) {
      // 01 / Concentric Target Ring + Floating Orbit Dots
      final ringPaint = Paint()
        ..color = strongInk
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.105;
      canvas.drawCircle(Offset(cx, cy), w * 0.24, ringPaint);
      canvas.drawCircle(Offset(cx, cy), w * 0.08, Paint()..color = mutedInk);
      canvas.drawCircle(Offset(cx + w * 0.26, cy - h * 0.24), w * 0.075, Paint()..color = strongInk);
      canvas.drawCircle(Offset(cx - w * 0.21, cy + h * 0.21), w * 0.045, Paint()..color = strongInk);
    } else if (artType == 1) {
      // 02 / Smiling Sunburst Star in crisp Black & White
      const int points = 9;
      final outerR = w * 0.35;
      final innerR = w * 0.18;
      final path = Path();
      for (int i = 0; i < points * 2; i++) {
        final r = i.isEven ? outerR : innerR;
        final angle = (i * math.pi / points) - math.pi / 2;
        final pt = Offset(cx + r * math.cos(angle), cy + r * math.sin(angle));
        if (i == 0) {
          path.moveTo(pt.dx, pt.dy);
        } else {
          path.lineTo(pt.dx, pt.dy);
        }
      }
      path.close();
      canvas.drawPath(path, Paint()..color = strongInk);
      // Inner face
      canvas.drawCircle(Offset(cx, cy), w * 0.15, Paint()..color = innerFill);
      canvas.drawCircle(Offset(cx - w * 0.055, cy - h * 0.025), w * 0.024, Paint()..color = strongInk);
      canvas.drawCircle(Offset(cx + w * 0.055, cy - h * 0.025), w * 0.024, Paint()..color = strongInk);
      final smilePaint = Paint()
        ..color = strongInk
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 2.0;
      canvas.drawArc(
        Rect.fromCenter(center: Offset(cx, cy + h * 0.01), width: w * 0.13, height: h * 0.10),
        0.2,
        math.pi - 0.4,
        false,
        smilePaint,
      );
    } else if (artType == 2) {
      // 03 / Dynamic Double-Loop Swirl + Dot
      final loopStroke = Paint()
        ..color = strongInk
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.10
        ..strokeCap = StrokeCap.round;
      final swirl = Path()
        ..moveTo(cx - w * 0.25, cy + h * 0.16)
        ..cubicTo(cx - w * 0.22, cy - h * 0.30, cx - w * 0.03, cy - h * 0.28, cx - w * 0.05, cy + h * 0.04)
        ..cubicTo(cx - w * 0.07, cy + h * 0.28, cx + w * 0.12, cy + h * 0.28, cx + w * 0.12, cy - h * 0.04)
        ..cubicTo(cx + w * 0.12, cy - h * 0.28, cx + w * 0.27, cy - h * 0.20, cx + w * 0.24, cy + h * 0.14);
      canvas.drawPath(swirl, loopStroke);
      canvas.drawCircle(Offset(cx + w * 0.23, cy + h * 0.16), w * 0.068, Paint()..color = mutedInk);
    } else {
      // 04 / Three Stacked Wave Lines + Accent Dots
      final wavePaint = Paint()
        ..color = strongInk
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.078
        ..strokeCap = StrokeCap.round;
      for (int row = -1; row <= 1; row++) {
        final y = cy + row * h * 0.13;
        final wave = Path()
          ..moveTo(cx - w * 0.22, y)
          ..quadraticBezierTo(cx - w * 0.11, y - h * 0.08, cx, y)
          ..quadraticBezierTo(cx + w * 0.11, y + h * 0.08, cx + w * 0.22, y);
        canvas.drawPath(wave, wavePaint);
      }
      canvas.drawCircle(Offset(cx - w * 0.04, cy - h * 0.27), w * 0.05, Paint()..color = mutedInk);
      canvas.drawCircle(Offset(cx + w * 0.16, cy + h * 0.25), w * 0.055, Paint()..color = mutedInk);
    }
  }

  @override
  bool shouldRepaint(covariant _MonochromeStatArtPainter oldDelegate) {
    return oldDelegate.artType != artType ||
        oldDelegate.isDark != isDark ||
        oldDelegate.fillProgress != fillProgress;
  }
}

class _TeamFlipPalette {
  final Color frontBg;
  final Color frontText;
  final Color backBg;
  final Color backText;

  const _TeamFlipPalette({
    required this.frontBg,
    required this.frontText,
    required this.backBg,
    required this.backText,
  });
}

class TeamFlipGuestCard extends StatefulWidget {
  final Map<String, dynamic> guest;
  final int paletteIndex;
  final VoidCallback onOpenDetails;

  const TeamFlipGuestCard({
    super.key,
    required this.guest,
    required this.paletteIndex,
    required this.onOpenDetails,
  });

  @override
  State<TeamFlipGuestCard> createState() => _TeamFlipGuestCardState();
}

class _TeamFlipGuestCardState extends State<TeamFlipGuestCard> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _flipAnim;
  bool _isFlipped = false;

  // Authentic TeamFlipCards Framer palettes
  static const List<_TeamFlipPalette> _palettes = [
    _TeamFlipPalette(
      frontBg: Color(0xFFE2402E),
      frontText: Color(0xFFF2A9C9),
      backBg: Color(0xFFF2A9C9),
      backText: Color(0xFF213A27),
    ),
    _TeamFlipPalette(
      frontBg: Color(0xFF213A27),
      frontText: Color(0xFFF2A9C9),
      backBg: Color(0xFFD2F54B),
      backText: Color(0xFF213A27),
    ),
    _TeamFlipPalette(
      frontBg: Color(0xFF4A262C),
      frontText: Color(0xFFE2402E),
      backBg: Color(0xFFE2402E),
      backText: Color(0xFFF2A9C9),
    ),
    _TeamFlipPalette(
      frontBg: Color(0xFFF2A9C9),
      frontText: Color(0xFF213A27),
      backBg: Color(0xFF2B1A78),
      backText: Color(0xFFF2A9C9),
    ),
  ];

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    );
    _flipAnim = CurvedAnimation(
      parent: _controller,
      curve: const Cubic(0.22, 1.0, 0.36, 1.0),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _setFlipped(bool value) {
    if (_isFlipped == value) return;
    _isFlipped = value;
    if (_isFlipped) {
      _controller.forward();
    } else {
      _controller.reverse();
    }
  }

  String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) {
      return parts[0].substring(0, math.min(2, parts[0].length)).toUpperCase();
    }
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final palette = _palettes[widget.paletteIndex % _palettes.length];
    final photoUrl = widget.guest['photo_url']?.toString() ?? '';
    final name = widget.guest['guest_name']?.toString() ?? 'Guest';
    final place = widget.guest['place']?.toString() ?? '';
    final district = widget.guest['district']?.toString() ?? '';
    final locationStr = [place, district].where((s) => s.isNotEmpty).join(', ');
    final purpose = widget.guest['purpose']?.toString() ?? 'Guest Visit';
    final phone = widget.guest['phone_number']?.toString() ?? '—';
    final donation = ((widget.guest['donation_amount'] ?? 0) as num).toDouble();
    final handledBy = widget.guest['handled_by']?.toString() ?? '';

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => _setFlipped(true),
      onExit: (_) => _setFlipped(false),
      child: GestureDetector(
        onTap: () => _setFlipped(!_isFlipped),
        child: AnimatedBuilder(
          animation: _flipAnim,
          builder: (context, _) {
            final angle = _flipAnim.value * math.pi;
            final showBack = angle > (math.pi / 2);

            return Transform(
              alignment: Alignment.center,
              transform: Matrix4.identity()
                ..setEntry(3, 2, 0.0012)
                ..rotateY(angle),
              child: showBack
                  ? Transform(
                      alignment: Alignment.center,
                      transform: Matrix4.rotationY(math.pi),
                      child: _buildBackFace(
                        palette: palette,
                        name: name,
                        purpose: purpose,
                        locationStr: locationStr,
                        phone: phone,
                        donation: donation,
                        handledBy: handledBy,
                      ),
                    )
                  : _buildFrontFace(
                      palette: palette,
                      name: name,
                      photoUrl: photoUrl,
                    ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildFrontFace({
    required _TeamFlipPalette palette,
    required String name,
    required String photoUrl,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: palette.frontBg,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.12),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (photoUrl.isNotEmpty)
            OptimizedNetworkImage(
              imageUrl: photoUrl,
              fit: BoxFit.cover,
              width: double.infinity,
              height: double.infinity,
              transformWidth: 280,
              transformQuality: 65,
              cacheWidth: 260,
              cacheHeight: 320,
              placeholder: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _initials(name),
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 28,
                        fontWeight: FontWeight.w700,
                        color: palette.frontText.withValues(alpha: 0.45),
                      ),
                    ),
                    const SizedBox(height: 6),
                    SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.8,
                        color: palette.frontText.withValues(alpha: 0.35),
                      ),
                    ),
                  ],
                ),
              ),
              fallback: Center(
                child: Text(
                  _initials(name),
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 34,
                    fontWeight: FontWeight.w700,
                    color: palette.frontText,
                  ),
                ),
              ),
            )
          else
            Center(
              child: Text(
                _initials(name),
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 34,
                  fontWeight: FontWeight.w700,
                  color: palette.frontText,
                ),
              ),
            ),

          // Bottom gradient overlay so guest name is crisp on any photo
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 44,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.transparent,
                    Colors.black.withValues(alpha: 0.86),
                  ],
                ),
              ),
            ),
          ),

          // Flip cue icon at top-right
          Positioned(
            top: 5,
            right: 5,
            child: Container(
              padding: const EdgeInsets.all(3.5),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.42),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.flip_rounded, size: 10, color: Colors.white),
            ),
          ),

          // Guest Name at bottom-left
          Positioned(
            left: 7,
            right: 7,
            bottom: 7,
            child: Text(
              name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.2,
                height: 1.12,
                color: Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBackFace({
    required _TeamFlipPalette palette,
    required String name,
    required String purpose,
    required String locationStr,
    required String phone,
    required double donation,
    required String handledBy,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: palette.backBg,
        borderRadius: BorderRadius.circular(14),
      ),
      padding: const EdgeInsets.all(8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.2,
                    color: palette.backText,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  purpose,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w600,
                    height: 1.1,
                    color: palette.backText.withValues(alpha: 0.92),
                  ),
                ),
                const SizedBox(height: 2),
                if (locationStr.isNotEmpty)
                  Text(
                    locationStr,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 9,
                      fontWeight: FontWeight.w500,
                      color: palette.backText.withValues(alpha: 0.85),
                    ),
                  ),
                Text(
                  phone,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 9,
                    fontWeight: FontWeight.w500,
                    color: palette.backText.withValues(alpha: 0.85),
                  ),
                ),
                if (donation > 0)
                  Text(
                    '₹${AppUtils.formatCurrency(donation).replaceAll('₹', '').trim()}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w800,
                      color: palette.backText,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          SizedBox(
            width: double.infinity,
            child: InkWell(
              onTap: widget.onOpenDetails,
              borderRadius: BorderRadius.circular(7),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4.5),
                decoration: BoxDecoration(
                  color: palette.backText,
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Flexible(
                      child: Text(
                        'Full Details',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 9,
                          fontWeight: FontWeight.w700,
                          color: palette.backBg,
                        ),
                      ),
                    ),
                    const SizedBox(width: 2),
                    Icon(Icons.arrow_forward_rounded, size: 9.5, color: palette.backBg),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ContextNode {
  final String key;
  final String label;
  final String description;
  final bool isHub;
  final int count;
  double x;
  double y;
  double vx = 0;
  double vy = 0;
  double radius;

  _ContextNode({
    required this.key,
    required this.label,
    required this.description,
    required this.isHub,
    required this.count,
    required this.x,
    required this.y,
    required this.radius,
  });
}

class _ContextEdge {
  final int from;
  final int to;
  final String label;
  final double restLength;

  const _ContextEdge({
    required this.from,
    required this.to,
    required this.label,
    required this.restLength,
  });
}

/// Interactive force-directed node graph inspired by Framer's `ContextGraph`
/// component (`https://framer.com/m/Context-graph-tMd2fe.js`).
class _GuestsByPlaceContextGraph extends StatefulWidget {
  final List<Map<String, dynamic>> places;

  const _GuestsByPlaceContextGraph({required this.places});

  @override
  State<_GuestsByPlaceContextGraph> createState() => _GuestsByPlaceContextGraphState();
}

class _GuestsByPlaceContextGraphState extends State<_GuestsByPlaceContextGraph>
    with SingleTickerProviderStateMixin {
  static const double _logicalW = 1000.0;
  static const double _logicalH = 850.0;
  static const double _rHub = 42.0;
  static const double _rNodeBase = 24.0;
  static const double _charge = 1850.0;
  static const double _spring = 0.02;

  late final AnimationController _ticker;
  List<_ContextNode> _nodes = [];
  List<_ContextEdge> _edges = [];
  int? _hoverIndex;
  int? _dragIndex;
  Size _viewSize = const Size(420, 245);

  static const List<Offset> _slotPositions = [
    Offset(0.24, 0.17),
    Offset(0.64, 0.19),
    Offset(0.84, 0.38),
    Offset(0.14, 0.42),
    Offset(0.81, 0.67),
    Offset(0.20, 0.72),
    Offset(0.58, 0.84),
    Offset(0.36, 0.85),
    Offset(0.45, 0.15),
  ];

  @override
  void initState() {
    super.initState();
    _initGraph();
    _ticker = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 1),
    )
      ..addListener(_stepPhysics)
      ..repeat();
  }

  @override
  void didUpdateWidget(covariant _GuestsByPlaceContextGraph oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.places != widget.places) {
      _initGraph();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  void _initGraph() {
    final top = widget.places.take(9).toList();
    final int totalShown = top.fold<int>(0, (s, e) => s + ((e['count'] ?? 0) as num).toInt());
    final int maxPlaceCount = top.isEmpty
        ? 1
        : top.map((e) => ((e['count'] ?? 0) as num).toInt()).reduce(math.max);

    final List<_ContextNode> nextNodes = [
      _ContextNode(
        key: 'hub',
        label: 'Places',
        description: '$totalShown total visits across top ${top.length} guest places.',
        isHub: true,
        count: totalShown,
        x: _logicalW * 0.49,
        y: _logicalH * 0.50,
        radius: _rHub,
      ),
    ];

    final List<_ContextEdge> nextEdges = [];
    for (int i = 0; i < top.length; i++) {
      final p = top[i];
      final String name = (p['place']?.toString() ?? 'Unknown').trim();
      final int count = ((p['count'] ?? 0) as num).toInt();
      final double pct = totalShown > 0 ? (count / totalShown) * 100 : 0;
      final slot = _slotPositions[i % _slotPositions.length];
      final double ratio = maxPlaceCount > 0 ? (count / maxPlaceCount) : 0.0;
      final double r = _rNodeBase + ratio * 12.0;

      nextNodes.add(
        _ContextNode(
          key: 'p_$i',
          label: name,
          description: '$count guests recorded (${pct.toStringAsFixed(1)}% of top places)',
          isHub: false,
          count: count,
          x: slot.dx * _logicalW,
          y: slot.dy * _logicalH,
          radius: r,
        ),
      );
    }

    for (int i = 1; i < nextNodes.length; i++) {
      final a = nextNodes[0];
      final b = nextNodes[i];
      final d = math.sqrt(math.pow(b.x - a.x, 2) + math.pow(b.y - a.y, 2));
      nextEdges.add(
        _ContextEdge(
          from: 0,
          to: i,
          label: '${b.count}',
          restLength: d.clamp(190.0, 360.0),
        ),
      );
    }

    _nodes = nextNodes;
    _edges = nextEdges;
    _hoverIndex = null;
    _dragIndex = null;
  }

  void _stepPhysics() {
    if (_nodes.isEmpty) return;

    final List<double> fx = List.filled(_nodes.length, 0.0);
    final List<double> fy = List.filled(_nodes.length, 0.0);

    // Pairwise repulsion matching ContextGraph.js
    for (int i = 0; i < _nodes.length; i++) {
      for (int j = i + 1; j < _nodes.length; j++) {
        final a = _nodes[i];
        final b = _nodes[j];
        final dx = a.x - b.x;
        final dy = a.y - b.y;
        final d = math.max(1.0, math.sqrt(dx * dx + dy * dy));
        final f = _charge / (d * d);
        final ux = dx / d;
        final uy = dy / d;
        fx[i] += ux * f;
        fy[i] += uy * f;
        fx[j] -= ux * f;
        fy[j] -= uy * f;
      }
    }

    // Spring attraction along edges
    for (final e in _edges) {
      final a = _nodes[e.from];
      final b = _nodes[e.to];
      final dx = b.x - a.x;
      final dy = b.y - a.y;
      final d = math.max(1.0, math.sqrt(dx * dx + dy * dy));
      final f = _spring * (d - e.restLength);
      final ux = dx / d;
      final uy = dy / d;
      fx[e.from] += ux * f;
      fy[e.from] += uy * f;
      fx[e.to] -= ux * f;
      fy[e.to] -= uy * f;
    }

    for (int i = 0; i < _nodes.length; i++) {
      final n = _nodes[i];
      if (_dragIndex == i) {
        n.vx = 0;
        n.vy = 0;
        continue;
      }
      n.vx = ((n.vx + fx[i]) * 0.85).clamp(-12.0, 12.0);
      n.vy = ((n.vy + fy[i]) * 0.85).clamp(-12.0, 12.0);
      n.x += n.vx;
      n.y += n.vy;

      final double padX = n.radius + 44.0;
      final double padY = n.radius + 44.0;
      n.x = n.x.clamp(padX, _logicalW - padX);
      n.y = n.y.clamp(padY, _logicalH - padY);
    }

    if (mounted) setState(() {});
  }

  Offset _toLogical(Offset local) {
    final sx = _logicalW / math.max(1.0, _viewSize.width);
    final sy = _logicalH / math.max(1.0, _viewSize.height);
    return Offset(local.dx * sx, local.dy * sy);
  }

  int? _hitTestNode(Offset logicalPos) {
    for (int i = 0; i < _nodes.length; i++) {
      final n = _nodes[i];
      final dx = n.x - logicalPos.dx;
      final dy = n.y - logicalPos.dy;
      if (math.sqrt(dx * dx + dy * dy) <= n.radius + 14.0) {
        return i;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final graphBg = isDark ? const Color(0xFF141518) : const Color(0xFFFAFAF7);
    final hubFill = isDark ? const Color(0xFFFAFAFA) : const Color(0xFF0B0B0C);
    final hubText = isDark ? const Color(0xFF0B0B0C) : Colors.white;
    final nodeFill = isDark ? const Color(0xFF1E2026) : Colors.white;
    final nodeStroke = isDark ? const Color(0xFF343741) : const Color(0xFFDADDE0);
    final nodeLabel = isDark ? const Color(0xFFF4F4F5) : const Color(0xFF0B0B0C);
    final edgeColor = isDark ? const Color(0xFF2E313A) : const Color(0xFFD7DADE);
    final edgeLabel = isDark ? const Color(0xFF9CA3AF) : const Color(0xFF7B8188);
    final cardBg = isDark ? const Color(0xFF1F2128) : Colors.white;
    final cardTitle = isDark ? const Color(0xFFFAFAFA) : const Color(0xFF0B0B0C);
    final cardText = isDark ? const Color(0xFFA1A1AA) : const Color(0xFF55606B);

    return LayoutBuilder(
      builder: (context, constraints) {
        _viewSize = Size(constraints.maxWidth, constraints.maxHeight);
        final sx = _viewSize.width / _logicalW;
        final sy = _viewSize.height / _logicalH;
        final hp = _hoverIndex != null && _hoverIndex! < _nodes.length ? _nodes[_hoverIndex!] : null;

        return ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: MouseRegion(
            cursor: _dragIndex != null
                ? SystemMouseCursors.grabbing
                : (_hoverIndex != null ? SystemMouseCursors.grab : SystemMouseCursors.basic),
            onHover: (ev) {
              if (_dragIndex != null) return;
              final hit = _hitTestNode(_toLogical(ev.localPosition));
              if (hit != _hoverIndex) {
                setState(() => _hoverIndex = hit);
              }
            },
            onExit: (_) {
              if (_dragIndex == null && _hoverIndex != null) {
                setState(() => _hoverIndex = null);
              }
            },
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (d) {
                final hit = _hitTestNode(_toLogical(d.localPosition));
                setState(() => _hoverIndex = hit);
              },
              onPanStart: (d) {
                final hit = _hitTestNode(_toLogical(d.localPosition));
                if (hit != null) {
                  setState(() {
                    _dragIndex = hit;
                    _hoverIndex = hit;
                  });
                }
              },
              onPanUpdate: (d) {
                if (_dragIndex == null) return;
                final p = _toLogical(d.localPosition);
                final n = _nodes[_dragIndex!];
                final double pad = n.radius + 40.0;
                n.x = p.dx.clamp(pad, _logicalW - pad);
                n.y = p.dy.clamp(pad, _logicalH - pad);
                setState(() {});
              },
              onPanEnd: (_) => setState(() => _dragIndex = null),
              onPanCancel: () => setState(() => _dragIndex = null),
              child: Container(
                color: graphBg,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: CustomPaint(
                        painter: _ContextGraphPainter(
                          nodes: _nodes,
                          edges: _edges,
                          hoverIndex: _hoverIndex,
                          logicalW: _logicalW,
                          logicalH: _logicalH,
                          graphBg: graphBg,
                          hubFill: hubFill,
                          hubText: hubText,
                          nodeFill: nodeFill,
                          nodeStroke: nodeStroke,
                          nodeLabel: nodeLabel,
                          edgeColor: edgeColor,
                          edgeLabel: edgeLabel,
                        ),
                      ),
                    ),
                    if (hp != null)
                      Builder(
                        builder: (context) {
                          final double cardW = math.min(200.0, _viewSize.width - 24.0);
                          final bool flipLeft = hp.x > _logicalW * 0.56;
                          final double anchorX = hp.x * sx;
                          final double anchorY = (hp.y * sy).clamp(36.0, _viewSize.height - 52.0);
                          final double rPx = hp.radius * math.min(sx, sy);
                          final double leftPos = flipLeft
                              ? (anchorX - rPx - 10 - cardW).clamp(8.0, _viewSize.width - cardW - 8)
                              : (anchorX + rPx + 10).clamp(8.0, _viewSize.width - cardW - 8);

                          return Positioned(
                            left: leftPos,
                            top: (anchorY - 34).clamp(8.0, _viewSize.height - 76.0),
                            width: cardW,
                            child: IgnorePointer(
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                decoration: BoxDecoration(
                                  color: cardBg,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: nodeStroke),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.14),
                                      blurRadius: 20,
                                      offset: const Offset(0, 6),
                                    ),
                                  ],
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      hp.label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: cardTitle,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      hp.description,
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 11.5,
                                        height: 1.35,
                                        color: cardText,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ContextGraphPainter extends CustomPainter {
  final List<_ContextNode> nodes;
  final List<_ContextEdge> edges;
  final int? hoverIndex;
  final double logicalW;
  final double logicalH;
  final Color graphBg;
  final Color hubFill;
  final Color hubText;
  final Color nodeFill;
  final Color nodeStroke;
  final Color nodeLabel;
  final Color edgeColor;
  final Color edgeLabel;

  const _ContextGraphPainter({
    required this.nodes,
    required this.edges,
    required this.hoverIndex,
    required this.logicalW,
    required this.logicalH,
    required this.graphBg,
    required this.hubFill,
    required this.hubText,
    required this.nodeFill,
    required this.nodeStroke,
    required this.nodeLabel,
    required this.edgeColor,
    required this.edgeLabel,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / logicalW;
    final sy = size.height / logicalH;
    final scaleR = math.min(sx, sy);

    final edgePaint = Paint()
      ..color = edgeColor
      ..strokeWidth = 1.0;

    // 1. Draw edges + midpoint count labels with background halo
    for (final e in edges) {
      final a = nodes[e.from];
      final b = nodes[e.to];
      final p1 = Offset(a.x * sx, a.y * sy);
      final p2 = Offset(b.x * sx, b.y * sy);
      final isHighlighted = hoverIndex == e.from || hoverIndex == e.to;
      edgePaint.color = isHighlighted ? hubFill.withValues(alpha: 0.45) : edgeColor;
      edgePaint.strokeWidth = isHighlighted ? 1.5 : 1.0;
      canvas.drawLine(p1, p2, edgePaint);

      final mid = Offset((p1.dx + p2.dx) / 2, (p1.dy + p2.dy) / 2);
      _drawTextWithHalo(
        canvas,
        e.label,
        mid,
        color: edgeLabel,
        fontSize: 9.5,
        fontWeight: FontWeight.w600,
        haloColor: graphBg,
      );
    }

    // 2. Draw nodes & labels
    for (int i = 0; i < nodes.length; i++) {
      final n = nodes[i];
      final center = Offset(n.x * sx, n.y * sy);
      final r = (n.radius * scaleR).clamp(8.0, 26.0);
      final isHovered = hoverIndex == i;

      canvas.drawCircle(
        center,
        r,
        Paint()..color = n.isHub ? hubFill : nodeFill,
      );
      canvas.drawCircle(
        center,
        r,
        Paint()
          ..color = isHovered ? hubFill : (n.isHub ? hubFill : nodeStroke)
          ..style = PaintingStyle.stroke
          ..strokeWidth = isHovered ? 2.2 : 1.4,
      );

      if (n.isHub) {
        _drawCenteredText(
          canvas,
          n.label,
          center,
          color: hubText,
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
        );
      } else {
        final String display = n.label.length > 13 ? '${n.label.substring(0, 11)}…' : n.label;
        _drawTextWithHalo(
          canvas,
          display,
          Offset(center.dx, center.dy - r - 8.5),
          color: nodeLabel,
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          haloColor: graphBg,
        );
      }
    }
  }

  void _drawCenteredText(
    Canvas canvas,
    String text,
    Offset center, {
    required Color color,
    required double fontSize,
    required FontWeight fontWeight,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(color: color, fontSize: fontSize, fontWeight: fontWeight),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(center.dx - tp.width / 2, center.dy - tp.height / 2));
  }

  void _drawTextWithHalo(
    Canvas canvas,
    String text,
    Offset center, {
    required Color color,
    required double fontSize,
    required FontWeight fontWeight,
    required Color haloColor,
  }) {
    final haloPainter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontSize: fontSize,
          fontWeight: fontWeight,
          foreground: Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 4.0
            ..strokeJoin = StrokeJoin.round
            ..color = haloColor,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final pos = Offset(center.dx - haloPainter.width / 2, center.dy - haloPainter.height / 2);
    haloPainter.paint(canvas, pos);

    final fgPainter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(color: color, fontSize: fontSize, fontWeight: fontWeight),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    fgPainter.paint(canvas, pos);
  }

  @override
  bool shouldRepaint(covariant _ContextGraphPainter oldDelegate) => true;
}

class _DonutPalette {
  final Color start;
  final Color end;
  const _DonutPalette(this.start, this.end);
}

class _DonutSegmentSpec {
  final int originalIndex;
  final String label;
  final int value;
  final double percentage;
  final double startAngleRad;
  final double sweepAngleRad;
  final _DonutPalette palette;

  const _DonutSegmentSpec({
    required this.originalIndex,
    required this.label,
    required this.value,
    required this.percentage,
    required this.startAngleRad,
    required this.sweepAngleRad,
    required this.palette,
  });
}

/// Interactive gradient donut chart inspired by Framer's `InteractiveInsightDonut`
/// (`https://framer.com/m/InteractiveInsightDonut-1-Q6YAFK.js`).
class GuestsByPurposeInsightDonut extends StatefulWidget {
  final List<Map<String, dynamic>> purposes;
  final int reloadTrigger;

  const GuestsByPurposeInsightDonut({
    super.key,
    required this.purposes,
    this.reloadTrigger = 0,
  });

  @override
  State<GuestsByPurposeInsightDonut> createState() => _GuestsByPurposeInsightDonutState();
}

class _GuestsByPurposeInsightDonutState extends State<GuestsByPurposeInsightDonut>
    with SingleTickerProviderStateMixin {
  late final AnimationController _introController;
  final Set<int> _hiddenIndices = {};
  int? _hoveredOriginalIndex;

  static const List<_DonutPalette> _palettes = [
    _DonutPalette(Color(0xFF3B82F6), Color(0xFF6366F1)),
    _DonutPalette(Color(0xFF22C55E), Color(0xFF4ADE80)),
    _DonutPalette(Color(0xFF8B5CF6), Color(0xFF7C3AED)),
    _DonutPalette(Color(0xFFEC4899), Color(0xFFF43F5E)),
    _DonutPalette(Color(0xFFF59E0B), Color(0xFFF97316)),
    _DonutPalette(Color(0xFF0EA5E9), Color(0xFF06B6D4)),
    _DonutPalette(Color(0xFF10B981), Color(0xFF059669)),
  ];

  @override
  void initState() {
    super.initState();
    _introController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    )..forward();
  }

  @override
  void didUpdateWidget(covariant GuestsByPurposeInsightDonut oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.purposes != widget.purposes || oldWidget.reloadTrigger != widget.reloadTrigger) {
      _hiddenIndices.clear();
      _hoveredOriginalIndex = null;
      _introController.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _introController.dispose();
    super.dispose();
  }

  List<_DonutSegmentSpec> _buildSegments() {
    final visible = <MapEntry<int, Map<String, dynamic>>>[];
    for (int i = 0; i < widget.purposes.length; i++) {
      final count = ((widget.purposes[i]['count'] ?? 0) as num).toInt();
      if (!_hiddenIndices.contains(i) && count > 0) {
        visible.add(MapEntry(i, widget.purposes[i]));
      }
    }

    final int total = visible.fold<int>(0, (s, e) => s + ((e.value['count'] ?? 0) as num).toInt());
    if (total == 0) return [];

    final double gapRad = visible.length > 1
        ? math.min(2.6 * math.pi / 180.0, (2 * math.pi * 0.14) / visible.length)
        : 0.0;
    final double totalGap = gapRad * visible.length;
    final double availableSweep = (2 * math.pi) - totalGap;

    double current = -math.pi / 2;
    final specs = <_DonutSegmentSpec>[];
    for (final entry in visible) {
      final int origIdx = entry.key;
      final String label = entry.value['purpose']?.toString() ?? 'Purpose';
      final int val = ((entry.value['count'] ?? 0) as num).toInt();
      final double pct = (val / total) * 100.0;
      final double sweep = (val / total) * availableSweep;

      specs.add(
        _DonutSegmentSpec(
          originalIndex: origIdx,
          label: label,
          value: val,
          percentage: pct,
          startAngleRad: current,
          sweepAngleRad: sweep,
          palette: _palettes[origIdx % _palettes.length],
        ),
      );
      current += sweep + (visible.length > 1 ? gapRad : 0.0);
    }
    return specs;
  }

  void _toggleHidden(int index) {
    setState(() {
      if (_hiddenIndices.contains(index)) {
        _hiddenIndices.remove(index);
      } else {
        _hiddenIndices.add(index);
        if (_hoveredOriginalIndex == index) {
          _hoveredOriginalIndex = null;
        }
      }
    });
  }

  int? _hitTestArc(Offset localPos, Size donutSize, List<_DonutSegmentSpec> segments) {
    final center = Offset(donutSize.width / 2, donutSize.height / 2);
    final dx = localPos.dx - center.dx;
    final dy = localPos.dy - center.dy;
    final dist = math.sqrt(dx * dx + dy * dy);
    final outerR = math.min(donutSize.width, donutSize.height) / 2 - 4;
    final innerR = outerR - 34;
    if (dist < innerR - 8 || dist > outerR + 8) return null;

    double angle = math.atan2(dy, dx);
    if (angle < -math.pi / 2) {
      angle += 2 * math.pi;
    }
    for (final s in segments) {
      final start = s.startAngleRad;
      final end = s.startAngleRad + s.sweepAngleRad;
      if (angle >= start && angle <= end) {
        return s.originalIndex;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surfaceBg = isDark ? const Color(0xFF141518) : const Color(0xFFFAFAF7);
    final cardTileBg = isDark ? Colors.white.withValues(alpha: 0.05) : Colors.black.withValues(alpha: 0.035);
    final cardTileBorder = isDark ? Colors.white.withValues(alpha: 0.10) : Colors.black.withValues(alpha: 0.08);
    final textPrimary = isDark ? Colors.white : const Color(0xFF0B0B0C);
    final textSubtle = isDark ? Colors.white.withValues(alpha: 0.62) : Colors.black.withValues(alpha: 0.58);

    final segments = _buildSegments();
    final int visibleTotal = segments.fold<int>(0, (s, e) => s + e.value);
    _DonutSegmentSpec? activeSeg;
    if (_hoveredOriginalIndex != null) {
      for (final s in segments) {
        if (s.originalIndex == _hoveredOriginalIndex) {
          activeSeg = s;
          break;
        }
      }
    }

    return Container(
      decoration: BoxDecoration(
        color: surfaceBg,
        borderRadius: BorderRadius.circular(16),
      ),
      padding: const EdgeInsets.all(12),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final double donutDim = math.min(182.0, math.min(constraints.maxHeight, constraints.maxWidth * 0.44));
          final Size donutSize = Size(donutDim, donutDim);

          return Row(
            children: [
              // Interactive Donut Canvas with Dynamic Center Summary
              SizedBox(
                width: donutDim + 12,
                child: Center(
                  child: SizedBox(
                    width: donutDim,
                    height: donutDim,
                    child: MouseRegion(
                      cursor: _hoveredOriginalIndex != null ? SystemMouseCursors.click : SystemMouseCursors.basic,
                      onHover: (ev) {
                        final hit = _hitTestArc(ev.localPosition, donutSize, segments);
                        if (hit != _hoveredOriginalIndex) {
                          setState(() => _hoveredOriginalIndex = hit);
                        }
                      },
                      onExit: (_) {
                        if (_hoveredOriginalIndex != null) {
                          setState(() => _hoveredOriginalIndex = null);
                        }
                      },
                      child: GestureDetector(
                        onTapDown: (d) {
                          final hit = _hitTestArc(d.localPosition, donutSize, segments);
                          setState(() {
                            _hoveredOriginalIndex = (_hoveredOriginalIndex == hit) ? null : hit;
                          });
                        },
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            if (isDark)
                              Container(
                                width: donutDim * 0.9,
                                height: donutDim * 0.9,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: RadialGradient(
                                    colors: [
                                      const Color(0xFF6366F1).withValues(alpha: 0.14),
                                      Colors.transparent,
                                    ],
                                  ),
                                ),
                              ),
                            Positioned.fill(
                              child: AnimatedBuilder(
                                animation: _introController,
                                builder: (context, _) {
                                  return CustomPaint(
                                    painter: _InsightDonutPainter(
                                      segments: segments,
                                      reveal: Curves.easeOutCubic.transform(_introController.value),
                                      activeOriginalIndex: _hoveredOriginalIndex,
                                      trackColor: isDark ? Colors.white.withValues(alpha: 0.06) : Colors.black.withValues(alpha: 0.05),
                                    ),
                                  );
                                },
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 24),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    activeSeg != null ? activeSeg.label : 'Total Visits',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w600,
                                      color: textSubtle,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${activeSeg != null ? activeSeg.value : visibleTotal}',
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 22,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -0.6,
                                      color: textPrimary,
                                    ),
                                  ),
                                  if (activeSeg != null)
                                    Text(
                                      '${activeSeg.percentage.toStringAsFixed(1)}%',
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: activeSeg.palette.start,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),

              // Interactive Toggle Legend Cards
              Expanded(
                child: ListView.separated(
                  physics: const BouncingScrollPhysics(),
                  itemCount: widget.purposes.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 6),
                  itemBuilder: (context, i) {
                    final item = widget.purposes[i];
                    final String purpose = item['purpose']?.toString() ?? 'Purpose';
                    final int count = ((item['count'] ?? 0) as num).toInt();
                    final bool isHidden = _hiddenIndices.contains(i);
                    final double pct = (!isHidden && visibleTotal > 0) ? (count / visibleTotal) * 100 : 0.0;
                    final pal = _palettes[i % _palettes.length];
                    final bool isHighlighted = _hoveredOriginalIndex == i && !isHidden;

                    return MouseRegion(
                      cursor: SystemMouseCursors.click,
                      onEnter: (_) {
                        if (!isHidden) setState(() => _hoveredOriginalIndex = i);
                      },
                      onExit: (_) {
                        if (_hoveredOriginalIndex == i) setState(() => _hoveredOriginalIndex = null);
                      },
                      child: GestureDetector(
                        onTap: () => _toggleHidden(i),
                        child: AnimatedOpacity(
                          duration: const Duration(milliseconds: 220),
                          opacity: isHidden ? 0.38 : 1.0,
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                            decoration: BoxDecoration(
                              color: isHighlighted ? pal.start.withValues(alpha: 0.14) : cardTileBg,
                              borderRadius: BorderRadius.circular(11),
                              border: Border.all(
                                color: isHighlighted ? pal.start : cardTileBorder,
                                width: isHighlighted ? 1.4 : 1.0,
                              ),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 10,
                                  height: 10,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    gradient: LinearGradient(
                                      colors: [pal.start, pal.end],
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    purpose,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      decoration: isHidden ? TextDecoration.lineThrough : null,
                                      color: textPrimary,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  '$count',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                    color: textPrimary,
                                  ),
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  '${pct.toStringAsFixed(0)}%',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                    color: textSubtle,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _InsightDonutPainter extends CustomPainter {
  final List<_DonutSegmentSpec> segments;
  final double reveal;
  final int? activeOriginalIndex;
  final Color trackColor;

  const _InsightDonutPainter({
    required this.segments,
    required this.reveal,
    required this.activeOriginalIndex,
    required this.trackColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    const double strokeW = 24.0;
    final radius = (math.min(size.width, size.height) / 2) - (strokeW / 2) - 4;
    if (radius <= 0) return;

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = trackColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeW,
    );

    if (segments.isEmpty) return;

    final rect = Rect.fromCircle(center: center, radius: radius);
    for (final s in segments) {
      final sweep = s.sweepAngleRad * reveal;
      if (sweep <= 0.0001) continue;

      final bool isActive = activeOriginalIndex == s.originalIndex;
      final bool isDimmed = activeOriginalIndex != null && !isActive;

      final midAngle = s.startAngleRad + sweep / 2;
      final gradStart = Offset(
        center.dx + radius * math.cos(s.startAngleRad),
        center.dy + radius * math.sin(s.startAngleRad),
      );
      final gradEnd = Offset(
        center.dx + radius * math.cos(s.startAngleRad + sweep),
        center.dy + radius * math.sin(s.startAngleRad + sweep),
      );

      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.butt
        ..strokeWidth = isActive ? strokeW + 5.0 : strokeW
        ..shader = LinearGradient(
          colors: [
            s.palette.start.withValues(alpha: isDimmed ? 0.42 : 1.0),
            s.palette.end.withValues(alpha: isDimmed ? 0.42 : 1.0),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ).createShader(Rect.fromPoints(gradStart, gradEnd));

      if (isActive) {
        final glowOffset = Offset(math.cos(midAngle) * 2.5, math.sin(midAngle) * 2.5);
        canvas.save();
        canvas.translate(glowOffset.dx, glowOffset.dy);
        canvas.drawArc(rect, s.startAngleRad, sweep, false, paint);
        canvas.restore();
      } else {
        canvas.drawArc(rect, s.startAngleRad, sweep, false, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _InsightDonutPainter oldDelegate) {
    return oldDelegate.segments != segments ||
        oldDelegate.reveal != reveal ||
        oldDelegate.activeOriginalIndex != activeOriginalIndex ||
        oldDelegate.trackColor != trackColor;
  }
}

class _WheelSegmentItem {
  final String id;
  final String shortName;
  final String fullName;
  final double rawValue;
  final String shortValueText;
  final String fullValueText;
  final double ratio;

  const _WheelSegmentItem({
    required this.id,
    required this.shortName,
    required this.fullName,
    required this.rawValue,
    required this.shortValueText,
    required this.fullValueText,
    required this.ratio,
  });
}

/// Interactive radial sector wheel modeled after `emotion-wheel-v2.tsx` (`EmotionWheel`),
/// featuring obsidian recessed tracks, rim-lit cobalt/cyan radial glow wedges, depth blur on
/// non-focused wedges, spring morphing on hover/tap, and a glowing center readout pill.
class AdminEmotionWheelCard extends StatefulWidget {
  final String title;
  final List<Map<String, dynamic>> data;
  final bool isDonation;
  final Color accentColor;
  final int reloadTrigger;

  const AdminEmotionWheelCard({
    super.key,
    required this.title,
    required this.data,
    required this.isDonation,
    required this.accentColor,
    this.reloadTrigger = 0,
  });

  @override
  State<AdminEmotionWheelCard> createState() => _AdminEmotionWheelCardState();
}

class _AdminEmotionWheelCardState extends State<AdminEmotionWheelCard>
    with TickerProviderStateMixin {
  late final AnimationController _introController;
  late final AnimationController _focusController;
  String? _hoveredId;
  String? _selectedId;
  double _wheelSize = 310;

  @override
  void initState() {
    super.initState();
    _introController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 850),
    )..forward();
    _focusController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
      reverseDuration: const Duration(milliseconds: 220),
    );
  }

  @override
  void didUpdateWidget(covariant AdminEmotionWheelCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.data != widget.data ||
        oldWidget.isDonation != widget.isDonation ||
        oldWidget.reloadTrigger != widget.reloadTrigger) {
      _hoveredId = null;
      _selectedId = null;
      _introController.forward(from: 0);
      _focusController.reverse();
    }
  }

  @override
  void dispose() {
    _introController.dispose();
    _focusController.dispose();
    super.dispose();
  }

  List<_WheelSegmentItem> _buildSegments() {
    final sorted = List<Map<String, dynamic>>.from(widget.data)
      ..sort((a, b) {
        final double va = widget.isDonation
            ? ((a['totalDonations'] ?? 0) as num).toDouble()
            : ((a['totalEntries'] ?? 0) as num).toDouble();
        final double vb = widget.isDonation
            ? ((b['totalDonations'] ?? 0) as num).toDouble()
            : ((b['totalEntries'] ?? 0) as num).toDouble();
        return vb.compareTo(va);
      });

    final top = sorted.take(8).toList();
    double maxVal = 0;
    for (final d in top) {
      final double val = widget.isDonation
          ? ((d['totalDonations'] ?? 0) as num).toDouble()
          : ((d['totalEntries'] ?? 0) as num).toDouble();
      if (val > maxVal) maxVal = val;
    }
    if (maxVal <= 0) maxVal = 1.0;

    return List.generate(top.length, (i) {
      final item = top[i];
      final fullName = (item['name']?.toString() ?? 'Admin').trim();
      final parts = fullName.split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
      String shortName = parts.isNotEmpty
          ? (parts.length > 1 ? '${parts[0]} ${parts[1][0]}.' : parts[0])
          : 'Admin';
      if (shortName.length > 11) shortName = '${shortName.substring(0, 9)}…';

      final double val = widget.isDonation
          ? ((item['totalDonations'] ?? 0) as num).toDouble()
          : ((item['totalEntries'] ?? 0) as num).toDouble();

      String shortValueText;
      String fullValueText;
      if (widget.isDonation) {
        fullValueText = AppUtils.formatCurrency(val);
        if (val >= 100000) {
          shortValueText = '₹${(val / 100000).toStringAsFixed(1)}L';
        } else if (val >= 1000) {
          shortValueText = '₹${(val / 1000).toStringAsFixed(0)}k';
        } else {
          shortValueText = '₹${val.toInt()}';
        }
      } else {
        shortValueText = '${val.toInt()}';
        fullValueText = '${val.toInt()} guests';
      }

      final double ratio = maxVal > 0 ? (val / maxVal).clamp(0.0, 1.0) : 0.0;
      return _WheelSegmentItem(
        id: 'seg_${i}_$fullName',
        shortName: shortName,
        fullName: fullName,
        rawValue: val,
        shortValueText: shortValueText,
        fullValueText: fullValueText,
        ratio: ratio,
      );
    });
  }

  String? _hitTestWedge(Offset localPos, double size, List<_WheelSegmentItem> segments) {
    if (segments.isEmpty) return null;
    final scale = size / 360.0;
    final cx = size / 2;
    final cy = size / 2;
    final dx = localPos.dx - cx;
    final dy = localPos.dy - cy;
    final dist = math.sqrt(dx * dx + dy * dy) / scale;
    if (dist < 22.0 || dist > 168.0) return null;

    double deg = (math.atan2(dy, dx) * 180.0 / math.pi) + 90.0;
    if (deg < 0) deg += 360.0;
    if (deg >= 360.0) deg -= 360.0;

    final step = 360.0 / segments.length;
    final idx = (deg ~/ step).clamp(0, segments.length - 1);
    return segments[idx].id;
  }

  void _updateHover(String? id) {
    if (_hoveredId == id) return;
    setState(() => _hoveredId = id);
    if ((_hoveredId ?? _selectedId) != null) {
      _focusController.forward();
    } else {
      _focusController.reverse();
    }
  }

  void _toggleSelect(String? id) {
    setState(() {
      if (id == null) {
        _selectedId = null;
      } else {
        _selectedId = (_selectedId == id) ? null : id;
      }
    });
    if ((_hoveredId ?? _selectedId) != null) {
      _focusController.forward();
    } else {
      _focusController.reverse();
    }
  }

  @override
  Widget build(BuildContext context) {
    final segments = _buildSegments();
    final String? focusedId = _hoveredId ?? _selectedId;
    _WheelSegmentItem? focusedSeg;
    if (focusedId != null) {
      for (final s in segments) {
        if (s.id == focusedId) {
          focusedSeg = s;
          break;
        }
      }
    }

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFF020612),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFF0D245C), width: 1.2),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF2667FF).withValues(alpha: 0.14),
            blurRadius: 22,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: const Color(0xFF2667FF).withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFF467DFF).withValues(alpha: 0.35)),
                ),
                child: Icon(
                  widget.isDonation ? Icons.monetization_on_outlined : Icons.radar_rounded,
                  color: const Color(0xFFC2FFFF),
                  size: 16,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  widget.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.plusJakartaSans(
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFFF4F8FF),
                    fontSize: 14,
                  ),
                ),
              ),
              if (focusedSeg != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFF071436),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: const Color(0xFF467DFF).withValues(alpha: 0.55)),
                  ),
                  child: Text(
                    '${focusedSeg.fullName}: ${focusedSeg.fullValueText}',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFFC2FFFF),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Center(
            child: LayoutBuilder(
              builder: (context, constraints) {
                _wheelSize = math.min(312.0, constraints.maxWidth).clamp(220.0, 312.0);
                return SizedBox(
                  width: _wheelSize,
                  height: _wheelSize,
                  child: MouseRegion(
                    cursor: _hoveredId != null ? SystemMouseCursors.click : SystemMouseCursors.basic,
                    onHover: (ev) => _updateHover(_hitTestWedge(ev.localPosition, _wheelSize, segments)),
                    onExit: (_) => _updateHover(null),
                    child: GestureDetector(
                      onTapDown: (d) => _toggleSelect(_hitTestWedge(d.localPosition, _wheelSize, segments)),
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Positioned.fill(
                            child: AnimatedBuilder(
                              animation: Listenable.merge([_introController, _focusController]),
                              builder: (context, _) {
                                return CustomPaint(
                                  painter: _EmotionWheelPainter(
                                    segments: segments,
                                    focusedId: focusedId,
                                    reveal: Curves.easeOutBack.transform(_introController.value.clamp(0.0, 1.0)).clamp(0.0, 1.05),
                                    focusT: Curves.easeOutCubic.transform(_focusController.value),
                                  ),
                                );
                              },
                            ),
                          ),
                          // Morphing center readout pill from emotion-wheel-v2.tsx
                          AnimatedSwitcher(
                            duration: const Duration(milliseconds: 200),
                            transitionBuilder: (child, anim) => FadeTransition(
                              opacity: anim,
                              child: ScaleTransition(scale: Tween<double>(begin: 0.78, end: 1.0).animate(anim), child: child),
                            ),
                            child: focusedSeg != null
                                ? Container(
                                    key: ValueKey(focusedSeg.id),
                                    width: 44,
                                    height: 44,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF020612).withValues(alpha: 0.96),
                                      shape: BoxShape.circle,
                                      border: Border.all(color: const Color(0xFF467DFF).withValues(alpha: 0.55), width: 1.1),
                                      boxShadow: [
                                        BoxShadow(
                                          color: const Color(0xFF2667FF).withValues(alpha: 0.45),
                                          blurRadius: 16,
                                        ),
                                        BoxShadow(
                                          color: const Color(0xFFC2FFFF).withValues(alpha: 0.45),
                                          blurRadius: 4,
                                          spreadRadius: -1,
                                        ),
                                      ],
                                    ),
                                    child: Text(
                                      focusedSeg.shortValueText,
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                        color: const Color(0xFFF4F8FF),
                                      ),
                                    ),
                                  )
                                : const SizedBox.shrink(),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _EmotionWheelPainter extends CustomPainter {
  final List<_WheelSegmentItem> segments;
  final String? focusedId;
  final double reveal;
  final double focusT;

  const _EmotionWheelPainter({
    required this.segments,
    required this.focusedId,
    required this.reveal,
    required this.focusT,
  });

  static const double _viewBox = 360.0;
  static const double _center = _viewBox / 2.0;
  static const double _innerRadius = 22.0;
  static const double _outerRadius = 162.0;
  static const double _maxFillRadius = 148.0;
  static const double _wedgeGap = 2.2;
  static const double _labelRadius = 120.0;

  Path _createRoundedSectorPath({
    required double cx,
    required double cy,
    required double rIn,
    required double rOut,
    required double startDeg,
    required double endDeg,
    required double halfGap,
    required double crIn,
    required double crOut,
  }) {
    final safeROut = math.max(rIn + 2.0, rOut);
    final a1 = (startDeg - 90.0) * math.pi / 180.0;
    final a2 = (endDeg - 90.0) * math.pi / 180.0;
    final span = a2 - a1;

    Offset pointAt(double r, double angle) =>
        Offset(cx + r * math.cos(angle), cy + r * math.sin(angle));

    double effectiveCrOut = math.min(crOut, math.min((safeROut - rIn) * 0.45, safeROut * span * 0.38));
    double effectiveCrIn = math.min(crIn, math.min((safeROut - rIn) * 0.45, rIn * span * 0.35));

    double rCo = safeROut - effectiveCrOut;
    double offCo = math.asin(((halfGap + effectiveCrOut) / math.max(rCo, 1e-3)).clamp(-0.99, 0.99));
    if (offCo * 2 >= span) {
      effectiveCrOut = math.max(0.5, (safeROut * math.sin(span / 2) - halfGap) / (1 + math.sin(span / 2)));
      rCo = safeROut - effectiveCrOut;
      offCo = math.asin(((halfGap + effectiveCrOut) / math.max(rCo, 1e-3)).clamp(-0.99, 0.99));
    }

    double rCi = rIn + effectiveCrIn;
    double offCi = math.asin(((halfGap + effectiveCrIn) / math.max(rCi, 1e-3)).clamp(-0.99, 0.99));
    if (offCi * 2 >= span) {
      effectiveCrIn = math.max(0.5, (rIn * math.sin(span / 2) - halfGap) / (1 - math.sin(span / 2)));
      rCi = rIn + effectiveCrIn;
      offCi = math.asin(((halfGap + effectiveCrIn) / math.max(rCi, 1e-3)).clamp(-0.99, 0.99));
    }

    final angCo1 = a1 + offCo;
    final angCo2 = a2 - offCo;
    final angCi1 = a1 + offCi;
    final angCi2 = a2 - offCi;

    final pOutStart = pointAt(safeROut, angCo1);
    final pOutEnd = pointAt(safeROut, angCo2);

    final cO2 = pointAt(rCo, angCo2);
    final pRad2Top = Offset(cO2.dx + effectiveCrOut * -math.sin(a2), cO2.dy + effectiveCrOut * math.cos(a2));

    final cI2 = pointAt(rCi, angCi2);
    final pRad2Bot = Offset(cI2.dx + effectiveCrIn * -math.sin(a2), cI2.dy + effectiveCrIn * math.cos(a2));

    final pInEnd = pointAt(rIn, angCi2);
    final pInStart = pointAt(rIn, angCi1);

    final cI1 = pointAt(rCi, angCi1);
    final pRad1Bot = Offset(cI1.dx + effectiveCrIn * math.sin(a1), cI1.dy - effectiveCrIn * math.cos(a1));

    final cO1 = pointAt(rCo, angCo1);
    final pRad1Top = Offset(cO1.dx + effectiveCrOut * math.sin(a1), cO1.dy - effectiveCrOut * math.cos(a1));

    return Path()
      ..moveTo(pRad1Top.dx, pRad1Top.dy)
      ..arcToPoint(pOutStart, radius: Radius.circular(effectiveCrOut), clockwise: true)
      ..arcToPoint(pOutEnd, radius: Radius.circular(safeROut), largeArc: (angCo2 - angCo1) > math.pi, clockwise: true)
      ..arcToPoint(pRad2Top, radius: Radius.circular(effectiveCrOut), clockwise: true)
      ..lineTo(pRad2Bot.dx, pRad2Bot.dy)
      ..arcToPoint(pInEnd, radius: Radius.circular(effectiveCrIn), clockwise: true)
      ..arcToPoint(pInStart, radius: Radius.circular(rIn), largeArc: (angCi2 - angCi1) > math.pi, clockwise: false)
      ..arcToPoint(pRad1Bot, radius: Radius.circular(effectiveCrIn), clockwise: true)
      ..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (segments.isEmpty) return;

    final scale = size.width / _viewBox;
    canvas.save();
    canvas.scale(scale, scale);

    final int count = segments.length;
    final double stepDeg = 360.0 / count;
    const double halfGap = _wedgeGap / 2.0;

    final trackShader = const RadialGradient(
      colors: [
        Color(0xFF020612),
        Color(0xFF03091A),
        Color(0xFF071436),
        Color(0xFF0D245C),
      ],
      stops: [0.0, 0.58, 0.86, 1.0],
    ).createShader(Rect.fromCircle(center: const Offset(_center, _center), radius: _outerRadius));

    for (int i = 0; i < count; i++) {
      final seg = segments[i];
      final double startDeg = i * stepDeg;
      final double endDeg = (i + 1) * stepDeg;
      final double midRad = (startDeg + stepDeg / 2.0 - 90.0) * math.pi / 180.0;
      final double asymRad = (startDeg + stepDeg * 0.64 - 90.0) * math.pi / 180.0;

      final bool isFocused = focusedId == seg.id;
      final bool isDimmed = focusedId != null && !isFocused;

      final double baseFillRadius = _innerRadius + (seg.ratio * reveal) * (_maxFillRadius - _innerRadius);
      final double targetFillRadius = isFocused
          ? math.min(_outerRadius - 3.0, baseFillRadius + 6.0 * focusT)
          : baseFillRadius;
      final double targetOuterRadius = isFocused ? _outerRadius + 5.0 * focusT : _outerRadius;

      final outerPath = _createRoundedSectorPath(
        cx: _center,
        cy: _center,
        rIn: _innerRadius,
        rOut: targetOuterRadius,
        startDeg: startDeg,
        endDeg: endDeg,
        halfGap: halfGap,
        crIn: 7.0,
        crOut: 14.0,
      );

      final fillPath = _createRoundedSectorPath(
        cx: _center,
        cy: _center,
        rIn: _innerRadius,
        rOut: math.max(_innerRadius + 6.0, targetFillRadius),
        startDeg: startDeg,
        endDeg: endDeg,
        halfGap: halfGap,
        crIn: 7.0,
        crOut: 12.0,
      );

      // Apply depth-of-field blur & dim on non-active wedges when focused
      if (isDimmed && focusT > 0.01) {
        canvas.saveLayer(
          const Rect.fromLTWH(0, 0, _viewBox, _viewBox),
          Paint()
            ..color = Colors.white.withValues(alpha: 1.0 - 0.58 * focusT)
            ..imageFilter = ui.ImageFilter.blur(sigmaX: 1.5 * focusT, sigmaY: 1.5 * focusT),
        );
      }

      // Soft ambient blue halo on hovered/selected wedge
      if (isFocused && focusT > 0.02) {
        canvas.drawPath(
          fillPath,
          Paint()
            ..color = const Color(0xFF2667FF).withValues(alpha: 0.45 * focusT)
            ..maskFilter = const ui.MaskFilter.blur(ui.BlurStyle.normal, 8.0),
        );
      }

      // 1. Recessed #020612 outer track wedge
      canvas.drawPath(outerPath, Paint()..shader = trackShader);
      canvas.drawPath(
        outerPath,
        Paint()
          ..color = isFocused
              ? const Color(0xFFC2FFFF).withValues(alpha: 0.45)
              : const Color(0xFF467DFF).withValues(alpha: 0.24)
          ..style = PaintingStyle.stroke
          ..strokeWidth = isFocused ? 1.25 : 0.9,
      );

      // 2. Clipped inner active wedge with cobalt-cyan glow
      if (seg.ratio > 0.01) {
        canvas.save();
        canvas.clipPath(fillPath);

        final gradStart = Offset(_center + _innerRadius * math.cos(midRad), _center + _innerRadius * math.sin(midRad));
        final gradEnd = Offset(_center + targetFillRadius * math.cos(midRad), _center + targetFillRadius * math.sin(midRad));

        // Base radial gradient (#020612 -> #0d276b -> #2667ff -> #467dff)
        canvas.drawPath(
          fillPath,
          Paint()
            ..shader = ui.Gradient.linear(
              gradStart,
              gradEnd,
              const [
                Color(0xFF020612),
                Color(0xFF040C22),
                Color(0xFF0D276B),
                Color(0xFF2667FF),
                Color(0xFF467DFF),
              ],
              const [0.0, 0.38, 0.68, 0.88, 1.0],
            ),
        );

        // Asymmetrical outer-rim bloom focal glow
        final glowCenter = Offset(
          _center + targetFillRadius * 0.94 * math.cos(asymRad),
          _center + targetFillRadius * 0.94 * math.sin(asymRad),
        );
        final glowRadius = math.max(36.0, (targetFillRadius - _innerRadius) * 0.85);
        canvas.drawPath(
          fillPath,
          Paint()
            ..shader = ui.Gradient.radial(
              glowCenter,
              glowRadius,
              [
                const Color(0xFFC2FFFF).withValues(alpha: 0.34),
                const Color(0xFF467DFF).withValues(alpha: 0.42),
                const Color(0xFF2667FF).withValues(alpha: 0.18),
                const Color(0xFF020612).withValues(alpha: 0.0),
              ],
              const [0.0, 0.36, 0.70, 1.0],
            ),
        );

        // Soft inset rim glow
        canvas.drawPath(
          fillPath,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 10.0
            ..maskFilter = const ui.MaskFilter.blur(ui.BlurStyle.normal, 3.5)
            ..shader = ui.Gradient.linear(
              gradStart,
              gradEnd,
              [
                const Color(0xFF2667FF).withValues(alpha: 0.12),
                const Color(0xFF2667FF).withValues(alpha: 0.48),
                const Color(0xFF467DFF).withValues(alpha: 0.90),
                const Color(0xFFC2FFFF).withValues(alpha: 0.95),
              ],
              const [0.0, 0.55, 0.88, 1.0],
            ),
        );

        // Crisp thin #c2ffff outer-edge highlight stroke
        canvas.drawPath(
          fillPath,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.0
            ..shader = ui.Gradient.linear(
              gradStart,
              gradEnd,
              [
                const Color(0xFF467DFF).withValues(alpha: 0.08),
                const Color(0xFF467DFF).withValues(alpha: 0.32),
                const Color(0xFFC2FFFF).withValues(alpha: 0.78),
                const Color(0xFFC2FFFF),
              ],
              const [0.0, 0.62, 0.90, 1.0],
            ),
        );

        canvas.restore();
      }

      // 3. Upright Value + Short Admin Name at labelRadius
      final double lRadius = isFocused ? _labelRadius + 3.0 * focusT : _labelRadius;
      final Offset labelPos = Offset(
        _center + lRadius * math.cos(midRad),
        _center + lRadius * math.sin(midRad),
      );

      final valPainter = TextPainter(
        text: TextSpan(
          text: seg.shortValueText,
          style: TextStyle(
            color: const Color(0xFFF4F8FF),
            fontSize: isFocused ? 13.5 : 12.5,
            fontWeight: isFocused ? FontWeight.w700 : FontWeight.w600,
            shadows: const [Shadow(color: Color(0xCC020612), blurRadius: 4)],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      valPainter.paint(canvas, Offset(labelPos.dx - valPainter.width / 2, labelPos.dy - valPainter.height));

      final namePainter = TextPainter(
        text: TextSpan(
          text: seg.shortName,
          style: const TextStyle(
            color: Color(0xFFC4D8FF),
            fontSize: 8.8,
            fontWeight: FontWeight.w500,
            shadows: [Shadow(color: Color(0xDD020612), blurRadius: 4)],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      namePainter.paint(canvas, Offset(labelPos.dx - namePainter.width / 2, labelPos.dy + 1));

      if (isDimmed && focusT > 0.01) {
        canvas.restore();
      }
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _EmotionWheelPainter oldDelegate) {
    return oldDelegate.segments != segments ||
        oldDelegate.focusedId != focusedId ||
        oldDelegate.reveal != reveal ||
        oldDelegate.focusT != focusT;
  }
}

/// Interactive layered horizontal funnel chart modeled after `funnel-chart.tsx` (`FunnelChart`),
/// featuring staggered entrance scaling, 3 concentric curved bezier rings per stage,
/// hover/tap focus expansion with non-active dimming, and grouped value/percentage/label badges.
class EventAttendanceFunnelChart extends StatefulWidget {
  final List<Map<String, dynamic>> stages;
  final int reloadTrigger;

  const EventAttendanceFunnelChart({
    super.key,
    required this.stages,
    this.reloadTrigger = 0,
  });

  @override
  State<EventAttendanceFunnelChart> createState() => _EventAttendanceFunnelChartState();
}

class _EventAttendanceFunnelChartState extends State<EventAttendanceFunnelChart>
    with TickerProviderStateMixin {
  late final AnimationController _introController;
  int? _hoveredIndex;

  @override
  void initState() {
    super.initState();
    _introController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 950),
    )..forward();
  }

  @override
  void didUpdateWidget(covariant EventAttendanceFunnelChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.stages != widget.stages || oldWidget.reloadTrigger != widget.reloadTrigger) {
      _hoveredIndex = null;
      _introController.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _introController.dispose();
    super.dispose();
  }

  String _formatCompact(int value) {
    if (value >= 1000000) return '${(value / 1000000).toStringAsFixed(1)}M';
    if (value >= 1000) return '${(value / 1000).toStringAsFixed(1)}k';
    return NumberFormat('#,##0').format(value);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.stages.isEmpty) return const SizedBox.shrink();

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fgColor = isDark ? const Color(0xFFFAFAFA) : const Color(0xFF18181B);
    final bgColor = isDark ? const Color(0xFF18191C) : Colors.white;
    final mutedText = isDark ? const Color(0xFFA1A1AA) : const Color(0xFF71717A);
    final funnelColor = AppColors.accent;
    final bandColor = isDark ? Colors.white.withValues(alpha: 0.03) : const Color(0xFFF4F1EB);
    final gridColor = isDark ? const Color(0xFF2D2F36) : const Color(0xFFE7E2D8);

    final int n = widget.stages.length;
    final int maxCount = math.max(1, ((widget.stages.first['count'] ?? 1) as num).toInt());
    final List<double> norms = widget.stages.map((s) {
      final v = ((s['count'] ?? 0) as num).toDouble();
      return (v / maxCount).clamp(0.14, 1.0);
    }).toList();

    return LayoutBuilder(
      builder: (context, constraints) {
        final double W = constraints.maxWidth;
        final double H = constraints.maxHeight;
        const double gap = 4.0;
        final double totalGap = gap * (n - 1);
        final double segW = math.max(40.0, (W - totalGap) / n);

        return AnimatedBuilder(
          animation: _introController,
          builder: (context, _) {
            return Stack(
              clipBehavior: Clip.none,
              children: [
                // Alternating subtle grid bands + vertical divider hairlines
                Positioned.fill(
                  child: Row(
                    children: List.generate(n, (i) {
                      return Container(
                        width: segW,
                        height: H,
                        margin: EdgeInsets.only(right: i == n - 1 ? 0 : gap),
                        decoration: BoxDecoration(
                          color: i.isEven ? bandColor : Colors.transparent,
                          borderRadius: BorderRadius.circular(10),
                          border: Border(
                            right: i < n - 1
                                ? BorderSide(color: gridColor.withValues(alpha: 0.55), width: 1)
                                : BorderSide.none,
                          ),
                        ),
                      );
                    }),
                  ),
                ),

                // Funnel Curved Bezier Ring Segments + Interactive Hover/Tap Grouped Labels
                Row(
                  children: List.generate(n, (i) {
                    final stage = widget.stages[i];
                    final String label = stage['label']?.toString() ?? 'Event';
                    final int value = ((stage['count'] ?? 0) as num).toInt();
                    final double pct = (value / maxCount) * 100.0;

                    final double normStart = norms[i];
                    final double normEnd = norms[math.min(i + 1, n - 1)];

                    final bool isHovered = _hoveredIndex == i;
                    final bool isDimmed = _hoveredIndex != null && _hoveredIndex != i;

                    final double localProgress = _introController.value.clamp(0.0, 1.0);
                    final double growScale = Curves.easeOutCubic.transform(localProgress).clamp(0.0, 1.0);

                    return Container(
                      width: segW,
                      height: H,
                      margin: EdgeInsets.only(right: i == n - 1 ? 0 : gap),
                      child: MouseRegion(
                        cursor: SystemMouseCursors.click,
                        onEnter: (_) => setState(() => _hoveredIndex = i),
                        onExit: (_) {
                          if (_hoveredIndex == i) setState(() => _hoveredIndex = null);
                        },
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => setState(() => _hoveredIndex = isHovered ? null : i),
                          child: AnimatedOpacity(
                            duration: const Duration(milliseconds: 220),
                            opacity: isDimmed ? 0.38 : 1.0,
                            child: Stack(
                              alignment: Alignment.center,
                              clipBehavior: Clip.none,
                              children: [
                                // 3 concentric curved funnel rings
                                Positioned.fill(
                                  child: Transform.scale(
                                    scaleX: growScale.clamp(0.0, 1.0),
                                    scaleY: growScale,
                                    alignment: Alignment.centerLeft,
                                    child: CustomPaint(
                                      painter: _FunnelSegmentPainter(
                                        normStart: normStart,
                                        normEnd: normEnd,
                                        color: funnelColor,
                                        layers: 3,
                                        isHovered: isHovered,
                                      ),
                                    ),
                                  ),
                                ),

                                // Grouped Vertical Label Overlay (Value, Percentage Pill, Stage Name)
                                AnimatedOpacity(
                                  duration: const Duration(milliseconds: 300),
                                  opacity: localProgress > 0.35 ? 1.0 : 0.0,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 4),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          _formatCompact(value),
                                          style: GoogleFonts.plusJakartaSans(
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w800,
                                            color: fgColor,
                                            shadows: [
                                              Shadow(color: bgColor.withValues(alpha: 0.75), blurRadius: 6),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(height: 5),
                                        AnimatedScale(
                                          duration: const Duration(milliseconds: 200),
                                          scale: isHovered ? 1.08 : 1.0,
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                            decoration: BoxDecoration(
                                              color: fgColor,
                                              borderRadius: BorderRadius.circular(999),
                                              boxShadow: [
                                                BoxShadow(
                                                  color: Colors.black.withValues(alpha: 0.16),
                                                  blurRadius: 6,
                                                  offset: const Offset(0, 2),
                                                ),
                                              ],
                                            ),
                                            child: Text(
                                              '${pct.round()}%',
                                              style: GoogleFonts.plusJakartaSans(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w800,
                                                color: bgColor,
                                              ),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(height: 5),
                                        Text(
                                          label,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          textAlign: TextAlign.center,
                                          style: GoogleFonts.plusJakartaSans(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                            color: isHovered ? fgColor : mutedText,
                                            shadows: [
                                              Shadow(color: bgColor.withValues(alpha: 0.75), blurRadius: 6),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  }),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _FunnelSegmentPainter extends CustomPainter {
  final double normStart;
  final double normEnd;
  final Color color;
  final int layers;
  final bool isHovered;

  const _FunnelSegmentPainter({
    required this.normStart,
    required this.normEnd,
    required this.color,
    required this.layers,
    required this.isHovered,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final double segW = size.width;
    final double H = size.height;
    final double my = H / 2;
    final double cx = segW * 0.55;

    for (int l = 0; l < layers; l++) {
      final double baseScale = 1.0 - (l / layers) * 0.35;
      final double hoverBoost = isHovered
          ? (1.0 + (l / math.max(layers - 1, 1)) * 0.12)
          : 1.0;
      final double layerScale = baseScale * hoverBoost;
      final double opacity = 0.18 + (l / math.max(layers - 1, 1)) * 0.65;

      final double h0 = normStart * H * 0.44 * layerScale;
      final double h1 = normEnd * H * 0.44 * layerScale;

      final Path path = Path()
        ..moveTo(0, my - h0)
        ..cubicTo(cx, my - h0, segW - cx, my - h1, segW, my - h1)
        ..lineTo(segW, my + h1)
        ..cubicTo(segW - cx, my + h1, cx, my + h0, 0, my + h0)
        ..close();

      canvas.drawPath(
        path,
        Paint()..color = color.withValues(alpha: opacity.clamp(0.0, 1.0)),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _FunnelSegmentPainter oldDelegate) {
    return oldDelegate.normStart != normStart ||
        oldDelegate.normEnd != normEnd ||
        oldDelegate.color != color ||
        oldDelegate.layers != layers ||
        oldDelegate.isHovered != isHovered;
  }
}

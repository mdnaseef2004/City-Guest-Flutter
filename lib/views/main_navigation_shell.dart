import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import '../config/constants.dart';
import '../core/responsive_layout.dart';
import '../core/widgets/ai_voice_assistant.dart';
import '../core/widgets/optimized_network_image.dart';
import '../core/widgets/profile_settings_dialog.dart';
import '../services/city_guest_ai_service.dart';
import '../providers/auth_provider.dart';
import '../providers/guest_provider.dart';
import '../providers/theme_provider.dart';
import 'dashboard/dashboard_view.dart';
import 'guests/add_guest_view.dart';
import 'guests/guest_records_view.dart';
import 'assignments/assignments_view.dart';
import 'events/events_view.dart';
import 'events/add_event_view.dart';
import 'reports/reports_view.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../services/notification_service.dart';
import '../services/supabase_service.dart';
import 'cro/cro_dashboard_view.dart';
import 'user_management/user_management_view.dart';
import 'notifications/notifications_view.dart';

class MainNavigationShell extends StatefulWidget {
  const MainNavigationShell({super.key});

  @override
  State<MainNavigationShell> createState() => _MainNavigationShellState();
}

class _MainNavigationShellState extends State<MainNavigationShell> {
  final GlobalKey<ScaffoldState> _mobileScaffoldKey = GlobalKey<ScaffoldState>();
  int _selectedIndex = 0;
  String? _reportsInitialTabKey;
  int? _hoveredNavIndex;
  RealtimeChannel? _notificationChannel;
  StreamSubscription<String?>? _notificationSelectSubscription;

  @override
  void initState() {
    super.initState();
    _listenToNotificationTap();
    _subscribeToNotifications();
  }

  @override
  void dispose() {
    _notificationSelectSubscription?.cancel();
    if (_notificationChannel != null) {
      SupabaseService.client.removeChannel(_notificationChannel!);
    }
    super.dispose();
  }

  void _listenToNotificationTap() {
    _notificationSelectSubscription = NotificationService.selectNotificationStream.stream.listen((payload) {
      final authProvider = Provider.of<AuthProvider>(context, listen: false);
      final navItems = _getNavItems(authProvider.isSuperAdmin, authProvider.isCro);
      final notificationIndex = navItems.indexWhere((item) => item.title == 'Notifications');
      if (notificationIndex != -1 && mounted) {
        setState(() {
          _selectedIndex = notificationIndex;
        });
      }
    });
  }

  void _subscribeToNotifications() {
    final user = SupabaseService.currentUser;
    if (user == null) return;

    final channelName = 'public:app_notifications_${user.id}_${DateTime.now().millisecondsSinceEpoch}';
    _notificationChannel = SupabaseService.client
        .channel(channelName)
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'app_notifications',
          callback: (payload) {
            final record = payload.newRecord;
            final targetUserId = record['user_id']?.toString();
            if (targetUserId == user.id || targetUserId == null) {
              final title = record['title']?.toString() ?? 'New Notification';
              final message = record['message']?.toString() ?? '';
              final type = record['type']?.toString() ?? 'info';

              // Show Android System Tray Notification (sound + vibration + notification bar)
              NotificationService.showSystemNotification(
                title: title,
                message: message,
              );

              if (mounted) {
                NotificationService.showNotificationPopup(
                  context,
                  title: title,
                  message: message,
                  isError: type == 'urgent' || type == 'error',
                  icon: type == 'urgent' ? Icons.warning_amber_rounded : Icons.notifications_active_rounded,
                );
              }
            }
          },
        )
        .subscribe();
  }

  List<NavItem> _getNavItems(bool isSuperAdmin, bool isCro) {
    if (isCro) {
      return [
        NavItem(id: 'cro_dashboard', title: 'CRO Dashboard', icon: Icons.support_agent_outlined, activeIcon: Icons.support_agent),
        NavItem(id: 'add_cro_guest', title: 'Add Guest', icon: Icons.person_add_outlined, activeIcon: Icons.person_add),
        NavItem(id: 'records', title: 'Records', icon: Icons.table_chart_outlined, activeIcon: Icons.table_chart),
        NavItem(id: 'assignments', title: 'Assignments', icon: Icons.assignment_ind_outlined, activeIcon: Icons.assignment_ind),
        NavItem(id: 'events', title: 'Events', icon: Icons.event_outlined, activeIcon: Icons.event),
        NavItem(id: 'reports', title: 'Reports', icon: Icons.assessment_outlined, activeIcon: Icons.assessment),
        NavItem(id: 'notifications', title: 'Notifications', icon: Icons.notifications_outlined, activeIcon: Icons.notifications),
      ];
    }

    return [
      NavItem(id: 'dashboard', title: 'Dashboard', icon: Icons.dashboard_outlined, activeIcon: Icons.dashboard),
      if (isSuperAdmin)
        NavItem(id: 'cro_dashboard', title: 'CRO Dashboard', icon: Icons.support_agent_outlined, activeIcon: Icons.support_agent),
      NavItem(id: 'add_guest', title: 'Add Guest', icon: Icons.person_add_outlined, activeIcon: Icons.person_add),
      NavItem(id: 'records', title: 'Records', icon: Icons.table_chart_outlined, activeIcon: Icons.table_chart),
      NavItem(id: 'assignments', title: 'Assignments', icon: Icons.assignment_ind_outlined, activeIcon: Icons.assignment_ind),
      NavItem(id: 'events', title: 'Events', icon: Icons.event_outlined, activeIcon: Icons.event),
      NavItem(id: 'reports', title: 'Reports', icon: Icons.assessment_outlined, activeIcon: Icons.assessment),
      if (isSuperAdmin)
        NavItem(id: 'users', title: 'Users', icon: Icons.manage_accounts_outlined, activeIcon: Icons.manage_accounts),
      NavItem(id: 'notifications', title: 'Notifications', icon: Icons.notifications_outlined, activeIcon: Icons.notifications),
    ];
  }

  int _indexOfNav(List<NavItem> navItems, String id) {
    final idx = navItems.indexWhere((n) => n.id == id);
    return idx >= 0 ? idx : 0;
  }

  void _openGuestInRecords(Map<String, dynamic> guest, bool isSuperAdmin, List<NavItem> navItems) {
    final name = guest['guest_name']?.toString().trim() ?? '';
    final phone = guest['phone_number']?.toString().trim() ?? '';
    final query = name.isNotEmpty ? name : phone;
    final guestProvider = Provider.of<GuestProvider>(context, listen: false);
    if (query.isNotEmpty) {
      guestProvider.focusGuestRecord(query, isSuperAdmin);
    }
    setState(() => _selectedIndex = _indexOfNav(navItems, 'records'));
  }

  void _openFilteredRecords(
    bool isSuperAdmin,
    List<NavItem> navItems, {
    String? startDate,
    String? endDate,
    String? donationFilter,
  }) {
    final guestProvider = Provider.of<GuestProvider>(context, listen: false);
    guestProvider.applyPresetFilter(
      isSuperAdmin,
      startDate: startDate,
      endDate: endDate,
      donationFilter: donationFilter,
    );
    setState(() => _selectedIndex = _indexOfNav(navItems, 'records'));
  }

  void _executeAiAction(AiQuickAction action, bool isSuperAdmin, bool isCro, List<NavItem> navItems) {
    switch (action.type) {
      case AiActionType.navigate:
        if (action.navId != null) {
          setState(() => _selectedIndex = _indexOfNav(navItems, action.navId!));
        }
        break;
      case AiActionType.filterRecords:
        _openFilteredRecords(
          isSuperAdmin,
          navItems,
          startDate: action.startDate,
          endDate: action.endDate,
          donationFilter: action.donationFilter,
        );
        break;
      case AiActionType.openGuestSearch:
        if (action.searchQuery != null) {
          Provider.of<GuestProvider>(context, listen: false)
              .focusGuestRecord(action.searchQuery!, isSuperAdmin);
        }
        setState(() => _selectedIndex = _indexOfNav(navItems, 'records'));
        break;
      case AiActionType.openAddGuestPrefill:
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => AddGuestView(
              isCroMode: isCro,
              initialDraft: action.draft,
            ),
          ),
        );
        break;
    }
  }

  Widget _getSelectedView(bool isSuperAdmin, bool isCro, List<NavItem> navItems) {
    final currentId = navItems[_selectedIndex].id;
    switch (currentId) {
      case 'dashboard':
        return DashboardView(
          onOpenDrawer: () => _showQuickActionsSheet(navItems, isSuperAdmin, isCro),
          onOpenNotifications: () {
            setState(() => _selectedIndex = _indexOfNav(navItems, 'notifications'));
          },
          onOpenGuestRecord: (guest) => _openGuestInRecords(guest, isSuperAdmin, navItems),
          onOpenFilteredRecords: ({startDate, endDate, donationFilter}) =>
              _openFilteredRecords(
            isSuperAdmin,
            navItems,
            startDate: startDate,
            endDate: endDate,
            donationFilter: donationFilter,
          ),
        );
      case 'cro_dashboard':
        return CroDashboardView(
          onOpenDrawer: () => _showQuickActionsSheet(navItems, isSuperAdmin, isCro),
          onOpenNotifications: () {
            setState(() => _selectedIndex = _indexOfNav(navItems, 'notifications'));
          },
          onOpenCroReports: () {
            setState(() {
              _reportsInitialTabKey = 'cro';
              _selectedIndex = _indexOfNav(navItems, 'reports');
            });
          },
          onOpenGuestRecord: (guest) => _openGuestInRecords(guest, isSuperAdmin, navItems),
          onOpenFilteredRecords: ({startDate, endDate, donationFilter}) =>
              _openFilteredRecords(
            isSuperAdmin,
            navItems,
            startDate: startDate,
            endDate: endDate,
            donationFilter: donationFilter,
          ),
        );
      case 'add_guest':
        return const AddGuestView();
      case 'add_cro_guest':
        return const AddGuestView(isCroMode: true);
      case 'records':
        return const GuestRecordsView();
      case 'assignments':
        return const AssignmentsView();
      case 'events':
        return const EventsView();
      case 'reports':
        return ReportsView(
          key: ValueKey('reports_${_reportsInitialTabKey ?? 'default'}'),
          initialTabKey: _reportsInitialTabKey,
        );
      case 'users':
        return const UserManagementView();
      case 'notifications':
        return const NotificationsView();
      default:
        return DashboardView(
          onOpenDrawer: () => _showQuickActionsSheet(navItems, isSuperAdmin, isCro),
          onOpenNotifications: () {
            setState(() => _selectedIndex = _indexOfNav(navItems, 'notifications'));
          },
          onOpenGuestRecord: (guest) => _openGuestInRecords(guest, isSuperAdmin, navItems),
          onOpenFilteredRecords: ({startDate, endDate, donationFilter}) =>
              _openFilteredRecords(
            isSuperAdmin,
            navItems,
            startDate: startDate,
            endDate: endDate,
            donationFilter: donationFilter,
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final authProvider = Provider.of<AuthProvider>(context);
    final profile = authProvider.profile;
    final isSuperAdmin = authProvider.isSuperAdmin;
    final isCro = authProvider.isCro;
    final navItems = _getNavItems(isSuperAdmin, isCro);

    // Ensure _selectedIndex is safely within bounds
    if (_selectedIndex >= navItems.length) {
      _selectedIndex = 0;
    }

    final hasProfilePic = profile?.profilePicture != null && profile!.profilePicture!.trim().isNotEmpty;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final warmCanvas = isDark ? const Color(0xFF111214) : const Color(0xFFFAF8F5);
    final sidebarBg = isDark ? const Color(0xFF16171A) : Colors.white;
    final warmTile = isDark ? const Color(0xFF26282E) : const Color(0xFFF1EDE6);
    final warmBorder = isDark ? const Color(0xFF2D2F36) : const Color(0xFFEDE9E1);
    final charcoalText = isDark ? const Color(0xFFF4F4F5) : const Color(0xFF18181B);
    final mutedText = isDark ? const Color(0xFFA1A1AA) : const Color(0xFF71717A);

    Widget buildSquircleLimeAvatar({required double size, required double radius}) {
      return Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: size,
            height: size,
            padding: const EdgeInsets.all(2.2),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(radius),
              gradient: const LinearGradient(
                colors: [Color(0xFFA3E635), Color(0xFF22C55E)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
            child: Container(
              padding: const EdgeInsets.all(1.5),
              decoration: BoxDecoration(
                color: sidebarBg,
                borderRadius: BorderRadius.circular(radius - 2),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(radius - 3.5),
                child: hasProfilePic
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
                            style: const TextStyle(color: Color(0xFF14532D), fontWeight: FontWeight.w800, fontSize: 16),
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
                          style: const TextStyle(color: Color(0xFF14532D), fontWeight: FontWeight.w800, fontSize: 16),
                        ),
                      ),
              ),
            ),
          ),
          Positioned(
            top: -2,
            right: -2,
            child: Container(
              width: 11,
              height: 11,
              decoration: BoxDecoration(
                color: const Color(0xFF10B981),
                shape: BoxShape.circle,
                border: Border.all(color: sidebarBg, width: 2),
              ),
            ),
          ),
        ],
      );
    }

    final Widget mobileTabletShell = QuickActionScope(
      onOpenQuickActions: () => _showQuickActionsSheet(navItems, isSuperAdmin, isCro),
      child: Scaffold(
        key: _mobileScaffoldKey,
        resizeToAvoidBottomInset: true,
        appBar: null,
        drawer: Drawer(
            backgroundColor: sidebarBg,
            child: SafeArea(
              child: Column(
                children: [
                  // Warm Minimalist Drawer Header
                  Container(
                    margin: const EdgeInsets.all(14),
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: warmTile,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: warmBorder),
                    ),
                    child: Column(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: warmBorder),
                          ),
                          child: Image.asset(
                            'assets/full_mkc_logo.png',
                            height: 36,
                            fit: BoxFit.contain,
                            errorBuilder: (context, error, stackTrace) => Icon(
                              Icons.apartment_rounded,
                              color: charcoalText,
                              size: 26,
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            InkWell(
                              onTap: () {
                                Navigator.pop(context);
                                showProfileSettingsModal(context);
                              },
                              borderRadius: BorderRadius.circular(16),
                              child: buildSquircleLimeAvatar(size: 48, radius: 15),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    profile?.name ?? 'User',
                                    style: GoogleFonts.plusJakartaSans(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 15,
                                      color: charcoalText,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    profile?.email ?? '',
                                    style: GoogleFonts.plusJakartaSans(
                                      color: mutedText,
                                      fontSize: 11,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 5),
                                  Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: isCro
                                              ? const Color(0xFF2563EB).withValues(alpha: 0.14)
                                              : (isDark ? const Color(0xFF14532D).withValues(alpha: 0.4) : const Color(0xFFECFDF5)),
                                          borderRadius: BorderRadius.circular(999),
                                        ),
                                        child: Text(
                                          isSuperAdmin ? 'Super Admin' : (isCro ? 'CRO' : 'Sub Admin'),
                                          style: GoogleFonts.plusJakartaSans(
                                            color: isCro
                                                ? const Color(0xFF2563EB)
                                                : (isDark ? const Color(0xFF86EFAC) : const Color(0xFF047857)),
                                            fontSize: 10,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      InkWell(
                                        onTap: () {
                                          Navigator.pop(context);
                                          showProfileSettingsModal(context);
                                        },
                                        borderRadius: BorderRadius.circular(999),
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                          child: Text(
                                            'Edit Profile',
                                            style: GoogleFonts.plusJakartaSans(
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w700,
                                              color: charcoalText,
                                              decoration: TextDecoration.underline,
                                            ),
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
                      ],
                    ),
                  ),

                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      children: [
                        for (int i = 0; i < navItems.length; i++)
                          Container(
                            margin: const EdgeInsets.only(bottom: 4),
                            decoration: _selectedIndex == i
                                ? BoxDecoration(
                                    color: charcoalText,
                                    borderRadius: BorderRadius.circular(14),
                                  )
                                : null,
                            child: ListTile(
                              dense: true,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                              leading: Icon(
                                _selectedIndex == i ? navItems[i].activeIcon : navItems[i].icon,
                                color: _selectedIndex == i ? sidebarBg : mutedText,
                              ),
                              title: Text(
                                navItems[i].title,
                                style: GoogleFonts.plusJakartaSans(
                                  fontWeight: _selectedIndex == i ? FontWeight.w700 : FontWeight.w600,
                                  color: _selectedIndex == i ? sidebarBg : charcoalText,
                                  fontSize: 14,
                                ),
                              ),
                              trailing: _selectedIndex == i
                                  ? Container(
                                      width: 7,
                                      height: 7,
                                      decoration: const BoxDecoration(
                                        color: Color(0xFF84CC16),
                                        shape: BoxShape.circle,
                                      ),
                                    )
                                  : null,
                              selected: _selectedIndex == i,
                              onTap: () {
                                Navigator.pop(context);
                                setState(() => _selectedIndex = i);
                              },
                            ),
                          ),
                      ],
                    ),
                  ),

                  Divider(height: 1, color: warmBorder),
                  Consumer<ThemeProvider>(
                    builder: (context, themeProvider, _) {
                      String label = 'Theme Mode: System';
                      IconData icon = Icons.brightness_auto_rounded;
                      if (themeProvider.themeMode == ThemeMode.dark) {
                        label = 'Theme Mode: Dark';
                        icon = Icons.dark_mode_rounded;
                      } else if (themeProvider.themeMode == ThemeMode.light) {
                        label = 'Theme Mode: Light';
                        icon = Icons.light_mode_rounded;
                      }
                      return ListTile(
                        dense: true,
                        leading: Icon(icon, color: charcoalText),
                        title: Text(
                          label,
                          style: GoogleFonts.plusJakartaSans(
                            fontWeight: FontWeight.w600,
                            color: charcoalText,
                            fontSize: 13,
                          ),
                        ),
                        trailing: Icon(Icons.swap_horiz_rounded, size: 18, color: mutedText),
                        onTap: () {
                          if (themeProvider.themeMode == ThemeMode.system) {
                            themeProvider.setThemeMode(ThemeMode.light);
                          } else if (themeProvider.themeMode == ThemeMode.light) {
                            themeProvider.setThemeMode(ThemeMode.dark);
                          } else {
                            themeProvider.setThemeMode(ThemeMode.system);
                          }
                        },
                      );
                    },
                  ),
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.logout_rounded, color: AppColors.danger),
                    title: const Text('Sign Out', style: TextStyle(color: AppColors.danger, fontWeight: FontWeight.bold)),
                    onTap: () => authProvider.signOut(),
                  ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          ),
          extendBody: true,
          body: Stack(
            children: [
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 280),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (Widget child, Animation<double> animation) {
                  return FadeTransition(
                    opacity: animation,
                    child: SlideTransition(
                      position: Tween<Offset>(
                        begin: const Offset(0.0, 0.015),
                        end: Offset.zero,
                      ).animate(animation),
                      child: child,
                    ),
                  );
                },
                child: KeyedSubtree(
                  key: ValueKey<int>(_selectedIndex),
                  child: _getSelectedView(isSuperAdmin, isCro, navItems),
                ),
              ),
              Positioned(
                right: 16,
                bottom: 92,
                child: AiVoiceFloatingButton(
                  onPressed: () => showAiVoiceAssistantSheet(
                    context,
                    onExecuteAction: (act) =>
                        _executeAiAction(act, isSuperAdmin, isCro, navItems),
                  ),
                ),
              ),
            ],
          ),
          bottomNavigationBar: _buildLiquidBottomNavBar(navItems, isCro),
        ),
      );

    return Scaffold(
      body: ResponsiveLayout(
        // Mobile & Tablet Layout: No top shell bar, floating bottom bar + Quick Action button
        mobile: mobileTabletShell,
        tablet: mobileTabletShell,

        // Desktop Layout: Warm Minimalist Sidebar matching Dashboard
        desktop: Row(
          children: [
            Container(
              width: 264,
              decoration: BoxDecoration(
                color: sidebarBg,
                border: Border(
                  right: BorderSide(color: warmBorder, width: 1),
                ),
              ),
              child: Column(
                children: [
                  // MKC Brand Header
                  Container(
                    padding: const EdgeInsets.fromLTRB(18, 24, 18, 18),
                    alignment: Alignment.center,
                    child: Column(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                          decoration: BoxDecoration(
                            color: warmCanvas,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: warmBorder),
                          ),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Image.asset(
                              'assets/full_mkc_logo.png',
                              height: 42,
                              fit: BoxFit.contain,
                              errorBuilder: (context, error, stackTrace) => Icon(
                                Icons.apartment_rounded,
                                color: charcoalText,
                                size: 28,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          AppConstants.appName,
                          style: GoogleFonts.plusJakartaSans(
                            fontWeight: FontWeight.w800,
                            fontSize: 18,
                            letterSpacing: -0.3,
                            color: charcoalText,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                          decoration: BoxDecoration(
                            color: isCro
                                ? const Color(0xFF2563EB).withValues(alpha: 0.14)
                                : (isDark ? const Color(0xFF14532D).withValues(alpha: 0.4) : const Color(0xFFECFDF5)),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            isSuperAdmin ? 'Super Admin' : (isCro ? 'Customer Relation Officer' : 'Sub Admin'),
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 11,
                              color: isCro
                                  ? const Color(0xFF2563EB)
                                  : (isDark ? const Color(0xFF86EFAC) : const Color(0xFF047857)),
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  Divider(height: 1, color: warmBorder),

                  // Navigation Links List
                  Expanded(
                    child: ListView.builder(
                      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 14),
                      itemCount: navItems.length,
                      itemBuilder: (context, index) {
                        final item = navItems[index];
                        final isSelected = _selectedIndex == index;
                        final isHovered = _hoveredNavIndex == index;

                        return MouseRegion(
                          cursor: SystemMouseCursors.click,
                          onEnter: (_) => setState(() => _hoveredNavIndex = index),
                          onExit: (_) => setState(() => _hoveredNavIndex = null),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 160),
                            curve: Curves.easeOutCubic,
                            margin: const EdgeInsets.only(bottom: 5),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? charcoalText
                                  : (isHovered ? warmTile : Colors.transparent),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: ListTile(
                              dense: true,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                              leading: Icon(
                                isSelected ? item.activeIcon : item.icon,
                                size: 20,
                                color: isSelected
                                    ? sidebarBg
                                    : (isHovered ? charcoalText : mutedText),
                              ),
                              title: Text(
                                item.title,
                                style: GoogleFonts.plusJakartaSans(
                                  color: isSelected
                                      ? sidebarBg
                                      : (isHovered ? charcoalText : (isDark ? const Color(0xFFD4D4D8) : const Color(0xFF3F3F46))),
                                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                                  fontSize: 14,
                                ),
                              ),
                              trailing: isSelected
                                  ? Container(
                                      width: 7,
                                      height: 7,
                                      decoration: const BoxDecoration(
                                        color: Color(0xFF84CC16),
                                        shape: BoxShape.circle,
                                      ),
                                    )
                                  : null,
                              onTap: () => setState(() => _selectedIndex = index),
                            ),
                          ),
                        );
                      },
                    ),
                  ),

                  // Log Out Footer Button
                  Padding(
                    padding: const EdgeInsets.all(14),
                    child: Material(
                      color: isDark ? AppColors.darkSoftTile : const Color(0xFFFEF2F2),
                      borderRadius: BorderRadius.circular(16),
                      child: InkWell(
                        onTap: () => authProvider.signOut(),
                        borderRadius: BorderRadius.circular(16),
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: isDark
                                  ? const Color(0xFFEF4444).withValues(alpha: 0.3)
                                  : const Color(0xFFFECACA),
                            ),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(Icons.logout_rounded, size: 19, color: Color(0xFFEF4444)),
                              const SizedBox(width: 8),
                              Text(
                                'Log Out',
                                style: GoogleFonts.plusJakartaSans(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13.5,
                                  color: const Color(0xFFEF4444),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // Main Content Body Area with Smooth Page Transition
            Expanded(
              child: Stack(
                children: [
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 240),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    transitionBuilder: (Widget child, Animation<double> animation) {
                      return FadeTransition(
                        opacity: animation,
                        child: child,
                      );
                    },
                    child: KeyedSubtree(
                      key: ValueKey<int>(_selectedIndex),
                      child: _getSelectedView(isSuperAdmin, isCro, navItems),
                    ),
                  ),
                  Positioned(
                    right: 24,
                    bottom: 24,
                    child: AiVoiceFloatingButton(
                      onPressed: () => showAiVoiceAssistantSheet(
                        context,
                        onExecuteAction: (act) =>
                            _executeAiAction(act, isSuperAdmin, isCro, navItems),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLiquidBottomNavBar(List<NavItem> navItems, bool isCro) {
    // Hide floating bottom navigation bar when soft keyboard is open on mobile to prevent blocking text fields
    if (MediaQuery.of(context).viewInsets.bottom > 0) {
      return const SizedBox.shrink();
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final charcoalText = isDark ? const Color(0xFFF4F4F5) : const Color(0xFF18181B);
    final warmBorder = isDark ? const Color(0xFF2D2F36) : const Color(0xFFEDE9E1);
    final List<int> mobileIndices = [
      _indexOfNav(navItems, isCro ? 'cro_dashboard' : 'dashboard'),
      _indexOfNav(navItems, isCro ? 'add_cro_guest' : 'add_guest'),
      _indexOfNav(navItems, 'records'),
      _indexOfNav(navItems, 'reports'),
    ];

    int activeIndex = mobileIndices.indexOf(_selectedIndex);
    if (activeIndex == -1) {
      activeIndex = 0;
    }

    return Center(
      heightFactor: 1.0,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Container(
          margin: const EdgeInsets.only(left: 20, right: 20, bottom: 18, top: 4),
          height: 60,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(32),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: isDark
                        ? [
                            const Color(0xFF1B1C20).withValues(alpha: 0.90),
                            const Color(0xFF111214).withValues(alpha: 0.88),
                          ]
                        : [
                            Colors.white.withValues(alpha: 0.92),
                            const Color(0xFFFAF8F5).withValues(alpha: 0.88),
                          ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(32),
                  border: Border.all(
                    color: warmBorder,
                    width: 1.4,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.08),
                      blurRadius: 20,
                      spreadRadius: 1,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                  child: Stack(
                    children: [
                      // Smooth Gliding Pill Background
                      AnimatedAlign(
                        duration: const Duration(milliseconds: 300),
                        curve: Curves.easeOutBack,
                        alignment: Alignment(-1.0 + (activeIndex * (2.0 / 3.0)), 0.0),
                        child: FractionallySizedBox(
                          widthFactor: 0.23,
                          heightFactor: 1.0,
                          child: Container(
                            decoration: BoxDecoration(
                              color: charcoalText,
                              borderRadius: BorderRadius.circular(24),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.14),
                                  blurRadius: 8,
                                  offset: const Offset(0, 3),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),

                      // Interactive Pure Icon Layer
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceAround,
                        children: List.generate(mobileIndices.length, (index) {
                          final isSelected = activeIndex == index;
                          final item = navItems[mobileIndices[index]];

                          return Expanded(
                            child: Tooltip(
                              message: item.title,
                              child: GestureDetector(
                                onTap: () {
                                  setState(() {
                                    _selectedIndex = mobileIndices[index];
                                  });
                                },
                                behavior: HitTestBehavior.opaque,
                                child: Center(
                                  child: AnimatedScale(
                                    duration: const Duration(milliseconds: 200),
                                    scale: isSelected ? 1.12 : 1.0,
                                    child: Icon(
                                      isSelected ? item.activeIcon : item.icon,
                                      size: 24,
                                      color: isSelected
                                          ? (isDark ? const Color(0xFF18181B) : Colors.white)
                                          : (isDark ? const Color(0xFFA1A1AA) : const Color(0xFF71717A)),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          );
                        }),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _showQuickActionsSheet(List<NavItem> navItems, bool isSuperAdmin, bool isCro) {
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final warmCanvas = isDark ? AppColors.darkBackground : AppColors.background;
    final warmTile = isDark ? AppColors.darkSoftTile : AppColors.softTile;
    final warmBorder = isDark ? AppColors.darkBorder : AppColors.border;
    final charcoalText = isDark ? AppColors.darkTextPrimary : AppColors.textPrimary;
    final mutedText = isDark ? AppColors.darkTextSecondary : AppColors.textSecondary;

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (sheetCtx) {
        return Container(
          decoration: BoxDecoration(
            color: warmCanvas,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
            border: Border(top: BorderSide(color: warmBorder, width: 1.2)),
          ),
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 22),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 14),
                    decoration: BoxDecoration(
                      color: mutedText.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Quick Actions',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: charcoalText,
                      ),
                    ),
                    Row(
                      children: [
                        Consumer<ThemeProvider>(
                          builder: (context, themeProvider, _) {
                            IconData themeIcon = Icons.brightness_auto_rounded;
                            String label = 'Auto';
                            if (themeProvider.themeMode == ThemeMode.dark) {
                              themeIcon = Icons.dark_mode_rounded;
                              label = 'Dark';
                            } else if (themeProvider.themeMode == ThemeMode.light) {
                              themeIcon = Icons.light_mode_rounded;
                              label = 'Light';
                            }
                            return Tooltip(
                              message: 'Theme: $label',
                              child: InkWell(
                                onTap: () {
                                  if (themeProvider.themeMode == ThemeMode.system) {
                                    themeProvider.setThemeMode(ThemeMode.light);
                                  } else if (themeProvider.themeMode == ThemeMode.light) {
                                    themeProvider.setThemeMode(ThemeMode.dark);
                                  } else {
                                    themeProvider.setThemeMode(ThemeMode.system);
                                  }
                                },
                                borderRadius: BorderRadius.circular(12),
                                child: Container(
                                  width: 40,
                                  height: 40,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: warmTile,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(color: warmBorder),
                                  ),
                                  child: Icon(themeIcon, size: 18, color: charcoalText),
                                ),
                              ),
                            );
                          },
                        ),
                        const SizedBox(width: 8),
                        Builder(
                          builder: (_) {
                            final notifIndex = _indexOfNav(navItems, 'notifications');
                            final isNotifSelected = _selectedIndex == notifIndex;
                            return Tooltip(
                              message: 'Notifications',
                              child: InkWell(
                                onTap: () {
                                  Navigator.pop(sheetCtx);
                                  setState(() => _selectedIndex = notifIndex);
                                },
                                borderRadius: BorderRadius.circular(12),
                                child: Container(
                                  width: 40,
                                  height: 40,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: isNotifSelected ? charcoalText : warmTile,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: isNotifSelected ? charcoalText : warmBorder,
                                    ),
                                  ),
                                  child: Stack(
                                    clipBehavior: Clip.none,
                                    children: [
                                      Icon(
                                        isNotifSelected
                                            ? Icons.notifications_rounded
                                            : Icons.notifications_outlined,
                                        size: 18,
                                        color: isNotifSelected
                                            ? (isDark ? const Color(0xFF18181B) : Colors.white)
                                            : charcoalText,
                                      ),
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
                            );
                          },
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                // Quick Create Row (Icon-only)
                Row(
                  children: [
                    Expanded(
                      child: Tooltip(
                        message: 'Add Guest',
                        child: ElevatedButton(
                          onPressed: () {
                            Navigator.pop(sheetCtx);
                            setState(() => _selectedIndex = _indexOfNav(navItems, isCro ? 'add_cro_guest' : 'add_guest'));
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.accent,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                          child: const Icon(Icons.person_add_alt_1_rounded, size: 20),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Tooltip(
                        message: 'Add Event',
                        child: ElevatedButton(
                          onPressed: () {
                            Navigator.pop(sheetCtx);
                            Navigator.push(context, MaterialPageRoute(builder: (_) => const AddEventView()));
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: isDark ? AppColors.darkSoftTile : AppColors.primary,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                          child: const Icon(Icons.event_available_rounded, size: 20),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Text(
                  'NAVIGATE',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                    color: mutedText,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (int i = 0; i < navItems.length; i++)
                      if (navItems[i].title != 'Notifications')
                        Tooltip(
                          message: navItems[i].title,
                          child: InkWell(
                            onTap: () {
                              Navigator.pop(sheetCtx);
                              setState(() => _selectedIndex = i);
                            },
                            borderRadius: BorderRadius.circular(14),
                            child: Container(
                              width: 48,
                              height: 48,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: _selectedIndex == i ? charcoalText : warmTile,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: _selectedIndex == i ? charcoalText : warmBorder,
                                ),
                              ),
                              child: Icon(
                                _selectedIndex == i
                                    ? navItems[i].activeIcon
                                    : navItems[i].icon,
                                size: 20,
                                color: _selectedIndex == i
                                    ? (isDark ? const Color(0xFF18181B) : Colors.white)
                                    : charcoalText,
                              ),
                            ),
                          ),
                        ),
                  ],
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: Tooltip(
                    message: 'Log Out',
                    child: OutlinedButton(
                      onPressed: () {
                        Navigator.pop(sheetCtx);
                        authProvider.signOut();
                      },
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(color: AppColors.danger.withValues(alpha: 0.35)),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      child: const Icon(Icons.logout_rounded, size: 20, color: AppColors.danger),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class NavItem {
  final String id;
  final String title;
  final IconData icon;
  final IconData activeIcon;

  NavItem({
    required this.id,
    required this.title,
    required this.icon,
    required this.activeIcon,
  });
}

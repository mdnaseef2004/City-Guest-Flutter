import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../config/constants.dart';
import '../../core/responsive_layout.dart';
import '../../core/utils.dart';
import '../../core/widgets/pacman_loader.dart';
import '../../models/event_model.dart';
import '../../models/guest_visit.dart';
import '../../models/profile.dart';
import '../../providers/auth_provider.dart';
import '../../services/event_service.dart';
import '../../services/excel_service.dart';
import '../../services/export_service.dart';
import '../../services/guest_service.dart';
import '../../services/pdf_service.dart';
import '../../services/supabase_service.dart';

class ReportsView extends StatefulWidget {
  final String? initialTabKey;

  const ReportsView({super.key, this.initialTabKey});

  @override
  State<ReportsView> createState() => _ReportsViewState();
}

class _ReportsViewState extends State<ReportsView> with SingleTickerProviderStateMixin {
  late TabController _tabController;
  late List<String> _tabKeys;
  final ScrollController _hScrollController = ScrollController();
  bool _isLoading = false;
  bool _isFiltersExpanded = false;
  List<GuestVisit> _allReportRows = [];
  List<GuestVisit> _reportRows = [];
  String? _selectedDonationDestination;

  // Filter States
  DateTime _dailyDate = DateTime.now();
  DateTime _monthlyDate = DateTime.now();
  DateTimeRange? _customDateRange;
  DateTimeRange? _donationDateRange;
  DateTimeRange? _adminPerfDateRange;
  List<EventModel> _adminPerfEvents = [];
  List<String> _selectedAdminNames = [];
  List<Profile> _adminUsers = [];

  // CRO Report Filter States
  String _croDateMode = 'all'; // all, daily, yesterday, date, month, custom
  DateTime _croSingleDate = DateTime.now();
  DateTimeRange? _croDateRange;
  List<String> _selectedCroNames = [];

  List<Profile> get _croUsers => _adminUsers.where((u) => u.isCro).toList();
  String get _currentTabKey => _tabKeys[_tabController.index];

  @override
  void initState() {
    super.initState();
    final auth = Provider.of<AuthProvider>(context, listen: false);
    _tabKeys = [
      'daily',
      'monthly',
      'custom',
      'donations',
      if (auth.isSuperAdmin) 'admin_perf',
      if (auth.isSuperAdmin || auth.isCro) 'cro',
    ];
    final initialIdx = widget.initialTabKey != null ? _tabKeys.indexOf(widget.initialTabKey!) : 0;
    _tabController = TabController(
      length: _tabKeys.length,
      vsync: this,
      initialIndex: initialIdx >= 0 ? initialIdx : 0,
    );
    _tabController.addListener(_handleTabChange);
    _loadReportData();
  }

  @override
  void dispose() {
    _tabController.removeListener(_handleTabChange);
    _tabController.dispose();
    _hScrollController.dispose();
    super.dispose();
  }

  void _handleTabChange() {
    setState(() {});
    if (_tabController.indexIsChanging) return;
    _loadReportData();
  }

  Future<void> _loadReportData() async {
    setState(() => _isLoading = true);
    final auth = Provider.of<AuthProvider>(context, listen: false);
    final isSuperAdmin = auth.isSuperAdmin;

    try {
      if ((isSuperAdmin || auth.isCro) && _adminUsers.isEmpty) {
        if (isSuperAdmin) {
          _adminUsers = await SupabaseService.getUsers();
        } else if (auth.profile != null) {
          _adminUsers = [auth.profile!];
        }
      }

      List<GuestVisit> rows = [];
      final String tabKey = _currentTabKey;

      if (tabKey == 'daily') {
        final dateStr = DateFormat('yyyy-MM-dd').format(_dailyDate);
        rows = await GuestService.getAllGuestsForReports(
          startDate: dateStr,
          endDate: dateStr,
          isSuperAdmin: isSuperAdmin,
        );
      } else if (tabKey == 'monthly') {
        final startOfMonth = DateTime(_monthlyDate.year, _monthlyDate.month, 1);
        final endOfMonth = DateTime(_monthlyDate.year, _monthlyDate.month + 1, 0);
        rows = await GuestService.getAllGuestsForReports(
          startDate: DateFormat('yyyy-MM-dd').format(startOfMonth),
          endDate: DateFormat('yyyy-MM-dd').format(endOfMonth),
          isSuperAdmin: isSuperAdmin,
        );
      } else if (tabKey == 'custom') {
        final start = _customDateRange?.start != null ? DateFormat('yyyy-MM-dd').format(_customDateRange!.start) : null;
        final end = _customDateRange?.end != null ? DateFormat('yyyy-MM-dd').format(_customDateRange!.end) : null;
        rows = await GuestService.getAllGuestsForReports(
          startDate: start,
          endDate: end,
          isSuperAdmin: isSuperAdmin,
        );
      } else if (tabKey == 'donations') {
        final start = _donationDateRange?.start != null ? DateFormat('yyyy-MM-dd').format(_donationDateRange!.start) : null;
        final end = _donationDateRange?.end != null ? DateFormat('yyyy-MM-dd').format(_donationDateRange!.end) : null;
        rows = await GuestService.getAllGuestsForReports(
          startDate: start,
          endDate: end,
          onlyDonations: true,
          isSuperAdmin: isSuperAdmin,
        );
        rows.sort((a, b) => b.donationAmount.compareTo(a.donationAmount));
      } else if (tabKey == 'admin_perf') {
        final start = _adminPerfDateRange?.start ?? DateTime(_monthlyDate.year, _monthlyDate.month, 1);
        final end = _adminPerfDateRange?.end ?? DateTime(_monthlyDate.year, _monthlyDate.month + 1, 0);
        final startStr = DateFormat('yyyy-MM-dd').format(start);
        final endStr = DateFormat('yyyy-MM-dd').format(end);

        rows = await GuestService.getAllGuestsForReports(
          startDate: startStr,
          endDate: endStr,
          isSuperAdmin: true,
        );
        final events = await EventService.getEvents(true);
        _adminPerfEvents = events
            .where((e) =>
                DateFormat('yyyy-MM-dd').format(e.eventDate).compareTo(startStr) >= 0 &&
                DateFormat('yyyy-MM-dd').format(e.eventDate).compareTo(endStr) <= 0)
            .toList();
      } else if (tabKey == 'cro') {
        String? start;
        String? end;
        final now = DateTime.now();
        if (_croDateMode == 'daily') {
          start = DateFormat('yyyy-MM-dd').format(now);
          end = start;
        } else if (_croDateMode == 'yesterday') {
          final yest = now.subtract(const Duration(days: 1));
          start = DateFormat('yyyy-MM-dd').format(yest);
          end = start;
        } else if (_croDateMode == 'date') {
          start = DateFormat('yyyy-MM-dd').format(_croSingleDate);
          end = start;
        } else if (_croDateMode == 'month') {
          final s = DateTime(_monthlyDate.year, _monthlyDate.month, 1);
          final e = DateTime(_monthlyDate.year, _monthlyDate.month + 1, 0);
          start = DateFormat('yyyy-MM-dd').format(s);
          end = DateFormat('yyyy-MM-dd').format(e);
        } else if (_croDateMode == 'custom' && _croDateRange != null) {
          start = DateFormat('yyyy-MM-dd').format(_croDateRange!.start);
          end = DateFormat('yyyy-MM-dd').format(_croDateRange!.end);
        }

        final allFetched = await GuestService.getAllGuestsForReports(
          startDate: start,
          endDate: end,
          isSuperAdmin: isSuperAdmin,
        );
        if (isSuperAdmin) {
          final croIds = _croUsers.map((u) => u.id).toSet();
          final croNamesLower = _croUsers.map((u) => u.name.trim().toLowerCase()).toSet();
          rows = allFetched.where((g) {
            if (croIds.contains(g.createdBy)) return true;
            final hb = (g.handledBy ?? '').trim().toLowerCase();
            return hb.isNotEmpty && croNamesLower.contains(hb);
          }).toList();
        } else {
          rows = allFetched;
        }
      }

      if (mounted) {
        setState(() {
          _allReportRows = rows;
          _applyLocalFilters();
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _applyLocalFilters() {
    List<GuestVisit> filtered = List<GuestVisit>.from(_allReportRows);

    if (_currentTabKey == 'cro' && _selectedCroNames.isNotEmpty) {
      final selectedLower = _selectedCroNames.map((n) => n.trim().toLowerCase()).toSet();
      final selectedIds = _croUsers
          .where((u) => selectedLower.contains(u.name.trim().toLowerCase()))
          .map((u) => u.id)
          .toSet();
      filtered = filtered.where((g) {
        if (selectedIds.contains(g.createdBy)) return true;
        final hb = (g.handledBy ?? '').trim().toLowerCase();
        final cb = (g.createdByName ?? '').trim().toLowerCase();
        return (hb.isNotEmpty && selectedLower.contains(hb)) ||
            (cb.isNotEmpty && selectedLower.contains(cb));
      }).toList();
    }

    final dest = _selectedDonationDestination;
    if (dest != null && dest.isNotEmpty) {
      if (dest == 'Others') {
        filtered = filtered.where((g) {
          final d = (g.donationTo ?? '').trim();
          return d.isNotEmpty && d != 'Jamiul Futuh' && d != 'Shorbahana';
        }).toList();
      } else {
        filtered = filtered.where((g) => (g.donationTo ?? '').trim() == dest).toList();
      }
    }

    _reportRows = filtered;
  }

  String _getCroFilterLabel() {
    final now = DateTime.now();
    switch (_croDateMode) {
      case 'daily':
        return 'Daily (${DateFormat('dd MMM yyyy').format(now)})';
      case 'yesterday':
        return 'Yesterday (${DateFormat('dd MMM yyyy').format(now.subtract(const Duration(days: 1)))})';
      case 'date':
        return 'Date: ${DateFormat('dd MMM yyyy').format(_croSingleDate)}';
      case 'month':
        return DateFormat('MMMM yyyy').format(_monthlyDate);
      case 'custom':
        if (_croDateRange != null) {
          return '${DateFormat('dd MMM yyyy').format(_croDateRange!.start)} - ${DateFormat('dd MMM yyyy').format(_croDateRange!.end)}';
        }
        return 'Custom Date';
      default:
        return 'All Time';
    }
  }

  List<String> _getAvailableDestinations() {
    const baseOptions = ['Jamiul Futuh', 'Shorbahana'];
    final customSet = <String>{};
    for (final g in _allReportRows) {
      final d = (g.donationTo ?? '').trim();
      if (d.isNotEmpty && !baseOptions.contains(d) && d != 'Others') {
        customSet.add(d);
      }
    }
    final active = _selectedDonationDestination;
    if (active != null && active.isNotEmpty && !baseOptions.contains(active) && active != 'Others') {
      customSet.add(active);
    }
    final customList = customSet.toList()..sort();
    return [...baseOptions, ...customList, 'Others'];
  }

  Widget _buildDestinationFilterDropdown() {
    final options = _getAvailableDestinations();
    final validValue = (_selectedDonationDestination != null && options.contains(_selectedDonationDestination))
        ? _selectedDonationDestination
        : null;
    final accent = AppColors.adaptiveAccent(context);

    return Container(
      height: 34,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: validValue != null
            ? accent.withValues(alpha: 0.12)
            : Theme.of(context).colorScheme.surface,
        border: Border.all(color: accent, width: 1.2),
        borderRadius: BorderRadius.circular(20),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String?>(
          value: validValue,
          isDense: true,
          dropdownColor: Theme.of(context).colorScheme.surface,
          icon: Icon(Icons.arrow_drop_down, size: 18, color: accent),
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: accent),
          selectedItemBuilder: (context) {
            return [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.account_balance_outlined, size: 14, color: accent),
                  const SizedBox(width: 5),
                  Text(
                    'Select Destination',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: accent),
                  ),
                ],
              ),
              ...options.map(
                (dest) => Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.account_balance_outlined, size: 14, color: accent),
                    const SizedBox(width: 5),
                    Text(
                      dest,
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: accent),
                    ),
                  ],
                ),
              ),
            ];
          },
          onChanged: (val) {
            setState(() {
              _selectedDonationDestination = val;
              _applyLocalFilters();
            });
          },
          items: [
            DropdownMenuItem<String?>(
              value: null,
              child: Text(
                'All Destinations',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
            ),
            ...options.map((dest) {
              return DropdownMenuItem<String?>(
                value: dest,
                child: Text(
                  dest,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
              );
            }),
          ],
        ),
      ),
    );
  }

  // Set Date Range Presets
  void _setPresetDateRange(String preset) {
    final now = DateTime.now();
    DateTimeRange range;

    if (preset == 'Today') {
      range = DateTimeRange(start: now, end: now);
    } else if (preset == 'Yesterday') {
      final yest = now.subtract(const Duration(days: 1));
      range = DateTimeRange(start: yest, end: yest);
    } else if (preset == 'This Week') {
      final startOfWeek = now.subtract(Duration(days: now.weekday - 1));
      range = DateTimeRange(start: startOfWeek, end: now);
    } else if (preset == 'Last Month') {
      final startOfLastMonth = DateTime(now.year, now.month - 1, 1);
      final endOfLastMonth = DateTime(now.year, now.month, 0);
      range = DateTimeRange(start: startOfLastMonth, end: endOfLastMonth);
    } else {
      // This Month
      final startOfMonth = DateTime(now.year, now.month, 1);
      range = DateTimeRange(start: startOfMonth, end: now);
    }

    setState(() {
      if (_currentTabKey == 'cro') {
        if (preset == 'All Time') {
          _croDateMode = 'all';
        } else if (preset == 'Today') {
          _croDateMode = 'daily';
        } else if (preset == 'Yesterday') {
          _croDateMode = 'yesterday';
        } else if (preset == 'Last Month') {
          _croDateMode = 'custom';
          _croDateRange = range;
        } else {
          _croDateMode = 'custom';
          _croDateRange = range;
        }
      } else if (_currentTabKey == 'daily') {
        _dailyDate = range.start;
      } else if (_currentTabKey == 'monthly') {
        _monthlyDate = range.start;
      } else if (_currentTabKey == 'donations') {
        _donationDateRange = range;
      } else if (_currentTabKey == 'admin_perf') {
        _adminPerfDateRange = range;
      } else {
        _customDateRange = range;
      }
    });
    _loadReportData();
  }

  // Calculate Metrics
  double get _totalDonations => _reportRows.fold(0.0, (sum, g) => sum + g.donationAmount);
  double get _highestDonation => _reportRows.isEmpty
      ? 0.0
      : _reportRows.map((g) => g.donationAmount).reduce((a, b) => a > b ? a : b);

  Widget _buildPresetButton(String label) {
    return SizedBox(
      height: 34,
      child: OutlinedButton(
        onPressed: () => _setPresetDateRange(label),
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          minimumSize: Size.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
        ),
        child: Text(label),
      ),
    );
  }

  Widget _buildDatePicker(String label, DateTime? value, Function(DateTime) onSelect) {
    return InkWell(
      onTap: () async {
        final d = await showDatePicker(
          context: context,
          initialDate: value ?? DateTime.now(),
          firstDate: DateTime(2020),
          lastDate: DateTime.now(),
        );
        if (d != null) onSelect(d);
      },
      borderRadius: BorderRadius.circular(8),
      child: Container(
        height: 34,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          border: Border.all(color: AppColors.adaptiveAccent(context), width: 1.2),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              value != null ? DateFormat('dd MMM yyyy').format(value) : label,
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.adaptiveAccent(context)),
            ),
            const SizedBox(width: 4),
            Icon(Icons.arrow_drop_down, size: 16, color: AppColors.adaptiveAccent(context)),
          ],
        ),
      ),
    );
  }

  Widget _buildSelectMonthDropdown() {
    final now = DateTime.now();
    final List<Map<String, dynamic>> options = [
      {'key': '', 'label': 'Select Month'},
    ];

    for (int y = now.year; y >= now.year - 2; y--) {
      final maxM = (y == now.year) ? now.month : 12;
      for (int m = maxM; m >= 1; m--) {
        final dt = DateTime(y, m, 1);
        final key = DateFormat('yyyy-MM').format(dt);
        final label = DateFormat('MMMM yyyy').format(dt);
        options.add({'key': key, 'label': label, 'date': dt});
      }
    }

    final currentKey = DateFormat('yyyy-MM').format(_monthlyDate);
    final selectedKey = options.any((opt) => opt['key'] == currentKey) ? currentKey : '';

    return Container(
      height: 34,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        border: Border.all(color: AppColors.adaptiveAccent(context), width: 1.2),
        borderRadius: BorderRadius.circular(20),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: selectedKey,
          isDense: true,
          dropdownColor: Theme.of(context).colorScheme.surface,
          icon: Icon(Icons.arrow_drop_down, size: 18, color: AppColors.adaptiveAccent(context)),
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.adaptiveAccent(context)),
          onChanged: (val) {
            if (val == null || val.isEmpty) return;
            final match = options.firstWhere((opt) => opt['key'] == val, orElse: () => {});
            if (match.containsKey('date')) {
              final dt = match['date'] as DateTime;
              final startOfMonth = DateTime(dt.year, dt.month, 1);
              final endOfMonth = DateTime(dt.year, dt.month + 1, 0);
              setState(() {
                _monthlyDate = dt;
                final range = DateTimeRange(start: startOfMonth, end: endOfMonth);
                if (_currentTabKey == 'cro') {
                  _croDateMode = 'month';
                  _croDateRange = range;
                } else if (_currentTabKey == 'custom') {
                  _customDateRange = range;
                } else if (_currentTabKey == 'donations') {
                  _donationDateRange = range;
                } else if (_currentTabKey == 'admin_perf') {
                  _adminPerfDateRange = range;
                }
              });
              _loadReportData();
            }
          },
          items: options.map((opt) {
            return DropdownMenuItem<String>(
              value: opt['key'] as String,
              child: Text(opt['label'] as String),
            );
          }).toList(),
        ),
      ),
    );
  }

  void _showAdminSelectionDialog({bool croOnly = false}) {
    final List<Profile> sourceList = croOnly ? _croUsers : _adminUsers;
    final List<String> tempSelected = List<String>.from(croOnly ? _selectedCroNames : _selectedAdminNames);
    final searchCtrl = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final query = searchCtrl.text.toLowerCase().trim();
            final filteredAdmins = sourceList.where((u) => u.name.toLowerCase().contains(query)).toList();

            return AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              title: Row(
                children: [
                  Icon(croOnly ? Icons.support_agent_rounded : Icons.badge_outlined, color: AppColors.adaptiveAccent(context)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      croOnly ? 'Select CRO Admins' : 'Select Admin Names',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: 380,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: searchCtrl,
                      decoration: InputDecoration(
                        hintText: croOnly ? 'Search CRO name...' : 'Search admin name...',
                        prefixIcon: const Icon(Icons.search, size: 18),
                        isDense: true,
                        border: const OutlineInputBorder(),
                      ),
                      onChanged: (_) => setDialogState(() {}),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        TextButton.icon(
                          onPressed: () => setDialogState(() {
                            tempSelected.clear();
                            tempSelected.addAll(sourceList.map((u) => u.name));
                          }),
                          icon: const Icon(Icons.select_all, size: 16),
                          label: const Text('Select All', style: TextStyle(fontSize: 12)),
                        ),
                        TextButton.icon(
                          onPressed: () => setDialogState(() {
                            tempSelected.clear();
                          }),
                          icon: const Icon(Icons.deselect, size: 16),
                          label: const Text('Deselect All', style: TextStyle(fontSize: 12, color: Colors.red)),
                        ),
                      ],
                    ),
                    const Divider(height: 1),
                    const SizedBox(height: 6),
                    if (filteredAdmins.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(16),
                        child: Text('No matching accounts found.', style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
                      )
                    else
                      Flexible(
                        child: SingleChildScrollView(
                          child: Column(
                            children: filteredAdmins.map<Widget>((u) {
                              final isChecked = tempSelected.contains(u.name);
                              return CheckboxListTile(
                                dense: true,
                                visualDensity: VisualDensity.compact,
                                title: Text(
                                  '${u.name} (${u.shortRoleLabel})',
                                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
                                ),
                                value: isChecked,
                                activeColor: AppColors.accent,
                                onChanged: (val) {
                                  setDialogState(() {
                                    if (val == true) {
                                      tempSelected.add(u.name);
                                    } else {
                                      tempSelected.remove(u.name);
                                    }
                                  });
                                },
                              );
                            }).toList(),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(backgroundColor: AppColors.adaptiveAccent(context), foregroundColor: Colors.white),
                  onPressed: () {
                    setState(() {
                      if (croOnly) {
                        _selectedCroNames = List<String>.from(tempSelected);
                        _applyLocalFilters();
                      } else {
                        _selectedAdminNames = List<String>.from(tempSelected);
                      }
                    });
                    Navigator.pop(ctx);
                  },
                  child: const Text('Apply Selection'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = Provider.of<AuthProvider>(context);
    final isSuperAdmin = auth.isSuperAdmin;

    return Scaffold(
      appBar: AppBar(
        leading: buildQuickActionLeading(context),
        title: const Text('Reports Center'),
        bottom: TabBar(
          controller: _tabController,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          labelPadding: const EdgeInsets.symmetric(horizontal: 10),
          indicatorColor: AppColors.adaptiveAccent(context),
          labelColor: AppColors.adaptiveAccent(context),
          unselectedLabelColor: AppColors.adaptiveSecondary(context),
          labelStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
          unselectedLabelStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
          tabs: _tabKeys.map((k) {
            switch (k) {
              case 'daily':
                return const Tab(height: 36, text: 'Daily');
              case 'monthly':
                return const Tab(height: 36, text: 'Monthly');
              case 'custom':
                return const Tab(height: 36, text: 'Custom Range');
              case 'donations':
                return const Tab(height: 36, text: 'Donations');
              case 'admin_perf':
                return const Tab(height: 36, text: 'Admin Performance');
              case 'cro':
                return const Tab(height: 36, text: 'CRO Reports');
              default:
                return const Tab(height: 36, text: 'Report');
            }
          }).toList(),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 100),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Controls Bar: Filter Button + Compact Exports + Collapsible Filters
            Card(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        ElevatedButton.icon(
                          onPressed: () => setState(() => _isFiltersExpanded = !_isFiltersExpanded),
                          icon: const Icon(Icons.tune_rounded, size: 18),
                          label: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Text('Filter', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                              if (_selectedDonationDestination != null ||
                                  (_currentTabKey == 'cro' && _selectedCroNames.isNotEmpty)) ...[
                                const SizedBox(width: 6),
                                Container(
                                  width: 7,
                                  height: 7,
                                  decoration: const BoxDecoration(
                                    color: AppColors.accent,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                              ],
                              const SizedBox(width: 4),
                              Icon(
                                _isFiltersExpanded ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded,
                                size: 18,
                              ),
                            ],
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _isFiltersExpanded
                                ? AppColors.primary
                                : (Theme.of(context).brightness == Brightness.dark ? AppColors.darkSoftTile : AppColors.softTile),
                            foregroundColor: _isFiltersExpanded
                                ? Colors.white
                                : Theme.of(context).colorScheme.onSurface,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                        PopupMenuButton<String>(
                          tooltip: 'Download Report',
                          offset: const Offset(0, 44),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          onSelected: (value) async {
                            if (value == 'excel') {
                              final messenger = ScaffoldMessenger.of(context);
                              final path = await ExcelService.exportGuestsToExcel(_reportRows);
                              if (path != null && mounted) {
                                messenger.showSnackBar(
                                  SnackBar(content: Text('Exported Excel: $path')),
                                );
                              }
                            } else if (value == 'pdf') {
                              if (_currentTabKey == 'admin_perf') {
                                await ExportService.exportOutreachDepartmentPdf(
                                  filterLabel: DateFormat('MMMM yyyy').format(_monthlyDate),
                                  guests: _reportRows,
                                  events: _adminPerfEvents,
                                  selectedAdminNames: _selectedAdminNames,
                                  allUsers: _adminUsers,
                                );
                              } else if (_currentTabKey == 'cro') {
                                await ExportService.exportCroReportPdf(
                                  filterLabel: _getCroFilterLabel(),
                                  guests: _reportRows,
                                  croUsers: _croUsers,
                                  selectedCroNames: _selectedCroNames,
                                );
                              } else if (_currentTabKey == 'donations') {
                                await ExportService.exportDonationsPdf(
                                  reportTitle: _selectedDonationDestination != null
                                      ? 'Donations Report ($_selectedDonationDestination)'
                                      : 'Donations Report',
                                  guests: _reportRows,
                                );
                              } else {
                                if (_reportRows.isNotEmpty) PdfService.printReceipt(_reportRows.first);
                              }
                            }
                          },
                          itemBuilder: (_) => const [
                            PopupMenuItem<String>(
                              value: 'excel',
                              child: Row(
                                children: [
                                  Icon(Icons.table_view_rounded, color: AppColors.accent, size: 18),
                                  SizedBox(width: 10),
                                  Text('Excel', style: TextStyle(fontWeight: FontWeight.w600)),
                                ],
                              ),
                            ),
                            PopupMenuItem<String>(
                              value: 'pdf',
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
                    AnimatedSize(
                      duration: const Duration(milliseconds: 240),
                      curve: Curves.easeOutCubic,
                      alignment: Alignment.topCenter,
                      child: !_isFiltersExpanded
                          ? const SizedBox.shrink()
                          : Padding(
                              padding: const EdgeInsets.only(top: 12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Divider(height: 1),
                                  const SizedBox(height: 12),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    crossAxisAlignment: WrapCrossAlignment.center,
                                    children: [
                                      if (_currentTabKey == 'daily') ...[
                                        _buildPresetButton('Today'),
                                        _buildPresetButton('Yesterday'),
                                      ] else if (_currentTabKey == 'monthly') ...[
                                        _buildPresetButton('This Month'),
                                        _buildPresetButton('Last Month'),
                                        _buildSelectMonthDropdown(),
                                      ] else if (_currentTabKey == 'admin_perf') ...[
                                        _buildPresetButton('Today'),
                                        _buildPresetButton('Yesterday'),
                                        _buildPresetButton('This Week'),
                                        _buildPresetButton('This Month'),
                                        _buildSelectMonthDropdown(),
                                        _buildDatePicker('Start Date', _adminPerfDateRange?.start, (date) {
                                          setState(() {
                                            _adminPerfDateRange = DateTimeRange(start: date, end: _adminPerfDateRange?.end ?? date);
                                          });
                                          _loadReportData();
                                        }),
                                        const Text('›', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                                        _buildDatePicker('End Date', _adminPerfDateRange?.end, (date) {
                                          setState(() {
                                            _adminPerfDateRange = DateTimeRange(start: _adminPerfDateRange?.start ?? date, end: date);
                                          });
                                          _loadReportData();
                                        }),
                                        OutlinedButton.icon(
                                          onPressed: () => _showAdminSelectionDialog(),
                                          icon: Icon(Icons.check_box_outlined, size: 16, color: AppColors.adaptiveAccent(context)),
                                          label: Text(
                                            _selectedAdminNames.isEmpty
                                                ? 'Select Admins (All)'
                                                : '${_selectedAdminNames.length} Admin(s) Selected',
                                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.adaptiveAccent(context)),
                                          ),
                                          style: OutlinedButton.styleFrom(
                                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                            side: BorderSide(color: AppColors.adaptiveAccent(context), width: 1.2),
                                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                                          ),
                                        ),
                                      ] else if (_currentTabKey == 'cro') ...[
                                        _buildPresetButton('All Time'),
                                        _buildPresetButton('Today'),
                                        _buildPresetButton('Yesterday'),
                                        _buildDatePicker(
                                          'Select Date',
                                          _croDateMode == 'date' ? _croSingleDate : null,
                                          (date) {
                                            setState(() {
                                              _croDateMode = 'date';
                                              _croSingleDate = date;
                                            });
                                            _loadReportData();
                                          },
                                        ),
                                        _buildSelectMonthDropdown(),
                                        _buildDatePicker(
                                          'Start Date',
                                          _croDateMode == 'custom' ? _croDateRange?.start : null,
                                          (date) {
                                            setState(() {
                                              _croDateMode = 'custom';
                                              _croDateRange = DateTimeRange(start: date, end: _croDateRange?.end ?? date);
                                            });
                                            _loadReportData();
                                          },
                                        ),
                                        const Text('›', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                                        _buildDatePicker(
                                          'End Date',
                                          _croDateMode == 'custom' ? _croDateRange?.end : null,
                                          (date) {
                                            setState(() {
                                              _croDateMode = 'custom';
                                              _croDateRange = DateTimeRange(start: _croDateRange?.start ?? date, end: date);
                                            });
                                            _loadReportData();
                                          },
                                        ),
                                        if (isSuperAdmin)
                                          OutlinedButton.icon(
                                            onPressed: () => _showAdminSelectionDialog(croOnly: true),
                                            icon: const Icon(Icons.checklist_rounded, size: 16, color: Color(0xFF2563EB)),
                                            label: Text(
                                              _selectedCroNames.isEmpty
                                                  ? 'Select CRO Admins (All)'
                                                  : '${_selectedCroNames.length} CRO(s) Selected',
                                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF2563EB)),
                                            ),
                                            style: OutlinedButton.styleFrom(
                                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                              side: const BorderSide(color: Color(0xFF2563EB), width: 1.2),
                                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                                            ),
                                          ),
                                      ] else ...[
                                        _buildPresetButton('Today'),
                                        _buildPresetButton('Yesterday'),
                                        _buildPresetButton('This Week'),
                                        _buildPresetButton('This Month'),
                                        _buildSelectMonthDropdown(),
                                        _buildDatePicker('Start Date', _currentTabKey == 'donations' ? _donationDateRange?.start : _customDateRange?.start, (date) {
                                          setState(() {
                                            if (_currentTabKey == 'donations') {
                                              _donationDateRange = DateTimeRange(start: date, end: _donationDateRange?.end ?? date);
                                            } else {
                                              _customDateRange = DateTimeRange(start: date, end: _customDateRange?.end ?? date);
                                            }
                                          });
                                          _loadReportData();
                                        }),
                                        const Text('›', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                                        _buildDatePicker('End Date', _currentTabKey == 'donations' ? _donationDateRange?.end : _customDateRange?.end, (date) {
                                          setState(() {
                                            if (_currentTabKey == 'donations') {
                                              _donationDateRange = DateTimeRange(start: _donationDateRange?.start ?? date, end: date);
                                            } else {
                                              _customDateRange = DateTimeRange(start: _customDateRange?.start ?? date, end: date);
                                            }
                                          });
                                          _loadReportData();
                                        }),
                                      ],
                                      _buildDestinationFilterDropdown(),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),

            // Summary Metric Cards
            Row(
              children: [
                Expanded(
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Total Donations', style: TextStyle(color: AppColors.adaptiveSecondary(context), fontSize: 14)),
                          const SizedBox(height: 6),
                          Text(
                            AppUtils.formatCurrency(_totalDonations),
                            style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: AppColors.adaptiveOnCard(context)),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _currentTabKey == 'donations'
                                ? 'Highest Donation'
                                : (_currentTabKey == 'cro' ? 'Total CRO Guests' : 'Total Guests'),
                            style: TextStyle(color: AppColors.adaptiveSecondary(context), fontSize: 14),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _currentTabKey == 'donations'
                                ? AppUtils.formatCurrency(_highestDonation)
                                : _reportRows.length.toString(),
                            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: AppColors.accent),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),

            // CRO Admin Summary Card (shown on CRO Reports tab)
            if (_currentTabKey == 'cro' && !_isLoading && isSuperAdmin) ...[
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'CRO Admin Summary',
                            style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                          ),
                          Text(
                            _getCroFilterLabel(),
                            style: TextStyle(fontSize: 12, color: AppColors.adaptiveSecondary(context)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      if (_croUsers.isEmpty)
                        const Text('No Customer Relation Officer accounts found.')
                      else
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: DataTable(
                            columns: const [
                              DataColumn(label: Text('CRO Name', style: TextStyle(fontWeight: FontWeight.bold))),
                              DataColumn(label: Text('Guests', style: TextStyle(fontWeight: FontWeight.bold))),
                              DataColumn(label: Text('Donations (₹)', style: TextStyle(fontWeight: FontWeight.bold))),
                            ],
                            rows: _croUsers
                                .where((u) => _selectedCroNames.isEmpty || _selectedCroNames.contains(u.name))
                                .map((cro) {
                              final matching = _reportRows.where((g) {
                                return g.createdBy == cro.id ||
                                    (g.handledBy ?? '').trim().toLowerCase() == cro.name.trim().toLowerCase();
                              }).toList();
                              final sum = matching.fold(0.0, (s, g) => s + g.donationAmount);
                              return DataRow(
                                cells: [
                                  DataCell(Text(cro.name, style: const TextStyle(fontWeight: FontWeight.w600))),
                                  DataCell(Text('${matching.length}', style: const TextStyle(fontWeight: FontWeight.bold))),
                                  DataCell(Text(AppUtils.formatCurrency(sum))),
                                ],
                              );
                            }).toList(),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],

            // Report Detailed Table
            _isLoading
                ? const Center(child: Padding(padding: EdgeInsets.all(40), child: PacmanLoader()))
                : _reportRows.isEmpty
                    ? const Center(child: Padding(padding: EdgeInsets.all(40), child: Text('No records found for selected period.')))
                    : Card(
                        child: Scrollbar(
                          controller: _hScrollController,
                          thumbVisibility: true,
                          trackVisibility: true,
                          thickness: 8.0,
                          radius: const Radius.circular(4),
                          child: SingleChildScrollView(
                            controller: _hScrollController,
                            scrollDirection: Axis.horizontal,
                            child: DataTable(
                              columns: const [
                                DataColumn(label: Text('Guest Name', style: TextStyle(fontWeight: FontWeight.bold))),
                                DataColumn(label: Text('Phone', style: TextStyle(fontWeight: FontWeight.bold))),
                                DataColumn(label: Text('Address', style: TextStyle(fontWeight: FontWeight.bold))),
                                DataColumn(label: Text('Location', style: TextStyle(fontWeight: FontWeight.bold))),
                                DataColumn(label: Text('Purpose', style: TextStyle(fontWeight: FontWeight.bold))),
                                DataColumn(label: Text('Donation (₹)', style: TextStyle(fontWeight: FontWeight.bold))),
                                DataColumn(label: Text('Donation To', style: TextStyle(fontWeight: FontWeight.bold))),
                                DataColumn(label: Text('Receipt No', style: TextStyle(fontWeight: FontWeight.bold))),
                                DataColumn(label: Text('Handled By', style: TextStyle(fontWeight: FontWeight.bold))),
                                DataColumn(label: Text('Date', style: TextStyle(fontWeight: FontWeight.bold))),
                              ],
                              rows: _reportRows.map((g) {
                                return DataRow(
                                  cells: [
                                    DataCell(Text(g.guestName, style: const TextStyle(fontWeight: FontWeight.bold))),
                                    DataCell(Text(g.phoneNumber)),
                                    DataCell(Text(g.place)),
                                    DataCell(Text(g.isInternational ? (g.country ?? 'Intl') : (g.state ?? g.district))),
                                    DataCell(Text(g.purpose.trim().isEmpty ? '-' : g.purpose)),
                                    DataCell(Text(g.donationAmount > 0 ? AppUtils.formatCurrency(g.donationAmount) : '-')),
                                    DataCell(Text((g.donationTo != null && g.donationTo!.trim().isNotEmpty) ? g.donationTo! : '-')),
                                    DataCell(Text(g.receiptNo ?? '-')),
                                    DataCell(Text(g.handledBy ?? '-')),
                                    DataCell(Text(AppUtils.formatDate(g.createdAt))),
                                  ],
                                );
                              }).toList(),
                            ),
                          ),
                        ),
                      ),
          ],
        ),
      ),
    );
  }
}

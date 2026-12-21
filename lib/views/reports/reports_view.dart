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
  const ReportsView({super.key});

  @override
  State<ReportsView> createState() => _ReportsViewState();
}

class _ReportsViewState extends State<ReportsView> with SingleTickerProviderStateMixin {
  late TabController _tabController;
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

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 5, vsync: this);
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
    final isSuperAdmin = Provider.of<AuthProvider>(context, listen: false).isSuperAdmin;

    try {
      List<GuestVisit> rows = [];
      final int index = _tabController.index;

      if (index == 0) {
        // Daily
        final dateStr = DateFormat('yyyy-MM-dd').format(_dailyDate);
        rows = await GuestService.getAllGuestsForReports(
          startDate: dateStr,
          endDate: dateStr,
          isSuperAdmin: isSuperAdmin,
        );
      } else if (index == 1) {
        // Monthly
        final startOfMonth = DateTime(_monthlyDate.year, _monthlyDate.month, 1);
        final endOfMonth = DateTime(_monthlyDate.year, _monthlyDate.month + 1, 0);
        rows = await GuestService.getAllGuestsForReports(
          startDate: DateFormat('yyyy-MM-dd').format(startOfMonth),
          endDate: DateFormat('yyyy-MM-dd').format(endOfMonth),
          isSuperAdmin: isSuperAdmin,
        );
      } else if (index == 2) {
        // Custom Range
        final start = _customDateRange?.start != null ? DateFormat('yyyy-MM-dd').format(_customDateRange!.start) : null;
        final end = _customDateRange?.end != null ? DateFormat('yyyy-MM-dd').format(_customDateRange!.end) : null;
        rows = await GuestService.getAllGuestsForReports(
          startDate: start,
          endDate: end,
          isSuperAdmin: isSuperAdmin,
        );
      } else if (index == 3) {
        // Donation
        final start = _donationDateRange?.start != null ? DateFormat('yyyy-MM-dd').format(_donationDateRange!.start) : null;
        final end = _donationDateRange?.end != null ? DateFormat('yyyy-MM-dd').format(_donationDateRange!.end) : null;
        rows = await GuestService.getAllGuestsForReports(
          startDate: start,
          endDate: end,
          onlyDonations: true,
          isSuperAdmin: isSuperAdmin,
        );
        rows.sort((a, b) => b.donationAmount.compareTo(a.donationAmount));
      } else if (index == 4) {
        // Admin Performance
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
        _adminPerfEvents = events.where((e) => DateFormat('yyyy-MM-dd').format(e.eventDate).compareTo(startStr) >= 0 && DateFormat('yyyy-MM-dd').format(e.eventDate).compareTo(endStr) <= 0).toList();
        if (_adminUsers.isEmpty) {
          _adminUsers = await SupabaseService.getUsers();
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
    final dest = _selectedDonationDestination;
    if (dest == null || dest.isEmpty) {
      _reportRows = List<GuestVisit>.from(_allReportRows);
      return;
    }
    if (dest == 'Others') {
      _reportRows = _allReportRows.where((g) {
        final d = (g.donationTo ?? '').trim();
        return d.isNotEmpty && d != 'Jamiul Futuh' && d != 'Shorbahana';
      }).toList();
      return;
    }
    _reportRows = _allReportRows.where((g) => (g.donationTo ?? '').trim() == dest).toList();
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
      if (_tabController.index == 0) {
        _dailyDate = range.start;
      } else if (_tabController.index == 1) {
        _monthlyDate = range.start;
      } else if (_tabController.index == 3) {
        _donationDateRange = range;
      } else if (_tabController.index == 4) {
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
                if (_tabController.index == 2) {
                  _customDateRange = range;
                } else if (_tabController.index == 3) {
                  _donationDateRange = range;
                } else if (_tabController.index == 4) {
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

  void _showAdminSelectionDialog() {
    final List<String> tempSelected = List<String>.from(_selectedAdminNames);
    final searchCtrl = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final query = searchCtrl.text.toLowerCase().trim();
            final filteredAdmins = _adminUsers.where((u) => u.name.toLowerCase().contains(query)).toList();

            return AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              title: Row(
                children: [
                  Icon(Icons.badge_outlined, color: AppColors.adaptiveAccent(context)),
                  const SizedBox(width: 10),
                  const Text('Select Admin Names', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                ],
              ),
              content: SizedBox(
                width: 380,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: searchCtrl,
                      decoration: const InputDecoration(
                        hintText: 'Search admin name...',
                        prefixIcon: Icon(Icons.search, size: 18),
                        isDense: true,
                        border: OutlineInputBorder(),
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
                            tempSelected.addAll(_adminUsers.map((u) => u.name));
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
                    Flexible(
                      child: SingleChildScrollView(
                        child: Column(
                          children: filteredAdmins.map<Widget>((u) {
                            final isChecked = tempSelected.contains(u.name);
                            return CheckboxListTile(
                              dense: true,
                              visualDensity: VisualDensity.compact,
                              title: Text(
                                '${u.name} (${u.role == "super_admin" ? "Super Admin" : "Sub Admin"})',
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
                      _selectedAdminNames = List<String>.from(tempSelected);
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
    final isSuperAdmin = Provider.of<AuthProvider>(context).isSuperAdmin;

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
          tabs: [
            const Tab(height: 36, text: 'Daily'),
            const Tab(height: 36, text: 'Monthly'),
            const Tab(height: 36, text: 'Custom Range'),
            const Tab(height: 36, text: 'Donations'),
            if (isSuperAdmin) const Tab(height: 36, text: 'Admin Performance'),
          ],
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
                              if (_selectedDonationDestination != null) ...[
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
                              if (_tabController.index == 4) {
                                await ExportService.exportOutreachDepartmentPdf(
                                  filterLabel: DateFormat('MMMM yyyy').format(_monthlyDate),
                                  guests: _reportRows,
                                  events: _adminPerfEvents,
                                  selectedAdminNames: _selectedAdminNames,
                                );
                              } else if (_tabController.index == 3) {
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
                                      if (_tabController.index == 0) ...[
                                        _buildPresetButton('Today'),
                                        _buildPresetButton('Yesterday'),
                                      ] else if (_tabController.index == 1) ...[
                                        _buildPresetButton('This Month'),
                                        _buildPresetButton('Last Month'),
                                        _buildSelectMonthDropdown(),
                                      ] else if (_tabController.index == 4) ...[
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
                                          onPressed: _showAdminSelectionDialog,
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
                                      ] else ...[
                                        _buildPresetButton('Today'),
                                        _buildPresetButton('Yesterday'),
                                        _buildPresetButton('This Week'),
                                        _buildPresetButton('This Month'),
                                        _buildSelectMonthDropdown(),
                                        _buildDatePicker('Start Date', _tabController.index == 3 ? _donationDateRange?.start : _customDateRange?.start, (date) {
                                          setState(() {
                                            if (_tabController.index == 3) {
                                              _donationDateRange = DateTimeRange(start: date, end: _donationDateRange?.end ?? date);
                                            } else {
                                              _customDateRange = DateTimeRange(start: date, end: _customDateRange?.end ?? date);
                                            }
                                          });
                                          _loadReportData();
                                        }),
                                        const Text('›', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                                        _buildDatePicker('End Date', _tabController.index == 3 ? _donationDateRange?.end : _customDateRange?.end, (date) {
                                          setState(() {
                                            if (_tabController.index == 3) {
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
                            _tabController.index == 3 ? 'Highest Donation' : 'Total Guests',
                            style: TextStyle(color: AppColors.adaptiveSecondary(context), fontSize: 14),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _tabController.index == 3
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
                                    DataCell(Text(g.purpose)),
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

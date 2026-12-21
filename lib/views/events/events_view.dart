import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../config/constants.dart';
import '../../core/responsive_layout.dart';
import '../../core/utils.dart';
import '../../core/widgets/pacman_loader.dart';
import '../../models/event_model.dart';
import '../../models/profile.dart';
import '../../providers/auth_provider.dart';
import '../../services/event_service.dart';
import '../../services/export_service.dart';
import '../../services/notification_service.dart';
import '../../services/pdf_service.dart';
import '../../services/supabase_service.dart';
import 'add_event_view.dart';

class EventsView extends StatefulWidget {
  const EventsView({super.key});

  @override
  State<EventsView> createState() => _EventsViewState();
}

class _EventsViewState extends State<EventsView> {
  bool _isLoading = true;
  List<EventModel> _allEvents = [];
  List<EventModel> _filteredEvents = [];
  List<Profile> _adminUsers = [];
  List<String> _selectedHandledByAdmins = [];

  final TextEditingController _searchController = TextEditingController();
  final TextEditingController _startDateController = TextEditingController();
  final TextEditingController _endDateController = TextEditingController();
  String? _selectedQuickFilter;
  String? _selectedMonthYearKey;
  bool _isFiltersExpanded = false;

  // Available Export Columns
  final List<Map<String, String>> _availableColumns = [
    {'key': 'eventName', 'label': 'Event Name'},
    {'key': 'eventDate', 'label': 'Event Date'},
    {'key': 'eventPlace', 'label': 'Location / Place'},
    {'key': 'membersCount', 'label': 'Attendees / Members'},
    {'key': 'organizedBy', 'label': 'Organized By'},
    {'key': 'handledBy', 'label': 'Handled By'},
    {'key': 'remarks', 'label': 'Remarks'},
  ];

  late Map<String, bool> _selectedExportColumns;

  @override
  void initState() {
    super.initState();
    _selectedExportColumns = {for (var col in _availableColumns) col['key']!: true};
    _loadEvents();
  }

  // Super Admin Edit Event Dialog
  Future<void> _showEditEventDialog(EventModel event) async {
    final nameCtrl = TextEditingController(text: event.eventName);
    final placeCtrl = TextEditingController(text: event.eventPlace);
    final countCtrl = TextEditingController(text: event.membersCount.toString());
    final orgCtrl = TextEditingController(text: event.organizedBy);
    final handledCtrl = TextEditingController(text: event.handledBy);
    final remarksCtrl = TextEditingController(text: event.remarks ?? '');
    DateTime selectedDate = event.eventDate;

    await showDialog(
      context: context,
      builder: (ctx) {
        bool isSubmitting = false;
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              title: Row(
                children: [
                  Icon(Icons.edit_note_rounded, color: AppColors.adaptiveAccent(context)),
                  const SizedBox(width: 10),
                  const Text('Edit Event Details', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                ],
              ),
              content: SingleChildScrollView(
                child: SizedBox(
                  width: 450,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextField(
                        controller: nameCtrl,
                        decoration: const InputDecoration(labelText: 'Event Name*', border: OutlineInputBorder()),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: placeCtrl,
                        decoration: const InputDecoration(labelText: 'Venue / Place*', border: OutlineInputBorder()),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: countCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(labelText: 'Attendees Count*', border: OutlineInputBorder()),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: InkWell(
                              onTap: () async {
                                final d = await showDatePicker(
                                  context: context,
                                  initialDate: selectedDate,
                                  firstDate: DateTime(2020),
                                  lastDate: DateTime(2030),
                                );
                                if (d != null) {
                                  setDialogState(() => selectedDate = d);
                                }
                              },
                              child: Container(
                                height: 55,
                                padding: const EdgeInsets.symmetric(horizontal: 12),
                                decoration: BoxDecoration(
                                  border: Border.all(color: Colors.grey.shade400),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Row(
                                  children: [
                                    Icon(Icons.calendar_today, size: 16, color: AppColors.adaptiveAccent(context)),
                                    const SizedBox(width: 8),
                                    Text(DateFormat('yyyy-MM-dd').format(selectedDate), style: const TextStyle(fontSize: 13)),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: orgCtrl,
                        decoration: const InputDecoration(labelText: 'Organized By*', border: OutlineInputBorder()),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: handledCtrl,
                        decoration: const InputDecoration(labelText: 'Handled By*', border: OutlineInputBorder()),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: remarksCtrl,
                        maxLines: 2,
                        decoration: const InputDecoration(labelText: 'Remarks / Notes', border: OutlineInputBorder()),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: isSubmitting
                      ? null
                      : () async {
                          if (nameCtrl.text.trim().isEmpty || placeCtrl.text.trim().isEmpty) {
                            AppUtils.showSnackBar(context, 'Please enter event name and place', isError: true);
                            return;
                          }
                          setDialogState(() => isSubmitting = true);
                          try {
                            await EventService.updateEvent(event.id, {
                              'event_name': nameCtrl.text.trim(),
                              'event_place': placeCtrl.text.trim(),
                              'members_count': int.tryParse(countCtrl.text.trim()) ?? event.membersCount,
                              'organized_by': orgCtrl.text.trim(),
                              'handled_by': handledCtrl.text.trim(),
                              'remarks': remarksCtrl.text.trim(),
                              'event_date': selectedDate.toIso8601String().split('T')[0],
                            });
                            if (context.mounted) {
                              Navigator.pop(ctx);
                              AppUtils.showSnackBar(context, 'Event details updated successfully!');
                              _loadEvents();
                            }
                          } catch (e) {
                            if (context.mounted) AppUtils.showSnackBar(context, 'Update failed: $e', isError: true);
                          } finally {
                            if (context.mounted) setDialogState(() => isSubmitting = false);
                          }
                        },
                  style: ElevatedButton.styleFrom(backgroundColor: AppColors.adaptiveAccent(context), foregroundColor: Colors.white),
                  child: const Text('Save Changes'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  // Super Admin Send Remark / Comment Dialog on Event
  Future<void> _showSendRemarkDialog(EventModel event) async {
    final remarkCtrl = TextEditingController(text: event.remarks ?? '');
    final superAdminName = Provider.of<AuthProvider>(context, listen: false).profile?.name ?? 'Super Admin';

    await showDialog(
      context: context,
      builder: (ctx) {
        bool isSubmitting = false;
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              title: Row(
                children: [
                  Icon(Icons.comment_rounded, color: AppColors.adaptiveAccent(context)),
                  const SizedBox(width: 10),
                  const Text('Add Remark / Feedback', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                ],
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Event: "${event.eventName}"', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                  const SizedBox(height: 4),
                  Text('Handled by: ${event.handledBy}', style: const TextStyle(fontSize: 12, color: Colors.grey)),
                  const SizedBox(height: 14),
                  TextField(
                    controller: remarkCtrl,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      hintText: 'Type your remark, thank you note, or instructions...',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
                ElevatedButton.icon(
                  onPressed: isSubmitting
                      ? null
                      : () async {
                          final text = remarkCtrl.text.trim();
                          if (text.isEmpty) {
                            AppUtils.showSnackBar(context, 'Please enter a remark comment', isError: true);
                            return;
                          }
                          setDialogState(() => isSubmitting = true);
                          try {
                            // Update remarks in Supabase
                            await EventService.updateEvent(event.id, {'remarks': text});

                            // If event creator ID is present, notify them!
                            if (event.createdBy != null && event.createdBy!.isNotEmpty) {
                              await NotificationService.sendRemarkToAdmin(
                                targetUserId: event.createdBy!,
                                remarkText: text,
                                superAdminName: superAdminName,
                                recordTitle: 'Event: ${event.eventName}',
                              );
                            }

                            if (context.mounted) {
                              Navigator.pop(ctx);
                              AppUtils.showSnackBar(context, 'Remark saved & notification sent to admin!');
                              _loadEvents();
                            }
                          } catch (e) {
                            if (context.mounted) AppUtils.showSnackBar(context, 'Failed to send remark: $e', isError: true);
                          } finally {
                            if (context.mounted) setDialogState(() => isSubmitting = false);
                          }
                        },
                  icon: const Icon(Icons.send_rounded, size: 16),
                  label: const Text('Send Remark'),
                  style: ElevatedButton.styleFrom(backgroundColor: AppColors.adaptiveAccent(context), foregroundColor: Colors.white),
                ),
              ],
            );
          },
        );
      },
    );
  }

  // Super Admin Delete Event Dialog
  Future<void> _showDeleteEventDialog(EventModel event) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: Colors.red),
            SizedBox(width: 10),
            Text('Delete Event?', style: TextStyle(fontWeight: FontWeight.bold)),
          ],
        ),
        content: Text('Are you sure you want to delete "${event.eventName}"? This action cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white),
            child: const Text('Delete Event'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      try {
        await EventService.deleteEvent(event.id);
        if (mounted) {
          AppUtils.showSnackBar(context, 'Event deleted successfully');
          _loadEvents();
        }
      } catch (e) {
        if (mounted) AppUtils.showSnackBar(context, 'Failed to delete event: $e', isError: true);
      }
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    _startDateController.dispose();
    _endDateController.dispose();
    super.dispose();
  }

  Future<void> _loadEvents() async {
    final isSuperAdmin = Provider.of<AuthProvider>(context, listen: false).isSuperAdmin;
    setState(() => _isLoading = true);
    try {
      final list = await EventService.getEvents(isSuperAdmin);
      final users = await SupabaseService.getUsers();
      if (mounted) {
        setState(() {
          _allEvents = list;
          _adminUsers = users;
          _applyFilters();
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _applyFilters() {
    final query = _searchController.text.trim().toLowerCase();
    final startDateStr = _startDateController.text.trim();
    final endDateStr = _endDateController.text.trim();

    DateTime? startDate;
    DateTime? endDate;

    if (startDateStr.isNotEmpty) {
      try {
        startDate = DateTime.parse(startDateStr);
      } catch (_) {}
    }
    if (endDateStr.isNotEmpty) {
      try {
        endDate = DateTime.parse(endDateStr).add(const Duration(days: 1)).subtract(const Duration(milliseconds: 1));
      } catch (_) {}
    }

    setState(() {
      _filteredEvents = _allEvents.where((e) {
        // Search Filter
        if (query.isNotEmpty) {
          final nameMatch = e.eventName.toLowerCase().contains(query);
          final placeMatch = e.eventPlace.toLowerCase().contains(query);
          final orgMatch = e.organizedBy.toLowerCase().contains(query);
          final handledMatch = e.handledBy.toLowerCase().contains(query);
          if (!nameMatch && !placeMatch && !orgMatch && !handledMatch) return false;
        }

        // Multi-Select Admin Filter
        if (_selectedHandledByAdmins.isNotEmpty) {
          final matchesHandled = _selectedHandledByAdmins.any((adminName) =>
            e.handledBy.toLowerCase().trim() == adminName.toLowerCase().trim()
          );
          if (!matchesHandled) return false;
        }

        // Date Range Filter
        if (startDate != null && e.eventDate.isBefore(startDate)) return false;
        if (endDate != null && e.eventDate.isAfter(endDate)) return false;

        return true;
      }).toList();
    });
  }

  void _applyQuickDateFilter(String type) {
    final now = DateTime.now();
    setState(() {
      _selectedQuickFilter = type;
      if (type == 'today') {
        final dateStr = DateFormat('yyyy-MM-dd').format(now);
        _startDateController.text = dateStr;
        _endDateController.text = dateStr;
      } else if (type == 'yesterday') {
        final yest = now.subtract(const Duration(days: 1));
        final dateStr = DateFormat('yyyy-MM-dd').format(yest);
        _startDateController.text = dateStr;
        _endDateController.text = dateStr;
      } else if (type == 'month') {
        final startOfMonth = DateTime(now.year, now.month, 1);
        final endOfMonth = DateTime(now.year, now.month + 1, 0);
        _startDateController.text = DateFormat('yyyy-MM-dd').format(startOfMonth);
        _endDateController.text = DateFormat('yyyy-MM-dd').format(endOfMonth);
      }
      _applyFilters();
    });
  }

  void _clearFilters() {
    setState(() {
      _searchController.clear();
      _startDateController.clear();
      _endDateController.clear();
      _selectedQuickFilter = null;
      _selectedMonthYearKey = null;
      _selectedHandledByAdmins.clear();
      _applyFilters();
    });
  }

  List<Map<String, String>> _generateMonthYearOptions() {
    final List<Map<String, String>> options = [
      {'key': '', 'label': '📅 Select Month'},
    ];

    final Set<String> keys = {};
    for (final e in _allEvents) {
      final key = DateFormat('yyyy-MM').format(e.eventDate);
      keys.add(key);
    }

    final now = DateTime.now();
    for (int i = 0; i < 24; i++) {
      final dt = DateTime(now.year, now.month - i, 1);
      final key = DateFormat('yyyy-MM').format(dt);
      keys.add(key);
    }

    final sortedKeys = keys.toList()..sort((a, b) => b.compareTo(a));

    for (final key in sortedKeys) {
      final parts = key.split('-');
      final year = int.parse(parts[0]);
      final month = int.parse(parts[1]);
      final dt = DateTime(year, month, 1);
      final label = DateFormat('MMMM yyyy').format(dt);
      options.add({'key': key, 'label': label});
    }

    return options;
  }

  void _onMonthYearSelected(String? key) {
    setState(() {
      _selectedMonthYearKey = key;
      _selectedQuickFilter = null;

      if (key == null || key.isEmpty) {
        _startDateController.clear();
        _endDateController.clear();
      } else {
        final parts = key.split('-');
        final year = int.parse(parts[0]);
        final month = int.parse(parts[1]);

        final start = DateTime(year, month, 1);
        final end = DateTime(year, month + 1, 0);

        _startDateController.text = DateFormat('yyyy-MM-dd').format(start);
        _endDateController.text = DateFormat('yyyy-MM-dd').format(end);
      }
      _applyFilters();
    });
  }

  Widget _buildSelectMonthDropdown() {
    final options = _generateMonthYearOptions();
    final isSelected = _selectedMonthYearKey != null && _selectedMonthYearKey!.isNotEmpty;

    return Container(
      height: 38,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        border: Border.all(
          color: isSelected ? AppColors.accent : (Theme.of(context).brightness == Brightness.dark ? AppColors.darkBorder : AppColors.border),
          width: isSelected ? 1.8 : 1.2,
        ),
        borderRadius: BorderRadius.circular(8),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: _selectedMonthYearKey ?? '',
          isDense: true,
          dropdownColor: Theme.of(context).colorScheme.surface,
          icon: Icon(Icons.arrow_drop_down, size: 18, color: Theme.of(context).colorScheme.onSurfaceVariant),
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: isSelected ? AppColors.adaptiveAccent(context) : Theme.of(context).colorScheme.onSurface,
          ),
          onChanged: _onMonthYearSelected,
          items: options.map((opt) {
            return DropdownMenuItem<String>(
              value: opt['key']!,
              child: Text(opt['label']!),
            );
          }).toList(),
        ),
      ),
    );
  }

  void _showAdminSelectionDialog() {
    final List<String> tempSelected = List<String>.from(_selectedHandledByAdmins);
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
                          children: filteredAdmins.map((u) {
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
                  onPressed: () {
                    setState(() {
                      _selectedHandledByAdmins = tempSelected;
                      _applyFilters();
                    });
                    Navigator.pop(ctx);
                  },
                  style: ElevatedButton.styleFrom(backgroundColor: AppColors.adaptiveAccent(context), foregroundColor: Colors.white),
                  child: Text('Apply Filter (${tempSelected.length})'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildAdminPerformanceButton() {
    return Tooltip(
      message: 'Admin Performance',
      child: InkWell(
        onTap: _showAdminPerformanceModalDialog,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: Theme.of(context).brightness == Brightness.dark ? AppColors.darkSoftTile : AppColors.primary,
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Icon(Icons.analytics_outlined, size: 20, color: Colors.white),
        ),
      ),
    );
  }

  void _showAdminPerformanceModalDialog() {
    final Map<String, List<EventModel>> eventsByAdmin = {};
    for (final e in _filteredEvents) {
      final name = e.handledBy.trim().isNotEmpty ? e.handledBy.trim() : 'Unknown';
      if (!eventsByAdmin.containsKey(name)) {
        eventsByAdmin[name] = [];
      }
      eventsByAdmin[name]!.add(e);
    }

    final totalEvents = _filteredEvents.length;
    final totalAttendees = _filteredEvents.fold<int>(0, (sum, e) => sum + e.membersCount);
    bool isGeneratingPdf = false;

    showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              title: Row(
                children: [
                  Icon(Icons.analytics_outlined, color: AppColors.adaptiveAccent(context), size: 24),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'Admin Event Performance',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
                    ),
                  ),
                  ElevatedButton.icon(
                    onPressed: isGeneratingPdf
                        ? null
                        : () async {
                            setModalState(() => isGeneratingPdf = true);
                            try {
                              await ExportService.exportAdminEventPerformancePdf(
                                reportTitle: 'Admin Event Performance Report',
                                eventsByAdmin: eventsByAdmin,
                                totalEvents: totalEvents,
                                totalParticipants: totalAttendees,
                              );
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(content: Text('PDF downloaded successfully!'), backgroundColor: Colors.green),
                                );
                              }
                            } catch (e) {
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text('Failed to download PDF: $e'), backgroundColor: Colors.red),
                                );
                              }
                            } finally {
                              setModalState(() => isGeneratingPdf = false);
                            }
                          },
                    icon: isGeneratingPdf
                        ? const PacmanLoader.mini(width: 38, height: 16)
                        : const Icon(Icons.picture_as_pdf_rounded, size: 16, color: Colors.white),
                    label: Text(isGeneratingPdf ? 'Exporting...' : 'Download PDF', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.redAccent,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: 650,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Total Summary Cards
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFF10B981).withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.3)),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceAround,
                          children: [
                            Column(
                              children: [
                                Text('Total Events Handled', style: TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                                const SizedBox(height: 2),
                                Text('$totalEvents', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.adaptiveOnCard(context))),
                              ],
                            ),
                            Container(height: 24, width: 1, color: Theme.of(context).dividerColor),
                            Column(
                              children: [
                                Text('Total Participants', style: TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                                const SizedBox(height: 2),
                                Text(NumberFormat('#,##,###').format(totalAttendees), style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.adaptiveOnCard(context))),
                              ],
                            ),
                            Container(height: 24, width: 1, color: Theme.of(context).dividerColor),
                            Column(
                              children: [
                                Text('Active Admins', style: TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                                const SizedBox(height: 2),
                                Text('${eventsByAdmin.length}', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.adaptiveOnCard(context))),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      const Text('Admin Event Breakdown:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                      const SizedBox(height: 10),

                      ...eventsByAdmin.entries.map((entry) {
                        final adminName = entry.key;
                        final adminEvents = entry.value;
                        final adminTotalEvents = adminEvents.length;
                        final adminTotalAttendees = adminEvents.fold<int>(0, (s, e) => s + e.membersCount);

                        return Container(
                          margin: const EdgeInsets.only(bottom: 12),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Theme.of(context).brightness == Brightness.dark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: Theme.of(context).brightness == Brightness.dark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Row(
                                    children: [
                                      Icon(Icons.person_pin_rounded, size: 18, color: AppColors.adaptiveAccent(context)),
                                      const SizedBox(width: 6),
                                      Text(adminName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                                    ],
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF10B981).withValues(alpha: 0.15),
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(color: const Color(0xFF10B981), width: 0.8),
                                    ),
                                    child: Text(
                                      '$adminTotalEvents Events · ${NumberFormat("#,##,###").format(adminTotalAttendees)} Participants',
                                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF047857)),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),

                              // List of Event Names & Participants Count for this admin
                              Column(
                                children: adminEvents.map((e) {
                                  return Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 3),
                                    child: Row(
                                      children: [
                                        const Icon(Icons.check_circle_outline_rounded, size: 14, color: AppColors.accent),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            '${e.eventName} (${e.eventPlace})',
                                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                        Text(
                                          DateFormat('dd MMM yyyy').format(e.eventDate),
                                          style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                                        ),
                                        const SizedBox(width: 12),
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: Colors.blue.withValues(alpha: 0.1),
                                            borderRadius: BorderRadius.circular(6),
                                          ),
                                          child: Text(
                                            '${NumberFormat("#,##,###").format(e.membersCount)} participants',
                                            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.blue),
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                }).toList(),
                              ),
                            ],
                          ),
                        );
                      }),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Close'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildPerfStatBox(String label, String val, IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(label, style: TextStyle(fontSize: 11, color: Colors.grey.shade600)),
              Text(val, style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: color)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildAdminSelectionButton() {
    final isSelected = _selectedHandledByAdmins.isNotEmpty;
    return Container(
      height: 42,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        border: Border.all(
          color: isSelected ? AppColors.accent : (Theme.of(context).brightness == Brightness.dark ? AppColors.darkBorder : AppColors.border),
          width: isSelected ? 2.0 : 1.2,
        ),
        borderRadius: BorderRadius.circular(8),
      ),
      child: InkWell(
        onTap: _showAdminSelectionDialog,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.badge_outlined, size: 16, color: isSelected ? AppColors.adaptiveAccent(context) : Theme.of(context).colorScheme.onSurfaceVariant),
            const SizedBox(width: 6),
            Text(
              _selectedHandledByAdmins.isEmpty
                  ? 'All Admin Names'
                  : '${_selectedHandledByAdmins.length} Admins Selected',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: isSelected ? AppColors.adaptiveAccent(context) : Theme.of(context).colorScheme.onSurface,
              ),
            ),
            const SizedBox(width: 4),
            Icon(Icons.arrow_drop_down, size: 18, color: Theme.of(context).colorScheme.onSurfaceVariant),
          ],
        ),
      ),
    );
  }

  // Interactive Checkbox Modal for Column Selection
  Future<void> _showEventColumnSelectionDialog(String format) async {
    final tempSelected = Map<String, bool>.from(_selectedExportColumns);

    await showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final activeCount = tempSelected.values.where((v) => v).length;

            return AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              title: Row(
                children: [
                  Icon(
                    format == 'pdf'
                        ? Icons.picture_as_pdf_rounded
                        : format == 'excel'
                            ? Icons.table_chart_rounded
                            : Icons.file_download_rounded,
                    color: format == 'pdf'
                        ? Colors.red
                        : format == 'excel'
                            ? Colors.green
                            : Colors.blue,
                  ),
                  const SizedBox(width: 10),
                  Text(
                    'Select Columns for ${format.toUpperCase()}',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              content: SizedBox(
                width: 400,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        TextButton.icon(
                          onPressed: () {
                            setDialogState(() {
                              for (var key in tempSelected.keys) {
                                tempSelected[key] = true;
                              }
                            });
                          },
                          icon: const Icon(Icons.select_all, size: 16),
                          label: const Text('Select All', style: TextStyle(fontSize: 12)),
                        ),
                        TextButton.icon(
                          onPressed: () {
                            setDialogState(() {
                              for (var key in tempSelected.keys) {
                                tempSelected[key] = false;
                              }
                            });
                          },
                          icon: const Icon(Icons.deselect, size: 16),
                          label: const Text('Deselect All', style: TextStyle(fontSize: 12)),
                        ),
                      ],
                    ),
                    const Divider(),
                    Flexible(
                      child: SingleChildScrollView(
                        child: Column(
                          children: _availableColumns.map((col) {
                            final key = col['key']!;
                            final label = col['label']!;
                            return CheckboxListTile(
                              dense: true,
                              title: Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
                              value: tempSelected[key] ?? false,
                              activeColor: AppColors.accent,
                              onChanged: (val) {
                                setDialogState(() {
                                  tempSelected[key] = val ?? false;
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
                  onPressed: activeCount == 0
                      ? null
                      : () {
                          setState(() {
                            _selectedExportColumns = tempSelected;
                          });
                          Navigator.pop(ctx);
                          if (format == 'pdf') _exportPdf();
                          if (format == 'excel') _exportExcel();
                          if (format == 'csv') _exportCsv();
                        },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.adaptiveAccent(context),
                    foregroundColor: Colors.white,
                  ),
                  child: Text('Download ${format.toUpperCase()} ($activeCount Columns)'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  // Export Handlers
  Future<void> _exportPdf() async {
    final activeKeys = _selectedExportColumns.entries.where((e) => e.value).map((e) => e.key).toList();
    final eventMaps = _filteredEvents.map((e) {
      final map = <String, dynamic>{};
      if (activeKeys.contains('eventName')) map['event_name'] = e.eventName;
      if (activeKeys.contains('eventPlace')) map['event_place'] = e.eventPlace;
      if (activeKeys.contains('membersCount')) map['members_count'] = e.membersCount;
      if (activeKeys.contains('eventDate')) map['event_date'] = DateFormat('yyyy-MM-dd').format(e.eventDate);
      if (activeKeys.contains('handledBy')) map['handled_by'] = e.handledBy;
      return map;
    }).toList();

    await ExportService.exportEventReportPdf(
      reportTitle: 'Event Attendance Analytics Report',
      events: eventMaps,
    );
  }

  Future<void> _exportExcel() async {
    final activeCols = _availableColumns.where((c) => _selectedExportColumns[c['key']] == true).toList();
    final headers = ['#', ...activeCols.map((c) => c['label']!)];

    final rows = _filteredEvents.asMap().entries.map((entry) {
      final idx = entry.key + 1;
      final e = entry.value;
      final row = <dynamic>[idx];
      for (var col in activeCols) {
        final key = col['key']!;
        if (key == 'eventName') row.add(e.eventName);
        if (key == 'eventDate') row.add(DateFormat('yyyy-MM-dd').format(e.eventDate));
        if (key == 'eventPlace') row.add(e.eventPlace);
        if (key == 'membersCount') row.add(e.membersCount);
        if (key == 'organizedBy') row.add(e.organizedBy);
        if (key == 'handledBy') row.add(e.handledBy);
        if (key == 'remarks') row.add(e.remarks ?? '');
      }
      return row;
    }).toList();

    await ExportService.exportToExcel(
      filename: 'Event_Records.xlsx',
      headers: headers,
      rows: rows,
    );
  }

  Future<void> _exportCsv() async {
    final activeCols = _availableColumns.where((c) => _selectedExportColumns[c['key']] == true).toList();
    final headers = ['#', ...activeCols.map((c) => c['label']!)];

    final rows = _filteredEvents.asMap().entries.map((entry) {
      final idx = entry.key + 1;
      final e = entry.value;
      final row = <dynamic>[idx];
      for (var col in activeCols) {
        final key = col['key']!;
        if (key == 'eventName') row.add(e.eventName);
        if (key == 'eventDate') row.add(DateFormat('yyyy-MM-dd').format(e.eventDate));
        if (key == 'eventPlace') row.add(e.eventPlace);
        if (key == 'membersCount') row.add(e.membersCount);
        if (key == 'organizedBy') row.add(e.organizedBy);
        if (key == 'handledBy') row.add(e.handledBy);
        if (key == 'remarks') row.add(e.remarks ?? '');
      }
      return row;
    }).toList();

    await ExportService.exportToCSV(
      filename: 'Event_Records.csv',
      headers: headers,
      rows: rows,
    );
  }

  Widget _buildFilterPill(String label, bool isSelected, VoidCallback onTap) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        height: 38,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: isSelected ? (isDark ? AppColors.accent : AppColors.primary) : (isDark ? AppColors.darkSoftTile : AppColors.softTile),
          border: Border.all(
            color: isSelected ? (isDark ? AppColors.accent : AppColors.primary) : (isDark ? AppColors.darkBorder : AppColors.border),
            width: 1,
          ),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
                color: isSelected ? Colors.white : (isDark ? AppColors.darkTextPrimary : AppColors.textPrimary),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isSuperAdmin = Provider.of<AuthProvider>(context).isSuperAdmin;
    final totalEvents = _filteredEvents.length;
    final totalAttendees = _filteredEvents.fold<int>(0, (sum, e) => sum + e.membersCount);

    return Scaffold(
      appBar: AppBar(
        leading: buildQuickActionLeading(context),
        title: const Text('Event Records'),
        actions: [
          Tooltip(
            message: 'Add Event',
            child: InkWell(
              onTap: () async {
                await Navigator.push(context, MaterialPageRoute(builder: (_) => const AddEventView()));
                _loadEvents();
              },
              borderRadius: BorderRadius.circular(12),
              child: Container(
                width: 38,
                height: 38,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.adaptiveAccent(context),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.add_rounded, color: Colors.white, size: 20),
              ),
            ),
          ),
          const SizedBox(width: 6),
          IconButton(icon: const Icon(Icons.refresh), onPressed: _loadEvents),
          const SizedBox(width: 6),
        ],
      ),
      floatingActionButton: Padding(
        padding: const EdgeInsets.only(bottom: 75),
        child: FloatingActionButton(
          onPressed: () async {
            await Navigator.push(context, MaterialPageRoute(builder: (_) => const AddEventView()));
            _loadEvents();
          },
          tooltip: 'Add Event',
          backgroundColor: AppColors.adaptiveAccent(context),
          foregroundColor: Colors.white,
          child: const Icon(Icons.add_rounded),
        ),
      ),
      body: _isLoading
          ? const Center(child: PacmanLoader())
          : RefreshIndicator(
              onRefresh: _loadEvents,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Filter Header Container (Warm Minimalist White Card)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        color: Theme.of(context).brightness == Brightness.dark ? AppColors.darkCardBg : Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: Theme.of(context).brightness == Brightness.dark ? AppColors.darkBorder : AppColors.border,
                          width: 1,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: Theme.of(context).brightness == Brightness.dark ? 0.2 : 0.03),
                            blurRadius: 16,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Builder(
                            builder: (context) {
                              final isDark = Theme.of(context).brightness == Brightness.dark;
                              int activeFilters = 0;
                              if (_searchController.text.isNotEmpty) activeFilters++;
                              if (_startDateController.text.isNotEmpty || _endDateController.text.isNotEmpty) activeFilters++;
                              if (_selectedHandledByAdmins.isNotEmpty) activeFilters++;
                              if (_selectedMonthYearKey != null && _selectedMonthYearKey!.isNotEmpty) activeFilters++;
                              if (_selectedQuickFilter != null) activeFilters++;

                              return SizedBox(
                                width: double.infinity,
                                child: Wrap(
                                  spacing: 10,
                                  runSpacing: 12,
                                  alignment: WrapAlignment.spaceBetween,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'Event Attendance Analytics',
                                          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Theme.of(context).colorScheme.onSurface),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          'Total Events: $totalEvents  •  Total Event Attendees: $totalAttendees',
                                          style: TextStyle(fontSize: 13, color: Theme.of(context).colorScheme.onSurfaceVariant, fontWeight: FontWeight.w500),
                                        ),
                                      ],
                                    ),
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 8,
                                      crossAxisAlignment: WrapCrossAlignment.center,
                                      children: [
                                        ElevatedButton.icon(
                                          onPressed: () => setState(() => _isFiltersExpanded = !_isFiltersExpanded),
                                          icon: const Icon(Icons.tune_rounded, size: 18),
                                          label: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              const Text('Filter', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                                              if (activeFilters > 0) ...[
                                                const SizedBox(width: 7),
                                                Container(
                                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                  decoration: BoxDecoration(
                                                    color: AppColors.accent,
                                                    borderRadius: BorderRadius.circular(999),
                                                  ),
                                                  child: Text(
                                                    '$activeFilters',
                                                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Colors.white),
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
                                                : (isDark ? AppColors.darkSoftTile : AppColors.softTile),
                                            foregroundColor: _isFiltersExpanded
                                                ? Colors.white
                                                : (isDark ? AppColors.darkTextPrimary : AppColors.textPrimary),
                                            elevation: 0,
                                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                          ),
                                        ),
                                        if (activeFilters > 0)
                                          OutlinedButton.icon(
                                            onPressed: _clearFilters,
                                            icon: const Icon(Icons.close_rounded, size: 15, color: Colors.redAccent),
                                            label: const Text('Clear', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.redAccent)),
                                            style: OutlinedButton.styleFrom(
                                              side: BorderSide(color: Colors.redAccent.withValues(alpha: 0.4)),
                                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                            ),
                                          ),
                                        _buildAdminPerformanceButton(),
                                        _buildDownloadReportButton(),
                                      ],
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),

                          AnimatedSize(
                            duration: const Duration(milliseconds: 240),
                            curve: Curves.easeOutCubic,
                            alignment: Alignment.topCenter,
                            child: !_isFiltersExpanded
                                ? const SizedBox.shrink()
                                : Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      const SizedBox(height: 14),
                                      const Divider(height: 1),
                                      const SizedBox(height: 14),

                          // Row 1: Search Field + Admin Multi-Select Checkbox
                          LayoutBuilder(
                            builder: (context, constraints) {
                              final isNarrow = constraints.maxWidth < 600;
                              if (isNarrow) {
                                return Column(
                                  children: [
                                    _buildBiggerSearchBar(),
                                    const SizedBox(height: 8),
                                    SizedBox(width: double.infinity, child: _buildAdminSelectionButton()),
                                  ],
                                );
                              }
                              return Row(
                                children: [
                                  Expanded(
                                    child: Container(
                                      constraints: const BoxConstraints(maxWidth: 360),
                                      child: _buildBiggerSearchBar(),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  _buildAdminSelectionButton(),
                                ],
                              );
                            },
                          ),

                          const SizedBox(height: 12),

                          // Row 2: Date Range Pickers & Quick Filter Pills
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              // Start Date Picker
                              Container(
                                height: 38,
                                width: 130,
                                padding: const EdgeInsets.symmetric(horizontal: 10),
                                decoration: BoxDecoration(
                                  color: Theme.of(context).colorScheme.surface,
                                  border: Border.all(
                                    color: Theme.of(context).brightness == Brightness.dark ? AppColors.darkBorder : AppColors.border,
                                    width: 1.2,
                                  ),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Row(
                                  children: [
                                    Icon(Icons.calendar_today, size: 14, color: AppColors.adaptiveAccent(context)),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: TextField(
                                        controller: _startDateController,
                                        readOnly: true,
                                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: Theme.of(context).colorScheme.onSurface),
                                        decoration: InputDecoration(
                                          hintText: 'Start Date',
                                          hintStyle: TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.onSurfaceVariant),
                                          filled: false,
                                          border: InputBorder.none,
                                          enabledBorder: InputBorder.none,
                                          focusedBorder: InputBorder.none,
                                          isDense: true,
                                          contentPadding: EdgeInsets.zero,
                                        ),
                                        onTap: () async {
                                          final d = await showDatePicker(
                                            context: context,
                                            initialDate: DateTime.now(),
                                            firstDate: DateTime(2020),
                                            lastDate: DateTime.now(),
                                          );
                                          if (d != null) {
                                            _startDateController.text = DateFormat('yyyy-MM-dd').format(d);
                                            setState(() => _selectedQuickFilter = null);
                                            _applyFilters();
                                          }
                                        },
                                      ),
                                    ),
                                  ],
                                ),
                              ),

                              Text('›', style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 18, fontWeight: FontWeight.bold)),

                              // End Date Picker
                              Container(
                                height: 38,
                                width: 130,
                                padding: const EdgeInsets.symmetric(horizontal: 10),
                                decoration: BoxDecoration(
                                  color: Theme.of(context).colorScheme.surface,
                                  border: Border.all(
                                    color: Theme.of(context).brightness == Brightness.dark ? AppColors.darkBorder : AppColors.border,
                                    width: 1.2,
                                  ),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Row(
                                  children: [
                                    Icon(Icons.calendar_today, size: 14, color: AppColors.adaptiveAccent(context)),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: TextField(
                                        controller: _endDateController,
                                        readOnly: true,
                                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: Theme.of(context).colorScheme.onSurface),
                                        decoration: InputDecoration(
                                          hintText: 'End Date',
                                          hintStyle: TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.onSurfaceVariant),
                                          filled: false,
                                          border: InputBorder.none,
                                          enabledBorder: InputBorder.none,
                                          focusedBorder: InputBorder.none,
                                          isDense: true,
                                          contentPadding: EdgeInsets.zero,
                                        ),
                                        onTap: () async {
                                          final d = await showDatePicker(
                                            context: context,
                                            initialDate: DateTime.now(),
                                            firstDate: DateTime(2020),
                                            lastDate: DateTime.now(),
                                          );
                                          if (d != null) {
                                            _endDateController.text = DateFormat('yyyy-MM-dd').format(d);
                                            setState(() => _selectedQuickFilter = null);
                                            _applyFilters();
                                          }
                                        },
                                      ),
                                    ),
                                  ],
                                ),
                              ),

                              _buildSelectMonthDropdown(),
                              _buildFilterPill('Today', _selectedQuickFilter == 'today', () => _applyQuickDateFilter('today')),
                              _buildFilterPill('Yesterday', _selectedQuickFilter == 'yesterday', () => _applyQuickDateFilter('yesterday')),
                              _buildFilterPill('This Month', _selectedQuickFilter == 'month', () => _applyQuickDateFilter('month')),
                            ],
                          ),
                                    ],
                                  ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 16),
                    Text('Event Records', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Theme.of(context).colorScheme.onSurface)),
                    const SizedBox(height: 10),

                    // Event List Records
                    _filteredEvents.isEmpty
                        ? Container(
                            height: 180,
                            alignment: Alignment.center,
                            child: Text('No events found for selected period or search.', style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                          )
                        : ListView.builder(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            itemCount: _filteredEvents.length,
                            itemBuilder: (context, index) {
                              final item = _filteredEvents[index];
                              return Card(
                                margin: const EdgeInsets.only(bottom: 12),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  side: BorderSide(
                                    color: Theme.of(context).brightness == Brightness.dark
                                        ? const Color(0xFF334155)
                                        : const Color(0xFFE2E8F0),
                                    width: 1,
                                  ),
                                ),
                                elevation: 2,
                                child: Padding(
                                  padding: const EdgeInsets.all(14),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      // Top Row: Icon + Event Name + Date Pill
                                      Row(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          const CircleAvatar(
                                            radius: 18,
                                            backgroundColor: Color(0xFF10B981),
                                            child: Icon(Icons.event_available_rounded, color: Colors.white, size: 20),
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  item.eventName,
                                                  style: TextStyle(
                                                    fontWeight: FontWeight.bold,
                                                    fontSize: 15,
                                                    color: Theme.of(context).colorScheme.onSurface,
                                                  ),
                                                ),
                                                const SizedBox(height: 2),
                                                Row(
                                                  children: [
                                                    Icon(Icons.location_on_outlined, size: 14, color: AppColors.adaptiveAccent(context)),
                                                    const SizedBox(width: 4),
                                                    Expanded(
                                                      child: Text(
                                                        item.eventPlace,
                                                        style: TextStyle(
                                                          fontSize: 12,
                                                          fontWeight: FontWeight.w600,
                                                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                                                        ),
                                                        overflow: TextOverflow.ellipsis,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ],
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFF10B981).withValues(alpha: 0.12),
                                              borderRadius: BorderRadius.circular(20),
                                              border: Border.all(color: const Color(0xFF10B981), width: 0.8),
                                            ),
                                            child: Text(
                                              AppUtils.formatDate(item.eventDate),
                                              style: const TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.bold,
                                                color: Color(0xFF059669),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),

                                      const SizedBox(height: 10),
                                      const Divider(height: 1),
                                      const SizedBox(height: 10),

                                      // Middle Grid / Info Chips
                                      Wrap(
                                        spacing: 12,
                                        runSpacing: 6,
                                        children: [
                                          Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              const Icon(Icons.groups_outlined, size: 15, color: Colors.blue),
                                              const SizedBox(width: 4),
                                              Text(
                                                'Members: ${item.membersCount}',
                                                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Theme.of(context).colorScheme.onSurface),
                                              ),
                                            ],
                                          ),
                                          Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              const Icon(Icons.business_center_outlined, size: 15, color: Colors.amber),
                                              const SizedBox(width: 4),
                                              Text(
                                                'Organized: ${item.organizedBy}',
                                                style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
                                              ),
                                            ],
                                          ),
                                          Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              const Icon(Icons.person_outline, size: 15, color: Colors.purple),
                                              const SizedBox(width: 4),
                                              Text(
                                                'Handled: ${item.handledBy}',
                                                style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),

                                      if (item.remarks != null && item.remarks!.trim().isNotEmpty) ...[
                                        const SizedBox(height: 8),
                                        Container(
                                          width: double.infinity,
                                          padding: const EdgeInsets.all(8),
                                          decoration: BoxDecoration(
                                            color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                                            borderRadius: BorderRadius.circular(8),
                                          ),
                                          child: Text(
                                            'Remarks: ${item.remarks}',
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              fontStyle: FontStyle.italic,
                                              color: Theme.of(context).colorScheme.onSurfaceVariant,
                                            ),
                                          ),
                                        ),
                                      ],

                                      const SizedBox(height: 10),

                                      // Action Buttons Row (Print PDF, Remark, Edit, Delete)
                                      Row(
                                        mainAxisAlignment: MainAxisAlignment.end,
                                        children: [
                                          Tooltip(
                                            message: 'Print PDF',
                                            child: InkWell(
                                              borderRadius: BorderRadius.circular(10),
                                              onTap: () {
                                                PdfService.showIndividualEventPrintOrDownloadDialog(context, item);
                                              },
                                              child: Container(
                                                width: 34,
                                                height: 34,
                                                decoration: BoxDecoration(
                                                  color: Theme.of(context).brightness == Brightness.dark ? AppColors.darkSoftTile : AppColors.primary,
                                                  borderRadius: BorderRadius.circular(10),
                                                ),
                                                child: const Icon(Icons.print_rounded, size: 17, color: Colors.white),
                                              ),
                                            ),
                                          ),
                                          if (isSuperAdmin) ...[
                                            const SizedBox(width: 8),
                                            IconButton(
                                              icon: const Icon(Icons.chat_bubble_outline_rounded, color: Color(0xFF8B5CF6), size: 20),
                                              tooltip: 'Add Remark / Send Feedback',
                                              constraints: const BoxConstraints(),
                                              padding: const EdgeInsets.all(6),
                                              onPressed: () => _showSendRemarkDialog(item),
                                            ),
                                            IconButton(
                                              icon: const Icon(Icons.edit_outlined, color: Colors.blue, size: 20),
                                              tooltip: 'Edit Event Details',
                                              constraints: const BoxConstraints(),
                                              padding: const EdgeInsets.all(6),
                                              onPressed: () => _showEditEventDialog(item),
                                            ),
                                            IconButton(
                                              icon: const Icon(Icons.delete_outline_rounded, color: Colors.red, size: 20),
                                              tooltip: 'Delete Event',
                                              constraints: const BoxConstraints(),
                                              padding: const EdgeInsets.all(6),
                                              onPressed: () => _showDeleteEventDialog(item),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _buildBiggerSearchBar() {
    return SizedBox(
      height: 42,
      child: TextField(
        controller: _searchController,
        style: TextStyle(fontSize: 13, color: Theme.of(context).colorScheme.onSurface),
        decoration: InputDecoration(
          hintText: 'Search events by name, place, handled by...',
          hintStyle: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
          prefixIcon: Icon(Icons.search, size: 20, color: AppColors.adaptiveAccent(context)),
          isDense: true,
          filled: true,
          fillColor: Theme.of(context).colorScheme.surface,
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide(
              color: Theme.of(context).brightness == Brightness.dark ? const Color(0xFF334155) : const Color(0xFFCBD5E1),
              width: 1.2,
            ),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide(color: AppColors.adaptiveAccent(context), width: 1.8),
          ),
          suffixIcon: _searchController.text.isNotEmpty
              ? IconButton(
                  icon: const Icon(Icons.clear, size: 16),
                  onPressed: () {
                    _searchController.clear();
                    _applyFilters();
                  },
                )
              : null,
        ),
        onChanged: (_) => _applyFilters(),
      ),
    );
  }

  Widget _buildDownloadReportButton() {
    return PopupMenuButton<String>(
      onSelected: (format) => _showEventColumnSelectionDialog(format),
      tooltip: 'Download Options',
      offset: const Offset(0, 45),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      itemBuilder: (context) => [
        const PopupMenuItem<String>(
          value: 'excel',
          child: Row(
            children: [
              Icon(Icons.table_chart_rounded, color: Colors.green, size: 18),
              SizedBox(width: 10),
              Text('Excel Spreadsheet (.xlsx)', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            ],
          ),
        ),
        const PopupMenuDivider(),
        const PopupMenuItem<String>(
          value: 'pdf',
          child: Row(
            children: [
              Icon(Icons.picture_as_pdf_rounded, color: Colors.red, size: 18),
              SizedBox(width: 10),
              Text('PDF Report (.pdf)', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            ],
          ),
        ),
        const PopupMenuDivider(),
        const PopupMenuItem<String>(
          value: 'csv',
          child: Row(
            children: [
              Icon(Icons.file_download_rounded, color: Colors.blue, size: 18),
              SizedBox(width: 10),
              Text('CSV Data File (.csv)', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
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
    );
  }
}

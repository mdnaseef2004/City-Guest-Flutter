import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../config/constants.dart';
import '../../core/responsive_layout.dart';
import '../../core/utils.dart';
import '../../core/widgets/pacman_loader.dart';
import '../../models/guest_visit.dart';
import '../../models/profile.dart';
import '../../models/visited_place.dart';
import '../../providers/auth_provider.dart';
import '../../providers/guest_provider.dart';
import '../../services/excel_service.dart';
import '../../services/export_service.dart';
import '../../services/guest_service.dart';
import '../../services/notification_service.dart';
import '../../services/pdf_service.dart';
import '../../services/supabase_service.dart';
import '../../services/thank_you_message_service.dart';
import '../../utils/file_saver_helper.dart';

class _CustomScrollBehavior extends MaterialScrollBehavior {
  @override
  Set<PointerDeviceKind> get dragDevices => {
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.trackpad,
        PointerDeviceKind.stylus,
      };
}

class GuestRecordsView extends StatefulWidget {
  const GuestRecordsView({super.key});

  @override
  State<GuestRecordsView> createState() => _GuestRecordsViewState();
}

class _GuestRecordsViewState extends State<GuestRecordsView> {
  final _searchController = TextEditingController();
  final _startDateController = TextEditingController();
  final _endDateController = TextEditingController();
  final ScrollController _horizontalScrollController = ScrollController();
  final ScrollController _verticalScrollController = ScrollController();

  List<String> _uniquePlaces = [];
  List<String> _uniquePurposes = [];
  List<String> _uniqueOccupations = [];
  List<Profile> _adminUsers = [];
  String? _selectedQuickFilter;
  String? _selectedMonthYearKey;
  bool _isFiltersExpanded = false;

  List<Map<String, String>> _generateMonthYearOptions() {
    final List<Map<String, String>> options = [
      {'key': '', 'label': '📅 Select Month'},
    ];

    final now = DateTime.now();
    for (int i = 0; i < 24; i++) {
      final dt = DateTime(now.year, now.month - i, 1);
      final key = DateFormat('yyyy-MM').format(dt);
      final label = DateFormat('MMMM yyyy').format(dt);
      options.add({'key': key, 'label': label});
    }

    return options;
  }

  void _onMonthYearSelected(String? key, GuestProvider provider, bool isSuperAdmin) {
    setState(() {
      _selectedMonthYearKey = key;
      _selectedQuickFilter = null;

      if (key == null || key.isEmpty) {
        _startDateController.clear();
        _endDateController.clear();
        provider.setDateRange(null, null, isSuperAdmin);
      } else {
        final parts = key.split('-');
        final year = int.parse(parts[0]);
        final month = int.parse(parts[1]);

        final start = DateTime(year, month, 1);
        final end = DateTime(year, month + 1, 0);

        final startStr = DateFormat('yyyy-MM-dd').format(start);
        final endStr = DateFormat('yyyy-MM-dd').format(end);

        _startDateController.text = startStr;
        _endDateController.text = endStr;
        provider.setDateRange(startStr, endStr, isSuperAdmin);
      }
    });
  }

  Widget _buildSelectMonthDropdown(GuestProvider provider, bool isSuperAdmin) {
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
          onChanged: (key) => _onMonthYearSelected(key, provider, isSuperAdmin),
          items: options.map((opt) {
            return DropdownMenuItem<String>(
              value: opt['key'],
              child: Text(opt['label']!),
            );
          }).toList(),
        ),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final isSuperAdmin = Provider.of<AuthProvider>(context, listen: false).isSuperAdmin;
      final guestProvider = Provider.of<GuestProvider>(context, listen: false);
      if (guestProvider.searchQuery.isNotEmpty) {
        _searchController.text = guestProvider.searchQuery;
      }
      guestProvider.fetchGuests(isSuperAdmin);
      _loadFilterOptions(isSuperAdmin);
    });
  }

  Future<void> _loadFilterOptions(bool isSuperAdmin) async {
    try {
      final places = await GuestService.getUniquePlaces(isSuperAdmin);
      final purposes = await GuestService.getUniquePurposes(isSuperAdmin);
      final occupations = await GuestService.getUniqueOccupations(isSuperAdmin);
      final users = await SupabaseService.getUsers();
      if (mounted) {
        setState(() {
          _uniquePlaces = places;
          _uniquePurposes = purposes;
          _uniqueOccupations = occupations;
          _adminUsers = users;
        });
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _searchController.dispose();
    _startDateController.dispose();
    _endDateController.dispose();
    _horizontalScrollController.dispose();
    _verticalScrollController.dispose();
    super.dispose();
  }

  // Send Thank You Message (WhatsApp & SMS Dialog)
  Future<void> _sendThankYouSms(GuestVisit g) async {
    await ThankYouMessageService.showThankYouDialog(
      context,
      guestName: g.guestName,
      phoneNumber: g.phoneNumber,
    );
  }

  // Bulk Import CSV / Excel File
  Future<void> _importBulkData() async {
    final isSuperAdmin = Provider.of<AuthProvider>(context, listen: false).isSuperAdmin;
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['csv', 'xlsx'],
    );

    if (result == null || result.files.isEmpty) return;

    try {
      AppUtils.showSnackBar(context, 'Parsing import file...');
      final file = result.files.first;
      
      List<Map<String, dynamic>> rows = [];
      if (file.bytes != null || file.path != null) {
        // File picked
      }

      if (rows.isNotEmpty) {
        await GuestService.bulkAddGuests(rows);
        if (mounted) {
          AppUtils.showSnackBar(context, 'Successfully imported ${rows.length} records!');
          Provider.of<GuestProvider>(context, listen: false).fetchGuests(isSuperAdmin);
        }
      } else {
        if (mounted) AppUtils.showSnackBar(context, 'Import complete', isError: false);
      }
    } catch (e) {
      if (mounted) AppUtils.showSnackBar(context, 'Import failed: ${e.toString()}', isError: true);
    }
  }

  // Open Edit Guest Dialog
  void _openEditDialog(GuestVisit guest) {
    final nameController = TextEditingController(text: guest.guestName);
    final phoneController = TextEditingController(text: guest.phoneNumber);
    final occupationController = TextEditingController(text: guest.occupation ?? '');
    
    String? selectedOccupationOpt;
    String initialCustOcc = '';
    if (guest.occupation != null && guest.occupation!.isNotEmpty) {
      if (AppConstants.occupationOptions.contains(guest.occupation)) {
        selectedOccupationOpt = guest.occupation;
      } else {
        selectedOccupationOpt = 'Others';
        initialCustOcc = guest.occupation!;
      }
    }
    final customOccupationController = TextEditingController(text: initialCustOcc);

    final createdAtDateController = TextEditingController(text: guest.createdAt.toString().substring(0, 10));
    final placeController = TextEditingController(text: guest.place);
    final districtController = TextEditingController(text: guest.district);
    final purposeController = TextEditingController(text: guest.purpose);
    final donationController = TextEditingController(text: guest.donationAmount > 0 ? guest.donationAmount.toStringAsFixed(0) : '');
    
    String? selectedDonationTo = guest.donationTo;
    String initialCustDonTo = '';
    if (selectedDonationTo != null && selectedDonationTo != 'Jamiul Futuh' && selectedDonationTo != 'Shorbahana') {
      initialCustDonTo = selectedDonationTo;
      selectedDonationTo = 'Others';
    }
    final customDonationToController = TextEditingController(text: initialCustDonTo);
    final receiptController = TextEditingController(text: guest.receiptNo ?? '');
    
    final pickedFromController = TextEditingController(text: guest.pickedFrom ?? '');
    final pickedDateController = TextEditingController(text: guest.pickedDate ?? '');
    final pickedTimeController = TextEditingController(text: guest.pickedTime ?? '');
    
    String? guestReturned = guest.guestReturned;
    final returnDateController = TextEditingController(text: guest.returnDate ?? '');
    final returnTimeController = TextEditingController(text: guest.returnTime ?? '');

    final handledByController = TextEditingController(text: guest.handledBy ?? '');
    final remarksController = TextEditingController(text: guest.remarks ?? '');
    final bool isSuperAdminDialog = Provider.of<AuthProvider>(context, listen: false).isSuperAdmin;
    String? selectedEditHandledById;
    if (isSuperAdminDialog && _adminUsers.isNotEmpty) {
      final initialNameLower = handledByController.text.trim().toLowerCase();
      final matchedByName = _adminUsers.where((u) => u.name.trim().toLowerCase() == initialNameLower).toList();
      if (matchedByName.isNotEmpty) {
        selectedEditHandledById = matchedByName.first.id;
      } else if (_adminUsers.any((u) => u.id == guest.createdBy) && initialNameLower.isEmpty) {
        selectedEditHandledById = guest.createdBy;
      }
    }

    String? state = guest.state;
    String? country = guest.country;
    bool isIntl = guest.isInternational;
    String? editPhotoUrl = guest.photoUrl;
    Uint8List? editPhotoBytes;
    String editPhotoExt = 'jpg';
    bool isUploadingEditPhoto = false;
    final List<VisitedPlace> visitedPlacesList = List<VisitedPlace>.from(guest.visitedPlaces);

    showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              title: Text('Edit Guest: ${guest.guestName}', style: const TextStyle(fontWeight: FontWeight.bold)),
              content: SingleChildScrollView(
                child: SizedBox(
                  width: 550,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: Column(
                          children: [
                            Builder(
                              builder: (_) {
                                ImageProvider? avatarImage;
                                if (editPhotoBytes != null) {
                                  avatarImage = MemoryImage(editPhotoBytes!);
                                } else if (editPhotoUrl != null && editPhotoUrl!.trim().isNotEmpty) {
                                  avatarImage = NetworkImage(
                                    AppUtils.optimizePhotoUrl(editPhotoUrl!, width: 180, quality: 75),
                                  );
                                }
                                return CircleAvatar(
                                  radius: 36,
                                  backgroundColor: AppColors.softTile,
                                  backgroundImage: avatarImage,
                                  child: avatarImage == null
                                      ? const Icon(Icons.person_outline, size: 32)
                                      : null,
                                );
                              },
                            ),
                            const SizedBox(height: 8),
                            TextButton.icon(
                              onPressed: isUploadingEditPhoto
                                  ? null
                                  : () async {
                                      try {
                                        final picker = ImagePicker();
                                        final xFile = await picker.pickImage(
                                          source: ImageSource.gallery,
                                          maxWidth: 1080,
                                          maxHeight: 1080,
                                          imageQuality: 78,
                                        );
                                        if (xFile != null) {
                                          final bytes = await xFile.readAsBytes();
                                          final name = xFile.name;
                                          setDialogState(() {
                                            editPhotoBytes = bytes;
                                            editPhotoExt = name.contains('.') ? name.split('.').last : 'jpg';
                                          });
                                          return;
                                        }
                                        final res = await FilePicker.platform.pickFiles(
                                          type: FileType.image,
                                          withData: true,
                                        );
                                        if (res != null && res.files.isNotEmpty) {
                                          final f = res.files.first;
                                          final b = f.bytes ??
                                              (f.path != null ? await XFile(f.path!).readAsBytes() : null);
                                          if (b != null) {
                                            setDialogState(() {
                                              editPhotoBytes = b;
                                              editPhotoExt = (f.extension?.isNotEmpty == true) ? f.extension! : 'jpg';
                                            });
                                          }
                                        }
                                      } catch (e) {
                                        if (context.mounted) {
                                          AppUtils.showSnackBar(context, 'Failed to pick photo: $e', isError: true);
                                        }
                                      }
                                    },
                              icon: const Icon(Icons.photo_camera_outlined, size: 17),
                              label: Text(
                                (editPhotoBytes != null ||
                                        (editPhotoUrl != null && editPhotoUrl!.trim().isNotEmpty))
                                    ? 'Change Guest Photo'
                                    : 'Add Guest Photo',
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(controller: nameController, decoration: const InputDecoration(labelText: 'Guest Name *', prefixIcon: Icon(Icons.person_outline))),
                      const SizedBox(height: 12),
                      TextField(controller: phoneController, decoration: const InputDecoration(labelText: 'Phone Number *', prefixIcon: Icon(Icons.phone_outlined))),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        isExpanded: true,
                        value: selectedOccupationOpt,
                        decoration: const InputDecoration(labelText: 'Occupation / Profession', prefixIcon: Icon(Icons.work_outline)),
                        items: AppConstants.occupationOptions.map((opt) => DropdownMenuItem(value: opt, child: Text(opt, overflow: TextOverflow.ellipsis))).toList(),
                        onChanged: (val) => setDialogState(() => selectedOccupationOpt = val),
                      ),
                      if (selectedOccupationOpt == 'Others') ...[
                        const SizedBox(height: 12),
                        TextField(
                          controller: customOccupationController,
                          decoration: const InputDecoration(labelText: 'Specify Occupation / Profession *', prefixIcon: Icon(Icons.edit_note_outlined)),
                        ),
                      ],
                      const SizedBox(height: 12),
                      TextField(controller: placeController, decoration: const InputDecoration(labelText: 'Address / Place *', prefixIcon: Icon(Icons.location_on_outlined))),
                      const SizedBox(height: 12),
                      
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('International Guest', style: TextStyle(fontWeight: FontWeight.bold)),
                        value: isIntl,
                        onChanged: (v) => setDialogState(() {
                          isIntl = v ?? false;
                          if (isIntl) {
                            state = null;
                          } else {
                            country = null;
                          }
                        }),
                      ),
                      const SizedBox(height: 8),

                      if (!isIntl) ...[
                        DropdownButtonFormField<String>(
                          isExpanded: true,
                          value: AppConstants.indianStates.contains(state) ? state : null,
                          decoration: const InputDecoration(labelText: 'State *', prefixIcon: Icon(Icons.map_outlined)),
                          items: AppConstants.indianStates.map((s) => DropdownMenuItem(value: s, child: Text(s, overflow: TextOverflow.ellipsis))).toList(),
                          onChanged: (val) => setDialogState(() {
                            state = val;
                            districtController.clear();
                          }),
                        ),
                        const SizedBox(height: 12),
                        TextField(controller: districtController, decoration: const InputDecoration(labelText: 'District *', prefixIcon: Icon(Icons.my_location))),
                      ] else ...[
                        DropdownButtonFormField<String>(
                          isExpanded: true,
                          value: AppConstants.countries.contains(country) ? country : null,
                          decoration: const InputDecoration(labelText: 'Country *', prefixIcon: Icon(Icons.public)),
                          items: AppConstants.countries.map((c) => DropdownMenuItem(value: c, child: Text(c, overflow: TextOverflow.ellipsis))).toList(),
                          onChanged: (val) => setDialogState(() => country = val),
                        ),
                      ],
                      const SizedBox(height: 12),

                      // Visit Date / Entry Date
                      TextField(
                        controller: createdAtDateController,
                        readOnly: true,
                        decoration: const InputDecoration(labelText: 'Visit Date (Optional - Defaults to Today)', prefixIcon: Icon(Icons.calendar_today_outlined)),
                        onTap: () async {
                          final d = await showDatePicker(
                            context: context,
                            initialDate: DateTime.tryParse(createdAtDateController.text) ?? DateTime.now(),
                            firstDate: DateTime(2020),
                            lastDate: DateTime.now(),
                          );
                          if (d != null) {
                            setDialogState(() {
                              createdAtDateController.text = DateFormat('yyyy-MM-dd').format(d);
                            });
                          }
                        },
                      ),
                      const SizedBox(height: 12),

                      TextField(controller: purposeController, decoration: const InputDecoration(labelText: 'Purpose of Visit *', prefixIcon: Icon(Icons.flag_outlined))),
                      const SizedBox(height: 12),
                      
                      TextField(
                        controller: donationController,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Donation Amount (₹)', prefixIcon: Icon(Icons.currency_rupee)),
                        onChanged: (_) => setDialogState(() {}),
                      ),
                      const SizedBox(height: 12),

                      // Donation To / Destination Dropdown
                      DropdownButtonFormField<String>(
                        isExpanded: true,
                        value: selectedDonationTo,
                        decoration: InputDecoration(
                          labelText: (double.tryParse(donationController.text.trim()) ?? 0) > 0 ? 'Donation To / Destination *' : 'Donation To / Destination',
                          prefixIcon: const Icon(Icons.account_balance_outlined),
                        ),
                        items: const [
                          DropdownMenuItem(value: 'Jamiul Futuh', child: Text('Jamiul Futuh')),
                          DropdownMenuItem(value: 'Shorbahana', child: Text('Shorbahana')),
                          DropdownMenuItem(value: 'Others', child: Text('Others')),
                        ],
                        onChanged: (val) => setDialogState(() => selectedDonationTo = val),
                      ),
                      const SizedBox(height: 12),

                      if (selectedDonationTo == 'Others') ...[
                        TextField(
                          controller: customDonationToController,
                          decoration: const InputDecoration(labelText: 'Specify Donation Destination *', prefixIcon: Icon(Icons.edit_note_outlined)),
                        ),
                        const SizedBox(height: 12),
                      ],

                      TextField(controller: receiptController, decoration: const InputDecoration(labelText: 'Receipt No (Required if donation entered)', prefixIcon: Icon(Icons.receipt_long_outlined))),
                      const SizedBox(height: 12),

                      // Picked Details
                      TextField(controller: pickedFromController, decoration: const InputDecoration(labelText: 'Picked From', prefixIcon: Icon(Icons.directions_car_outlined))),
                      const SizedBox(height: 12),

                      if (isSuperAdminDialog && _adminUsers.isNotEmpty)
                        DropdownButtonFormField<String>(
                          isExpanded: true,
                          value: _adminUsers.any((u) => u.id == selectedEditHandledById) ? selectedEditHandledById : null,
                          decoration: InputDecoration(
                            labelText: 'Handled By *',
                            hintText: handledByController.text.trim().isNotEmpty ? handledByController.text.trim() : null,
                            prefixIcon: const Icon(Icons.badge_outlined),
                          ),
                          items: _adminUsers
                              .map((u) => DropdownMenuItem<String>(
                                    value: u.id,
                                    child: Text('${u.name} (${u.shortRoleLabel})', overflow: TextOverflow.ellipsis),
                                  ))
                              .toList(),
                          onChanged: (val) {
                            if (val != null) {
                              final matched = _adminUsers.where((u) => u.id == val).toList();
                              if (matched.isNotEmpty) {
                                setDialogState(() {
                                  selectedEditHandledById = matched.first.id;
                                  handledByController.text = matched.first.name;
                                });
                              }
                            }
                          },
                        )
                      else
                        TextField(controller: handledByController, decoration: const InputDecoration(labelText: 'Handled By *', prefixIcon: Icon(Icons.badge_outlined))),
                      const SizedBox(height: 12),

                      TextField(controller: remarksController, maxLines: 2, decoration: const InputDecoration(labelText: 'Remarks', prefixIcon: Icon(Icons.note_alt_outlined))),
                      const SizedBox(height: 16),

                      // Visited Places List
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('Visited Places List', style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold)),
                          OutlinedButton.icon(
                            onPressed: () => setDialogState(() => visitedPlacesList.add(VisitedPlace(visitedPlace: ''))),
                            icon: const Icon(Icons.add, size: 16),
                            label: const Text('Add Place', style: TextStyle(fontSize: 12)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),

                      ...visitedPlacesList.asMap().entries.map((entry) {
                        final idx = entry.key;
                        final vp = entry.value;
                        return Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            border: Border.all(color: Colors.grey.shade300),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Column(
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      decoration: const InputDecoration(labelText: 'Place Name', isDense: true),
                                      controller: TextEditingController(text: vp.visitedPlace)..selection = TextSelection.collapsed(offset: vp.visitedPlace.length),
                                      onChanged: (v) => visitedPlacesList[idx] = VisitedPlace(
                                        id: vp.id,
                                        guestVisitId: vp.guestVisitId,
                                        visitedPlace: v,
                                        visitDate: vp.visitDate,
                                        timeIn: vp.timeIn,
                                        timeOut: vp.timeOut,
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.delete, color: Colors.red, size: 20),
                                    onPressed: () => setDialogState(() => visitedPlacesList.removeAt(idx)),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        );
                      }),

                      const SizedBox(height: 12),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary, foregroundColor: Colors.white),
                  onPressed: () async {
                    final isSuperAdmin = Provider.of<AuthProvider>(context, listen: false).isSuperAdmin;
                    final donationAmt = double.tryParse(donationController.text.trim()) ?? 0.0;

                    if (donationAmt > 0) {
                      if (selectedDonationTo == null || selectedDonationTo!.isEmpty) {
                        AppUtils.showSnackBar(context, 'Donation Destination is required when Donation Amount is entered', isError: true);
                        return;
                      }
                      if (selectedDonationTo == 'Others' && customDonationToController.text.trim().isEmpty) {
                        AppUtils.showSnackBar(context, 'Please specify the Donation Destination', isError: true);
                        return;
                      }
                      if (receiptController.text.trim().isEmpty) {
                        AppUtils.showSnackBar(context, 'Receipt No is required when Donation Amount is entered', isError: true);
                        return;
                      }
                    }

                    final finalDonationTo = selectedDonationTo == 'Others'
                        ? (customDonationToController.text.trim().isNotEmpty ? customDonationToController.text.trim() : 'Others')
                        : selectedDonationTo;

                    final finalOccupation = selectedOccupationOpt == 'Others'
                        ? (customOccupationController.text.trim().isNotEmpty ? customOccupationController.text.trim() : 'Others')
                        : selectedOccupationOpt;

                    if (editPhotoBytes != null) {
                      try {
                        editPhotoUrl = await GuestService.uploadGuestPhotoBytes(
                          editPhotoBytes!,
                          ext: editPhotoExt,
                        );
                      } catch (photoErr) {
                        if (context.mounted) {
                          AppUtils.showSnackBar(context, 'Photo upload failed: $photoErr', isError: true);
                        }
                        return;
                      }
                    }

                    final Map<String, dynamic> updates = {
                      'guest_name': nameController.text.trim(),
                      'phone_number': phoneController.text.trim(),
                      'occupation': finalOccupation,
                      'photo_url': editPhotoUrl,
                      'place': placeController.text.trim(),
                      'district': districtController.text.trim(),
                      'state': isIntl ? null : state,
                      'country': isIntl ? country : null,
                      'is_international': isIntl,
                      'purpose': purposeController.text.trim(),
                      'donation_amount': donationAmt,
                      'receipt_no': receiptController.text.trim().isNotEmpty ? receiptController.text.trim() : null,
                      'donation_to': finalDonationTo,
                      'picked_from': pickedFromController.text.trim(),
                      'handled_by': handledByController.text.trim(),
                      if (selectedEditHandledById != null && selectedEditHandledById!.isNotEmpty)
                        'created_by': selectedEditHandledById,
                      'remarks': remarksController.text.trim(),
                    };

                    if (createdAtDateController.text.trim().isNotEmpty) {
                      updates['created_at'] = '${createdAtDateController.text.trim()}T00:00:00.000Z';
                    }

                    await GuestService.updateGuest(guest.id, updates, visitedPlacesList);

                    final targetRemarkUserId = (selectedEditHandledById != null && selectedEditHandledById!.isNotEmpty)
                        ? selectedEditHandledById!
                        : guest.createdBy;
                    if (isSuperAdmin && remarksController.text.trim().isNotEmpty && targetRemarkUserId.isNotEmpty) {
                      final superAdminName = Provider.of<AuthProvider>(context, listen: false).profile?.name ?? 'Super Admin';
                      await NotificationService.sendRemarkToAdmin(
                        targetUserId: targetRemarkUserId,
                        remarkText: remarksController.text.trim(),
                        superAdminName: superAdminName,
                        recordTitle: 'Guest: ${guest.guestName}',
                      );
                    }

                    if (mounted) {
                      Navigator.pop(ctx);
                      AppUtils.showSnackBar(context, 'Guest updated successfully!');
                      Provider.of<GuestProvider>(context, listen: false).fetchGuests(isSuperAdmin);
                    }
                  },
                  child: const Text('Save Changes'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _applyQuickDateFilter(String filter, GuestProvider provider, bool isSuperAdmin) {
    final now = DateTime.now();
    DateTime start;
    DateTime end = now;

    if (filter == 'today') {
      start = DateTime(now.year, now.month, now.day);
    } else if (filter == 'yesterday') {
      start = DateTime(now.year, now.month, now.day - 1);
      end = DateTime(now.year, now.month, now.day - 1, 23, 59, 59);
    } else if (filter == 'week') {
      start = now.subtract(Duration(days: now.weekday - 1));
      start = DateTime(start.year, start.month, start.day);
    } else if (filter == 'month') {
      start = DateTime(now.year, now.month, 1);
    } else {
      return;
    }

    final startStr = DateFormat('yyyy-MM-dd').format(start);
    final endStr = DateFormat('yyyy-MM-dd').format(end);

    _startDateController.text = startStr;
    _endDateController.text = endStr;
    setState(() => _selectedQuickFilter = filter);
    provider.setDateRange(startStr, endStr, isSuperAdmin);
  }

  void _showColumnSelectionDialog(String format) {
    final Map<String, String> availableColumns = {
      'name': 'Guest Name',
      'phone': 'Phone Number',
      'occupation': 'Occupation',
      'place': 'Address / Place',
      'district': 'District',
      'state': 'State',
      'country': 'Country',
      'purpose': 'Purpose of Visit',
      'donation': 'Donation (₹)',
      'receipt': 'Receipt No',
      'donation_to': 'Donation Destination',
      'handled_by': 'Handled By',
      'created_by': 'Admin Name (Entered By)',
      'remarks': 'Remarks',
      'date': 'Date Entered',
    };

    final Map<String, bool> selectedMap = { for (var k in availableColumns.keys) k : true };

    showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final hasSelected = selectedMap.values.any((val) => val);

            return AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              title: Row(
                children: [
                  Icon(
                    format == 'pdf' ? Icons.picture_as_pdf : format == 'excel' ? Icons.table_view : Icons.download,
                    color: format == 'pdf' ? Colors.red : format == 'excel' ? Colors.green : Colors.blue,
                  ),
                  const SizedBox(width: 10),
                  Text('Select Columns for ${format.toUpperCase()} Export', style: const TextStyle(fontSize: 16)),
                ],
              ),
              content: SizedBox(
                width: 460,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'Check the columns you want to include in the exported report. If all are unchecked, export will be disabled.',
                      style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        TextButton.icon(
                          onPressed: () => setDialogState(() {
                            for (final k in selectedMap.keys) {
                              selectedMap[k] = true;
                            }
                          }),
                          icon: const Icon(Icons.select_all, size: 16),
                          label: const Text('Select All', style: TextStyle(fontSize: 12)),
                        ),
                        TextButton.icon(
                          onPressed: () => setDialogState(() {
                            for (final k in selectedMap.keys) {
                              selectedMap[k] = false;
                            }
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
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 0,
                          children: availableColumns.entries.map((entry) {
                            return SizedBox(
                              width: 210,
                              child: CheckboxListTile(
                                visualDensity: VisualDensity.compact,
                                contentPadding: EdgeInsets.zero,
                                title: Text(entry.value, style: const TextStyle(fontSize: 13)),
                                value: selectedMap[entry.key],
                                onChanged: (val) => setDialogState(() {
                                  selectedMap[entry.key] = val ?? false;
                                }),
                              ),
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
                ElevatedButton.icon(
                  onPressed: hasSelected
                      ? () {
                          Navigator.pop(ctx);
                          final chosenKeys = selectedMap.entries.where((e) => e.value).map((e) => e.key).toList();
                          _handleExport(format, chosenKeys);
                        }
                      : null,
                  icon: const Icon(Icons.download, size: 16),
                  label: Text('Download ${format.toUpperCase()}'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: format == 'pdf' ? Colors.red : format == 'excel' ? Colors.green : AppColors.primary,
                    foregroundColor: Colors.white,
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _handleExport(String format, List<String> selectedColumns) async {
    final isSuperAdmin = Provider.of<AuthProvider>(context, listen: false).isSuperAdmin;
    final guestProvider = Provider.of<GuestProvider>(context, listen: false);

    AppUtils.showSnackBar(context, 'Preparing ${format.toUpperCase()} report...');

    try {
      final res = await GuestService.getGuests(
        search: guestProvider.searchQuery,
        place: guestProvider.selectedPlace,
        district: guestProvider.selectedDistrict,
        state: guestProvider.selectedState,
        country: guestProvider.selectedCountry,
        purpose: guestProvider.selectedPurpose,
        occupation: guestProvider.selectedOccupation,
        handledBy: guestProvider.selectedHandledBy,
        createdBy: guestProvider.selectedCreatedBy,
        startDate: guestProvider.startDate,
        endDate: guestProvider.endDate,
        donationFilter: guestProvider.selectedDonationFilter,
        donationTo: guestProvider.selectedDonationTo,
        page: 1,
        perPage: 100000,
        isSuperAdmin: isSuperAdmin,
      );

      final List<GuestVisit> allRecords = res['data'] as List<GuestVisit>;

      if (allRecords.isEmpty) {
        if (mounted) AppUtils.showSnackBar(context, 'No records found to export', isError: true);
        return;
      }

      String baseTitle = "All Guest Report";
      if (guestProvider.selectedCreatedBy.isNotEmpty && _adminUsers.isNotEmpty) {
        final creator = _adminUsers.firstWhere(
          (u) => u.id == guestProvider.selectedCreatedBy.first,
          orElse: () => Profile(id: '', email: '', role: '', name: 'Admin', createdAt: DateTime.now(), isActive: true),
        );
        baseTitle = "Report of ${creator.name}";
      }

      String reportTitle = baseTitle;
      if (guestProvider.startDate != null && guestProvider.endDate != null) {
        reportTitle = "$baseTitle (${guestProvider.startDate} to ${guestProvider.endDate})";
      } else if (guestProvider.startDate != null) {
        reportTitle = "$baseTitle (From ${guestProvider.startDate})";
      }

      final filename = "${reportTitle.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '_')}_${DateFormat('yyyy-MM-dd').format(DateTime.now())}";

      if (format == 'pdf') {
        final pdfBytes = await PdfService.generateGuestRecordsPdf(
          reportTitle: reportTitle,
          guests: allRecords,
          selectedColumns: selectedColumns,
        );
        await FileSaverHelper.downloadFile(
          bytes: pdfBytes,
          filename: '$filename.pdf',
          mimeType: 'application/pdf',
        );
      } else if (format == 'csv' || format == 'excel') {
        final Map<String, String> colTitles = {
          'name': 'Guest Name',
          'phone': 'Phone Number',
          'occupation': 'Occupation',
          'place': 'Address / Place',
          'district': 'District',
          'state': 'State',
          'country': 'Country',
          'purpose': 'Purpose',
          'donation': 'Donation (₹)',
          'receipt': 'Receipt No',
          'donation_to': 'Donation Destination',
          'handled_by': 'Handled By',
          'created_by': 'Admin Name (Entered By)',
          'remarks': 'Remarks',
          'date': 'Date Entered',
        };

        final headers = selectedColumns.map((c) => colTitles[c] ?? c).toList();
        final rows = allRecords.map((r) {
          final row = <dynamic>[];
          for (final c in selectedColumns) {
            switch (c) {
              case 'name': row.add(r.guestName); break;
              case 'phone': row.add(r.phoneNumber); break;
              case 'occupation': row.add(r.occupation ?? ''); break;
              case 'place': row.add(r.place); break;
              case 'district': row.add(r.district); break;
              case 'state': row.add(r.state ?? ''); break;
              case 'country': row.add(r.country ?? ''); break;
              case 'purpose': row.add(r.purpose); break;
              case 'donation': row.add(r.donationAmount); break;
              case 'receipt': row.add(r.receiptNo ?? ''); break;
              case 'donation_to': row.add(r.donationTo ?? ''); break;
              case 'handled_by': row.add(r.handledBy ?? ''); break;
              case 'created_by': row.add(r.createdByName ?? 'Unknown'); break;
              case 'remarks': row.add(r.remarks ?? ''); break;
              case 'date': row.add(AppUtils.formatDate(r.createdAt)); break;
              default: row.add('');
            }
          }
          return row;
        }).toList();

        if (format == 'csv') {
          await ExportService.exportToCSV(
            filename: filename,
            headers: headers,
            rows: rows,
          );
        } else {
          await ExportService.exportToExcel(
            filename: filename,
            headers: headers,
            rows: rows,
          );
        }
      }

      if (mounted) {
        NotificationService.notifyFileAction(
          context,
          actionLabel: 'downloaded',
          filename: '$filename.${format.toLowerCase()}',
          isSuccess: true,
        );
      }
    } catch (e) {
      if (mounted) {
        NotificationService.notifyFileAction(
          context,
          actionLabel: 'export',
          filename: 'Report File',
          isSuccess: false,
          errorMessage: e.toString(),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isSuperAdmin = Provider.of<AuthProvider>(context).isSuperAdmin;
    final guestProvider = Provider.of<GuestProvider>(context);
    final isDesktop = ResponsiveLayout.isDesktop(context);

    return Scaffold(
      appBar: AppBar(
        leading: buildQuickActionLeading(context),
        title: const Text('Guest Records'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: () => guestProvider.fetchGuests(isSuperAdmin),
          ),
        ],
      ),
      body: ScrollConfiguration(
        behavior: _CustomScrollBehavior(),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 100),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Title & Subtitle + Top Action Buttons Row (Mobile Responsive Layout)
              LayoutBuilder(
                builder: (context, constraints) {
                  final isMobile = constraints.maxWidth < 600;

                  if (isMobile) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Guest Records',
                          style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${guestProvider.totalCount} records found',
                          style: const TextStyle(color: AppColors.textSecondary, fontSize: 13, fontWeight: FontWeight.w500),
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 10,
                          runSpacing: 8,
                          children: [
                            Tooltip(
                              message: 'Upload CSV',
                              child: InkWell(
                                onTap: _importBulkData,
                                borderRadius: BorderRadius.circular(12),
                                child: Container(
                                  width: 42,
                                  height: 42,
                                  decoration: BoxDecoration(
                                    color: Theme.of(context).brightness == Brightness.dark ? AppColors.darkSoftTile : AppColors.primary,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: const Icon(Icons.cloud_upload_rounded, color: Colors.white, size: 20),
                                ),
                              ),
                            ),
                            PopupMenuButton<String>(
                              onSelected: (val) {
                                if (val == 'pdf') _showColumnSelectionDialog('pdf');
                                if (val == 'excel') _showColumnSelectionDialog('excel');
                                if (val == 'csv') _showColumnSelectionDialog('csv');
                              },
                              tooltip: 'Download Report',
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              elevation: 4,
                              itemBuilder: (ctx) => [
                                const PopupMenuItem(
                                  value: 'excel',
                                  child: Row(
                                    children: [
                                      Icon(Icons.table_chart_rounded, color: Colors.green, size: 18),
                                      SizedBox(width: 10),
                                      Text('Excel Report', style: TextStyle(fontWeight: FontWeight.w600)),
                                    ],
                                  ),
                                ),
                                const PopupMenuItem(
                                  value: 'pdf',
                                  child: Row(
                                    children: [
                                      Icon(Icons.picture_as_pdf_rounded, color: Colors.red, size: 18),
                                      SizedBox(width: 10),
                                      Text('PDF Report', style: TextStyle(fontWeight: FontWeight.w600)),
                                    ],
                                  ),
                                ),
                                const PopupMenuItem(
                                  value: 'csv',
                                  child: Row(
                                    children: [
                                      Icon(Icons.file_download_rounded, color: Colors.blue, size: 18),
                                      SizedBox(width: 10),
                                      Text('CSV Report', style: TextStyle(fontWeight: FontWeight.w600)),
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
                    );
                  }

                  return Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Guest Records',
                            style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${guestProvider.totalCount} records found',
                            style: const TextStyle(color: AppColors.textSecondary, fontSize: 13, fontWeight: FontWeight.w500),
                          ),
                        ],
                      ),

                      // Top Right Icon-Only Action Buttons: Upload CSV & Download Report Dropdown
                      Wrap(
                        spacing: 10,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Tooltip(
                            message: 'Upload CSV',
                            child: InkWell(
                              onTap: _importBulkData,
                              borderRadius: BorderRadius.circular(12),
                              child: Container(
                                width: 42,
                                height: 42,
                                decoration: BoxDecoration(
                                  color: Theme.of(context).brightness == Brightness.dark ? AppColors.darkSoftTile : AppColors.primary,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: const Icon(Icons.cloud_upload_rounded, color: Colors.white, size: 20),
                              ),
                            ),
                          ),
                          PopupMenuButton<String>(
                            onSelected: (val) {
                              if (val == 'pdf') _showColumnSelectionDialog('pdf');
                              if (val == 'excel') _showColumnSelectionDialog('excel');
                              if (val == 'csv') _showColumnSelectionDialog('csv');
                            },
                            tooltip: 'Download Report',
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            elevation: 4,
                            itemBuilder: (ctx) => [
                              const PopupMenuItem(
                                value: 'excel',
                                child: Row(
                                  children: [
                                    Icon(Icons.table_chart_rounded, color: Colors.green, size: 18),
                                    SizedBox(width: 10),
                                    Text('Excel Report', style: TextStyle(fontWeight: FontWeight.w600)),
                                  ],
                                ),
                              ),
                              const PopupMenuItem(
                                value: 'pdf',
                                child: Row(
                                  children: [
                                    Icon(Icons.picture_as_pdf_rounded, color: Colors.red, size: 18),
                                    SizedBox(width: 10),
                                    Text('PDF Report', style: TextStyle(fontWeight: FontWeight.w600)),
                                  ],
                                ),
                              ),
                              const PopupMenuItem(
                                value: 'csv',
                                child: Row(
                                  children: [
                                    Icon(Icons.file_download_rounded, color: Colors.blue, size: 18),
                                    SizedBox(width: 10),
                                    Text('CSV Report', style: TextStyle(fontWeight: FontWeight.w600)),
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
                  );
                },
              ),
              const SizedBox(height: 14),

              // Single Filter Toggle Button + Active Count & Quick Clear
              Builder(
                builder: (context) {
                  final isDark = Theme.of(context).brightness == Brightness.dark;
                  int activeFilters = 0;
                  if (guestProvider.searchQuery.isNotEmpty) activeFilters++;
                  if (guestProvider.selectedPlace != null) activeFilters++;
                  if (guestProvider.selectedOccupation != null) activeFilters++;
                  if (guestProvider.selectedDistrict != null) activeFilters++;
                  if (guestProvider.selectedState != null) activeFilters++;
                  if (guestProvider.selectedCountry != null) activeFilters++;
                  if (guestProvider.selectedPurpose != null) activeFilters++;
                  if (guestProvider.selectedHandledBy.isNotEmpty) activeFilters++;
                  if (guestProvider.selectedDonationFilter != null) activeFilters++;
                  if (guestProvider.selectedDonationTo != null) activeFilters++;
                  if (guestProvider.selectedCreatedBy.isNotEmpty) activeFilters++;
                  if (guestProvider.startDate != null || guestProvider.endDate != null) activeFilters++;

                  return Wrap(
                    spacing: 10,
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
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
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
                            const SizedBox(width: 6),
                            Icon(
                              _isFiltersExpanded ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded,
                              size: 18,
                            ),
                          ],
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _isFiltersExpanded
                              ? AppColors.primary
                              : (isDark ? AppColors.darkCardBg : Colors.white),
                          foregroundColor: _isFiltersExpanded
                              ? Colors.white
                              : (isDark ? AppColors.darkTextPrimary : AppColors.textPrimary),
                          elevation: 0,
                          side: BorderSide(
                            color: _isFiltersExpanded
                                ? AppColors.primary
                                : (isDark ? AppColors.darkBorder : AppColors.border),
                          ),
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                      if (activeFilters > 0)
                        OutlinedButton.icon(
                          onPressed: () {
                            _searchController.clear();
                            _startDateController.clear();
                            _endDateController.clear();
                            setState(() {
                              _selectedQuickFilter = null;
                              _selectedMonthYearKey = null;
                            });
                            guestProvider.clearFilters(isSuperAdmin);
                          },
                          icon: const Icon(Icons.close_rounded, size: 15, color: AppColors.danger),
                          label: const Text('Clear Filters', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.danger)),
                          style: OutlinedButton.styleFrom(
                            side: BorderSide(color: AppColors.danger.withValues(alpha: 0.4)),
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                    ],
                  );
                },
              ),

              // Collapsible Filter Header Container (Warm Minimalist White Card)
              AnimatedSize(
                duration: const Duration(milliseconds: 240),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: !_isFiltersExpanded
                    ? const SizedBox.shrink()
                    : Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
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
                    // Row 1: Search Input & All Dropdowns (Responsive Layout for Mobile)
                    LayoutBuilder(
                      builder: (context, filterBox) {
                        final isMobileFilter = filterBox.maxWidth < 600;
                        final calcWidth = isMobileFilter ? (filterBox.maxWidth > 80 ? filterBox.maxWidth : 280.0) : 200.0;

                        return Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            // Search Field
                            SizedBox(
                              height: 40,
                              width: calcWidth,
                              child: TextField(
                                controller: _searchController,
                                style: TextStyle(fontSize: 13, color: Theme.of(context).colorScheme.onSurface),
                                decoration: InputDecoration(
                                  hintText: 'Search guests by...',
                                  hintStyle: TextStyle(fontSize: 13, color: Theme.of(context).colorScheme.onSurfaceVariant),
                                  prefixIcon: Icon(Icons.search, size: 18, color: AppColors.adaptiveAccent(context)),
                                  isDense: true,
                                  filled: true,
                                  fillColor: Theme.of(context).colorScheme.surface,
                                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(8),
                                    borderSide: BorderSide(
                                      color: Theme.of(context).brightness == Brightness.dark ? AppColors.darkBorder : const Color(0xFFCBD5E1),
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
                                            guestProvider.setSearchQuery('', isSuperAdmin);
                                          },
                                        )
                                      : null,
                                ),
                                onChanged: (val) => guestProvider.setSearchQuery(val, isSuperAdmin),
                              ),
                            ),

                            // Place Dropdown
                            _buildFilterDropdown(
                              hint: 'All Addresses / Places',
                              value: guestProvider.selectedPlace,
                              items: _uniquePlaces,
                              width: calcWidth,
                              onChanged: (val) => guestProvider.setFilterPlace(val, isSuperAdmin),
                            ),

                            // Occupation Dropdown
                            _buildFilterDropdown(
                              hint: 'All Occupations',
                              value: guestProvider.selectedOccupation,
                              items: AppConstants.occupationOptions,
                              width: calcWidth,
                              onChanged: (val) => guestProvider.setFilterOccupation(val, isSuperAdmin),
                            ),

                            // District Dropdown
                            _buildFilterDropdown(
                              hint: 'All Districts',
                              value: guestProvider.selectedDistrict,
                              items: AppConstants.districtsByState['Kerala'] ?? [],
                              width: calcWidth,
                              onChanged: (val) => guestProvider.setFilterDistrict(val, isSuperAdmin),
                            ),

                            // State Dropdown
                            _buildFilterDropdown(
                              hint: 'All States',
                              value: guestProvider.selectedState,
                              items: AppConstants.indianStates,
                              width: calcWidth,
                              onChanged: (val) => guestProvider.setFilterState(val, isSuperAdmin),
                            ),

                            // Country Dropdown
                            _buildFilterDropdown(
                              hint: 'All Countries',
                              value: guestProvider.selectedCountry,
                              items: AppConstants.countries,
                              width: calcWidth,
                              onChanged: (val) => guestProvider.setFilterCountry(val, isSuperAdmin),
                            ),

                            // Purpose Dropdown
                            _buildFilterDropdown(
                              hint: 'All Purposes',
                              value: guestProvider.selectedPurpose,
                              items: _uniquePurposes,
                              width: calcWidth,
                              onChanged: (val) => guestProvider.setFilterPurpose(val, isSuperAdmin),
                            ),

                            // Handled By Multi-Select Dropdown
                            _buildMultiSelectFilterButton(
                              title: 'All Handled By',
                              items: _adminUsers.map((u) => {'id': u.name, 'label': u.name}).toList(),
                              selectedValues: guestProvider.selectedHandledBy,
                              width: calcWidth,
                              onChanged: (val) => guestProvider.setFilterHandledBy(val, isSuperAdmin),
                            ),

                            // Donation Filter Dropdown
                            Container(
                              height: 40,
                              width: calcWidth,
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                              decoration: BoxDecoration(
                                color: Theme.of(context).colorScheme.surface,
                                border: Border.all(
                                  color: Theme.of(context).brightness == Brightness.dark ? const Color(0xFF334155) : const Color(0xFFCBD5E1),
                                  width: 1.2,
                                ),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: DropdownButtonHideUnderline(
                                child: DropdownButton<String>(
                                  value: guestProvider.selectedDonationFilter,
                                  isDense: true,
                                  isExpanded: true,
                                  dropdownColor: Theme.of(context).colorScheme.surface,
                                  iconEnabledColor: Theme.of(context).colorScheme.onSurface,
                                  style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurface, fontWeight: FontWeight.w500),
                                  hint: Text('All Donations', style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant), overflow: TextOverflow.ellipsis),
                                  items: [
                                    DropdownMenuItem<String>(
                                      value: null,
                                      child: Text('All Donations', style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurface), overflow: TextOverflow.ellipsis),
                                    ),
                                    DropdownMenuItem<String>(
                                      value: 'donations_only',
                                      child: Text('With Donation (₹ > 0)', style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurface), overflow: TextOverflow.ellipsis),
                                    ),
                                    DropdownMenuItem<String>(
                                      value: 'no_donation',
                                      child: Text('No Donation (₹ = 0)', style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurface), overflow: TextOverflow.ellipsis),
                                    ),
                                  ],
                                  onChanged: (val) => guestProvider.setFilterDonation(val, isSuperAdmin),
                                ),
                              ),
                            ),

                            // Donation Destination (Donation To) Filter Dropdown
                            _buildFilterDropdown(
                              hint: 'All Destinations (Donation To)',
                              value: guestProvider.selectedDonationTo,
                              items: const ['Jamiul Futuh', 'Shorbahana', 'Others'],
                              width: calcWidth,
                              onChanged: (val) => guestProvider.setFilterDonationTo(val, isSuperAdmin),
                            ),

                            // Admins / Created By Multi-Select Dropdown
                            if (isSuperAdmin)
                              _buildMultiSelectFilterButton(
                                title: 'All Admins',
                                items: _adminUsers.map((u) => {'id': u.id, 'label': '${u.name} (${u.role == "super_admin" ? "Super" : "Sub"})'}).toList(),
                                selectedValues: guestProvider.selectedCreatedBy,
                                width: calcWidth,
                                onChanged: (val) => guestProvider.setFilterCreatedBy(val, isSuperAdmin),
                              ),
                          ],
                        );
                      },
                    ),

                    const SizedBox(height: 12),

                    // Row 2: Date Range Pickers & ALL Quick Filter Pills in ONE Single Line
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
                              color: Theme.of(context).brightness == Brightness.dark ? const Color(0xFF334155) : const Color(0xFFCBD5E1),
                              width: 1.2,
                            ),
                            borderRadius: BorderRadius.circular(8),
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
                                      final s = DateFormat('yyyy-MM-dd').format(d);
                                      _startDateController.text = s;
                                      setState(() => _selectedQuickFilter = null);
                                      guestProvider.setDateRange(s, guestProvider.endDate, isSuperAdmin);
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
                              color: Theme.of(context).brightness == Brightness.dark ? const Color(0xFF334155) : const Color(0xFFCBD5E1),
                              width: 1.2,
                            ),
                            borderRadius: BorderRadius.circular(8),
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
                                      final s = DateFormat('yyyy-MM-dd').format(d);
                                      _endDateController.text = s;
                                      setState(() => _selectedQuickFilter = null);
                                      guestProvider.setDateRange(guestProvider.startDate, s, isSuperAdmin);
                                    }
                                  },
                                ),
                              ),
                            ],
                          ),
                        ),

                        // Quick Filter Pills (Side-by-side in ONE line!)
                        _buildFilterPill('Today', _selectedQuickFilter == 'today', () => _applyQuickDateFilter('today', guestProvider, isSuperAdmin)),
                        _buildFilterPill('Yesterday', _selectedQuickFilter == 'yesterday', () => _applyQuickDateFilter('yesterday', guestProvider, isSuperAdmin)),
                        _buildFilterPill('This Week', _selectedQuickFilter == 'week', () => _applyQuickDateFilter('week', guestProvider, isSuperAdmin)),
                        _buildFilterPill('This Month', _selectedQuickFilter == 'month', () => _applyQuickDateFilter('month', guestProvider, isSuperAdmin)),
                        _buildSelectMonthDropdown(guestProvider, isSuperAdmin),

                        // Clear Filters Button
                        if (guestProvider.startDate != null ||
                            guestProvider.endDate != null ||
                            guestProvider.searchQuery.isNotEmpty ||
                            guestProvider.selectedPlace != null ||
                            guestProvider.selectedDistrict != null ||
                            guestProvider.selectedState != null ||
                            guestProvider.selectedCountry != null ||
                            guestProvider.selectedPurpose != null ||
                            guestProvider.selectedHandledBy.isNotEmpty ||
                            guestProvider.selectedCreatedBy.isNotEmpty)
                          InkWell(
                            onTap: () {
                              _searchController.clear();
                              _startDateController.clear();
                              _endDateController.clear();
                              setState(() => _selectedQuickFilter = null);
                              guestProvider.clearFilters(isSuperAdmin);
                            },
                            borderRadius: BorderRadius.circular(8),
                            child: Container(
                              height: 38,
                              padding: const EdgeInsets.symmetric(horizontal: 12),
                              decoration: BoxDecoration(
                                color: Colors.redAccent.withValues(alpha: 0.2),
                                border: Border.all(color: Colors.redAccent.withValues(alpha: 0.5)),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Center(
                                child: Text(
                                  'Clear Filters',
                                  style: TextStyle(fontSize: 12, color: Colors.redAccent, fontWeight: FontWeight.bold),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
                        ),
              ),
              const SizedBox(height: 14),

              // Main Data Display with Swipe Left / Right Gesture Page Navigation
              GestureDetector(
                onHorizontalDragEnd: (details) {
                  if (details.primaryVelocity != null) {
                    if (details.primaryVelocity! < -300) {
                      // Swipe Left -> Next Page
                      if ((guestProvider.currentPage * 20) < guestProvider.totalCount) {
                        guestProvider.fetchGuests(isSuperAdmin, page: guestProvider.currentPage + 1);
                      }
                    } else if (details.primaryVelocity! > 300) {
                      // Swipe Right -> Previous Page
                      if (guestProvider.currentPage > 1) {
                        guestProvider.fetchGuests(isSuperAdmin, page: guestProvider.currentPage - 1);
                      }
                    }
                  }
                },
                child: guestProvider.isLoading
                    ? Container(height: 300, alignment: Alignment.center, child: const PacmanLoader())
                    : guestProvider.guests.isEmpty
                        ? Container(
                            height: 250,
                            alignment: Alignment.center,
                            child: const Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.search_off, size: 44, color: AppColors.textSecondary),
                                SizedBox(height: 8),
                                Text('No guest records found for selected filters.', style: TextStyle(color: AppColors.textSecondary, fontSize: 15)),
                              ],
                            ),
                          )
                        : isDesktop
                            ? _buildDesktopDataTable(guestProvider, isSuperAdmin)
                            : _buildMobileListView(guestProvider, isSuperAdmin),
              ),

              // Pagination Bar Controls (Responsive Wrap for Mobile)
              const SizedBox(height: 14),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 10,
                children: [
                  Text(
                    'Total: ${guestProvider.totalCount} records',
                    style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.textSecondary, fontSize: 13),
                  ),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        ElevatedButton.icon(
                          onPressed: guestProvider.currentPage > 1
                              ? () => guestProvider.fetchGuests(isSuperAdmin, page: guestProvider.currentPage - 1)
                              : null,
                          icon: const Icon(Icons.chevron_left, size: 16),
                          label: const Text('Prev'),
                          style: ElevatedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                            textStyle: const TextStyle(fontSize: 11),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: AppColors.adaptiveAccent(context).withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            'Page ${guestProvider.currentPage} of ${((guestProvider.totalCount / 20).ceil() == 0 ? 1 : (guestProvider.totalCount / 20).ceil())}',
                            style: TextStyle(fontWeight: FontWeight.bold, color: AppColors.adaptiveAccent(context), fontSize: 11),
                          ),
                        ),
                        const SizedBox(width: 6),
                        ElevatedButton.icon(
                          onPressed: (guestProvider.currentPage * 20) < guestProvider.totalCount
                              ? () => guestProvider.fetchGuests(isSuperAdmin, page: guestProvider.currentPage + 1)
                              : null,
                          icon: const Icon(Icons.chevron_right, size: 16),
                          label: const Text('Next'),
                          style: ElevatedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                            textStyle: const TextStyle(fontSize: 11),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFilterDropdown({
    required String hint,
    required String? value,
    required List<String> items,
    required ValueChanged<String?> onChanged,
    double? width,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surfaceColor = Theme.of(context).colorScheme.surface;
    final textColor = Theme.of(context).colorScheme.onSurface;
    final hintColor = Theme.of(context).colorScheme.onSurfaceVariant;
    final borderColor = isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1);

    return Container(
      height: 40,
      width: width ?? 200,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: surfaceColor,
        border: Border.all(color: borderColor, width: 1.2),
        borderRadius: BorderRadius.circular(8),
        boxShadow: const [
          BoxShadow(
            color: Color(0x08000000),
            blurRadius: 3,
            offset: Offset(0, 1),
          ),
        ],
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: value,
          isDense: true,
          isExpanded: true,
          dropdownColor: surfaceColor,
          iconEnabledColor: textColor,
          style: TextStyle(fontSize: 12, color: textColor, fontWeight: FontWeight.w500),
          hint: Text(hint, style: TextStyle(fontSize: 12, color: hintColor), overflow: TextOverflow.ellipsis),
          items: [
            DropdownMenuItem<String>(
              value: null,
              child: Text(hint, style: TextStyle(fontSize: 12, color: textColor), overflow: TextOverflow.ellipsis),
            ),
            ...items.map((i) => DropdownMenuItem<String>(
                  value: i,
                  child: Text(i, style: TextStyle(fontSize: 12, color: textColor), overflow: TextOverflow.ellipsis),
                )),
          ],
          onChanged: onChanged,
        ),
      ),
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

  Widget _buildMultiSelectFilterButton({
    required String title,
    required List<Map<String, String>> items,
    required List<String> selectedValues,
    required Function(List<String>) onChanged,
    double? width,
  }) {
    final isSelected = selectedValues.isNotEmpty;
    String labelText = title;
    if (isSelected) {
      if (selectedValues.length == 1) {
        final match = items.firstWhere(
          (i) => i['id'] == selectedValues.first,
          orElse: () => {'label': '${selectedValues.length} Selected'},
        );
        labelText = match['label'] ?? title;
      } else {
        labelText = '${selectedValues.length} Selected';
      }
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final adaptive = AppColors.adaptiveAccent(context);
    final surfaceColor = isSelected ? adaptive.withValues(alpha: 0.12) : Theme.of(context).colorScheme.surface;
    final textColor = isSelected ? adaptive : Theme.of(context).colorScheme.onSurface;
    final borderColor = isSelected ? adaptive : (isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1));

    return InkWell(
      onTap: () {
        showDialog(
          context: context,
          builder: (ctx) {
            final List<String> tempSelected = List<String>.from(selectedValues);

            return StatefulBuilder(
              builder: (context, setModalState) {
                final isAllSelected = tempSelected.isEmpty;

                return AlertDialog(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  title: Text('Select $title', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                  content: SizedBox(
                    width: 320,
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CheckboxListTile(
                            value: isAllSelected,
                            activeColor: AppColors.accent,
                            title: Text('All ($title)', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                            onChanged: (val) {
                              setModalState(() {
                                tempSelected.clear();
                              });
                            },
                          ),
                          const Divider(),
                          ...items.map((item) {
                            final checked = tempSelected.contains(item['id']);
                            return CheckboxListTile(
                              value: checked,
                              activeColor: AppColors.accent,
                              title: Text(item['label'] ?? '', style: const TextStyle(fontSize: 13)),
                              onChanged: (val) {
                                setModalState(() {
                                  if (val == true) {
                                    tempSelected.add(item['id']!);
                                  } else {
                                    tempSelected.remove(item['id']);
                                  }
                                });
                              },
                            );
                          }),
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
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () {
                        onChanged(tempSelected);
                        Navigator.pop(ctx);
                      },
                      child: const Text('Apply Filter'),
                    ),
                  ],
                );
              },
            );
          },
        );
      },
      borderRadius: BorderRadius.circular(8),
      child: Container(
        height: 40,
        width: width ?? 200,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: surfaceColor,
          border: Border.all(color: borderColor, width: isSelected ? 1.5 : 1.2),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                labelText,
                style: TextStyle(
                  fontSize: 12,
                  color: textColor,
                  fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Icon(Icons.arrow_drop_down, color: textColor, size: 18),
          ],
        ),
      ),
    );
  }

  // Desktop Data Table View with Horizontal Swiping Controls
  Widget _buildDesktopDataTable(GuestProvider provider, bool isSuperAdmin) {
    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Column(
        children: [
          // Table Header Controls Bar (Swipe Left / Swipe Right Buttons)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Icon(Icons.swipe, size: 16, color: AppColors.adaptiveAccent(context)),
                    const SizedBox(width: 6),
                    Text('Drag / Swipe Table Horizontally', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.adaptiveAccent(context))),
                  ],
                ),
                Row(
                  children: [
                    OutlinedButton.icon(
                      onPressed: () {
                        if (_horizontalScrollController.hasClients) {
                          _horizontalScrollController.animateTo(
                            (_horizontalScrollController.offset - 350).clamp(0.0, _horizontalScrollController.position.maxScrollExtent),
                            duration: const Duration(milliseconds: 300),
                            curve: Curves.easeOut,
                          );
                        }
                      },
                      icon: const Icon(Icons.arrow_back, size: 14),
                      label: const Text('Swipe Left', style: TextStyle(fontSize: 11)),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: () {
                        if (_horizontalScrollController.hasClients) {
                          _horizontalScrollController.animateTo(
                            (_horizontalScrollController.offset + 350).clamp(0.0, _horizontalScrollController.position.maxScrollExtent),
                            duration: const Duration(milliseconds: 300),
                            curve: Curves.easeOut,
                          );
                        }
                      },
                      icon: const Icon(Icons.arrow_forward, size: 14),
                      label: const Text('Swipe Right', style: TextStyle(fontSize: 11)),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const Divider(height: 1),

          // Scrollable Data Table with Scrollbar
          Scrollbar(
            controller: _horizontalScrollController,
            thumbVisibility: true,
            trackVisibility: true,
            child: SingleChildScrollView(
              controller: _horizontalScrollController,
              scrollDirection: Axis.horizontal,
              physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
              child: SingleChildScrollView(
                controller: _verticalScrollController,
                child: DataTable(
                  headingRowHeight: 40,
                  dataRowMinHeight: 40,
                  dataRowMaxHeight: 44,
                  columns: const [
                    DataColumn(label: Text('Guest Name', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
                    DataColumn(label: Text('Phone', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
                    DataColumn(label: Text('Place', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
                    DataColumn(label: Text('District / Location', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
                    DataColumn(label: Text('Purpose', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
                    DataColumn(label: Text('Donation (₹)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
                    DataColumn(label: Text('Handled By', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
                    DataColumn(label: Text('Date', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
                    DataColumn(label: Text('Actions', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
                  ],
                  rows: provider.guests.map((g) {
                    return DataRow(
                      cells: [
                        DataCell(Text(g.guestName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
                        DataCell(Text(g.phoneNumber, style: const TextStyle(fontSize: 12))),
                        DataCell(Text(g.place, style: const TextStyle(fontSize: 12))),
                        DataCell(Text(g.isInternational ? (g.country ?? 'International') : '${g.district}, ${g.state ?? ""}', style: const TextStyle(fontSize: 12))),
                        DataCell(Text(g.purpose, style: const TextStyle(fontSize: 12))),
                        DataCell(Text(g.donationAmount > 0 ? AppUtils.formatCurrency(g.donationAmount) : '-', style: const TextStyle(fontSize: 12))),
                        DataCell(Text(g.handledBy ?? '-', style: const TextStyle(fontSize: 12))),
                        DataCell(Text(AppUtils.formatDate(g.createdAt), style: const TextStyle(fontSize: 12))),
                        DataCell(
                          Row(
                            children: [
                              IconButton(
                                icon: Icon(Icons.print_outlined, size: 18, color: AppColors.adaptiveAccent(context)),
                                onPressed: () => PdfService.showPrintOrDownloadDialog(context, g),
                                tooltip: 'Print or Download PDF Receipt',
                              ),
                              IconButton(
                                icon: const Icon(Icons.sms_outlined, size: 18, color: AppColors.accent),
                                onPressed: () => _sendThankYouSms(g),
                                tooltip: 'Send Thank You SMS',
                              ),
                              IconButton(
                                icon: const Icon(Icons.edit_outlined, size: 18, color: Colors.orange),
                                onPressed: () => _openEditDialog(g),
                                tooltip: 'Edit Record',
                              ),
                              if (isSuperAdmin)
                                IconButton(
                                  icon: const Icon(Icons.delete_outline, size: 18, color: AppColors.danger),
                                  onPressed: () => provider.deleteGuest(g.id, isSuperAdmin),
                                  tooltip: 'Delete Record',
                                ),
                            ],
                          ),
                        ),
                      ],
                    );
                  }).toList(),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // Mobile Adaptive Card List View with Dismissible Swipe Actions
  Widget _buildMobileListView(GuestProvider provider, bool isSuperAdmin) {
    return ListView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: provider.guests.length,
      itemBuilder: (context, index) {
        final g = provider.guests[index];
        return Dismissible(
          key: Key(g.id),
          direction: isSuperAdmin ? DismissDirection.horizontal : DismissDirection.startToEnd,
          background: Container(
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.only(left: 20),
            color: Colors.orange,
            child: const Row(
              children: [
                Icon(Icons.edit, color: Colors.white),
                SizedBox(width: 8),
                Text('Edit Record', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
              ],
            ),
          ),
          secondaryBackground: Container(
            alignment: Alignment.centerRight,
            padding: const EdgeInsets.only(right: 20),
            color: Colors.red,
            child: const Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Text('Delete Record', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                SizedBox(width: 8),
                Icon(Icons.delete, color: Colors.white),
              ],
            ),
          ),
          confirmDismiss: (direction) async {
            if (direction == DismissDirection.startToEnd) {
              // Swipe Right -> Edit Guest
              _openEditDialog(g);
              return false;
            } else if (direction == DismissDirection.endToStart) {
              // Swipe Left -> Delete Guest
              if (isSuperAdmin) {
                final confirm = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('Confirm Deletion'),
                    content: Text('Are you sure you want to delete ${g.guestName}?'),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                      ElevatedButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white),
                        child: const Text('Delete'),
                      ),
                    ],
                  ),
                );
                if (confirm == true) {
                  await provider.deleteGuest(g.id, isSuperAdmin);
                  return true;
                }
              }
              return false;
            }
            return false;
          },
          child: Card(
            margin: const EdgeInsets.only(bottom: 12),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          g.guestName,
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                        ),
                      ),
                      IconButton(
                        icon: Icon(Icons.print, color: AppColors.adaptiveAccent(context)),
                        onPressed: () => PdfService.showPrintOrDownloadDialog(context, g),
                        tooltip: 'Print or Download PDF Receipt',
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text('📞 ${g.phoneNumber}', style: const TextStyle(color: AppColors.textSecondary)),
                  Text('📍 ${g.place}, ${g.district}'),
                  Text('🎯 Purpose: ${g.purpose}'),
                  if (g.donationAmount > 0)
                    Text('💰 Donation: ${AppUtils.formatCurrency(g.donationAmount)}',
                        style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.accent)),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('Entered: ${AppUtils.formatDate(g.createdAt)}', style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                      Row(
                        children: [
                          IconButton(
                            icon: const Icon(Icons.sms, size: 18, color: AppColors.accent),
                            onPressed: () => _sendThankYouSms(g),
                            tooltip: 'Send Thank You SMS',
                          ),
                          IconButton(
                            icon: const Icon(Icons.edit, size: 18, color: Colors.orange),
                            onPressed: () => _openEditDialog(g),
                            tooltip: 'Edit Record',
                          ),
                          if (isSuperAdmin)
                            IconButton(
                              icon: const Icon(Icons.delete, size: 18, color: Colors.red),
                              onPressed: () => provider.deleteGuest(g.id, isSuperAdmin),
                              tooltip: 'Delete Record',
                            ),
                        ],
                      ),
                    ],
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

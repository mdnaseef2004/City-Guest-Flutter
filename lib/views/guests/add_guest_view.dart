import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../config/constants.dart';
import '../../core/responsive_layout.dart';
import '../../core/utils.dart';
import '../../core/widgets/pacman_loader.dart';
import '../../models/profile.dart';
import '../../models/visited_place.dart';
import '../../providers/auth_provider.dart';
import '../../services/city_guest_ai_service.dart';
import '../../services/guest_service.dart';
import '../../services/notification_service.dart';
import '../../services/supabase_service.dart';
import '../../services/thank_you_message_service.dart';

class AddGuestView extends StatefulWidget {
  final bool isCroMode;
  final VoidCallback? onGuestSaved;
  final VoiceGuestDraft? initialDraft;

  const AddGuestView({
    super.key,
    this.isCroMode = false,
    this.onGuestSaved,
    this.initialDraft,
  });

  @override
  State<AddGuestView> createState() => _AddGuestViewState();
}

class _AddGuestViewState extends State<AddGuestView> {
  final _formKey = GlobalKey<FormState>();

  final _guestNameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _occupationController = TextEditingController();
  final _customOccupationController = TextEditingController();
  final _createdAtDateController = TextEditingController();
  final _placeController = TextEditingController();
  final _districtController = TextEditingController();
  final _purposeController = TextEditingController();
  final _donationController = TextEditingController();
  final _receiptNoController = TextEditingController();
  final _customDonationToController = TextEditingController();
  final _pickedFromController = TextEditingController();
  final _handledByController = TextEditingController();
  final _remarksController = TextEditingController();

  String? _selectedState;
  String? _selectedCountry;
  String? _selectedDonationTo;
  String? _selectedOccupation;
  String? _selectedHandledByUserId;
  bool _isInternational = false;
  Uint8List? _guestPhotoBytes;
  String _guestPhotoExt = 'jpg';
  bool _isSaving = false;

  List<Profile> _allAdminUsers = [];
  final List<VisitedPlaceInput> _visitedPlaces = [];

  @override
  void initState() {
    super.initState();
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    if (authProvider.profile != null) {
      _selectedHandledByUserId = authProvider.profile!.id;
      _handledByController.text = authProvider.profile!.name;
    }
    final draft = widget.initialDraft;
    if (draft != null) {
      if (draft.guestName?.isNotEmpty == true) _guestNameController.text = draft.guestName!;
      if (draft.phoneNumber?.isNotEmpty == true) _phoneController.text = draft.phoneNumber!;
      if (draft.place?.isNotEmpty == true) {
        _placeController.text = draft.place!;
        final placeLower = draft.place!.toLowerCase();
        for (final entry in AppConstants.districtsByState.entries) {
          for (final dist in entry.value) {
            if (placeLower.contains(dist.toLowerCase())) {
              _selectedState = entry.key;
              _districtController.text = dist;
              break;
            }
          }
          if (_selectedState != null) break;
        }
      }
      if (draft.purpose?.isNotEmpty == true) _purposeController.text = draft.purpose!;
      if (draft.donationAmount != null && draft.donationAmount! > 0) {
        _donationController.text = draft.donationAmount!.toStringAsFixed(0);
      }
      if (draft.donationTo?.isNotEmpty == true) {
        _selectedDonationTo = draft.donationTo;
      }
    }
    if (authProvider.isSuperAdmin) {
      SupabaseService.getUsers().then((users) {
        if (mounted) {
          final activeUsers = users.where((u) => u.isActive).toList();
          final sorted = List<Profile>.from(activeUsers.isNotEmpty ? activeUsers : users);
          if (widget.isCroMode) {
            sorted.sort((a, b) {
              if (a.isCro != b.isCro) return a.isCro ? -1 : 1;
              return a.name.toLowerCase().compareTo(b.name.toLowerCase());
            });
          } else {
            int roleOrder(Profile p) => p.isSuperAdmin ? 0 : (p.isSubAdmin ? 1 : 2);
            sorted.sort((a, b) {
              final rCmp = roleOrder(a).compareTo(roleOrder(b));
              if (rCmp != 0) return rCmp;
              return a.name.toLowerCase().compareTo(b.name.toLowerCase());
            });
          }
          setState(() {
            _allAdminUsers = sorted;
            if (widget.isCroMode) {
              final firstCro = sorted.where((u) => u.isCro).toList();
              if (firstCro.isNotEmpty) {
                _selectedHandledByUserId = firstCro.first.id;
                _handledByController.text = firstCro.first.name;
              }
            } else if (_selectedHandledByUserId == null && authProvider.profile != null) {
              _selectedHandledByUserId = authProvider.profile!.id;
              _handledByController.text = authProvider.profile!.name;
            }
          });
        }
      });
    }
  }

  @override
  void dispose() {
    _guestNameController.dispose();
    _phoneController.dispose();
    _occupationController.dispose();
    _customOccupationController.dispose();
    _createdAtDateController.dispose();
    _placeController.dispose();
    _districtController.dispose();
    _purposeController.dispose();
    _donationController.dispose();
    _receiptNoController.dispose();
    _customDonationToController.dispose();
    _pickedFromController.dispose();
    _handledByController.dispose();
    _remarksController.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto() async {
    ImageSource? source = ImageSource.gallery;
    final bool isMobilePlatform = !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS);
    if (isMobilePlatform) {
      source = await showModalBottomSheet<ImageSource>(
        context: context,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        builder: (sheetCtx) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 8),
              ListTile(
                leading: const Icon(Icons.photo_library_outlined),
                title: const Text('Choose from Gallery'),
                onTap: () => Navigator.pop(sheetCtx, ImageSource.gallery),
              ),
              ListTile(
                leading: const Icon(Icons.camera_alt_outlined),
                title: const Text('Take a Photo'),
                onTap: () => Navigator.pop(sheetCtx, ImageSource.camera),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      );
      if (source == null) return;
    }

    try {
      final picker = ImagePicker();
      final pickedFile = await picker.pickImage(
        source: source,
        maxWidth: 1080,
        maxHeight: 1080,
        imageQuality: 78,
      );
      if (pickedFile != null) {
        final bytes = await pickedFile.readAsBytes();
        final name = pickedFile.name;
        final ext = name.contains('.') ? name.split('.').last : 'jpg';
        if (mounted) {
          setState(() {
            _guestPhotoBytes = bytes;
            _guestPhotoExt = ext;
          });
        }
        return;
      }
    } catch (_) {
      // Fallback to FilePicker below
    }

    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.image,
        withData: true,
      );
      if (result != null && result.files.isNotEmpty) {
        final file = result.files.first;
        Uint8List? bytes = file.bytes;
        if (bytes == null && file.path != null) {
          bytes = await XFile(file.path!).readAsBytes();
        }
        if (bytes != null && mounted) {
          setState(() {
            _guestPhotoBytes = bytes;
            _guestPhotoExt = (file.extension?.isNotEmpty == true) ? file.extension! : 'jpg';
          });
        }
      }
    } catch (e) {
      if (mounted) {
        AppUtils.showSnackBar(context, 'Unable to select photo: $e', isError: true);
      }
    }
  }

  void _addVisitedPlaceField() {
    setState(() {
      _visitedPlaces.add(VisitedPlaceInput());
    });
  }

  void _removeVisitedPlaceField(int index) {
    setState(() {
      _visitedPlaces.removeAt(index);
    });
  }

  Future<void> _submitForm() async {
    if (!_formKey.currentState!.validate()) {
      AppUtils.showSnackBar(context, 'Please fill in all required fields', isError: true);
      return;
    }

    final donation = double.tryParse(_donationController.text.trim()) ?? 0.0;
    if (donation > 0) {
      if (_selectedDonationTo == null || _selectedDonationTo!.isEmpty) {
        AppUtils.showSnackBar(context, 'Donation Destination is required when Donation Amount is entered', isError: true);
        return;
      }
      if (_selectedDonationTo == 'Others' && _customDonationToController.text.trim().isEmpty) {
        AppUtils.showSnackBar(context, 'Please specify the Donation Destination', isError: true);
        return;
      }
      if (_receiptNoController.text.trim().isEmpty) {
        AppUtils.showSnackBar(context, 'Receipt No is required when Donation Amount is entered', isError: true);
        return;
      }
    }

    setState(() => _isSaving = true);

    try {
      final authProvider = Provider.of<AuthProvider>(context, listen: false);
      String? targetHandledById;
      if (authProvider.isSuperAdmin && _allAdminUsers.isNotEmpty) {
        if (_selectedHandledByUserId != null &&
            _allAdminUsers.any((u) => u.id == _selectedHandledByUserId)) {
          targetHandledById = _selectedHandledByUserId;
        } else {
          final nameLower = _handledByController.text.trim().toLowerCase();
          final matched = _allAdminUsers.where((u) => u.name.trim().toLowerCase() == nameLower).toList();
          if (matched.isNotEmpty) {
            targetHandledById = matched.first.id;
          }
        }
      }

      // Check duplicate guest
      final isDuplicate = await GuestService.checkDuplicateGuest(
        _guestNameController.text.trim(),
        targetUserId: targetHandledById,
      );
      if (isDuplicate && mounted) {
        final proceed = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Duplicate Entry Detected'),
            content: Text('A guest named "${_guestNameController.text.trim()}" was already recorded today by you. Add anyway?'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
              ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Add Anyway')),
            ],
          ),
        );
        if (proceed != true) {
          setState(() => _isSaving = false);
          return;
        }
      }

      // Upload photo if selected
      String? photoUrl;
      if (_guestPhotoBytes != null) {
        try {
          photoUrl = await GuestService.uploadGuestPhotoBytes(
            _guestPhotoBytes!,
            ext: _guestPhotoExt,
          );
        } catch (photoErr) {
          if (mounted) {
            AppUtils.showSnackBar(
              context,
              'Photo upload failed: $photoErr',
              isError: true,
            );
          }
          setState(() => _isSaving = false);
          return;
        }
      }

      final places = _visitedPlaces
          .where((vp) => vp.placeController.text.trim().isNotEmpty)
          .map((vp) => VisitedPlace(
                visitedPlace: vp.placeController.text.trim(),
                timeIn: vp.timeInController.text.trim(),
                timeOut: vp.timeOutController.text.trim(),
              ))
          .toList();

      final savedName = _guestNameController.text.trim();
      final savedPhone = _phoneController.text.trim();
      final finalDonationTo = donation > 0
          ? (_selectedDonationTo == 'Others'
              ? (_customDonationToController.text.trim().isNotEmpty ? _customDonationToController.text.trim() : 'Others')
              : _selectedDonationTo)
          : null;
      final finalReceiptNo = donation > 0 ? _receiptNoController.text.trim() : '';
      final finalOccupation = _selectedOccupation == 'Others'
          ? (_customOccupationController.text.trim().isNotEmpty ? _customOccupationController.text.trim() : 'Others')
          : (_selectedOccupation ?? _occupationController.text.trim());

      final effectiveCroMode = widget.isCroMode || authProvider.isCro;

      await GuestService.addGuest(
        guestName: savedName,
        phoneNumber: savedPhone,
        occupation: finalOccupation,
        photoUrl: photoUrl,
        place: _placeController.text.trim(),
        district: _districtController.text.trim(),
        state: _selectedState,
        country: _selectedCountry,
        isInternational: _isInternational,
        purpose: effectiveCroMode ? '' : _purposeController.text.trim(),
        donationAmount: donation,
        receiptNo: finalReceiptNo,
        donationTo: finalDonationTo,
        createdAtDate: _createdAtDateController.text.trim().isNotEmpty ? '${_createdAtDateController.text.trim()}T00:00:00.000Z' : null,
        pickedFrom: _pickedFromController.text.trim(),
        handledBy: _handledByController.text.trim(),
        createdByUserId: targetHandledById,
        remarks: _remarksController.text.trim(),
        visitedPlaces: places,
      );

      if (mounted) {
        final currentAdminName = Provider.of<AuthProvider>(context, listen: false).profile?.name ?? 'Admin';
        final placeStr = _placeController.text.trim();

        // Show loud popup notification banner with sound
        NotificationService.showNotificationPopup(
          context,
          title: 'Guest Recorded Successfully!',
          message: '$savedName has been saved to database.',
          icon: Icons.person_add_alt_1_rounded,
        );

        // Store notification for Super Admins & selected Handled By admin in Notification Centre
        NotificationService.notifyGuestAdded(
          adminName: currentAdminName,
          guestName: savedName,
          place: placeStr,
          handledByUserId: targetHandledById,
        );

        _resetForm();
        widget.onGuestSaved?.call();
        ThankYouMessageService.showThankYouDialog(
          context,
          guestName: savedName,
          phoneNumber: savedPhone,
        );
      }
    } catch (e) {
      if (mounted) AppUtils.showSnackBar(context, e.toString(), isError: true);
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  void _resetForm() {
    _formKey.currentState?.reset();
    _guestNameController.clear();
    _phoneController.clear();
    _occupationController.clear();
    _customOccupationController.clear();
    _createdAtDateController.clear();
    _placeController.clear();
    _districtController.clear();
    _purposeController.clear();
    _donationController.clear();
    _receiptNoController.clear();
    _customDonationToController.clear();
    _pickedFromController.clear();
    _remarksController.clear();
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    setState(() {
      _selectedState = null;
      _selectedCountry = null;
      _selectedDonationTo = null;
      _selectedOccupation = null;
      _isInternational = false;
      _guestPhotoBytes = null;
      _guestPhotoExt = 'jpg';
      _visitedPlaces.clear();
      if (widget.isCroMode) {
        final firstCro = _allAdminUsers.where((u) => u.isCro).toList();
        if (firstCro.isNotEmpty) {
          _selectedHandledByUserId = firstCro.first.id;
          _handledByController.text = firstCro.first.name;
        }
      } else if (authProvider.profile != null) {
        _selectedHandledByUserId = authProvider.profile!.id;
        _handledByController.text = authProvider.profile!.name;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final authProvider = Provider.of<AuthProvider>(context);
    final isSuperAdmin = authProvider.isSuperAdmin;
    final effectiveCroMode = widget.isCroMode || authProvider.isCro;
    final canPop = ModalRoute.of(context)?.canPop ?? false;
    final districts = _selectedState != null
        ? AppConstants.districtsByState[_selectedState] ?? []
        : <String>[];

    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      appBar: AppBar(
        leading: canPop ? null : buildQuickActionLeading(context),
        title: Text(effectiveCroMode ? 'Add CRO Guest' : 'Add New Guest Visit'),
      ),
      body: SingleChildScrollView(
        physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 100),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 780),
            child: Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: isDark ? AppColors.darkCardBg : Colors.white,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: isDark ? AppColors.darkBorder : AppColors.border),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.22 : 0.03),
                    blurRadius: 18,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Photo Upload Section (Squircle Lime-Ringed Avatar)
                    Center(
                      child: Column(
                        children: [
                          GestureDetector(
                            onTap: _pickPhoto,
                            child: Container(
                              width: 90,
                              height: 90,
                              padding: const EdgeInsets.all(3),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(28),
                                gradient: const LinearGradient(
                                  colors: [Color(0xFFA3E635), Color(0xFF22C55E)],
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                ),
                              ),
                              child: Container(
                                decoration: BoxDecoration(
                                  color: isDark ? AppColors.darkSoftTile : AppColors.softTile,
                                  borderRadius: BorderRadius.circular(25),
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(25),
                                  child: _guestPhotoBytes != null
                                      ? Image.memory(_guestPhotoBytes!, fit: BoxFit.cover)
                                      : Icon(
                                          Icons.camera_alt_outlined,
                                          size: 34,
                                          color: isDark ? AppColors.darkTextPrimary : AppColors.textPrimary,
                                        ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            alignment: WrapAlignment.center,
                            children: [
                              TextButton.icon(
                                onPressed: _pickPhoto,
                                icon: const Icon(Icons.photo_library_outlined, size: 18),
                                label: Text(_guestPhotoBytes == null ? 'Add Guest Photo' : 'Change Photo'),
                                style: TextButton.styleFrom(
                                  backgroundColor: isDark ? AppColors.darkSoftTile : AppColors.softTile,
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                ),
                              ),
                              if (_guestPhotoBytes != null)
                                TextButton.icon(
                                  onPressed: () => setState(() => _guestPhotoBytes = null),
                                  icon: const Icon(Icons.close_rounded, size: 16, color: AppColors.danger),
                                  label: const Text('Remove', style: TextStyle(color: AppColors.danger)),
                                  style: TextButton.styleFrom(
                                    backgroundColor: isDark ? AppColors.darkSoftTile : AppColors.softTile,
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),

              // Form Inputs Grid
              TextFormField(
                controller: _guestNameController,
                decoration: const InputDecoration(
                  labelText: 'Guest Name *',
                  prefixIcon: Icon(Icons.person_outline),
                ),
                validator: (v) => v == null || v.trim().isEmpty ? 'Required' : null,
              ),
              const SizedBox(height: 16),

              TextFormField(
                controller: _phoneController,
                keyboardType: TextInputType.phone,
                decoration: InputDecoration(
                  labelText: _isInternational ? 'Phone Number' : 'Phone Number *',
                  prefixIcon: const Icon(Icons.phone_outlined),
                ),
                validator: (v) => !_isInternational && (v == null || v.trim().isEmpty) ? 'Required' : null,
              ),
              const SizedBox(height: 16),

              DropdownButtonFormField<String>(
                isExpanded: true,
                value: AppConstants.occupationOptions.contains(_selectedOccupation) ? _selectedOccupation : null,
                decoration: const InputDecoration(
                  labelText: 'Occupation / Profession',
                  prefixIcon: Icon(Icons.work_outline),
                ),
                items: AppConstants.occupationOptions
                    .map((opt) => DropdownMenuItem(
                          value: opt,
                          child: Text(opt, overflow: TextOverflow.ellipsis),
                        ))
                    .toList(),
                onChanged: (val) => setState(() => _selectedOccupation = val),
              ),
              if (_selectedOccupation == 'Others') ...[
                const SizedBox(height: 16),
                TextFormField(
                  controller: _customOccupationController,
                  decoration: const InputDecoration(
                    labelText: 'Specify Occupation / Profession *',
                    prefixIcon: Icon(Icons.edit_note_outlined),
                  ),
                  validator: (v) => _selectedOccupation == 'Others' && (v == null || v.trim().isEmpty) ? 'Required' : null,
                ),
              ],
              const SizedBox(height: 16),

              TextFormField(
                controller: _placeController,
                decoration: const InputDecoration(
                  labelText: 'Full Address / Place *',
                  prefixIcon: Icon(Icons.location_on_outlined),
                ),
                validator: (v) => v == null || v.trim().isEmpty ? 'Required' : null,
              ),
              const SizedBox(height: 16),

              // International Toggle
              CheckboxListTile(
                title: const Text('International Guest'),
                value: _isInternational,
                onChanged: (val) {
                  setState(() {
                    _isInternational = val ?? false;
                    _selectedState = null;
                    _selectedCountry = null;
                  });
                },
                controlAffinity: ListTileControlAffinity.leading,
              ),
              const SizedBox(height: 12),

              // State / Country Dropdown
              if (!_isInternational) ...[
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  value: _selectedState,
                  decoration: const InputDecoration(
                    labelText: 'State *',
                    prefixIcon: Icon(Icons.map_outlined),
                  ),
                  items: AppConstants.indianStates.map((st) {
                    return DropdownMenuItem(value: st, child: Text(st, overflow: TextOverflow.ellipsis));
                  }).toList(),
                  onChanged: (st) {
                    setState(() {
                      _selectedState = st;
                      _districtController.clear();
                    });
                  },
                  validator: (v) => !_isInternational && v == null ? 'Required' : null,
                ),
                const SizedBox(height: 16),

                if (districts.isNotEmpty)
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    key: ValueKey('district_dropdown_$_selectedState'),
                    value: districts.contains(_districtController.text) ? _districtController.text : null,
                    decoration: const InputDecoration(
                      labelText: 'District *',
                      prefixIcon: Icon(Icons.my_location),
                    ),
                    items: districts.map((d) => DropdownMenuItem(value: d, child: Text(d, overflow: TextOverflow.ellipsis))).toList(),
                    onChanged: (d) {
                      setState(() {
                        _districtController.text = d ?? '';
                      });
                    },
                    validator: (v) => !_isInternational && (v == null || v.trim().isEmpty) ? 'Required' : null,
                  )
                else
                  TextFormField(
                    controller: _districtController,
                    decoration: const InputDecoration(
                      labelText: 'District *',
                      prefixIcon: Icon(Icons.my_location),
                    ),
                    validator: (v) => !_isInternational && (v == null || v.trim().isEmpty) ? 'Required' : null,
                  ),
              ] else ...[
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  value: _selectedCountry,
                  decoration: const InputDecoration(
                    labelText: 'Country *',
                    prefixIcon: Icon(Icons.public),
                  ),
                  items: AppConstants.countries.map((c) {
                    return DropdownMenuItem(value: c, child: Text(c, overflow: TextOverflow.ellipsis));
                  }).toList(),
                  onChanged: (c) => setState(() => _selectedCountry = c),
                  validator: (v) => _isInternational && v == null ? 'Required' : null,
                ),
              ],
              const SizedBox(height: 16),

              // Visit Date
              TextFormField(
                controller: _createdAtDateController,
                readOnly: true,
                decoration: const InputDecoration(
                  labelText: 'Visit Date',
                  prefixIcon: Icon(Icons.calendar_today_outlined),
                ),
                onTap: () async {
                  final d = await showDatePicker(
                    context: context,
                    initialDate: DateTime.now(),
                    firstDate: DateTime(2020),
                    lastDate: DateTime.now(),
                  );
                  if (d != null) {
                    _createdAtDateController.text = DateFormat('yyyy-MM-dd').format(d);
                  }
                },
              ),
              const SizedBox(height: 16),

              if (!effectiveCroMode) ...[
                TextFormField(
                  controller: _purposeController,
                  decoration: const InputDecoration(
                    labelText: 'Purpose of Visit *',
                    prefixIcon: Icon(Icons.flag_outlined),
                  ),
                  validator: (v) => v == null || v.trim().isEmpty ? 'Required' : null,
                ),
                const SizedBox(height: 16),
              ],

              TextFormField(
                controller: _donationController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Donation Amount (₹)',
                  prefixIcon: Icon(Icons.currency_rupee),
                ),
                onChanged: (val) {
                  setState(() {
                    if ((double.tryParse(val.trim()) ?? 0) <= 0) {
                      _selectedDonationTo = null;
                      _customDonationToController.clear();
                      _receiptNoController.clear();
                    }
                  });
                },
              ),
              const SizedBox(height: 16),

              // Donation Destination & Receipt No (shown only when donation amount > 0)
              AnimatedSize(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: (double.tryParse(_donationController.text.trim()) ?? 0) <= 0
                    ? const SizedBox.shrink()
                    : Column(
                        children: [
                          DropdownButtonFormField<String>(
                            isExpanded: true,
                            value: _selectedDonationTo,
                            decoration: const InputDecoration(
                              labelText: 'Donation To / Destination *',
                              prefixIcon: Icon(Icons.account_balance_outlined),
                            ),
                            items: const [
                              DropdownMenuItem(value: 'Jamiul Futuh', child: Text('Jamiul Futuh')),
                              DropdownMenuItem(value: 'Shorbahana', child: Text('Shorbahana')),
                              DropdownMenuItem(value: 'Others', child: Text('Others')),
                            ],
                            onChanged: (val) {
                              setState(() {
                                _selectedDonationTo = val;
                              });
                            },
                          ),
                          const SizedBox(height: 16),
                          if (_selectedDonationTo == 'Others') ...[
                            TextFormField(
                              controller: _customDonationToController,
                              decoration: const InputDecoration(
                                labelText: 'Specify Donation Destination *',
                                prefixIcon: Icon(Icons.edit_note_outlined),
                              ),
                              validator: (v) => _selectedDonationTo == 'Others' && (v == null || v.trim().isEmpty) ? 'Required' : null,
                            ),
                            const SizedBox(height: 16),
                          ],
                          TextFormField(
                            controller: _receiptNoController,
                            decoration: const InputDecoration(
                              labelText: 'Receipt No *',
                              prefixIcon: Icon(Icons.receipt_long_outlined),
                            ),
                          ),
                          const SizedBox(height: 16),
                        ],
                      ),
              ),

              // Handled By Field — Dropdown for Super Admin to select admin (Sub Admin / Super Admin / CRO), text field for Sub Admin
              if (isSuperAdmin && _allAdminUsers.isNotEmpty) ...[
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  value: _allAdminUsers.any((u) => u.id == _selectedHandledByUserId) ? _selectedHandledByUserId : null,
                  decoration: const InputDecoration(
                    labelText: 'Handled By *',
                    prefixIcon: Icon(Icons.badge_outlined),
                  ),
                  items: _allAdminUsers.map((u) {
                    return DropdownMenuItem<String>(
                      value: u.id,
                      child: Text('${u.name} (${u.shortRoleLabel})', overflow: TextOverflow.ellipsis),
                    );
                  }).toList(),
                  onChanged: (val) {
                    if (val != null) {
                      final matched = _allAdminUsers.where((u) => u.id == val).toList();
                      if (matched.isNotEmpty) {
                        setState(() {
                          _selectedHandledByUserId = matched.first.id;
                          _handledByController.text = matched.first.name;
                        });
                      }
                    }
                  },
                  validator: (v) => v == null || v.trim().isEmpty ? 'Required' : null,
                ),
                const SizedBox(height: 16),
              ] else ...[
                TextFormField(
                  controller: _handledByController,
                  decoration: const InputDecoration(
                    labelText: 'Handled By *',
                    prefixIcon: Icon(Icons.badge_outlined),
                  ),
                  validator: (v) => v == null || v.trim().isEmpty ? 'Required' : null,
                ),
                const SizedBox(height: 16),
              ],

              // Multiple Visited Places Section
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Visited Places List',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                  ),
                  OutlinedButton.icon(
                    onPressed: _addVisitedPlaceField,
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Add Place'),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              ListView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: _visitedPlaces.length,
                itemBuilder: (context, index) {
                  final item = _visitedPlaces[index];
                  return Card(
                    margin: const EdgeInsets.only(bottom: 12),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: item.placeController,
                              decoration: const InputDecoration(labelText: 'Visited Place Name'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          IconButton(
                            icon: const Icon(Icons.delete_outline, color: Colors.red),
                            onPressed: () => _removeVisitedPlaceField(index),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),

              const SizedBox(height: 32),

              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _resetForm,
                      child: const Text('Clear Form'),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: _isSaving ? null : _submitForm,
                      child: _isSaving
                          ? const PacmanLoader.mini(width: 56, height: 20)
                          : const Text('Save Record'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
            ),
          ),
        ),
      ),
    );
  }
}

class VisitedPlaceInput {
  final TextEditingController placeController = TextEditingController();
  final TextEditingController timeInController = TextEditingController();
  final TextEditingController timeOutController = TextEditingController();
}

import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../providers/auth_provider.dart';
import '../../services/supabase_service.dart';
import '../utils.dart';
import 'pacman_loader.dart';

/// Opens the monochrome Profile Settings modal for any signed-in user
/// (Super Admin, Sub Admin, or Customer Relation Officer).
Future<void> showProfileSettingsModal(
  BuildContext context, {
  VoidCallback? onSaved,
}) async {
  final authProvider = Provider.of<AuthProvider>(context, listen: false);
  final profile = authProvider.profile;
  final nameController = TextEditingController(text: profile?.name ?? '');
  final photoUrlController = TextEditingController(text: profile?.profilePicture ?? '');
  final dobController = TextEditingController(text: profile?.dateOfBirth ?? '');
  final phoneController = TextEditingController(text: profile?.phoneNumber ?? '');

  Uint8List? pickedPreviewBytes;
  bool isUploadingPhoto = false;
  bool isSaving = false;

  final bool isMobilePlatform = !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  Future<({Uint8List bytes, String ext})?> pickProfileImage(
    BuildContext modalCtx,
  ) async {
    ImageSource? source = ImageSource.gallery;
    if (isMobilePlatform) {
      source = await showModalBottomSheet<ImageSource>(
        context: modalCtx,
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
      if (source == null) return null;
    }

    try {
      final picker = ImagePicker();
      final xFile = await picker.pickImage(
        source: source,
        maxWidth: 900,
        maxHeight: 900,
        imageQuality: 82,
      );
      if (xFile != null) {
        final bytes = await xFile.readAsBytes();
        final name = xFile.name;
        final ext = name.contains('.') ? name.split('.').last : 'jpg';
        return (bytes: bytes, ext: ext);
      }
    } catch (_) {
      // Fall back to FilePicker below if ImagePicker isn't available on desktop.
    }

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
      if (bytes != null) {
        final ext = (file.extension?.isNotEmpty == true) ? file.extension! : 'jpg';
        return (bytes: bytes, ext: ext);
      }
    }
    return null;
  }

  await showDialog(
    context: context,
    builder: (dialogCtx) {
      return StatefulBuilder(
        builder: (modalCtx, setModalState) {
          final hasUrlPic = photoUrlController.text.trim().isNotEmpty;
          final isDark = Theme.of(modalCtx).brightness == Brightness.dark;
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

          ImageProvider? avatarProvider;
          if (pickedPreviewBytes != null) {
            avatarProvider = MemoryImage(pickedPreviewBytes!);
          } else if (hasUrlPic) {
            avatarProvider = NetworkImage(
              AppUtils.optimizePhotoUrl(
                photoUrlController.text.trim(),
                width: 200,
                quality: 75,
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
                                'Profile Settings',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 16.5,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                  letterSpacing: -0.2,
                                ),
                              ),
                              const SizedBox(height: 1),
                              Text(
                                profile?.email ?? 'Manage your account details',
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
                          onTap: () => Navigator.pop(dialogCtx),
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
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(24, 22, 24, 22),
                      child: Column(
                        children: [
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
                                    backgroundImage: avatarProvider,
                                    child: avatarProvider == null
                                        ? Text(
                                            nameController.text.isNotEmpty
                                                ? nameController.text[0].toUpperCase()
                                                : 'A',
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
                          ElevatedButton.icon(
                            onPressed: isUploadingPhoto
                                ? null
                                : () async {
                                    final picked = await pickProfileImage(modalCtx);
                                    if (picked == null) return;
                                    setModalState(() {
                                      pickedPreviewBytes = picked.bytes;
                                      isUploadingPhoto = true;
                                    });
                                    try {
                                      final user = SupabaseService.currentUser;
                                      if (user == null) {
                                        throw Exception('Session expired. Please sign in again.');
                                      }
                                      final publicUrl = await SupabaseService.uploadProfilePicture(
                                        picked.bytes,
                                        user.id,
                                        ext: picked.ext,
                                      );
                                      photoUrlController.text = publicUrl;
                                      if (modalCtx.mounted) setModalState(() {});
                                    } catch (e) {
                                      if (modalCtx.mounted) {
                                        setModalState(() => pickedPreviewBytes = null);
                                        AppUtils.showSnackBar(
                                          modalCtx,
                                          'Error uploading photo: $e',
                                          isError: true,
                                        );
                                      }
                                    } finally {
                                      if (modalCtx.mounted) {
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
                          TextField(
                            controller: nameController,
                            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: inkPrimary),
                            decoration: monoInputDecoration(
                              label: 'Full Name',
                              icon: Icons.person_outline_rounded,
                            ),
                          ),
                          const SizedBox(height: 14),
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
                                    context: modalCtx,
                                    initialDate: DateTime.tryParse(dobController.text.trim()) ?? DateTime(1995),
                                    firstDate: DateTime(1940),
                                    lastDate: DateTime.now(),
                                  );
                                  if (picked != null) {
                                    dobController.text = DateFormat('yyyy-MM-dd').format(picked);
                                    if (modalCtx.mounted) setModalState(() {});
                                  }
                                },
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),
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
                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton(
                                  onPressed: (isSaving || isUploadingPhoto)
                                      ? null
                                      : () => Navigator.pop(dialogCtx),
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
                                  onPressed: (isSaving || isUploadingPhoto)
                                      ? null
                                      : () async {
                                          if (nameController.text.trim().isEmpty) {
                                            AppUtils.showSnackBar(
                                              modalCtx,
                                              'Name cannot be empty',
                                              isError: true,
                                            );
                                            return;
                                          }
                                          setModalState(() => isSaving = true);
                                          try {
                                            await authProvider.updateProfile(
                                              name: nameController.text,
                                              profilePicture: photoUrlController.text,
                                              dateOfBirth: dobController.text,
                                              phoneNumber: phoneController.text,
                                            );
                                            if (dialogCtx.mounted) {
                                              Navigator.pop(dialogCtx);
                                            }
                                            if (context.mounted) {
                                              AppUtils.showSnackBar(
                                                context,
                                                'Profile settings successfully saved!',
                                              );
                                              onSaved?.call();
                                            }
                                          } catch (e) {
                                            if (modalCtx.mounted) {
                                              AppUtils.showSnackBar(
                                                modalCtx,
                                                'Error updating profile: $e',
                                                isError: true,
                                              );
                                            }
                                          } finally {
                                            if (modalCtx.mounted) {
                                              setModalState(() => isSaving = false);
                                            }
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
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                    padding: const EdgeInsets.symmetric(vertical: 13),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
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

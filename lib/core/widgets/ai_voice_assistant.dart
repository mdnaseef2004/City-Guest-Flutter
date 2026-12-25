import 'dart:math' as math;
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../config/constants.dart';
import '../../providers/auth_provider.dart';
import '../../services/city_guest_ai_service.dart';
import '../../services/voice_agent_service.dart';
import '../utils.dart';
import 'pacman_loader.dart';

class _ChatMessage {
  final String text;
  final String? speakText;
  final bool isUser;
  final bool isMalayalam;
  final List<AiQuickAction> actions;
  final Uint8List? imageBytes;

  const _ChatMessage({
    required this.text,
    this.speakText,
    required this.isUser,
    this.isMalayalam = false,
    this.actions = const [],
    this.imageBytes,
  });
}

/// Automatically applies GoogleFonts.anekMalayalam for crisp Malayalam typography
/// and GoogleFonts.plusJakartaSans for English/numeric editorial styling.
TextStyle _aiTypography(
  String text, {
  double fontSize = 14,
  FontWeight fontWeight = FontWeight.w500,
  Color? color,
  double? height,
  double? letterSpacing,
}) {
  final bool hasMalayalam = RegExp(r'[\u0D00-\u0D7F]').hasMatch(text);
  if (hasMalayalam) {
    return GoogleFonts.anekMalayalam(
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      height: height ?? 1.55,
      letterSpacing: letterSpacing,
    );
  }
  return GoogleFonts.plusJakartaSans(
    fontSize: fontSize,
    fontWeight: fontWeight,
    color: color,
    height: height ?? 1.48,
    letterSpacing: letterSpacing,
  );
}

/// Animated iridescent swirling AI orb icon with translucent neon light ribbons,
/// deep emerald-black glass core, and expressive glowing white pill eyes (`||`).
class MascotAiIcon extends StatefulWidget {
  final double size;
  final bool isAnimating;
  final bool showPlumBackdrop;

  const MascotAiIcon({
    super.key,
    this.size = 58,
    this.isAnimating = true,
    this.showPlumBackdrop = true,
  });

  @override
  State<MascotAiIcon> createState() => _MascotAiIconState();
}

class _MascotAiIconState extends State<MascotAiIcon> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 5200),
    );
    if (widget.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant MascotAiIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isAnimating && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!widget.isAnimating && _controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          return CustomPaint(
            painter: _MascotAiPainter(
              progress: _controller.value,
              showBackdrop: widget.showPlumBackdrop,
            ),
          );
        },
      ),
    );
  }
}

class _MascotAiPainter extends CustomPainter {
  final double progress;
  final bool showBackdrop;

  _MascotAiPainter({
    required this.progress,
    this.showBackdrop = true,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final s = math.min(size.width, size.height);
    final center = Offset(size.width / 2, size.height / 2);
    final t = progress * 2 * math.pi;

    // 1. Subtle drop shadow + pure black circular badge backdrop
    final double orbOuterR = s * 0.44;
    if (showBackdrop) {
      canvas.drawCircle(
        center.translate(0, s * 0.045),
        s * 0.45,
        Paint()
          ..color = Colors.black.withValues(alpha: 0.34)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, s * 0.11),
      );
      canvas.drawCircle(
        center,
        s * 0.48,
        Paint()..color = const Color(0xFF040507),
      );
    }

    // 2. Soft diffused outer neon halo glow
    final haloRect = Rect.fromCircle(center: center, radius: orbOuterR);
    final haloSweep = SweepGradient(
      transform: GradientRotation(t - 0.6),
      colors: const [
        Color(0xFFFF5A36), // Coral red-orange
        Color(0xFFEC4899), // Hot pink
        Color(0xFF8B5CF6), // Violet
        Color(0xFF3B82F6), // Cobalt blue
        Color(0xFF06B6D4), // Electric cyan
        Color(0xFF10B981), // Emerald green
        Color(0xFFF59E0B), // Warm amber
        Color(0xFFFF5A36),
      ],
    );
    canvas.drawCircle(
      center,
      s * 0.365,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.13
        ..shader = haloSweep.createShader(haloRect)
        ..color = Colors.white.withValues(alpha: 0.55)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, s * 0.085),
    );

    // 3. Dark emerald-tinted volumetric core sphere
    final double coreR = s * 0.315;
    final coreRect = Rect.fromCircle(center: center, radius: coreR);
    final Offset innerLightOffset = Offset(
      center.dx + math.cos(t) * s * 0.03,
      center.dy + s * 0.03 + math.sin(t) * s * 0.025,
    );
    canvas.drawCircle(
      center,
      coreR,
      Paint()
        ..shader = RadialGradient(
          center: Alignment(
            (innerLightOffset.dx - center.dx) / coreR * 0.6,
            (innerLightOffset.dy - center.dy) / coreR * 0.6,
          ),
          radius: 1.05,
          colors: const [
            Color(0xFF0D4F40),
            Color(0xFF052422),
            Color(0xFF03080C),
            Color(0xFF040507),
          ],
          stops: const [0.0, 0.48, 0.84, 1.0],
        ).createShader(coreRect),
    );

    // 4. Overlapping swirling iridescent luminous ribbons around perimeter
    void drawSwirlRibbon({
      required double angleOffset,
      required double radiusScale,
      required double rxStretch,
      required double ryStretch,
      required double strokeScale,
      required double blurScale,
      required List<Color> colors,
      required List<double> stops,
    }) {
      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.rotate(t + angleOffset);

      final r = s * radiusScale;
      final oval = Rect.fromCenter(
        center: Offset(s * 0.016, -s * 0.012),
        width: r * 2 * rxStretch,
        height: r * 2 * ryStretch,
      );

      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * strokeScale
        ..strokeCap = StrokeCap.round
        ..shader = SweepGradient(
          colors: colors,
          stops: stops,
        ).createShader(oval);
      if (blurScale > 0) {
        paint.maskFilter = MaskFilter.blur(BlurStyle.normal, s * blurScale);
      }

      canvas.drawOval(oval, paint);
      canvas.restore();
    }

    // Ribbon 1: Warm coral / amber-orange / magenta upper flare
    drawSwirlRibbon(
      angleOffset: -0.55,
      radiusScale: 0.345,
      rxStretch: 1.08,
      ryStretch: 0.96,
      strokeScale: 0.088,
      blurScale: 0.036,
      colors: const [
        Color(0xD9FF6A2B),
        Color(0xCCFF2E7E),
        Color(0x337C3AED),
        Color(0x1106B6D4),
        Color(0x66FBBF24),
        Color(0xD9FF6A2B),
      ],
      stops: const [0.0, 0.20, 0.45, 0.68, 0.86, 1.0],
    );

    // Ribbon 2: Cool cyan / royal blue / violet lower-left arc
    drawSwirlRibbon(
      angleOffset: 2.1,
      radiusScale: 0.34,
      rxStretch: 1.05,
      ryStretch: 0.95,
      strokeScale: 0.082,
      blurScale: 0.034,
      colors: const [
        Color(0xCC06B6D4),
        Color(0xCC3B82F6),
        Color(0xB89333EA),
        Color(0x22EC4899),
        Color(0x8810B981),
        Color(0xCC06B6D4),
      ],
      stops: const [0.0, 0.24, 0.50, 0.70, 0.88, 1.0],
    );

    // Ribbon 3: Crisp luminous inner rim highlight
    drawSwirlRibbon(
      angleOffset: 0.45,
      radiusScale: 0.328,
      rxStretch: 1.01,
      ryStretch: 0.99,
      strokeScale: 0.034,
      blurScale: 0.012,
      colors: const [
        Color(0xCCFF9E64),
        Color(0xBBF472B6),
        Color(0x88818CF8),
        Color(0xCC22D3EE),
        Color(0xAA34D399),
        Color(0xCCFF9E64),
      ],
      stops: const [0.0, 0.22, 0.45, 0.68, 0.86, 1.0],
    );

    // 5. Minimalist expressive white pill eyes (`||`) gliding gently inside the core
    final double gazeX = math.sin(t) * s * 0.035;
    final double gazeY = math.sin(t * 2) * s * 0.014;
    // Brief smooth blink at ~88% of loop
    double blinkFactor = 1.0;
    if (progress > 0.86 && progress < 0.93) {
      final b = (progress - 0.86) / 0.07;
      blinkFactor = 1.0 - math.sin(b * math.pi) * 0.78;
    }

    final eyeW = math.max(1.8, s * 0.056);
    final eyeH = math.max(2.2, s * 0.132 * blinkFactor);
    final eyeGap = s * 0.088;
    final eyeRadius = Radius.circular(eyeW / 2);

    final leftCenter = Offset(center.dx + gazeX - eyeGap, center.dy + gazeY);
    final rightCenter = Offset(center.dx + gazeX + eyeGap, center.dy + gazeY);

    final leftEyeRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: leftCenter, width: eyeW, height: eyeH),
      eyeRadius,
    );
    final rightEyeRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: rightCenter, width: eyeW, height: eyeH),
      eyeRadius,
    );

    final eyeGlow = Paint()
      ..color = const Color(0xFFBAE6FD).withValues(alpha: 0.75)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, s * 0.032);
    canvas.drawRRect(leftEyeRect, eyeGlow);
    canvas.drawRRect(rightEyeRect, eyeGlow);

    final eyeFill = Paint()..color = Colors.white;
    canvas.drawRRect(leftEyeRect, eyeFill);
    canvas.drawRRect(rightEyeRect, eyeFill);
  }

  @override
  bool shouldRepaint(covariant _MascotAiPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.showBackdrop != showBackdrop;
}

class AiVoiceFloatingButton extends StatelessWidget {
  final VoidCallback onPressed;

  const AiVoiceFloatingButton({super.key, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'AI Voice Agent (മലയാളം / English)',
      child: Material(
        color: Colors.transparent,
        shape: const CircleBorder(),
        child: InkWell(
          onTap: () {
            VoiceAgentService().unlockAudio();
            onPressed();
          },
          customBorder: const CircleBorder(),
          child: const Padding(
            padding: EdgeInsets.all(2),
            child: MascotAiIcon(size: 58, showPlumBackdrop: true),
          ),
        ),
      ),
    );
  }
}

Future<void> showAiVoiceAssistantSheet(
  BuildContext context, {
  required void Function(AiQuickAction action) onExecuteAction,
}) async {
  VoiceAgentService().unlockAudio();
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _AiVoiceAssistantSheet(onExecuteAction: onExecuteAction),
  );
  await VoiceAgentService().stopListening();
  await VoiceAgentService().stopSpeaking();
}

class _AiVoiceAssistantSheet extends StatefulWidget {
  final void Function(AiQuickAction action) onExecuteAction;

  const _AiVoiceAssistantSheet({required this.onExecuteAction});

  @override
  State<_AiVoiceAssistantSheet> createState() => _AiVoiceAssistantSheetState();
}

class _AiVoiceAssistantSheetState extends State<_AiVoiceAssistantSheet> {
  final VoiceAgentService _voice = VoiceAgentService();
  final TextEditingController _textController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  final List<_ChatMessage> _messages = [];
  List<AiHistoryItem> _recentHistory = [];
  bool _showHistoryPanel = true;
  VoiceGuestDraft? _activeDraft;
  String? _awaitingSlot;
  bool _isThinking = false;
  bool _isListening = false;
  bool _autoSpeak = true;
  String _liveTranscript = '';

  @override
  void initState() {
    super.initState();
    final isMl = _voice.isMalayalamMode;
    _messages.add(
      _ChatMessage(
        text: isMl
            ? 'നമസ്കാരം! ഞാൻ സിറ്റി ഗസ്റ്റ് AI വോയിസ് ഏജന്റാണ്.\nമലയാളത്തിലോ ഇംഗ്ലീഷിലോ സംസാരിക്കാം അല്ലെങ്കിൽ താഴെ ടൈപ്പ് ചെയ്യാം.'
            : 'Hello! I am your City Guest AI Voice Agent.\nSpeak or type in Malayalam or English — I will answer and speak back.',
        speakText: isMl
            ? 'നമസ്കാരം! ഞാൻ സിറ്റി ഗസ്റ്റ് വോയിസ് അസിസ്റ്റന്റാണ്.'
            : 'Hello! I am your City Guest AI Voice Agent.',
        isUser: false,
        isMalayalam: isMl,
      ),
    );
    _loadHistory();
  }

  Future<void> _loadHistory() async {
    final userId = Provider.of<AuthProvider>(context, listen: false).profile?.id;
    final items = await CityGuestAiService.loadRecentHistory(userId);
    if (!mounted) return;
    setState(() {
      _recentHistory = items;
    });
  }

  Future<void> _recordHistory({
    required String query,
    required String replyText,
    required bool isMalayalam,
    String kind = 'chat',
  }) async {
    if (!mounted) return;
    final userId = Provider.of<AuthProvider>(context, listen: false).profile?.id;
    final updated = await CityGuestAiService.saveHistoryEntry(
      userId: userId,
      item: AiHistoryItem(
        query: query,
        replyText: replyText,
        isMalayalam: isMalayalam,
        timestamp: DateTime.now(),
        kind: kind,
      ),
    );
    if (!mounted) return;
    setState(() {
      _recentHistory = updated;
    });
  }

  Future<void> _openHistoryItem(AiHistoryItem item) async {
    if (item.kind == 'photo') {
      final draft = CityGuestAiService.extractGuestFromOcrText(
        item.replyText,
        isCro: Provider.of<AuthProvider>(context, listen: false).isCro,
      );
      setState(() {
        _showHistoryPanel = false;
        _messages.add(
          _ChatMessage(
            text: item.query,
            isUser: true,
            isMalayalam: item.isMalayalam,
          ),
        );
        _messages.add(
          _ChatMessage(
            text: item.replyText,
            isUser: false,
            isMalayalam: item.isMalayalam,
            actions: draft.hasAnyField
                ? [
                    AiQuickAction(
                      label: item.isMalayalam ? 'ആഡ് ഗസ്റ്റ് ഫോം തുറക്കുക' : 'Open Pre-filled Add Guest',
                      type: AiActionType.openAddGuestPrefill,
                      draft: draft,
                    ),
                  ]
                : const [],
          ),
        );
      });
      _scrollToBottom();
      return;
    }

    setState(() => _showHistoryPanel = false);
    await _sendQuery(item.query);
  }

  @override
  void dispose() {
    _textController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _sendQuery(String query) async {
    _voice.unlockAudio();
    final clean = query.trim();
    if (clean.isEmpty || _isThinking) return;

    _textController.clear();
    final auth = Provider.of<AuthProvider>(context, listen: false);
    final isMl = CityGuestAiService.detectMalayalamOrManglish(
      clean,
      defaultMalayalam: _voice.isMalayalamMode,
    );

    setState(() {
      _messages.add(_ChatMessage(text: clean, isUser: true, isMalayalam: isMl));
      _isThinking = true;
      _liveTranscript = '';
    });
    _scrollToBottom();

    try {
      final reply = await CityGuestAiService.processQuery(
        rawInput: clean,
        profile: auth.profile,
        isSuperAdmin: auth.isSuperAdmin,
        isCro: auth.isCro,
        preferMalayalam: _voice.isMalayalamMode,
        activeDraft: _activeDraft,
        awaitingSlot: _awaitingSlot,
      );

      if (!mounted) return;
      setState(() {
        _activeDraft = reply.updatedDraft;
        _awaitingSlot = reply.awaitingSlot;
        _messages.add(
          _ChatMessage(
            text: reply.text,
            speakText: reply.speakText,
            isUser: false,
            isMalayalam: reply.isMalayalam,
            actions: reply.actions,
          ),
        );
        _isThinking = false;
      });
      _scrollToBottom();

      final bool isPdfReply = reply.actions.any((a) => a.type == AiActionType.downloadPdf);
      await _recordHistory(
        query: clean,
        replyText: reply.text,
        isMalayalam: reply.isMalayalam,
        kind: isPdfReply ? 'pdf' : 'chat',
      );

      if (_autoSpeak) {
        await _voice.speak(reply.speakText, forceMalayalam: reply.isMalayalam);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isThinking = false;
        _messages.add(
          _ChatMessage(
            text: 'Error processing request: $e',
            isUser: false,
          ),
        );
      });
      _scrollToBottom();
    }
  }

  Future<void> _pickAndScanPhoto() async {
    if (_isThinking) return;
    _voice.unlockAudio();

    ImageSource? source = ImageSource.gallery;
    final bool isMobilePlatform = !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS);
    if (isMobilePlatform) {
      final isMl = _voice.isMalayalamMode;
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
                leading: const Icon(Icons.camera_alt_outlined),
                title: Text(isMl ? 'ക്യാമറയിൽ ഫോട്ടോ എടുക്കുക' : 'Take Photo with Camera'),
                onTap: () => Navigator.pop(sheetCtx, ImageSource.camera),
              ),
              ListTile(
                leading: const Icon(Icons.photo_library_outlined),
                title: Text(isMl ? 'ഗാലറിയിൽ നിന്ന് തിരഞ്ഞെടുക്കുക' : 'Choose from Gallery'),
                onTap: () => Navigator.pop(sheetCtx, ImageSource.gallery),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      );
      if (source == null || !mounted) return;
    }

    Uint8List? pickedBytes;
    String mimeType = 'image/jpeg';

    try {
      final picker = ImagePicker();
      final xFile = await picker.pickImage(
        source: source,
        maxWidth: 1800,
        maxHeight: 1800,
        imageQuality: 92,
      );
      if (xFile != null) {
        pickedBytes = await xFile.readAsBytes();
        final lowerName = xFile.name.toLowerCase();
        if (lowerName.endsWith('.png')) mimeType = 'image/png';
      }
    } catch (_) {}

    if (pickedBytes == null) {
      try {
        final res = await FilePicker.platform.pickFiles(
          type: FileType.image,
          withData: true,
        );
        if (res != null && res.files.isNotEmpty) {
          final file = res.files.first;
          pickedBytes = file.bytes ??
              (file.path != null ? await XFile(file.path!).readAsBytes() : null);
          if ((file.extension?.toLowerCase() ?? '') == 'png') {
            mimeType = 'image/png';
          }
        }
      } catch (e) {
        if (mounted) {
          AppUtils.showSnackBar(context, 'Unable to pick image: $e', isError: true);
        }
        return;
      }
    }

    if (pickedBytes == null || !mounted) return;

    final auth = Provider.of<AuthProvider>(context, listen: false);
    final isMl = _voice.isMalayalamMode;

    setState(() {
      _messages.add(
        _ChatMessage(
          text: isMl ? 'ഗസ്റ്റ് വിവരങ്ങളുള്ള ഫോട്ടോ സ്കാൻ ചെയ്യുന്നു...' : 'Scanning guest details from photo...',
          isUser: true,
          isMalayalam: isMl,
          imageBytes: pickedBytes,
        ),
      );
      _isThinking = true;
    });
    _scrollToBottom();

    try {
      final reply = await CityGuestAiService.processPhotoOcr(
        imageBytes: pickedBytes,
        mimeType: mimeType,
        isCro: auth.isCro,
        preferMalayalam: isMl,
      );
      if (!mounted) return;
      setState(() {
        _activeDraft = reply.updatedDraft;
        _awaitingSlot = reply.awaitingSlot;
        _messages.add(
          _ChatMessage(
            text: reply.text,
            speakText: reply.speakText,
            isUser: false,
            isMalayalam: reply.isMalayalam,
            actions: reply.actions,
          ),
        );
        _isThinking = false;
      });
      _scrollToBottom();

      final scanLabel = reply.updatedDraft?.guestName != null
          ? 'Photo Scan: ${reply.updatedDraft!.guestName}'
          : (isMl ? 'ഫോട്ടോ സ്കാൻ' : 'Photo Scan');
      await _recordHistory(
        query: scanLabel,
        replyText: reply.text,
        isMalayalam: reply.isMalayalam,
        kind: 'photo',
      );

      if (_autoSpeak) {
        await _voice.speak(reply.speakText, forceMalayalam: reply.isMalayalam);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isThinking = false;
        _messages.add(
          _ChatMessage(
            text: 'Photo scan error: $e',
            isUser: false,
            isMalayalam: isMl,
          ),
        );
      });
      _scrollToBottom();
    }
  }

  Future<void> _handleActionTap(AiQuickAction act) async {
    _voice.unlockAudio();
    if (act.type == AiActionType.scanPhoto) {
      await _pickAndScanPhoto();
      return;
    }
    if (act.type == AiActionType.downloadPdf && act.pdfKind != null) {
      if (_isThinking) return;
      final auth = Provider.of<AuthProvider>(context, listen: false);
      final isMl = _voice.isMalayalamMode;
      setState(() => _isThinking = true);
      _scrollToBottom();
      try {
        final res = await CityGuestAiService.executePdfDownloadAction(
          pdfKind: act.pdfKind!,
          guestQuery: act.pdfGuestQuery,
          isSuperAdmin: auth.isSuperAdmin,
          isCro: auth.isCro,
          isMl: isMl,
        );
        if (!mounted) return;
        setState(() {
          _isThinking = false;
          _messages.add(
            _ChatMessage(
              text: res.message,
              speakText: res.speakMessage,
              isUser: false,
              isMalayalam: isMl,
            ),
          );
        });
        _scrollToBottom();
        await _recordHistory(
          query: act.label,
          replyText: res.message,
          isMalayalam: isMl,
          kind: 'pdf',
        );
        if (_autoSpeak) {
          await _voice.speak(res.speakMessage, forceMalayalam: isMl);
        }
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _isThinking = false;
          _messages.add(_ChatMessage(text: 'PDF export failed: $e', isUser: false));
        });
        _scrollToBottom();
      }
      return;
    }

    Navigator.pop(context);
    widget.onExecuteAction(act);
  }

  Future<void> _toggleMic() async {
    _voice.unlockAudio();
    if (_isListening) {
      await _voice.stopListening();
      final text = _liveTranscript.trim();
      setState(() => _isListening = false);
      if (text.isNotEmpty) {
        await _sendQuery(text);
      }
      return;
    }

    setState(() {
      _isListening = true;
      _liveTranscript = '';
    });

    final started = await _voice.startListening(
      onResult: (words, isFinal) async {
        if (!mounted) return;
        setState(() {
          _liveTranscript = words;
          _textController.text = words;
        });
        if (isFinal) {
          await _voice.stopListening();
          if (!mounted) return;
          setState(() => _isListening = false);
          if (words.trim().isNotEmpty) {
            await _sendQuery(words);
          }
        }
      },
      onStatus: (status) {
        if (!mounted) return;
        if (status == 'done' || status == 'notListening') {
          setState(() => _isListening = false);
        }
      },
      onError: (err) {
        if (!mounted) return;
        setState(() => _isListening = false);
        AppUtils.showSnackBar(
          context,
          _voice.isMalayalamMode
              ? 'മൈക്രോഫോൺ ലഭ്യമല്ല ($err). ദയവായി ടൈപ്പ് ചെയ്യുക.'
              : 'Microphone unavailable ($err). You can type below.',
          isError: true,
        );
      },
    );

    if (!started && mounted) {
      setState(() => _isListening = false);
      AppUtils.showSnackBar(
        context,
        _voice.isMalayalamMode
            ? 'മൈക്രോഫോൺ അനുമതി ആവശ്യമാണ് അല്ലെങ്കിൽ ഈ ബ്രൗസറിൽ ലഭ്യമല്ല.'
            : 'Microphone permission required or speech recognition unavailable.',
        isError: true,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetBg = isDark ? const Color(0xFF101114) : const Color(0xFFFAF9F6);
    final headerBg = isDark ? const Color(0xFF17191E) : const Color(0xFF09090B);
    final cardBg = isDark ? const Color(0xFF1A1C22) : Colors.white;
    final softBg = isDark ? const Color(0xFF22242C) : const Color(0xFFF1EFE9);
    final borderCol = isDark ? const Color(0xFF2A2D36) : const Color(0xFFE6E2D8);
    final ink = isDark ? const Color(0xFFFAFAFA) : const Color(0xFF09090B);
    final muted = isDark ? const Color(0xFFA1A1AA) : const Color(0xFF6B7280);
    final bool isMl = _voice.isMalayalamMode;

    final auth = Provider.of<AuthProvider>(context);
    final roleBadge = auth.profile?.shortRoleLabel ?? 'Admin';

    final quickPrompts = auth.isCro
        ? (isMl
            ? const [
                'ഇന്നത്തെ ഗസ്റ്റുകൾ എത്ര?',
                'ഇന്നത്തെ ഗസ്റ്റ് PDF ഡൗൺലോഡ്',
                'CRO റിപ്പോർട്ട് PDF ഡൗൺലോഡ്',
                'പുതിയ ഗസ്റ്റിനെ ചേർക്കുക',
                'പ്രധാന സ്ഥലങ്ങൾ',
              ]
            : const [
                "How many guests today?",
                "Download today's guests PDF",
                "Download CRO report PDF",
                "Add guest",
                "Show top places",
              ])
        : auth.isSuperAdmin
            ? (isMl
                ? const [
                    'ഇന്നത്തെ ഗസ്റ്റുകൾ എത്ര?',
                    'ഇന്നത്തെ ഗസ്റ്റ് PDF ഡൗൺലോഡ്',
                    'അഡ്മിൻ പെർഫോമൻസ് PDF',
                    'CRO റിപ്പോർട്ട് PDF',
                    'ഈ മാസത്തെ ഡൊണേഷൻ എത്ര?',
                    'പുതിയ ഗസ്റ്റിനെ ചേർക്കുക',
                  ]
                : const [
                    "How many guests today?",
                    "Download today's guests PDF",
                    "Download admin performance PDF",
                    "Download CRO report PDF",
                    "Download donations PDF",
                    "Add guest",
                  ])
            : (isMl
                ? const [
                    'ഇന്നത്തെ ഗസ്റ്റുകൾ എത്ര?',
                    'ഇന്നത്തെ ഗസ്റ്റ് PDF ഡൗൺലോഡ്',
                    'ഈ മാസത്തെ ഡൊണേഷൻ എത്ര?',
                    'പുതിയ ഗസ്റ്റിനെ ചേർക്കുക',
                    'പ്രധാന സ്ഥലങ്ങൾ',
                  ]
                : const [
                    "How many guests today?",
                    "Download today's guests PDF",
                    "Download donations PDF",
                    "Add guest",
                    "Show top places",
                  ]);

    final bool isCompactMobile = MediaQuery.sizeOf(context).width < 520;
    final Widget langTogglePill = Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _LangChip(
            label: 'മലയാളം',
            active: isMl,
            onTap: () {
              _voice.unlockAudio();
              setState(() => _voice.setLocale('ml-IN'));
            },
          ),
          _LangChip(
            label: 'EN',
            active: !isMl,
            onTap: () {
              _voice.unlockAudio();
              setState(() => _voice.setLocale('en-IN'));
            },
          ),
        ],
      ),
    );

    final List<Widget> headerActionIcons = [
      IconButton(
        tooltip: isMl ? 'അവസാന 5 ഹിസ്റ്ററി' : 'Recent 5 History',
        padding: EdgeInsets.all(isCompactMobile ? 6 : 8),
        constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
        icon: Icon(
          Icons.history_rounded,
          color: _showHistoryPanel && _recentHistory.isNotEmpty
              ? const Color(0xFF34D399)
              : Colors.white70,
          size: 20,
        ),
        onPressed: () {
          setState(() => _showHistoryPanel = !_showHistoryPanel);
        },
      ),
      IconButton(
        tooltip: _autoSpeak ? 'Auto Voice On' : 'Muted',
        padding: EdgeInsets.all(isCompactMobile ? 6 : 8),
        constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
        icon: Icon(
          _autoSpeak ? Icons.volume_up_rounded : Icons.volume_off_rounded,
          color: _autoSpeak ? const Color(0xFF34D399) : Colors.white54,
          size: 20,
        ),
        onPressed: () {
          _voice.unlockAudio();
          setState(() => _autoSpeak = !_autoSpeak);
          if (!_autoSpeak) _voice.stopSpeaking();
        },
      ),
      IconButton(
        padding: EdgeInsets.all(isCompactMobile ? 6 : 8),
        constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
        icon: Icon(Icons.close_rounded, color: Colors.white.withValues(alpha: 0.72), size: 20),
        onPressed: () => Navigator.pop(context),
      ),
    ];

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Center(
        heightFactor: 1.0,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: Container(
            height: MediaQuery.of(context).size.height * (isCompactMobile ? 0.84 : 0.80),
            decoration: BoxDecoration(
              color: sheetBg,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
              border: Border.all(color: borderCol, width: 1.1),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.28),
                  blurRadius: 32,
                  offset: const Offset(0, -6),
                ),
              ],
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                // Premium Obsidian Header (Responsive for Mobile & Desktop)
                Container(
                  color: headerBg,
                  padding: EdgeInsets.fromLTRB(isCompactMobile ? 16 : 18, 10, isCompactMobile ? 12 : 12, 14),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 40,
                        height: 4,
                        margin: const EdgeInsets.only(bottom: 10),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.22),
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                      if (isCompactMobile) ...[
                        Row(
                          children: [
                            const MascotAiIcon(size: 38, showPlumBackdrop: true),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'City Guest AI',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 16.5,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white,
                                  letterSpacing: -0.2,
                                ),
                              ),
                            ),
                            ...headerActionIcons,
                          ],
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                              decoration: BoxDecoration(
                                color: AppColors.accent.withValues(alpha: 0.18),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(color: AppColors.accent.withValues(alpha: 0.45)),
                              ),
                              child: Text(
                                roleBadge,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFF6EE7B7),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                isMl ? 'മലയാളം • English' : 'Malayalam & English',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: _aiTypography(
                                  isMl ? 'മലയാളം • English' : 'Malayalam & English',
                                  fontSize: 11,
                                  fontWeight: FontWeight.w500,
                                  color: Colors.white.withValues(alpha: 0.65),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            langTogglePill,
                          ],
                        ),
                      ] else
                        Row(
                          children: [
                            const MascotAiIcon(size: 44, showPlumBackdrop: true),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'City Guest AI',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w800,
                                      color: Colors.white,
                                      letterSpacing: -0.2,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    isMl
                                        ? 'മലയാളം • English • $roleBadge'
                                        : 'Malayalam & English • $roleBadge',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: _aiTypography(
                                      isMl ? 'മലയാളം • English • $roleBadge' : 'Malayalam & English • $roleBadge',
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w500,
                                      color: Colors.white.withValues(alpha: 0.68),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            langTogglePill,
                            const SizedBox(width: 4),
                            ...headerActionIcons,
                          ],
                        ),
                    ],
                  ),
                ),

            // Quick Options Strip (Scan Photo + Role-Scoped Prompt Chips)
            Container(
              height: 50,
              decoration: BoxDecoration(
                color: cardBg,
                border: Border(bottom: BorderSide(color: borderCol)),
              ),
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                itemCount: quickPrompts.length + 1,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (ctx, i) {
                  if (i == 0) {
                    final scanLbl = isMl ? 'ഫോട്ടോ സ്കാൻ' : 'Scan Photo';
                    return InkWell(
                      onTap: _isThinking ? null : _pickAndScanPhoto,
                      borderRadius: BorderRadius.circular(999),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 5),
                        decoration: BoxDecoration(
                          color: AppColors.accent.withValues(alpha: isDark ? 0.22 : 0.12),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: AppColors.accent, width: 1.1),
                        ),
                        alignment: Alignment.center,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.document_scanner_rounded, size: 14, color: AppColors.accent),
                            const SizedBox(width: 6),
                            Text(
                              scanLbl,
                              style: _aiTypography(
                                scanLbl,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: AppColors.accent,
                                height: 1.2,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }
                  final prompt = quickPrompts[i - 1];
                  return InkWell(
                    onTap: () => _sendQuery(prompt),
                    borderRadius: BorderRadius.circular(999),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 5),
                      decoration: BoxDecoration(
                        color: softBg,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: borderCol),
                      ),
                      alignment: Alignment.center,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.auto_awesome_rounded, size: 13, color: AppColors.accent),
                          const SizedBox(width: 6),
                          Text(
                            prompt,
                            style: _aiTypography(
                              prompt,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: ink,
                              height: 1.2,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),

            // Recent 5 History Panel (collapsible via History button in header)
            if (_showHistoryPanel && _recentHistory.isNotEmpty)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.fromLTRB(14, 10, 14, 2),
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: borderCol),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.history_rounded, size: 15, color: AppColors.accent),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            isMl
                                ? 'അവസാന 5 ഹിസ്റ്ററി (${_recentHistory.length})'
                                : 'Recent History (${_recentHistory.length}/5)',
                            style: _aiTypography(
                              isMl ? 'അവസാന 5 ഹിസ്റ്ററി' : 'Recent History',
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: ink,
                              height: 1.2,
                            ),
                          ),
                        ),
                        InkWell(
                          onTap: () async {
                            final userId = Provider.of<AuthProvider>(context, listen: false).profile?.id;
                            await CityGuestAiService.clearHistory(userId);
                            if (mounted) {
                              setState(() => _recentHistory = []);
                            }
                          },
                          borderRadius: BorderRadius.circular(8),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            child: Text(
                              isMl ? 'ക്ലിയർ' : 'Clear',
                              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: muted),
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        InkWell(
                          onTap: () => setState(() => _showHistoryPanel = false),
                          borderRadius: BorderRadius.circular(8),
                          child: Padding(
                            padding: const EdgeInsets.all(2),
                            child: Icon(Icons.keyboard_arrow_up_rounded, size: 17, color: muted),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 165),
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: _recentHistory.length,
                        separatorBuilder: (_, __) => Divider(height: 6, color: borderCol.withValues(alpha: 0.6)),
                        itemBuilder: (ctx, i) {
                          final item = _recentHistory[i];
                          final IconData iconData = item.kind == 'photo'
                              ? Icons.document_scanner_outlined
                              : (item.kind == 'pdf' ? Icons.picture_as_pdf_rounded : Icons.chat_bubble_outline_rounded);
                          final Color iconColor = item.kind == 'pdf'
                              ? const Color(0xFFDC2626)
                              : (item.kind == 'photo' ? const Color(0xFF2563EB) : AppColors.accent);
                          final timeLabel = DateFormat('dd MMM, hh:mm a').format(item.timestamp.toLocal());

                          return InkWell(
                            onTap: () => _openHistoryItem(item),
                            borderRadius: BorderRadius.circular(10),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                              child: Row(
                                children: [
                                  Icon(iconData, size: 15, color: iconColor),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      item.query,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: _aiTypography(
                                        item.query,
                                        fontSize: 12.2,
                                        fontWeight: FontWeight.w600,
                                        color: ink,
                                        height: 1.25,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    timeLabel,
                                    style: TextStyle(fontSize: 10, color: muted),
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

            // Chat Messages Stream
            Expanded(
              child: ListView.builder(
                controller: _scrollController,
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                itemCount: _messages.length + (_isThinking ? 1 : 0),
                itemBuilder: (ctx, idx) {
                  if (_isThinking && idx == _messages.length) {
                    return const Align(
                      alignment: Alignment.centerLeft,
                      child: Padding(
                        padding: EdgeInsets.symmetric(vertical: 8),
                        child: PacmanLoader.mini(width: 58, height: 22),
                      ),
                    );
                  }

                  final msg = _messages[idx];
                  if (msg.isUser) {
                    return Align(
                      alignment: Alignment.centerRight,
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        constraints: BoxConstraints(
                          maxWidth: MediaQuery.of(context).size.width * 0.76,
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 11),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: isDark
                                ? [const Color(0xFFFAFAFA), const Color(0xFFE4E4E7)]
                                : [const Color(0xFF18181B), const Color(0xFF09090B)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: const BorderRadius.only(
                            topLeft: Radius.circular(18),
                            topRight: Radius.circular(18),
                            bottomLeft: Radius.circular(18),
                            bottomRight: Radius.circular(5),
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.12),
                              blurRadius: 10,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (msg.imageBytes != null) ...[
                              ClipRRect(
                                borderRadius: BorderRadius.circular(12),
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(maxHeight: 160, maxWidth: 220),
                                  child: Image.memory(msg.imageBytes!, fit: BoxFit.cover),
                                ),
                              ),
                              const SizedBox(height: 8),
                            ],
                            Text(
                              msg.text,
                              style: _aiTypography(
                                msg.text,
                                fontSize: 13.8,
                                fontWeight: FontWeight.w500,
                                color: isDark ? const Color(0xFF09090B) : Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }

                  return Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Padding(
                          padding: EdgeInsets.only(top: 2, right: 8),
                          child: MascotAiIcon(size: 28, isAnimating: false, showPlumBackdrop: true),
                        ),
                        Flexible(
                          child: Container(
                            constraints: BoxConstraints(
                              maxWidth: MediaQuery.of(context).size.width * 0.78,
                            ),
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: cardBg,
                              borderRadius: const BorderRadius.only(
                                topLeft: Radius.circular(6),
                                topRight: Radius.circular(18),
                                bottomLeft: Radius.circular(18),
                                bottomRight: Radius.circular(18),
                              ),
                              border: Border.all(color: borderCol, width: 1.0),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: isDark ? 0.22 : 0.04),
                                  blurRadius: 12,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  msg.text,
                                  style: _aiTypography(
                                    msg.text,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w500,
                                    color: ink,
                                  ),
                                ),
                                if (msg.speakText != null) ...[
                                  const SizedBox(height: 10),
                                  InkWell(
                                    onTap: () {
                                      _voice.unlockAudio();
                                      _voice.speak(
                                        msg.speakText!,
                                        forceMalayalam: msg.isMalayalam,
                                      );
                                    },
                                    borderRadius: BorderRadius.circular(999),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                      decoration: BoxDecoration(
                                        color: AppColors.accent.withValues(alpha: 0.10),
                                        borderRadius: BorderRadius.circular(999),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Icon(Icons.volume_up_rounded, size: 14, color: AppColors.accent),
                                          const SizedBox(width: 5),
                                          Text(
                                            msg.isMalayalam ? 'കേൾക്കുക' : 'Listen',
                                            style: _aiTypography(
                                              msg.isMalayalam ? 'കേൾക്കുക' : 'Listen',
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w700,
                                              color: AppColors.accent,
                                              height: 1.2,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                                if (msg.actions.isNotEmpty) ...[
                                  const SizedBox(height: 10),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: msg.actions.map((act) {
                                      final bool isPdf = act.type == AiActionType.downloadPdf;
                                      final bool isScan = act.type == AiActionType.scanPhoto;
                                      return InkWell(
                                        onTap: () => _handleActionTap(act),
                                        borderRadius: BorderRadius.circular(999),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                                          decoration: BoxDecoration(
                                            gradient: LinearGradient(
                                              colors: isPdf
                                                  ? [const Color(0xFFDC2626), const Color(0xFFB91C1C)]
                                                  : (isScan
                                                      ? [const Color(0xFF2563EB), const Color(0xFF1D4ED8)]
                                                      : [const Color(0xFF10B981), const Color(0xFF059669)]),
                                            ),
                                            borderRadius: BorderRadius.circular(999),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              if (isPdf) ...[
                                                const Icon(Icons.picture_as_pdf_rounded, size: 13, color: Colors.white),
                                                const SizedBox(width: 5),
                                              ] else if (isScan) ...[
                                                const Icon(Icons.document_scanner_rounded, size: 13, color: Colors.white),
                                                const SizedBox(width: 5),
                                              ],
                                              Text(
                                                act.label,
                                                style: _aiTypography(
                                                  act.label,
                                                  fontSize: 11.5,
                                                  fontWeight: FontWeight.w700,
                                                  color: Colors.white,
                                                  height: 1.2,
                                                ),
                                              ),
                                              const SizedBox(width: 4),
                                              Icon(
                                                isPdf
                                                    ? Icons.download_rounded
                                                    : (isScan ? Icons.camera_alt_rounded : Icons.arrow_forward_rounded),
                                                size: 13,
                                                color: Colors.white,
                                              ),
                                            ],
                                          ),
                                        ),
                                      );
                                    }).toList(),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),

            ValueListenableBuilder<bool>(
              valueListenable: _voice.speakingNotifier,
              builder: (_, speaking, __) {
                if (!speaking) return const SizedBox.shrink();
                final label = isMl ? 'സംസാരിക്കുന്നു...' : 'Speaking...';
                final stopLbl = isMl ? 'നിർത്തുക' : 'Stop';
                return Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  color: const Color(0xFF2563EB).withValues(alpha: 0.12),
                  child: Row(
                    children: [
                      const Icon(Icons.volume_up_rounded, color: Color(0xFF2563EB), size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          label,
                          style: _aiTypography(
                            label,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF2563EB),
                            height: 1.2,
                          ),
                        ),
                      ),
                      InkWell(
                        onTap: () => _voice.stopSpeaking(),
                        child: Text(
                          stopLbl,
                          style: _aiTypography(
                            stopLbl,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: AppColors.danger,
                            height: 1.2,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),

            if (_isListening)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                color: AppColors.accent.withValues(alpha: 0.12),
                child: Row(
                  children: [
                    const Icon(Icons.mic_rounded, color: AppColors.accent, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _liveTranscript.isNotEmpty
                            ? _liveTranscript
                            : (isMl ? 'ശ്രദ്ധിക്കുന്നു... മലയാളത്തിൽ സംസാരിക്കുക' : 'Listening... Speak now'),
                        style: _aiTypography(
                          _liveTranscript.isNotEmpty
                              ? _liveTranscript
                              : (isMl ? 'ശ്രദ്ധിക്കുന്നു... മലയാളത്തിൽ സംസാരിക്കുക' : 'Listening... Speak now'),
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.accent,
                          height: 1.2,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

            // Premium Input & Mic Dock
            Container(
              padding: EdgeInsets.fromLTRB(isCompactMobile ? 10 : 14, 10, isCompactMobile ? 10 : 14, 14),
              decoration: BoxDecoration(
                color: cardBg,
                border: Border(top: BorderSide(color: borderCol)),
              ),
              child: SafeArea(
                top: false,
                child: Row(
                  children: [
                    GestureDetector(
                      onTap: _toggleMic,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        width: isCompactMobile ? 42 : 46,
                        height: isCompactMobile ? 42 : 46,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: _isListening
                                ? [const Color(0xFFEF4444), const Color(0xFFDC2626)]
                                : [const Color(0xFF10B981), const Color(0xFF059669)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: (_isListening ? Colors.red : AppColors.accent).withValues(alpha: 0.36),
                              blurRadius: _isListening ? 16 : 10,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        child: Icon(
                          _isListening ? Icons.stop_rounded : Icons.mic_rounded,
                          color: Colors.white,
                          size: isCompactMobile ? 20 : 22,
                        ),
                      ),
                    ),
                    SizedBox(width: isCompactMobile ? 6 : 8),
                    Tooltip(
                      message: isMl ? 'ഫോട്ടോ സ്കാൻ ചെയ്യുക (പേര്, നമ്പർ, സ്ഥലം)' : 'Scan Guest Photo (Name, Phone, Place)',
                      child: InkWell(
                        onTap: _isThinking ? null : _pickAndScanPhoto,
                        borderRadius: BorderRadius.circular(999),
                        child: Container(
                          width: isCompactMobile ? 40 : 44,
                          height: isCompactMobile ? 40 : 44,
                          decoration: BoxDecoration(
                            color: softBg,
                            shape: BoxShape.circle,
                            border: Border.all(color: borderCol),
                          ),
                          child: Icon(
                            Icons.document_scanner_outlined,
                            size: isCompactMobile ? 18 : 20,
                            color: ink,
                          ),
                        ),
                      ),
                    ),
                    SizedBox(width: isCompactMobile ? 6 : 8),
                    Expanded(
                      child: TextField(
                        controller: _textController,
                        textInputAction: TextInputAction.send,
                        onTap: () => _voice.unlockAudio(),
                        onChanged: (_) => _voice.unlockAudio(),
                        onSubmitted: _sendQuery,
                        style: _aiTypography(
                          _textController.text,
                          fontSize: isCompactMobile ? 13.5 : 14,
                          fontWeight: FontWeight.w500,
                          color: ink,
                          height: 1.35,
                        ),
                        decoration: InputDecoration(
                          hintText: isMl
                              ? (isCompactMobile ? 'ചോദിക്കുക / ടൈപ്പ്...' : 'ചോദിക്കുക അല്ലെങ്കിൽ മൈക്ക് അമർത്തുക...')
                              : (isCompactMobile ? 'Ask or type...' : 'Ask in Malayalam or English...'),
                          hintStyle: _aiTypography(
                            isMl
                                ? (isCompactMobile ? 'ചോദിക്കുക / ടൈപ്പ്...' : 'ചോദിക്കുക അല്ലെങ്കിൽ മൈക്ക് അമർത്തുക...')
                                : (isCompactMobile ? 'Ask or type...' : 'Ask in Malayalam or English...'),
                            fontSize: isCompactMobile ? 12.2 : 13,
                            fontWeight: FontWeight.w500,
                            color: muted,
                            height: 1.3,
                          ),
                          filled: true,
                          fillColor: softBg,
                          isDense: isCompactMobile,
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: isCompactMobile ? 14 : 16,
                            vertical: isCompactMobile ? 11 : 12,
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(999),
                            borderSide: BorderSide(color: borderCol),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(999),
                            borderSide: const BorderSide(color: AppColors.accent, width: 1.4),
                          ),
                        ),
                      ),
                    ),
                    SizedBox(width: isCompactMobile ? 6 : 8),
                    InkWell(
                      onTap: () => _sendQuery(_textController.text),
                      borderRadius: BorderRadius.circular(999),
                      child: Container(
                        width: isCompactMobile ? 42 : 46,
                        height: isCompactMobile ? 42 : 46,
                        decoration: BoxDecoration(
                          color: isDark ? Colors.white : const Color(0xFF09090B),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.arrow_upward_rounded,
                          size: isCompactMobile ? 19 : 20,
                          color: isDark ? const Color(0xFF09090B) : Colors.white,
                        ),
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
  }
}

class _LangChip extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _LangChip({
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
        decoration: BoxDecoration(
          color: active ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: _aiTypography(
            label,
            fontSize: 11,
            fontWeight: FontWeight.w800,
            color: active ? const Color(0xFF09090B) : Colors.white70,
            height: 1.2,
          ),
        ),
      ),
    );
  }
}

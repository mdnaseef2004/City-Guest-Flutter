import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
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

  const _ChatMessage({
    required this.text,
    this.speakText,
    required this.isUser,
    this.isMalayalam = false,
    this.actions = const [],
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

/// Animated 3D-extruded magenta rounded-triangle mascot icon with squinting `> <` face,
/// floating bobbing + 3D perspective tilt, and pill ground shadow.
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
      duration: const Duration(milliseconds: 4200),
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
              showPlumBackdrop: widget.showPlumBackdrop,
            ),
          );
        },
      ),
    );
  }
}

class _MascotAiPainter extends CustomPainter {
  final double progress;
  final bool showPlumBackdrop;

  _MascotAiPainter({
    required this.progress,
    this.showPlumBackdrop = true,
  });

  Path _buildRoundedTrianglePath(List<Offset> pts, double cornerRadius) {
    final path = Path();
    for (int i = 0; i < 3; i++) {
      final prev = pts[(i + 2) % 3];
      final curr = pts[i];
      final next = pts[(i + 1) % 3];

      final v1 = prev - curr;
      final v2 = next - curr;
      final l1 = v1.distance;
      final l2 = v2.distance;
      final r1 = math.min(cornerRadius, l1 * 0.32);
      final r2 = math.min(cornerRadius, l2 * 0.32);

      final pStart = curr + (v1 / l1) * r1;
      final pEnd = curr + (v2 / l2) * r2;

      if (i == 0) {
        path.moveTo(pStart.dx, pStart.dy);
      } else {
        path.lineTo(pStart.dx, pStart.dy);
      }
      path.quadraticBezierTo(curr.dx, curr.dy, pEnd.dx, pEnd.dy);
    }
    path.close();
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final s = math.min(size.width, size.height);
    final center = Offset(size.width / 2, size.height / 2);
    final t = progress * 2 * math.pi;

    // 1. Optional plum-purple circular vignette backdrop matching the pin canvas
    if (showPlumBackdrop) {
      final outerShadow = Paint()
        ..color = Colors.black.withValues(alpha: 0.28)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, s * 0.14);
      canvas.drawCircle(center.translate(0, s * 0.05), s * 0.47, outerShadow);

      final bgRect = Rect.fromCircle(center: center, radius: s * 0.48);
      final bgPaint = Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFF421541),
            Color(0xFF8C3C87),
            Color(0xFF4B1949),
          ],
          stops: [0.0, 0.52, 1.0],
        ).createShader(bgRect);
      canvas.drawCircle(center, s * 0.48, bgPaint);

      // Subtle glossy top-edge hairline border
      canvas.drawCircle(
        center,
        s * 0.472,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1.0, s * 0.025)
          ..color = const Color(0xFFE879F9).withValues(alpha: 0.30),
      );
    }

    final floatY = math.sin(t) * (s * 0.032);
    final tiltX = math.sin(t) * 0.16;
    final tiltY = math.cos(t) * 0.18;
    final tiltZ = math.sin(t + 0.5) * 0.08 - 0.12;

    // 2. Floating horizontal ground shadow pill underneath mascot
    final shadowWidth = s * (0.22 - math.sin(t) * 0.02);
    final shadowHeight = math.max(2.2, s * 0.055);
    final shadowCenter = Offset(center.dx, center.dy + s * 0.295);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: shadowCenter, width: shadowWidth, height: shadowHeight),
        Radius.circular(shadowHeight / 2),
      ),
      Paint()
        ..color = showPlumBackdrop
            ? const Color(0xFF2B0B2A).withValues(alpha: 0.72)
            : Colors.black.withValues(alpha: 0.32),
    );

    // 3. Transform local plane for 3D tilting downward rounded triangle
    final triCenter = Offset(center.dx + s * 0.015, center.dy - s * 0.045 + floatY);
    final triRadius = s * (showPlumBackdrop ? 0.245 : 0.34);

    // Base downward-pointing equilateral vertices tilted playfully
    final baseVerts = <Offset>[
      Offset(-triRadius * 0.92, -triRadius * 0.62), // upper-left
      Offset(triRadius * 0.96, -triRadius * 0.52),  // upper-right
      Offset(-triRadius * 0.04, triRadius * 0.96),  // bottom tip
    ];

    List<Offset> projectVerts(Offset shift, double scaleX, double scaleY) {
      return baseVerts.map((v) {
        final rx = v.dx * math.cos(tiltZ) - v.dy * math.sin(tiltZ);
        final ry = v.dx * math.sin(tiltZ) + v.dy * math.cos(tiltZ);
        return Offset(
          triCenter.dx + rx * scaleX + shift.dx,
          triCenter.dy + ry * scaleY + shift.dy,
        );
      }).toList();
    }

    final double scaleX = 1.0 - tiltY.abs() * 0.14;
    final double scaleY = 1.0 - tiltX.abs() * 0.10;
    final cornerR = triRadius * 0.32;

    // 4. Layered 3D extruded dark-plum wall shifted down-left
    final depthVec = Offset(
      -s * (0.068 + tiltY * 0.025),
      s * (0.036 + tiltX * 0.018),
    );
    const int steps = 8;
    for (int i = steps; i >= 1; i--) {
      final frac = i / steps;
      final backPath = _buildRoundedTrianglePath(
        projectVerts(depthVec * frac, scaleX, scaleY),
        cornerR,
      );
      canvas.drawPath(
        backPath,
        Paint()
          ..color = Color.lerp(
            const Color(0xFF4E052C),
            const Color(0xFF17010D),
            frac,
          )!,
      );
    }

    // 5. Vibrant Magenta/Fuchsia 3D Front Face
    final frontPts = projectVerts(Offset.zero, scaleX, scaleY);
    final frontPath = _buildRoundedTrianglePath(frontPts, cornerR);
    final faceBounds = frontPath.getBounds();

    final facePaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topRight,
        end: Alignment.bottomLeft,
        colors: [
          Color(0xFFF42595),
          Color(0xFFD6137A),
          Color(0xFF930851),
        ],
        stops: [0.0, 0.55, 1.0],
      ).createShader(faceBounds);
    canvas.drawPath(frontPath, facePaint);

    // Subtle beveled highlight on upper-right edge
    canvas.drawPath(
      frontPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.8, s * 0.016)
        ..color = const Color(0xFFFF85C8).withValues(alpha: 0.45),
    );

    // 6. Cute Expressive `> <` Squinting Chevron Eyes + Tiny Mouth Dash
    final faceCenter = Offset(
      (frontPts[0].dx + frontPts[1].dx + frontPts[2].dx) / 3,
      (frontPts[0].dy + frontPts[1].dy + frontPts[2].dy) / 3 - triRadius * 0.05,
    );

    Offset rotateFacePt(Offset local) {
      final rx = (local.dx * math.cos(tiltZ) - local.dy * math.sin(tiltZ)) * scaleX;
      final ry = (local.dx * math.sin(tiltZ) + local.dy * math.cos(tiltZ)) * scaleY;
      return faceCenter + Offset(rx, ry);
    }

    final strokeW = math.max(1.3, s * 0.032);
    final faceStroke = Paint()
      ..color = const Color(0xFF1A020F)
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeW
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final eyeDx = triRadius * 0.25;
    final eyeY = -triRadius * 0.08;
    final eyeH = triRadius * 0.12;
    final eyeW = triRadius * 0.12;

    // Left eye `>` pointing inward right
    final leftEye = Path()
      ..moveTo(rotateFacePt(Offset(-eyeDx - eyeW * 0.5, eyeY - eyeH)).dx,
          rotateFacePt(Offset(-eyeDx - eyeW * 0.5, eyeY - eyeH)).dy)
      ..lineTo(rotateFacePt(Offset(-eyeDx + eyeW * 0.5, eyeY)).dx,
          rotateFacePt(Offset(-eyeDx + eyeW * 0.5, eyeY)).dy)
      ..lineTo(rotateFacePt(Offset(-eyeDx - eyeW * 0.5, eyeY + eyeH)).dx,
          rotateFacePt(Offset(-eyeDx - eyeW * 0.5, eyeY + eyeH)).dy);
    canvas.drawPath(leftEye, faceStroke);

    // Right eye `<` pointing inward left
    final rightEye = Path()
      ..moveTo(rotateFacePt(Offset(eyeDx + eyeW * 0.5, eyeY - eyeH)).dx,
          rotateFacePt(Offset(eyeDx + eyeW * 0.5, eyeY - eyeH)).dy)
      ..lineTo(rotateFacePt(Offset(eyeDx - eyeW * 0.5, eyeY)).dx,
          rotateFacePt(Offset(eyeDx - eyeW * 0.5, eyeY)).dy)
      ..lineTo(rotateFacePt(Offset(eyeDx + eyeW * 0.5, eyeY + eyeH)).dx,
          rotateFacePt(Offset(eyeDx + eyeW * 0.5, eyeY + eyeH)).dy);
    canvas.drawPath(rightEye, faceStroke);

    // Tiny centered dash mouth
    final mouthY = triRadius * 0.15;
    final mouthHalfW = triRadius * 0.10;
    final m1 = rotateFacePt(Offset(-mouthHalfW, mouthY));
    final m2 = rotateFacePt(Offset(mouthHalfW, mouthY));
    canvas.drawLine(m1, m2, faceStroke);
  }

  @override
  bool shouldRepaint(covariant _MascotAiPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.showPlumBackdrop != showPlumBackdrop;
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

    final quickPrompts = isMl
        ? const [
            'ഇന്നത്തെ ഗസ്റ്റുകൾ എത്ര?',
            'ഈ മാസത്തെ ഡൊണേഷൻ എത്ര?',
            'പുതിയ ഗസ്റ്റിനെ ചേർക്കുക',
            'പ്രധാന സ്ഥലങ്ങൾ',
          ]
        : const [
            "How many guests today?",
            "This month's donations?",
            "Add guest",
            "Show top places",
          ];

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        height: MediaQuery.of(context).size.height * 0.80,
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
            // Premium Obsidian Header
            Container(
              color: headerBg,
              padding: const EdgeInsets.fromLTRB(18, 10, 12, 14),
              child: Column(
                children: [
                  Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.22),
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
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
                                  ? 'മലയാളം • English Voice Concierge'
                                  : 'Malayalam & English Voice Concierge',
                              style: _aiTypography(
                                isMl ? 'മലയാളം • English Voice Concierge' : 'Malayalam & English Voice Concierge',
                                fontSize: 11.5,
                                fontWeight: FontWeight.w500,
                                color: Colors.white.withValues(alpha: 0.68),
                              ),
                            ),
                          ],
                        ),
                      ),
                      // Language Toggle Pill
                      Container(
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
                      ),
                      const SizedBox(width: 4),
                      IconButton(
                        tooltip: _autoSpeak ? 'Auto Voice On' : 'Muted',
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
                        icon: Icon(Icons.close_rounded, color: Colors.white.withValues(alpha: 0.72), size: 20),
                        onPressed: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // Quick Prompt Suggestion Chips
            Container(
              height: 50,
              decoration: BoxDecoration(
                color: cardBg,
                border: Border(bottom: BorderSide(color: borderCol)),
              ),
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                itemCount: quickPrompts.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (ctx, i) {
                  return InkWell(
                    onTap: () => _sendQuery(quickPrompts[i]),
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
                            quickPrompts[i],
                            style: _aiTypography(
                              quickPrompts[i],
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
                        child: Text(
                          msg.text,
                          style: _aiTypography(
                            msg.text,
                            fontSize: 13.8,
                            fontWeight: FontWeight.w500,
                            color: isDark ? const Color(0xFF09090B) : Colors.white,
                          ),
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
                                      return InkWell(
                                        onTap: () {
                                          Navigator.pop(context);
                                          widget.onExecuteAction(act);
                                        },
                                        borderRadius: BorderRadius.circular(999),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                                          decoration: BoxDecoration(
                                            gradient: const LinearGradient(
                                              colors: [Color(0xFF10B981), Color(0xFF059669)],
                                            ),
                                            borderRadius: BorderRadius.circular(999),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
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
                                              const Icon(Icons.arrow_forward_rounded, size: 13, color: Colors.white),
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
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 16),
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
                        width: 48,
                        height: 48,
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
                          size: 22,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _textController,
                        textInputAction: TextInputAction.send,
                        onTap: () => _voice.unlockAudio(),
                        onChanged: (_) => _voice.unlockAudio(),
                        onSubmitted: _sendQuery,
                        style: _aiTypography(
                          _textController.text,
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: ink,
                          height: 1.35,
                        ),
                        decoration: InputDecoration(
                          hintText: isMl
                              ? 'ചോദിക്കുക അല്ലെങ്കിൽ മൈക്ക് അമർത്തുക...'
                              : 'Ask in Malayalam or English...',
                          hintStyle: _aiTypography(
                            isMl
                                ? 'ചോദിക്കുക അല്ലെങ്കിൽ മൈക്ക് അമർത്തുക...'
                                : 'Ask in Malayalam or English...',
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: muted,
                            height: 1.3,
                          ),
                          filled: true,
                          fillColor: softBg,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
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
                    const SizedBox(width: 8),
                    InkWell(
                      onTap: () => _sendQuery(_textController.text),
                      borderRadius: BorderRadius.circular(999),
                      child: Container(
                        width: 46,
                        height: 46,
                        decoration: BoxDecoration(
                          color: isDark ? Colors.white : const Color(0xFF09090B),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.arrow_upward_rounded,
                          size: 20,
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

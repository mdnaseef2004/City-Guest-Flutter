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

class AiVoiceFloatingButton extends StatelessWidget {
  final VoidCallback onPressed;

  const AiVoiceFloatingButton({super.key, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFFFAFAFA) : const Color(0xFF09090B);
    final fg = isDark ? const Color(0xFF09090B) : Colors.white;

    return Tooltip(
      message: 'AI Voice Agent (മലയാളം / English)',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () {
            VoiceAgentService().unlockAudio();
            onPressed();
          },
          borderRadius: BorderRadius.circular(999),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: AppColors.accent.withValues(alpha: 0.75),
                width: 1.4,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.25),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 26,
                  height: 26,
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      colors: [Color(0xFF10B981), Color(0xFF059669)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.mic_rounded, size: 15, color: Colors.white),
                ),
                const SizedBox(width: 8),
                Text(
                  'AI Voice',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: fg,
                    letterSpacing: 0.1,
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
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFF10B981), Color(0xFF047857)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.circular(14),
                          boxShadow: [
                            BoxShadow(
                              color: AppColors.accent.withValues(alpha: 0.4),
                              blurRadius: 12,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        child: const Icon(Icons.graphic_eq_rounded, color: Colors.white, size: 22),
                      ),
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
                        Container(
                          width: 28,
                          height: 28,
                          margin: const EdgeInsets.only(top: 2, right: 8),
                          decoration: BoxDecoration(
                            color: AppColors.accent.withValues(alpha: 0.14),
                            shape: BoxShape.circle,
                            border: Border.all(color: AppColors.accent.withValues(alpha: 0.4)),
                          ),
                          child: const Icon(Icons.graphic_eq_rounded, size: 15, color: AppColors.accent),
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

import 'dart:convert';
import 'dart:typed_data';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../config/constants.dart';
import '../core/utils.dart';
import '../models/guest_visit.dart';
import '../models/profile.dart';
import '../utils/file_saver_helper.dart';
import 'assignment_service.dart';
import 'event_service.dart';
import 'guest_service.dart';
import 'ocr_helper.dart';
import 'pdf_service.dart';
import 'supabase_service.dart';

enum AiActionType {
  navigate,
  filterRecords,
  openAddGuestPrefill,
  openGuestSearch,
  downloadPdf,
  scanPhoto,
}

class VoiceGuestDraft {
  final String? guestName;
  final String? phoneNumber;
  final String? place;
  final String? purpose;
  final double? donationAmount;
  final String? donationTo;

  const VoiceGuestDraft({
    this.guestName,
    this.phoneNumber,
    this.place,
    this.purpose,
    this.donationAmount,
    this.donationTo,
  });

  VoiceGuestDraft merge(VoiceGuestDraft other) {
    return VoiceGuestDraft(
      guestName: (other.guestName?.trim().isNotEmpty == true) ? other.guestName!.trim() : guestName,
      phoneNumber: (other.phoneNumber?.trim().isNotEmpty == true) ? other.phoneNumber!.trim() : phoneNumber,
      place: (other.place?.trim().isNotEmpty == true) ? other.place!.trim() : place,
      purpose: (other.purpose?.trim().isNotEmpty == true) ? other.purpose!.trim() : purpose,
      donationAmount: other.donationAmount ?? donationAmount,
      donationTo: (other.donationTo?.trim().isNotEmpty == true) ? other.donationTo!.trim() : donationTo,
    );
  }

  bool get hasAnyField =>
      (guestName?.isNotEmpty == true) ||
      (phoneNumber?.isNotEmpty == true) ||
      (place?.isNotEmpty == true) ||
      (purpose?.isNotEmpty == true) ||
      (donationAmount != null && donationAmount! > 0);

  bool isReady({required bool isCro}) {
    final hasCore = (guestName?.isNotEmpty == true) &&
        (phoneNumber?.isNotEmpty == true) &&
        (place?.isNotEmpty == true);
    if (isCro) return hasCore;
    return hasCore && (purpose?.isNotEmpty == true);
  }
}

class AiQuickAction {
  final String label;
  final AiActionType type;
  final String? navId;
  final String? startDate;
  final String? endDate;
  final String? donationFilter;
  final String? searchQuery;
  final VoiceGuestDraft? draft;
  final String? pdfKind;
  final String? pdfGuestQuery;

  const AiQuickAction({
    required this.label,
    required this.type,
    this.navId,
    this.startDate,
    this.endDate,
    this.donationFilter,
    this.searchQuery,
    this.draft,
    this.pdfKind,
    this.pdfGuestQuery,
  });
}

class AiReply {
  final String text;
  final String speakText;
  final bool isMalayalam;
  final List<AiQuickAction> actions;
  final VoiceGuestDraft? updatedDraft;
  final String? awaitingSlot;

  const AiReply({
    required this.text,
    required this.speakText,
    required this.isMalayalam,
    this.actions = const [],
    this.updatedDraft,
    this.awaitingSlot,
  });
}

class AiHistoryItem {
  final String query;
  final String replyText;
  final bool isMalayalam;
  final DateTime timestamp;
  final String kind; // 'chat' | 'photo' | 'pdf'

  const AiHistoryItem({
    required this.query,
    required this.replyText,
    required this.isMalayalam,
    required this.timestamp,
    this.kind = 'chat',
  });

  factory AiHistoryItem.fromJson(Map<String, dynamic> json) {
    return AiHistoryItem(
      query: json['query']?.toString() ?? '',
      replyText: json['replyText']?.toString() ?? '',
      isMalayalam: json['isMalayalam'] == true,
      timestamp: DateTime.tryParse(json['timestamp']?.toString() ?? '') ?? DateTime.now(),
      kind: json['kind']?.toString() ?? 'chat',
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'query': query,
      'replyText': replyText,
      'isMalayalam': isMalayalam,
      'timestamp': timestamp.toIso8601String(),
      'kind': kind,
    };
  }
}

/// Built-in bilingual (Malayalam `ml-IN` + Manglish + English) smart assistant
/// scoped strictly to the signed-in user's role & Supabase data.
class CityGuestAiService {
  static const int maxRecentHistory = 5;

  static String _historyStorageKey(String? userId) =>
      'ai_agent_history_${(userId != null && userId.isNotEmpty) ? userId : 'default'}';

  static Future<List<AiHistoryItem>> loadRecentHistory(String? userId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_historyStorageKey(userId));
      if (raw == null || raw.trim().isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map((m) => AiHistoryItem.fromJson(Map<String, dynamic>.from(m)))
          .where((item) => item.query.trim().isNotEmpty)
          .take(maxRecentHistory)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  static Future<List<AiHistoryItem>> saveHistoryEntry({
    required String? userId,
    required AiHistoryItem item,
  }) async {
    try {
      final current = await loadRecentHistory(userId);
      final normalizedQuery = item.query.trim().toLowerCase();
      final updated = <AiHistoryItem>[
        item,
        ...current.where((e) => e.query.trim().toLowerCase() != normalizedQuery),
      ].take(maxRecentHistory).toList();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _historyStorageKey(userId),
        jsonEncode(updated.map((e) => e.toJson()).toList()),
      );
      return updated;
    } catch (_) {
      return const [];
    }
  }

  static Future<void> clearHistory(String? userId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_historyStorageKey(userId));
    } catch (_) {}
  }

  static bool detectMalayalamOrManglish(String text, {required bool defaultMalayalam}) {
    if (RegExp(r'[\u0D00-\u0D7F]').hasMatch(text)) return true;
    final lower = text.toLowerCase();
    const manglishMarkers = [
      'innathe', 'innu', 'ethra', 'aake', 'sthalam', 'sthalangal',
      'uddesham', 'uddeshyam', 'cherkuka', 'cherkkuka', 'cheyyuka',
      'kanikkuka', 'masam', 'paripadi', 'pise', 'paisa', 'peru',
      'njan', 'ente', 'ningal', 'namaskaram', 'malayalam',
    ];
    for (final m in manglishMarkers) {
      if (lower.contains(m)) return true;
    }
    // If user clearly spoke or typed in English words, respond & speak back in English!
    if (RegExp(r'[A-Za-z]').hasMatch(text)) {
      return false;
    }
    return defaultMalayalam;
  }

  static Future<AiReply> processQuery({
    required String rawInput,
    required Profile? profile,
    required bool isSuperAdmin,
    required bool isCro,
    required bool preferMalayalam,
    VoiceGuestDraft? activeDraft,
    String? awaitingSlot,
  }) async {
    final input = rawInput.trim();
    if (input.isEmpty) {
      return AiReply(
        text: preferMalayalam
            ? 'ദയവായി ഒരു ചോദ്യം ചോദിക്കുകയോ ടൈപ്പ് ചെയ്യുകയോ ചെയ്യുക.'
            : 'Please say or type a command or question.',
        speakText: preferMalayalam
            ? 'ദയവായി ഒരു ചോദ്യം ചോദിക്കുക.'
            : 'Please ask a question.',
        isMalayalam: preferMalayalam,
      );
    }

    final bool isMl = detectMalayalamOrManglish(input, defaultMalayalam: preferMalayalam);
    final lower = input.toLowerCase();

    // 0. Cancel active voice guest draft if requested
    if (activeDraft != null &&
        _containsAny(lower, ['cancel', 'stop', 'റദ്ദാക്കുക', 'വേണ്ട', 'venda', 'clear'])) {
      return AiReply(
        text: isMl
            ? 'ഗസ്റ്റ് എൻട്രി റദ്ദാക്കി. മറ്റെന്തെങ്കിലും സഹായം വേണോ?'
            : 'Cancelled the guest entry draft. How else can I help?',
        speakText: isMl
            ? 'ഗസ്റ്റ് എൻട്രി റദ്ദാക്കി.'
            : 'Cancelled the guest entry.',
        isMalayalam: isMl,
        updatedDraft: null,
        awaitingSlot: null,
      );
    }

    // 1. Continue guided voice-to-guest slot filling if in progress or user triggers Add Guest
    final bool triggersAddGuest = _containsAny(lower, [
      'add guest', 'new guest', 'create guest', 'record guest', 'dictate guest',
      'ഗസ്റ്റിനെ ചേർക്കുക', 'പുതിയ ഗസ്റ്റ്', 'ഗസ്റ്റ് ചേർക്കുക', 'ഗസ്റ്റ് ആഡ്',
      'puthiya guest', 'guest cherk', 'guest add',
    ]);

    if (awaitingSlot != null && activeDraft != null) {
      return _handleGuidedGuestSlot(
        input: input,
        draft: activeDraft,
        slot: awaitingSlot,
        isCro: isCro,
        isMl: isMl,
      );
    }

    if (triggersAddGuest) {
      final parsed = _extractGuestFields(input, isCro: isCro);
      return _buildDraftProgressReply(
        draft: activeDraft != null ? activeDraft.merge(parsed) : parsed,
        isCro: isCro,
        isMl: isMl,
      );
    }

    // 1a. Scan Photo / Visiting Card / Slip command
    if (_containsAny(lower, [
      'scan photo', 'scan image', 'scan card', 'scan guest', 'upload photo',
      'photo to text', 'ocr', 'ഫോട്ടോ സ്കാൻ', 'സ്കാൻ ചെയ്യുക', 'സ്കാൻ',
    ]) || lower == 'scan') {
      return AiReply(
        text: isMl
            ? 'ഗസ്റ്റിന്റെ പേര്, ഫോൺ നമ്പർ, സ്ഥലം എന്നിവയുള്ള ഫോട്ടോ അപ്‌ലോഡ് ചെയ്യാൻ താഴെയുള്ള "ഫോട്ടോ സ്കാൻ" ബട്ടൺ അമർത്തുക.'
            : 'Tap "Scan Photo Now" below to upload or capture a guest photo and convert the Name, Phone Number, and Place into text.',
        speakText: isMl
            ? 'ഫോട്ടോ സ്കാൻ ചെയ്യാൻ ബട്ടൺ അമർത്തുക.'
            : 'Tap Scan Photo Now to extract guest details from an image.',
        isMalayalam: isMl,
        actions: [
          AiQuickAction(
            label: isMl ? 'ഇപ്പോൾ ഫോട്ടോ സ്കാൻ ചെയ്യുക' : 'Scan Photo Now',
            type: AiActionType.scanPhoto,
          ),
        ],
      );
    }

    // 1b. Direct PDF download request in Malayalam / English
    final pdfReply = await _tryHandlePdfDownloadRequest(
      rawInput: input,
      lower: lower,
      isSuperAdmin: isSuperAdmin,
      isCro: isCro,
      isMl: isMl,
    );
    if (pdfReply != null) return pdfReply;

    // 2. Quick Navigation commands
    final navReply = _tryHandleNavigation(lower, isSuperAdmin: isSuperAdmin, isCro: isCro, isMl: isMl);
    if (navReply != null) return navReply;

    // 2b. Recent 5 History query
    if (_containsAny(lower, [
      'history', 'recent 5', 'last 5', 'recent queries', 'previous',
      'ഹിസ്റ്ററി', 'പഴയ ചോദ്യങ്ങൾ', 'മുൻപത്തെ',
    ])) {
      final hist = await loadRecentHistory(profile?.id);
      if (hist.isEmpty) {
        return AiReply(
          text: isMl ? 'ഇതുവരെ സമീപകാല ഹിസ്റ്ററി ഒന്നുമില്ല.' : 'No recent Agent AI history yet.',
          speakText: isMl ? 'സമീപകാല ഹിസ്റ്ററി ലഭ്യമല്ല.' : 'No recent history yet.',
          isMalayalam: isMl,
        );
      }
      final listText = hist
          .asMap()
          .entries
          .map((e) => '${e.key + 1}. ${e.value.query}')
          .join('\n');
      return AiReply(
        text: isMl
            ? 'അവസാന 5 ഹിസ്റ്ററി:\n$listText'
            : 'Last ${hist.length} recent history:\n$listText',
        speakText: isMl
            ? 'അവസാന ${hist.length} ചോദ്യങ്ങളുടെ ഹിസ്റ്ററി കാണിച്ചിരിക്കുന്നു.'
            : 'Showing your last ${hist.length} recent queries.',
        isMalayalam: isMl,
      );
    }

    // 3. Greetings / Help
    if (_containsAny(lower, [
      'hello', 'hi ', 'hey', 'salam', 'assalam', 'namaskaram', 'help', 'what can you do',
      'ഹലോ', 'നമസ്കാരം', 'സലാം', 'സഹായം', 'എന്തൊക്കെ ചെയ്യാം',
    ]) || lower == 'hi') {
      final userName = profile?.name ?? (isCro ? 'CRO' : 'Admin');
      final textMl = 'നമസ്കാരം $userName! ഞാൻ സിറ്റി ഗസ്റ്റ് വോയിസ് അസിസ്റ്റന്റാണ്.\n'
          'നിങ്ങൾക്ക് ചോദിക്കാവുന്നവ:\n'
          '• ഇന്നത്തെ ഗസ്റ്റുകൾ എത്ര?\n'
          '• ഇന്നത്തെ ഗസ്റ്റ് PDF ഡൗൺലോഡ് ചെയ്യുക\n'
          '• ഈ മാസത്തെ / ആകെ ഡൊണേഷൻ എത്ര?\n'
          '• സ്കാൻ ബട്ടൺ വഴി ഫോട്ടോയിൽ നിന്ന് പേര്, നമ്പർ, സ്ഥലം എന്നിവ ടെക്സ്റ്റാക്കുക\n'
          '• ഗസ്റ്റ് <പേര്> സ്ഥലം <സ്ഥലം> ഫോൺ <നമ്പർ> ചേർക്കുക';
      final textEn = 'Hello $userName! I am your City Guest Voice Assistant.\n'
          'Try asking:\n'
          '• "How many guests today?"\n'
          '• "Download today\'s guests PDF" or "Download donations PDF"\n'
          '• Tap the scan icon to convert a guest photo (Name, Phone, Place) into text\n'
          '• "Add guest Rashid from Calicut phone 9876543210"\n'
          '• "Show top places" or "Open reports"';
      return AiReply(
        text: isMl ? textMl : textEn,
        speakText: isMl
            ? 'നമസ്കാരം $userName. സിറ്റി ഗസ്റ്റ് അസിസ്റ്റന്റിലേക്ക് സ്വാഗതം. ഇന്നത്തെ ഗസ്റ്റുകളെക്കുറിച്ചോ ഡൊണേഷനുകളെക്കുറിച്ചോ ചോദിക്കാം, അല്ലെങ്കിൽ വോയിസ് വഴി പുതിയ ഗസ്റ്റിനെ ചേർക്കാം.'
            : 'Hello $userName. Welcome to City Guest Assistant. Ask me about guests, donations, events, or say add guest to fill a form by voice.',
        isMalayalam: isMl,
      );
    }

    // 4. Assignments / Tasks (Role-scoped via AssignmentService)
    if (_containsAny(lower, ['assignment', 'task', 'pending', 'അസൈൻമെന്റ്', 'ടാസ്ക്', 'ജോലി'])) {
      final assignments = await AssignmentService.getAssignments(isSuperAdmin);
      final pending = assignments.where((a) => a.status == 'pending').length;
      final inProgress = assignments.where((a) => a.status == 'in_progress').length;
      final completed = assignments.where((a) => a.status == 'completed').length;

      final textMl = 'അസൈൻമെന്റ് വിവരങ്ങൾ (${assignments.length} ആകെ):\n'
          '• പെൻഡിംഗ്: $pending\n'
          '• പുരോഗതിയിൽ: $inProgress\n'
          '• പൂർത്തിയായത്: $completed';
      final textEn = 'Assignments overview (${assignments.length} total):\n'
          '• Pending: $pending\n'
          '• In Progress: $inProgress\n'
          '• Completed: $completed';
      return AiReply(
        text: isMl ? textMl : textEn,
        speakText: isMl
            ? 'ആകെ ${assignments.length} അസൈൻമെന്റുകളിൽ $pending പെൻഡിംഗും $completed പൂർത്തിയായതുമാണ്.'
            : 'You have $pending pending and $completed completed out of ${assignments.length} assignments.',
        isMalayalam: isMl,
        actions: [
          AiQuickAction(
            label: isMl ? 'അസൈൻമെന്റുകൾ തുറക്കുക' : 'Open Assignments',
            type: AiActionType.navigate,
            navId: 'assignments',
          ),
        ],
      );
    }

    // 5. Fetch scoped Dashboard / CRO stats cleanly from Supabase
    final stats = isCro
        ? await GuestService.getCroDashboardStats(isSuperAdmin)
        : await GuestService.getDashboardStats(isSuperAdmin);

    final int totalGuests = ((stats['totalGuests'] ?? 0) as num).toInt();
    final int todayCount = ((stats['todayGuests'] ?? 0) as num).toInt();
    final double totalDonations = ((stats['totalDonations'] ?? 0) as num).toDouble();
    final double monthlyDonations = ((stats['monthlyDonations'] ?? 0) as num).toDouble();
    final int monthlyGuestsCount = ((stats['monthlyGuestsCount'] ?? 0) as num).toInt();
    final List<Map<String, dynamic>> rawGuests =
        List<Map<String, dynamic>>.from(stats['rawGuests'] ?? []);
    final List<Map<String, dynamic>> places =
        List<Map<String, dynamic>>.from(stats['guestsByPlace'] ?? []);
    final List<Map<String, dynamic>> purposes =
        List<Map<String, dynamic>>.from(stats['guestsByPurpose'] ?? []);
    final List<Map<String, dynamic>> rawEvents =
        List<Map<String, dynamic>>.from(stats['rawEvents'] ?? []);
    final int totalEventMembers = ((stats['totalEventMembers'] ?? 0) as num).toInt();

    final now = DateTime.now();
    final todayStr = DateFormat('yyyy-MM-dd').format(now);
    final monthStartStr = DateFormat('yyyy-MM-dd').format(DateTime(now.year, now.month, 1));

    // 6. Specific Place check (e.g. "Guests from Malappuram")
    if (_containsAny(lower, ['place', 'places', 'location', 'from ', 'സ്ഥലം', 'സ്ഥലങ്ങൾ', 'sthalam', 'sthalangal'])) {
      if (places.isEmpty) {
        return AiReply(
          text: isMl ? 'ഇതുവരെ സ്ഥലങ്ങളുടെ വിവരങ്ങൾ ലഭ്യമല്ല.' : 'No guest location data is recorded yet.',
          speakText: isMl ? 'സ്ഥലങ്ങളുടെ വിവരങ്ങൾ ലഭ്യമല്ല.' : 'No location data recorded yet.',
          isMalayalam: isMl,
        );
      }
      final topSummary = places.take(5).map((p) => '${p['place']}: ${p['count']}').join('\n• ');
      final speakTop = places.take(3).map((p) => '${p['place']} ${p['count']}').join(', ');
      return AiReply(
        text: isMl
            ? 'പ്രധാന ഗസ്റ്റ് സ്ഥലങ്ങൾ:\n• $topSummary'
            : 'Top guest locations:\n• $topSummary',
        speakText: isMl
            ? 'പ്രധാന സ്ഥലങ്ങൾ: $speakTop.'
            : 'Top guest locations are $speakTop.',
        isMalayalam: isMl,
      );
    }

    // 7. Purpose of visit breakdown (Super Admin & Sub Admin only — CRO entries do not record purpose)
    if (_containsAny(lower, ['purpose', 'reason', 'ഉദ്ദേശ്യം', 'uddesham', 'uddeshyam', 'എന്തിനാണ്'])) {
      if (isCro && !isSuperAdmin) {
        return AiReply(
          text: isMl
              ? 'CRO അക്കൗണ്ടുകളിൽ സന്ദർശന ഉദ്ദേശ്യം (Purpose of Visit) രേഖപ്പെടുത്താറില്ല.'
              : 'Customer Relation Officer (CRO) records do not include Purpose of Visit under admin rules.',
          speakText: isMl
              ? 'സിആർഒ അക്കൗണ്ടുകളിൽ സന്ദർശന ഉദ്ദേശ്യം രേഖപ്പെടുത്താറില്ല.'
              : 'CRO accounts do not record Purpose of Visit.',
          isMalayalam: isMl,
        );
      }
      if (purposes.isEmpty) {
        return AiReply(
          text: isMl ? 'സന്ദർശന ഉദ്ദേശ്യ വിവരങ്ങൾ ലഭ്യമല്ല.' : 'No guest purpose breakdown is available.',
          speakText: isMl ? 'ഉദ്ദേശ്യ വിവരങ്ങൾ ലഭ്യമല്ല.' : 'No purpose breakdown available.',
          isMalayalam: isMl,
        );
      }
      final topPurpose = purposes.take(5).map((p) => '${p['purpose']}: ${p['count']}').join('\n• ');
      return AiReply(
        text: isMl
            ? 'സന്ദർശന ഉദ്ദേശ്യങ്ങൾ:\n• $topPurpose'
            : 'Top visit purposes:\n• $topPurpose',
        speakText: isMl
            ? 'പ്രധാന സന്ദർശന ഉദ്ദേശ്യം ${purposes.first['purpose']}, ${purposes.first['count']} പേർ.'
            : 'The top purpose is ${purposes.first['purpose']} with ${purposes.first['count']} guests.',
        isMalayalam: isMl,
      );
    }

    // 8. Event attendance & events query
    if (_containsAny(lower, ['event', 'events', 'attendee', 'attendance', 'ഇവന്റ്', 'പരിപാടി', 'paripadi'])) {
      return AiReply(
        text: isMl
            ? 'ഇവന്റ് വിവരങ്ങൾ:\n• ആകെ ഇവന്റുകൾ: ${rawEvents.length}\n• ആകെ പങ്കെടുത്തവർ: $totalEventMembers'
            : 'Event Attendance summary:\n• Total Events: ${rawEvents.length}\n• Total Attendees: $totalEventMembers',
        speakText: isMl
            ? 'ആകെ ${rawEvents.length} ഇവന്റുകളിലായി $totalEventMembers പേർ പങ്കെടുത്തു.'
            : 'There are ${rawEvents.length} events with $totalEventMembers total attendees.',
        isMalayalam: isMl,
        actions: [
          AiQuickAction(
            label: isMl ? 'ഇവന്റുകൾ തുറക്കുക' : 'Open Events',
            type: AiActionType.navigate,
            navId: 'events',
          ),
        ],
      );
    }

    // 9. Donations queries (today / monthly / total)
    if (_containsAny(lower, [
      'donation', 'donations', 'amount', 'fund', 'collection', 'money',
      'ഡൊണേഷൻ', 'സംഭാവന', 'പണം', 'രൂപ', 'pise', 'paisa', 'cash',
    ])) {
      final isMonthOnly = _containsAny(lower, ['month', 'monthly', 'ഈ മാസം', 'മാസത്തെ', 'masam']);
      final todayRows = rawGuests.where((r) {
        final dt = DateTime.tryParse(r['created_at']?.toString() ?? '')?.toLocal();
        return dt != null && DateFormat('yyyy-MM-dd').format(dt) == todayStr;
      }).toList();
      final double todayDonations = todayRows.fold(
        0.0,
        (s, r) => s + ((r['donation_amount'] ?? 0) as num).toDouble(),
      );

      if (_containsAny(lower, ['today', 'ഇന്നത്തെ', 'innathe', 'innu'])) {
        final fToday = AppUtils.formatCurrency(todayDonations);
        return AiReply(
          text: isMl
              ? 'ഇന്നത്തെ ഡൊണേഷൻ തുക: $fToday (${todayRows.length} ഗസ്റ്റുകൾ)\nഈ മാസത്തെ ആകെ: ${AppUtils.formatCurrency(monthlyDonations)}'
              : "Today's donations: $fToday (${todayRows.length} guests)\nMonthly total: ${AppUtils.formatCurrency(monthlyDonations)}",
          speakText: isMl
              ? 'ഇന്ന് $fToday ഡൊണേഷൻ ലഭിച്ചു.'
              : "Today's donation total is $fToday.",
          isMalayalam: isMl,
          actions: [
            AiQuickAction(
              label: isMl ? 'ഇന്നത്തെ റെക്കോർഡുകൾ' : "Today's Records",
              type: AiActionType.filterRecords,
              startDate: todayStr,
              endDate: todayStr,
            ),
          ],
        );
      }

      final fMonth = AppUtils.formatCurrency(monthlyDonations);
      final fTotal = AppUtils.formatCurrency(totalDonations);
      return AiReply(
        text: isMl
            ? 'ഡൊണേഷൻ കണക്കുകൾ:\n• ഈ മാസം ($monthlyGuestsCount ഗസ്റ്റുകൾ): $fMonth\n• ആകെ ഡൊണേഷൻ: $fTotal'
            : 'Donation summary:\n• This Month ($monthlyGuestsCount guests): $fMonth\n• All-Time Total: $fTotal',
        speakText: isMonthOnly
            ? (isMl ? 'ഈ മാസത്തെ ഡൊണേഷൻ $fMonth ആണ്.' : 'This month donations total $fMonth.')
            : (isMl
                ? 'ഈ മാസം $fMonth ഉം ആകെ $fTotal ഉം ഡൊണേഷൻ ലഭിച്ചിട്ടുണ്ട്.'
                : 'This month donations are $fMonth, and all-time total is $fTotal.'),
        isMalayalam: isMl,
        actions: [
          AiQuickAction(
            label: isMl ? 'ഈ മാസത്തെ ഡൊണേഷനുകൾ' : 'Monthly Donations',
            type: AiActionType.filterRecords,
            startDate: monthStartStr,
            endDate: todayStr,
            donationFilter: 'donations_only',
          ),
          AiQuickAction(
            label: isMl ? 'എല്ലാ ഡൊണേഷനുകളും' : 'All Donations',
            type: AiActionType.filterRecords,
            donationFilter: 'donations_only',
          ),
        ],
      );
    }

    // 10. Today's Guests query
    if (_containsAny(lower, ['today', 'ഇന്നത്തെ', 'ഇന്ന്', 'innathe', 'innu'])) {
      final todayList = rawGuests.where((r) {
        final dt = DateTime.tryParse(r['created_at']?.toString() ?? '')?.toLocal();
        return dt != null && DateFormat('yyyy-MM-dd').format(dt) == todayStr;
      }).toList();
      final count = todayCount > 0 ? todayCount : todayList.length;
      final preview = todayList.take(4).map((g) => '${g['guest_name']} (${g['place'] ?? ''})').join('\n• ');

      final textMl = count == 0
          ? 'ഇന്ന് ഇതുവരെ ഗസ്റ്റുകളൊന്നും രേഖപ്പെടുത്തിയിട്ടില്ല.'
          : 'ഇന്ന് $count ഗസ്റ്റുകളെ രേഖപ്പെടുത്തിയിട്ടുണ്ട്:\n• $preview';
      final textEn = count == 0
          ? 'No guests recorded today yet.'
          : '$count guest(s) recorded today:\n• $preview';
      return AiReply(
        text: isMl ? textMl : textEn,
        speakText: count == 0
            ? (isMl ? 'ഇന്ന് ഇതുവരെ ഗസ്റ്റുകളെ രേഖപ്പെടുത്തിയിട്ടില്ല.' : 'No guests recorded today yet.')
            : (isMl ? 'ഇന്ന് $count ഗസ്റ്റുകൾ വന്നിട്ടുണ്ട്.' : 'There are $count guests recorded today.'),
        isMalayalam: isMl,
        actions: [
          AiQuickAction(
            label: isMl ? 'ഇന്നത്തെ ഗസ്റ്റുകളെ കാണുക' : "View Today's Guests",
            type: AiActionType.filterRecords,
            startDate: todayStr,
            endDate: todayStr,
          ),
        ],
      );
    }

    // 11. Admin / Own Performance query (strictly role-scoped!)
    if (_containsAny(lower, ['performance', 'admin', 'sub admin', 'cro', 'പെർഫോമൻസ്', 'അഡ്മിൻ'])) {
      if (!isSuperAdmin) {
        final fTotal = AppUtils.formatCurrency(totalDonations);
        final fMonth = AppUtils.formatCurrency(monthlyDonations);
        return AiReply(
          text: isMl
              ? 'നിങ്ങളുടെ വ്യക്തിഗത പെർഫോമൻസ്:\n• ആകെ ഗസ്റ്റുകൾ: $totalGuests\n• ഇന്ന്: $todayCount\n• ഈ മാസത്തെ ഡൊണേഷൻ: $fMonth\n• ആകെ ഡൊണേഷൻ: $fTotal'
              : 'Your personal performance:\n• Total Guests: $totalGuests\n• Today: $todayCount\n• Monthly Donations: $fMonth\n• Total Donations: $fTotal',
          speakText: isMl
              ? 'നിങ്ങൾ ആകെ $totalGuests ഗസ്റ്റുകളെയും $fTotal ഡൊണേഷനും രേഖപ്പെടുത്തി.'
              : 'You have recorded $totalGuests guests and $fTotal in donations.',
          isMalayalam: isMl,
        );
      }

      List<Map<String, dynamic>> perfList;
      if (isCro || _containsAny(lower, ['cro', 'സിആർഒ'])) {
        final croStats = isCro ? stats : await GuestService.getCroDashboardStats(true);
        perfList = List<Map<String, dynamic>>.from(croStats['croPerf'] ?? []);
      } else if (_containsAny(lower, ['super admin', 'superadmin'])) {
        perfList = List<Map<String, dynamic>>.from(stats['superAdminPerf'] ?? []);
      } else if (_containsAny(lower, ['sub admin', 'subadmin'])) {
        perfList = List<Map<String, dynamic>>.from(stats['subAdminPerf'] ?? []);
      } else {
        perfList = [
          ...List<Map<String, dynamic>>.from(stats['superAdminPerf'] ?? []),
          ...List<Map<String, dynamic>>.from(stats['subAdminPerf'] ?? []),
        ];
      }
      perfList.sort((a, b) => ((b['totalEntries'] ?? 0) as int).compareTo((a['totalEntries'] ?? 0) as int));
      final topPerf = perfList.take(4).map((p) {
        return '${p['name']}: ${p['totalEntries']} guests (${AppUtils.formatCurrency(p['totalDonations'] ?? 0)})';
      }).join('\n• ');
      return AiReply(
        text: topPerf.isEmpty
            ? (isMl ? 'പെർഫോമൻസ് വിവരങ്ങൾ ലഭ്യമല്ല.' : 'No performance records found.')
            : (isMl ? 'പ്രധാന പെർഫോമൻസ്:\n• $topPerf' : 'Top performance:\n• $topPerf'),
        speakText: topPerf.isEmpty
            ? (isMl ? 'പെർഫോമൻസ് വിവരങ്ങൾ ലഭ്യമല്ല.' : 'No performance records found.')
            : (isMl
                ? 'ഏറ്റവും കൂടുതൽ ഗസ്റ്റുകളെ ചേർത്തത് ${perfList.first['name']}, ${perfList.first['totalEntries']} ഗസ്റ്റുകൾ.'
                : 'Top contributor is ${perfList.first['name']} with ${perfList.first['totalEntries']} guests.'),
        isMalayalam: isMl,
      );
    }

    // 12. Search Guest by Name or Phone inside scoped rawGuests
    final searchCandidate = _extractSearchCandidate(input);
    if (searchCandidate.isNotEmpty) {
      final q = searchCandidate.toLowerCase();
      final matches = rawGuests.where((r) {
        final name = (r['guest_name']?.toString() ?? '').toLowerCase();
        final phone = (r['phone_number']?.toString() ?? '').toLowerCase();
        final place = (r['place']?.toString() ?? '').toLowerCase();
        return name.contains(q) || phone.contains(q) || place.contains(q);
      }).toList();

      if (matches.isNotEmpty) {
        final summary = matches.take(3).map((m) {
          final don = ((m['donation_amount'] ?? 0) as num).toDouble();
          final donText = don > 0 ? ' • ${AppUtils.formatCurrency(don)}' : '';
          return '${m['guest_name']} (${m['place'] ?? '-'}) • ${m['phone_number'] ?? '-'}$donText';
        }).join('\n• ');
        return AiReply(
          text: isMl
              ? '"$searchCandidate" തിരയലിൽ ${matches.length} ഗസ്റ്റുകളെ കണ്ടെത്തി:\n• $summary'
              : 'Found ${matches.length} match(es) for "$searchCandidate":\n• $summary',
          speakText: isMl
              ? '${matches.length} ഗസ്റ്റുകളെ കണ്ടെത്തി. ആദ്യത്തേത് ${matches.first['guest_name']}.'
              : 'Found ${matches.length} guest records matching $searchCandidate.',
          isMalayalam: isMl,
          actions: [
            AiQuickAction(
              label: isMl ? 'റെക്കോർഡ്സിൽ കാണുക' : 'Open in Records',
              type: AiActionType.openGuestSearch,
              searchQuery: matches.first['guest_name']?.toString() ?? searchCandidate,
            ),
          ],
        );
      }
    }

    // 13. General / Total Guests summary fallback
    if (_containsAny(lower, ['total', 'guests', 'guest', 'summary', 'count', 'how many', 'overview', 'ആകെ', 'എത്ര', 'ഗസ്റ്റ്', 'ethra'])) {
      final fMonth = AppUtils.formatCurrency(monthlyDonations);
      final fTotal = AppUtils.formatCurrency(totalDonations);
      return AiReply(
        text: isMl
            ? 'സിറ്റി ഗസ്റ്റ് സംഗ്രഹം:\n• ആകെ ഗസ്റ്റുകൾ: $totalGuests\n• ഇന്നത്തെ ഗസ്റ്റുകൾ: $todayCount\n• ഈ മാസത്തെ ഡൊണേഷൻ: $fMonth\n• ആകെ ഡൊണേഷൻ: $fTotal'
            : 'City Guest summary:\n• Total Guests: $totalGuests\n• Today\'s Guests: $todayCount\n• Monthly Donations: $fMonth\n• Total Donations: $fTotal',
        speakText: isMl
            ? 'ആകെ $totalGuests ഗസ്റ്റുകളും ഇന്ന് $todayCount ഗസ്റ്റുകളുമാണ്. ആകെ ഡൊണേഷൻ $fTotal ആണ്.'
            : 'Total guests are $totalGuests with $todayCount today. Total donations are $fTotal.',
        isMalayalam: isMl,
        actions: [
          AiQuickAction(
            label: isMl ? 'എല്ലാ റെക്കോർഡുകളും' : 'View All Records',
            type: AiActionType.filterRecords,
          ),
        ],
      );
    }

    // 14. Unrecognized query friendly bilingual prompt
    return AiReply(
      text: isMl
          ? 'ക്ഷമിക്കണം, എനിക്ക് കൃത്യമായി മനസ്സിലായില്ല. ഇങ്ങനെ ചോദിക്കാം:\n• "ഇന്നത്തെ ഗസ്റ്റുകൾ എത്ര?"\n• "ഈ മാസത്തെ ഡൊണേഷൻ എത്ര?"\n• "ഗസ്റ്റ് അഹമ്മദ് സ്ഥലം മലപ്പുറം ഫോൺ 9876543210 ചേർക്കുക"\n• "റെക്കോർഡ്സ് തുറക്കുക"'
          : 'I did not quite catch that. Try asking:\n• "How many guests today?"\n• "What is this month\'s donation?"\n• "Add guest Rashid from Calicut phone 9876543210"\n• "Open reports"',
      speakText: isMl
          ? 'ക്ഷമിക്കണം, വ്യക്തമായില്ല. ഇന്നത്തെ ഗസ്റ്റുകൾ, ഡൊണേഷൻ, അല്ലെങ്കിൽ ഗസ്റ്റ് ചേർക്കുക എന്ന് ചോദിക്കാം.'
          : 'Sorry, I did not catch that. Ask about guests, donations, or say add guest.',
      isMalayalam: isMl,
    );
  }

  static AiReply? _tryHandleNavigation(
    String lower, {
    required bool isSuperAdmin,
    required bool isCro,
    required bool isMl,
  }) {
    final bool hasNavVerb = _containsAny(lower, [
      'open', 'go to', 'show ', 'navigate', 'switch to',
      'തുറക്കുക', 'കാണിക്കുക', 'പോകുക', 'turakkuka', 'kanikkuka',
    ]);
    if (!hasNavVerb) return null;

    if (_containsAny(lower, ['report', 'reports', 'pdf', 'റിപ്പോർട്ട്'])) {
      return AiReply(
        text: isMl ? 'റിപ്പോർട്ട് പേജ് തുറക്കാം.' : 'Opening Reports.',
        speakText: isMl ? 'റിപ്പോർട്ട് തുറക്കുന്നു.' : 'Opening Reports.',
        isMalayalam: isMl,
        actions: [
          AiQuickAction(
            label: isMl ? 'റിപ്പോർട്ട്സ് തുറക്കുക' : 'Open Reports',
            type: AiActionType.navigate,
            navId: 'reports',
          ),
        ],
      );
    }
    if (_containsAny(lower, ['record', 'records', 'list', 'റെക്കോർഡ്', 'ലിസ്റ്റ്'])) {
      return AiReply(
        text: isMl ? 'ഗസ്റ്റ് റെക്കോർഡ്സ് തുറക്കാം.' : 'Opening Guest Records.',
        speakText: isMl ? 'റെക്കോർഡ്സ് തുറക്കുന്നു.' : 'Opening Guest Records.',
        isMalayalam: isMl,
        actions: [
          AiQuickAction(
            label: isMl ? 'റെക്കോർഡ്സ് തുറക്കുക' : 'Open Records',
            type: AiActionType.navigate,
            navId: 'records',
          ),
        ],
      );
    }
    if (_containsAny(lower, ['event', 'events', 'ഇവന്റ്', 'പരിപാടി'])) {
      return AiReply(
        text: isMl ? 'ഇവന്റ്സ് പേജ് തുറക്കാം.' : 'Opening Events.',
        speakText: isMl ? 'ഇവന്റ്സ് തുറക്കുന്നു.' : 'Opening Events.',
        isMalayalam: isMl,
        actions: [
          AiQuickAction(
            label: isMl ? 'ഇവന്റ്സ് തുറക്കുക' : 'Open Events',
            type: AiActionType.navigate,
            navId: 'events',
          ),
        ],
      );
    }
    if (_containsAny(lower, ['notification', 'notifications', 'നോട്ടിഫിക്കേഷൻ'])) {
      return AiReply(
        text: isMl ? 'നോട്ടിഫിക്കേഷനുകൾ തുറക്കാം.' : 'Opening Notifications.',
        speakText: isMl ? 'നോട്ടിഫിക്കേഷൻ തുറക്കുന്നു.' : 'Opening Notifications.',
        isMalayalam: isMl,
        actions: [
          AiQuickAction(
            label: isMl ? 'നോട്ടിഫിക്കേഷൻ' : 'Open Notifications',
            type: AiActionType.navigate,
            navId: 'notifications',
          ),
        ],
      );
    }
    if (_containsAny(lower, ['users', 'user management', 'യൂസേഴ്സ്'])) {
      if (!isSuperAdmin) {
        return AiReply(
          text: isMl
              ? 'യൂസർ മാനേജ്മെന്റ് സൂപ്പർ അഡ്മിനുകൾക്ക് മാത്രമേ അനുവദിച്ചിട്ടുള്ളൂ.'
              : 'Access denied: User Management is only available to Super Admins.',
          speakText: isMl
              ? 'യൂസർ മാനേജ്മെന്റ് സൂപ്പർ അഡ്മിനുകൾക്ക് മാത്രമാണ്.'
              : 'User Management is restricted to Super Admins only.',
          isMalayalam: isMl,
        );
      }
      return AiReply(
        text: isMl ? 'യൂസർ മാനേജ്മെന്റ് തുറക്കാം.' : 'Opening User Management.',
        speakText: isMl ? 'യൂസർ മാനേജ്മെന്റ് തുറക്കുന്നു.' : 'Opening Users.',
        isMalayalam: isMl,
        actions: [
          AiQuickAction(
            label: isMl ? 'യൂസേഴ്സ് തുറക്കുക' : 'Open Users',
            type: AiActionType.navigate,
            navId: 'users',
          ),
        ],
      );
    }
    if (_containsAny(lower, ['cro dashboard', 'cro'])) {
      if (!isSuperAdmin && !isCro) {
        return AiReply(
          text: isMl
              ? 'CRO ഡാഷ്ബോർഡ് സൂപ്പർ അഡ്മിനുകൾക്കും CRO ഓഫീസർമാർക്കും മാത്രമാണ്.'
              : 'Access denied: CRO Dashboard is restricted to Super Admins and CRO officers.',
          speakText: isMl
              ? 'CRO ഡാഷ്ബോർഡ് നിങ്ങൾക്ക് അനുവദിച്ചിട്ടില്ല.'
              : 'CRO Dashboard is restricted to Super Admins and CROs.',
          isMalayalam: isMl,
        );
      }
      return AiReply(
        text: isMl ? 'CRO ഡാഷ്ബോർഡ് തുറക്കാം.' : 'Opening CRO Dashboard.',
        speakText: isMl ? 'CRO ഡാഷ്ബോർഡ് തുറക്കുന്നു.' : 'Opening CRO Dashboard.',
        isMalayalam: isMl,
        actions: [
          AiQuickAction(
            label: isMl ? 'CRO ഡാഷ്ബോർഡ്' : 'Open CRO Dashboard',
            type: AiActionType.navigate,
            navId: 'cro_dashboard',
          ),
        ],
      );
    }
    if (_containsAny(lower, ['dashboard', 'home', 'ഡാഷ്ബോർഡ്'])) {
      return AiReply(
        text: isMl ? 'ഡാഷ്ബോർഡ് തുറക്കാം.' : 'Opening Dashboard.',
        speakText: isMl ? 'ഡാഷ്ബോർഡ് തുറക്കുന്നു.' : 'Opening Dashboard.',
        isMalayalam: isMl,
        actions: [
          AiQuickAction(
            label: isMl ? 'ഡാഷ്ബോർഡ്' : 'Open Dashboard',
            type: AiActionType.navigate,
            navId: isCro ? 'cro_dashboard' : 'dashboard',
          ),
        ],
      );
    }
    return null;
  }

  static AiReply _handleGuidedGuestSlot({
    required String input,
    required VoiceGuestDraft draft,
    required String slot,
    required bool isCro,
    required bool isMl,
  }) {
    final extracted = _extractGuestFields(input, isCro: isCro);
    VoiceGuestDraft next = draft.merge(extracted);

    // If user answered directly with plain text (no keyword prefix), map to the requested slot!
    if (slot == 'name' && (extracted.guestName == null || extracted.guestName!.isEmpty)) {
      next = next.merge(VoiceGuestDraft(guestName: input.trim()));
    } else if (slot == 'phone' && (extracted.phoneNumber == null || extracted.phoneNumber!.isEmpty)) {
      final digits = input.replaceAll(RegExp(r'[^0-9+]'), '');
      if (digits.length >= 7) {
        next = next.merge(VoiceGuestDraft(phoneNumber: digits));
      }
    } else if (slot == 'place' && (extracted.place == null || extracted.place!.isEmpty)) {
      next = next.merge(VoiceGuestDraft(place: input.trim()));
    } else if (slot == 'purpose' && !isCro && (extracted.purpose == null || extracted.purpose!.isEmpty)) {
      next = next.merge(VoiceGuestDraft(purpose: input.trim()));
    }

    return _buildDraftProgressReply(draft: next, isCro: isCro, isMl: isMl);
  }

  static AiReply _buildDraftProgressReply({
    required VoiceGuestDraft draft,
    required bool isCro,
    required bool isMl,
  }) {
    String? nextSlot;
    if (draft.guestName == null || draft.guestName!.isEmpty) {
      nextSlot = 'name';
    } else if (draft.phoneNumber == null || draft.phoneNumber!.isEmpty) {
      nextSlot = 'phone';
    } else if (draft.place == null || draft.place!.isEmpty) {
      nextSlot = 'place';
    } else if (!isCro && (draft.purpose == null || draft.purpose!.isEmpty)) {
      nextSlot = 'purpose';
    }

    final linesMl = <String>[];
    final linesEn = <String>[];
    if (draft.guestName?.isNotEmpty == true) {
      linesMl.add('• പേര്: ${draft.guestName}');
      linesEn.add('• Name: ${draft.guestName}');
    }
    if (draft.phoneNumber?.isNotEmpty == true) {
      linesMl.add('• ഫോൺ: ${draft.phoneNumber}');
      linesEn.add('• Phone: ${draft.phoneNumber}');
    }
    if (draft.place?.isNotEmpty == true) {
      linesMl.add('• സ്ഥലം: ${draft.place}');
      linesEn.add('• Place: ${draft.place}');
    }
    if (!isCro && draft.purpose?.isNotEmpty == true) {
      linesMl.add('• ഉദ്ദേശ്യം: ${draft.purpose}');
      linesEn.add('• Purpose: ${draft.purpose}');
    }
    if (draft.donationAmount != null && draft.donationAmount! > 0) {
      linesMl.add('• ഡൊണേഷൻ: ${AppUtils.formatCurrency(draft.donationAmount!)}');
      linesEn.add('• Donation: ${AppUtils.formatCurrency(draft.donationAmount!)}');
    }

    if (nextSlot != null) {
      final promptMl = switch (nextSlot) {
        'name' => 'ഗസ്റ്റിന്റെ പേര് എന്താണ്?',
        'phone' => 'ഗസ്റ്റിന്റെ ഫോൺ നമ്പർ പറയുക.',
        'place' => 'ഗസ്റ്റ് എവിടെ നിന്നാണ് (സ്ഥലം)?',
        'purpose' => 'സന്ദർശന ഉദ്ദേശ്യം എന്താണ്?',
        _ => '',
      };
      final promptEn = switch (nextSlot) {
        'name' => 'What is the guest\'s full name?',
        'phone' => 'Please say or enter the guest\'s phone number.',
        'place' => 'Where is the guest from (place)?',
        'purpose' => 'What is the purpose of visit?',
        _ => '',
      };

      final headerMl = linesMl.isEmpty ? '' : 'ശേഖരിച്ച വിവരങ്ങൾ:\n${linesMl.join('\n')}\n\n';
      final headerEn = linesEn.isEmpty ? '' : 'Captured details:\n${linesEn.join('\n')}\n\n';

      return AiReply(
        text: isMl ? '$headerMl$promptMl' : '$headerEn$promptEn',
        speakText: isMl ? promptMl : promptEn,
        isMalayalam: isMl,
        updatedDraft: draft,
        awaitingSlot: nextSlot,
        actions: draft.hasAnyField
            ? [
                AiQuickAction(
                  label: isMl ? 'ഫോം തുറക്കുക (പ്രീ-ഫിൽ)' : 'Open Pre-filled Form',
                  type: AiActionType.openAddGuestPrefill,
                  draft: draft,
                ),
              ]
            : const [],
      );
    }

    return AiReply(
      text: isMl
          ? 'ഗസ്റ്റ് വിവരങ്ങൾ തയ്യാറായി:\n${linesMl.join('\n')}\n\nതാഴെയുള്ള ബട്ടൺ അമർത്തി ഫോം തുറന്ന് സേവ് ചെയ്യാം.'
          : 'Guest details ready:\n${linesEn.join('\n')}\n\nTap below to open the pre-filled Add Guest form.',
      speakText: isMl
          ? 'ഗസ്റ്റ് വിവരങ്ങൾ തയ്യാറാണ്. ഫോം തുറന്ന് സേവ് ചെയ്യാവുന്നതാണ്.'
          : 'Guest details are ready. Tap to open the pre-filled form.',
      isMalayalam: isMl,
      updatedDraft: null,
      awaitingSlot: null,
      actions: [
        AiQuickAction(
          label: isMl ? 'ആഡ് ഗസ്റ്റ് ഫോം തുറക്കുക' : 'Open Pre-filled Add Guest',
          type: AiActionType.openAddGuestPrefill,
          draft: draft,
        ),
      ],
    );
  }

  static VoiceGuestDraft _extractGuestFields(String input, {required bool isCro}) {
    String? phone;
    final phoneMatch = RegExp(r'(?:\+?\d[\d\s-]{7,13}\d)').firstMatch(input);
    if (phoneMatch != null) {
      phone = phoneMatch.group(0)?.replaceAll(RegExp(r'[\s-]'), '');
    }

    double? donation;
    final donMatch = RegExp(
      r'(?:donation|amount|rs\.?|rupees|ഡൊണേഷൻ|സംഭാവന|രൂപ)\s*[:\-]?\s*(\d+(?:\.\d+)?)',
      caseSensitive: false,
    ).firstMatch(input);
    if (donMatch != null) {
      donation = double.tryParse(donMatch.group(1) ?? '');
    }

    String? place;
    final placeMatch = RegExp(
      r'(?:from|place|സ്ഥലം|sthalam)\s*[:\-]?\s*([A-Za-z\u0D00-\u0D7F\s]{2,30}?)(?=\s+(?:phone|ഫോൺ|purpose|ഉദ്ദേശ്യം|donation|ഡൊണേഷൻ|സംഭാവന|\d)|$)',
      caseSensitive: false,
    ).firstMatch(input);
    if (placeMatch != null) {
      place = placeMatch.group(1)?.trim();
    }

    String? purpose;
    if (!isCro) {
      final purpMatch = RegExp(
        r'(?:purpose|for|ഉദ്ദേശ്യം|uddesham|uddeshyam)\s*[:\-]?\s*([A-Za-z\u0D00-\u0D7F\s]{2,40}?)(?=\s+(?:phone|ഫോൺ|from|place|സ്ഥലം|donation|ഡൊണേഷൻ|\d)|$)',
        caseSensitive: false,
      ).firstMatch(input);
      if (purpMatch != null) {
        purpose = purpMatch.group(1)?.trim();
      }
    }

    String? name;
    final nameMatch = RegExp(
      r'(?:add guest|new guest|guest|name|ഗസ്റ്റിനെ ചേർക്കുക|ഗസ്റ്റ്|പേര്|peru)\s*[:\-]?\s*([A-Za-z\u0D00-\u0D7F\s.]{2,40}?)(?=\s+(?:from|place|സ്ഥലം|sthalam|phone|ഫോൺ|purpose|ഉദ്ദേശ്യം|donation|ഡൊണേഷൻ|\d)|$)',
      caseSensitive: false,
    ).firstMatch(input);
    if (nameMatch != null) {
      final candidate = nameMatch.group(1)?.trim() ?? '';
      if (candidate.isNotEmpty &&
          !_containsAny(candidate.toLowerCase(), ['ചേർക്കുക', 'cherkuka', 'add', 'form'])) {
        name = candidate;
      }
    }

    String? donationTo;
    final lower = input.toLowerCase();
    if (lower.contains('jamiul')) donationTo = 'Jamiul Futuh';
    if (lower.contains('shorbahana')) donationTo = 'Shorbahana';

    return VoiceGuestDraft(
      guestName: name,
      phoneNumber: phone,
      place: place,
      purpose: purpose,
      donationAmount: donation,
      donationTo: donationTo,
    );
  }

  static String _extractSearchCandidate(String input) {
    final cleaned = input
        .replaceAll(
          RegExp(
            r'\b(search|find|lookup|show|details|about|guest|guests|record|records)\b',
            caseSensitive: false,
          ),
          ' ',
        )
        .replaceAll(
          RegExp(r'(തിരയുക|കാണിക്കുക|വിവരങ്ങൾ|ഗസ്റ്റ്|ഗസ്റ്റിനെ)'),
          ' ',
        )
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return cleaned.length >= 2 ? cleaned : '';
  }

  static bool _containsAny(String haystack, List<String> needles) {
    for (final n in needles) {
      if (haystack.contains(n)) return true;
    }
    return false;
  }

  /// Extracts text from an uploaded guest slip/card/screenshot image and
  /// parses Name, Phone Number, and Place into an editable [VoiceGuestDraft].
  static Future<AiReply> processPhotoOcr({
    required Uint8List imageBytes,
    String mimeType = 'image/jpeg',
    required bool isCro,
    required bool preferMalayalam,
  }) async {
    String extractedText = '';
    try {
      extractedText = await extractTextFromImageBytes(
        imageBytes,
        mimeType: mimeType,
      );
    } catch (e) {
      return AiReply(
        text: preferMalayalam
            ? 'ഫോട്ടോയിൽ നിന്ന് ടെക്സ്റ്റ് വായിക്കാൻ കഴിഞ്ഞില്ല ($e). വ്യക്തമായ ഫോട്ടോ അപ്‌ലോഡ് ചെയ്യുകയോ താഴെ ടൈപ്പ് ചെയ്യുകയോ ചെയ്യുക.'
            : 'Could not read text from the photo ($e). Please try a clearer photo or type the details below.',
        speakText: preferMalayalam
            ? 'ഫോട്ടോയിൽ നിന്ന് ടെക്സ്റ്റ് വായിക്കാൻ കഴിഞ്ഞില്ല.'
            : 'Could not read text from the photo.',
        isMalayalam: preferMalayalam,
      );
    }

    final cleanRaw = extractedText.trim();
    if (cleanRaw.isEmpty) {
      return AiReply(
        text: preferMalayalam
            ? 'ഫോട്ടോയിൽ വ്യക്തമായ അക്ഷരങ്ങളോ നമ്പറോ കണ്ടെത്താനായില്ല. ദയവായി നല്ല വെളിച്ചത്തിൽ വ്യക്തമായ ഫോട്ടോ നൽകുക.'
            : 'No readable text or phone number was detected in this photo. Please try a clearer, well-lit image.',
        speakText: preferMalayalam
            ? 'ഫോട്ടോയിൽ അക്ഷരങ്ങൾ കണ്ടെത്താനായില്ല.'
            : 'No readable text detected in this photo.',
        isMalayalam: preferMalayalam,
      );
    }

    final draft = extractGuestFromOcrText(cleanRaw, isCro: isCro);

    final nameVal = draft.guestName ?? (preferMalayalam ? 'കണ്ടെത്താനായില്ല' : 'Not detected');
    final phoneVal = draft.phoneNumber ?? (preferMalayalam ? 'കണ്ടെത്താനായില്ല' : 'Not detected');
    final placeVal = draft.place ?? (preferMalayalam ? 'കണ്ടെത്താനായില്ല' : 'Not detected');

    final previewRaw = cleanRaw.length > 280 ? '${cleanRaw.substring(0, 280)}...' : cleanRaw;

    final String textMl = 'ഫോട്ടോയിൽ നിന്നുള്ള ടെക്സ്റ്റ്:\n$previewRaw\n\n'
        'തിരിച്ചറിഞ്ഞ വിവരങ്ങൾ:\n'
        '• പേര്: $nameVal\n'
        '• ഫോൺ നമ്പർ: $phoneVal\n'
        '• സ്ഥലം: $placeVal\n\n'
        'താഴെയുള്ള ബട്ടൺ അമർത്തി ആഡ് ഗസ്റ്റ് ഫോം തുറക്കാം, അല്ലെങ്കിൽ തിരുത്താൻ ടൈപ്പ് ചെയ്യുക.';

    final String textEn = 'Converted Text from Photo:\n$previewRaw\n\n'
        'Detected Guest Details:\n'
        '• Name: $nameVal\n'
        '• Phone: $phoneVal\n'
        '• Place: $placeVal\n\n'
        'Tap below to open the pre-filled Add Guest form, or reply to edit any missing field.';

    String? missingSlot;
    if (draft.guestName == null || draft.guestName!.isEmpty) {
      missingSlot = 'name';
    } else if (draft.phoneNumber == null || draft.phoneNumber!.isEmpty) {
      missingSlot = 'phone';
    } else if (draft.place == null || draft.place!.isEmpty) {
      missingSlot = 'place';
    } else if (!isCro && (draft.purpose == null || draft.purpose!.isEmpty)) {
      missingSlot = 'purpose';
    }

    final speakMl = draft.guestName != null
        ? 'ഫോട്ടോയിൽ നിന്ന് ${draft.guestName} എന്ന ഗസ്റ്റിന്റെ വിവരങ്ങൾ വായിച്ചെടുത്തു.'
        : 'ഫോട്ടോയിൽ നിന്നുള്ള വിവരങ്ങൾ ടെക്സ്റ്റാക്കി മാറ്റിയിട്ടുണ്ട്.';
    final speakEn = draft.guestName != null
        ? 'Extracted text from photo for guest ${draft.guestName}. You can open the pre-filled Add Guest form now.'
        : 'Converted the photo to text. Review the extracted details and open the Add Guest form.';

    return AiReply(
      text: preferMalayalam ? textMl : textEn,
      speakText: preferMalayalam ? speakMl : speakEn,
      isMalayalam: preferMalayalam,
      updatedDraft: draft,
      awaitingSlot: missingSlot,
      actions: [
        AiQuickAction(
          label: preferMalayalam ? 'ആഡ് ഗസ്റ്റ് ഫോം തുറക്കുക' : 'Open Pre-filled Add Guest',
          type: AiActionType.openAddGuestPrefill,
          draft: draft,
        ),
      ],
    );
  }

  /// Parses Name, Phone Number, and Place from raw multi-line OCR output.
  static VoiceGuestDraft extractGuestFromOcrText(String rawText, {required bool isCro}) {
    final lines = rawText
        .split(RegExp(r'\r?\n'))
        .map((l) => l.replaceAll(RegExp(r'\s+'), ' ').trim())
        .where((l) => l.isNotEmpty)
        .toList();

    String? phone;
    String? name;
    String? place;
    String? purpose;

    final phoneKeywordRe = RegExp(
      r'(?:phone|ph|mob|mobile|tel|cell|contact|whatsapp|call|no\.?|number|ഫോൺ|നമ്പർ)',
      caseSensitive: false,
    );
    final phoneNumberRe = RegExp(r'(?:\+?\d[\d\s\-().]{7,16}\d)');
    final emailOrUrlRe = RegExp(r'(@|https?://|www\.)', caseSensitive: false);

    String? normalizePhoneCandidate(String candidate) {
      final hasPlus = candidate.trim().startsWith('+');
      final digits = candidate.replaceAll(RegExp(r'[^0-9]'), '');
      if (digits.length < 8 || digits.length > 15) return null;
      return hasPlus ? '+$digits' : digits;
    }

    int? phoneLineIndex;
    // Pass 1: Look for labeled phone lines first
    for (int i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (!phoneKeywordRe.hasMatch(line)) continue;
      final m = phoneNumberRe.firstMatch(line);
      if (m != null) {
        final norm = normalizePhoneCandidate(m.group(0)!);
        if (norm != null) {
          phone = norm;
          phoneLineIndex = i;
          break;
        }
      }
    }
    // Pass 2: Any valid phone number pattern anywhere in text
    if (phone == null) {
      for (int i = 0; i < lines.length; i++) {
        for (final m in phoneNumberRe.allMatches(lines[i])) {
          final norm = normalizePhoneCandidate(m.group(0)!);
          if (norm != null) {
            phone = norm;
            phoneLineIndex = i;
            break;
          }
        }
        if (phone != null) break;
      }
    }

    // Check explicit labeled lines for Name / Place / Purpose
    final nameLabelRe = RegExp(
      r'^(?:name|guest(?:\s+name)?|full\s+name|visitor|mr\.?|mrs\.?|ms\.?|dr\.?|പേര്)\s*[:\-–.]?\s*(.+)$',
      caseSensitive: false,
    );
    final strictNameLabelRe = RegExp(
      r'^(?:name|guest(?:\s+name)?|full\s+name|visitor|പേര്)\s*[:\-–]\s*(.+)$',
      caseSensitive: false,
    );
    final placeLabelRe = RegExp(
      r'^(?:place|from|address|addr|location|loc|city|town|village|district|dist|സ്ഥലം)\s*[:\-–]\s*(.+)$',
      caseSensitive: false,
    );
    final purposeLabelRe = RegExp(
      r'^(?:purpose|visit|reason|meeting|ഉദ്ദേശ്യം)\s*[:\-–]\s*(.+)$',
      caseSensitive: false,
    );

    final Set<int> consumedIndices = {};
    for (int i = 0; i < lines.length; i++) {
      final line = lines[i];
      final mStrictName = strictNameLabelRe.firstMatch(line);
      if (mStrictName != null && name == null) {
        final val = mStrictName.group(1)!.replaceAll(phoneNumberRe, '').trim();
        if (val.isNotEmpty) {
          name = val;
          consumedIndices.add(i);
          continue;
        }
      }
      final mPlace = placeLabelRe.firstMatch(line);
      if (mPlace != null && place == null) {
        final val = mPlace.group(1)!.replaceAll(phoneNumberRe, '').trim();
        if (val.isNotEmpty) {
          place = val;
          consumedIndices.add(i);
          continue;
        }
      }
      if (!isCro) {
        final mPurpose = purposeLabelRe.firstMatch(line);
        if (mPurpose != null && purpose == null) {
          final val = mPurpose.group(1)!.trim();
          if (val.isNotEmpty) {
            purpose = val;
            consumedIndices.add(i);
            continue;
          }
        }
      }
    }

    // Handle single-line combined entries like "Rashid 9876543210 Malappuram"
    if (phone != null && phoneLineIndex != null && (name == null || place == null)) {
      final phoneLine = lines[phoneLineIndex];
      final m = phoneNumberRe.firstMatch(phoneLine);
      if (m != null) {
        final before = phoneLine
            .substring(0, m.start)
            .replaceAll(phoneKeywordRe, '')
            .replaceAll(RegExp(r'^[:\-–,\s]+|[:\-–,\s]+$'), '')
            .trim();
        final after = phoneLine
            .substring(m.end)
            .replaceAll(RegExp(r'^[:\-–,\s]+|[:\-–,\s]+$'), '')
            .trim();
        if (name == null && before.length >= 2 && RegExp(r'[A-Za-z\u0D00-\u0D7F]').hasMatch(before)) {
          name = before;
          consumedIndices.add(phoneLineIndex);
        }
        if (place == null && after.length >= 2 && RegExp(r'[A-Za-z\u0D00-\u0D7F]').hasMatch(after)) {
          place = after;
          consumedIndices.add(phoneLineIndex);
        }
      }
    }

    // Heuristic pass over remaining clean text lines for Name & Place
    final remainingLines = <String>[];
    for (int i = 0; i < lines.length; i++) {
      if (consumedIndices.contains(i)) continue;
      var line = lines[i];
      if (emailOrUrlRe.hasMatch(line)) continue;
      // Remove phone fragment if line had leftover label or number
      line = line
          .replaceAll(phoneNumberRe, '')
          .replaceAll(phoneKeywordRe, '')
          .replaceAll(RegExp(r'^[:\-–,|•\s]+|[:\-–,|•\s]+$'), '')
          .trim();
      if (line.length < 2) continue;
      if (!RegExp(r'[A-Za-z\u0D00-\u0D7F]').hasMatch(line)) continue;
      remainingLines.add(line);
    }

    // Match known Kerala/India districts/states to help distinguish Place vs Name
    final knownDistrictsLower = <String>{};
    for (final list in AppConstants.districtsByState.values) {
      for (final d in list) {
        knownDistrictsLower.add(d.toLowerCase());
      }
    }
    bool looksLikePlace(String text) {
      final l = text.toLowerCase();
      if (knownDistrictsLower.any((d) => l.contains(d))) return true;
      if (l.contains(',') ||
          RegExp(r'\b(road|rd|street|st|nagar|puram|city|dist|kerala|india|post|po|pin)\b', caseSensitive: false)
              .hasMatch(l)) {
        return true;
      }
      return false;
    }

    for (final cand in remainingLines) {
      if (place == null && looksLikePlace(cand) && name != null) {
        place = cand;
        continue;
      }
      if (name == null) {
        // Support comma-separated "Name, Place" on first line
        if (cand.contains(',') && !looksLikePlace(cand.split(',').first)) {
          final parts = cand.split(',');
          final p0 = parts.first.trim();
          final p1 = parts.sublist(1).join(',').trim();
          if (p0.length >= 2) name = p0;
          if (place == null && p1.length >= 2) place = p1;
          continue;
        }
        final mTitle = nameLabelRe.firstMatch(cand);
        name = (mTitle != null && !cand.contains(',')) ? cand : cand;
        continue;
      }
      if (place == null && cand.toLowerCase() != name.toLowerCase()) {
        place = cand;
      }
    }

    return VoiceGuestDraft(
      guestName: name,
      phoneNumber: phone,
      place: place,
      purpose: purpose,
    );
  }

  static Future<AiReply?> _tryHandlePdfDownloadRequest({
    required String rawInput,
    required String lower,
    required bool isSuperAdmin,
    required bool isCro,
    required bool isMl,
  }) async {
    final bool hasPdfWord = _containsAny(lower, ['pdf', 'പിഡിഎഫ്', 'receipt', 'രസീത്']);
    final bool hasDownloadVerb = _containsAny(lower, [
      'download', 'export', 'save', 'print', 'generate', 'give me', 'send',
      'ഡൗൺലോഡ്', 'എടുക്കുക', 'നൽകുക', 'വേണം', 'താ', 'തരൂ',
    ]);
    final bool hasReportTopic = _containsAny(lower, [
      'report', 'guest', 'guests', 'donation', 'donations', 'event', 'events',
      'cro', 'performance', 'record', 'records',
      'റിപ്പോർട്ട്', 'ഗസ്റ്റ്', 'ഡൊണേഷൻ', 'സംഭാവന', 'ഇവന്റ്', 'റെക്കോർഡ്',
    ]);

    if (!hasPdfWord && !(hasDownloadVerb && hasReportTopic)) {
      return null;
    }

    String? detectedKind;
    String? guestQuery;

    // Enforce admin rules on restricted report types
    if (_containsAny(lower, ['cro', 'സിആർഒ']) && !isSuperAdmin && !isCro) {
      return AiReply(
        text: isMl
            ? 'CRO റിപ്പോർട്ട് PDF സൂപ്പർ അഡ്മിനുകൾക്കും CRO ഓഫീസർമാർക്കും മാത്രമേ ഡൗൺലോഡ് ചെയ്യാൻ കഴിയൂ.'
            : 'Access denied: CRO Reports PDF is restricted to Super Admins and CRO officers.',
        speakText: isMl
            ? 'CRO റിപ്പോർട്ട് നിങ്ങൾക്ക് അനുവദിച്ചിട്ടില്ല.'
            : 'CRO reports are restricted to Super Admins and CROs.',
        isMalayalam: isMl,
      );
    }
    if (_containsAny(lower, ['performance', 'admin performance', 'പെർഫോമൻസ്']) &&
        !isSuperAdmin &&
        !_containsAny(lower, ['my ', 'personal', 'എന്റെ'])) {
      return AiReply(
        text: isMl
            ? 'ടീം അഡ്മിൻ പെർഫോമൻസ് PDF സൂപ്പർ അഡ്മിനുകൾക്ക് മാത്രമാണ്. നിങ്ങളുടെ ഗസ്റ്റുകളുടെ PDF വേണമെങ്കിൽ "ഇന്നത്തെ ഗസ്റ്റ് PDF" അല്ലെങ്കിൽ "എന്റെ ഗസ്റ്റ് PDF" എന്ന് ചോദിക്കുക.'
            : 'Access denied: Team Admin Performance PDF is restricted to Super Admins. Say "Download my guests PDF" or "Download today\'s guests PDF" for your own records.',
        speakText: isMl
            ? 'ടീം പെർഫോമൻസ് പിഡിഎഫ് സൂപ്പർ അഡ്മിനുകൾക്ക് മാത്രമാണ്.'
            : 'Team Admin Performance PDF is only available to Super Admins.',
        isMalayalam: isMl,
      );
    }

    if (_containsAny(lower, ['event', 'events', 'attendance', 'ഇവന്റ്', 'പരിപാടി'])) {
      detectedKind = 'events';
    } else if (_containsAny(lower, ['performance', 'admin performance', 'പെർഫോമൻസ്'])) {
      detectedKind = isSuperAdmin ? 'performance' : 'all';
    } else if (_containsAny(lower, ['donation', 'donations', 'സംഭാവന', 'ഡൊണേഷൻ'])) {
      detectedKind = 'donations';
    } else if (_containsAny(lower, ['today', 'ഇന്നത്തെ', 'ഇന്ന്', 'innathe'])) {
      detectedKind = 'today';
    } else if (_containsAny(lower, ['yesterday', 'ഇന്നലെ', 'innale'])) {
      detectedKind = 'yesterday';
    } else if (_containsAny(lower, ['week', 'weekly', 'ആഴ്ച'])) {
      detectedKind = 'week';
    } else if (_containsAny(lower, ['month', 'monthly', 'ഈ മാസം', 'മാസത്തെ', 'masam'])) {
      detectedKind = 'month';
    } else if (_containsAny(lower, ['cro', 'സിആർഒ']) || (isCro && _containsAny(lower, ['report', 'റിപ്പോർട്ട്']))) {
      detectedKind = 'cro';
    } else if (_containsAny(lower, ['all', 'complete', 'full', 'my ', 'എല്ലാ', 'മുഴുവൻ', 'എന്റെ'])) {
      detectedKind = 'all';
    } else if (_containsAny(lower, ['receipt', 'രസീത്', 'for '])) {
      final candidate = _extractPdfGuestCandidate(rawInput);
      if (candidate.isNotEmpty) {
        detectedKind = 'guest_receipt';
        guestQuery = candidate;
      }
    }

    // If user didn't specify which report (e.g. just "download pdf"), show 1-tap role-scoped PDF chips
    if (detectedKind == null) {
      final actions = <AiQuickAction>[
        AiQuickAction(
          label: isMl ? 'ഇന്നത്തെ ഗസ്റ്റ് PDF' : "Today's Guests PDF",
          type: AiActionType.downloadPdf,
          pdfKind: 'today',
        ),
        AiQuickAction(
          label: isMl ? 'ഈ മാസത്തെ PDF' : 'This Month PDF',
          type: AiActionType.downloadPdf,
          pdfKind: 'month',
        ),
        AiQuickAction(
          label: isMl ? 'ഡൊണേഷൻ PDF' : 'Donations PDF',
          type: AiActionType.downloadPdf,
          pdfKind: 'donations',
        ),
        AiQuickAction(
          label: isMl ? 'എല്ലാ ഗസ്റ്റുകളും PDF' : 'All Guests PDF',
          type: AiActionType.downloadPdf,
          pdfKind: 'all',
        ),
        AiQuickAction(
          label: isMl ? 'ഇവന്റ്സ് PDF' : 'Events PDF',
          type: AiActionType.downloadPdf,
          pdfKind: 'events',
        ),
        if (isCro || isSuperAdmin)
          AiQuickAction(
            label: isMl ? 'CRO റിപ്പോർട്ട് PDF' : 'CRO Report PDF',
            type: AiActionType.downloadPdf,
            pdfKind: 'cro',
          ),
        if (isSuperAdmin)
          AiQuickAction(
            label: isMl ? 'അഡ്മിൻ പെർഫോമൻസ് PDF' : 'Admin Performance PDF',
            type: AiActionType.downloadPdf,
            pdfKind: 'performance',
          ),
      ];

      return AiReply(
        text: isMl
            ? 'ഏത് PDF റിപ്പോർട്ടാണ് ഡൗൺലോഡ് ചെയ്യേണ്ടതെന്ന് തിരഞ്ഞെടുക്കുക (അല്ലെങ്കിൽ "ഇന്നത്തെ ഗസ്റ്റ് PDF ഡൗൺലോഡ് ചെയ്യുക" എന്ന് ചോദിക്കുക):'
            : 'Choose a PDF report below to download right away, or ask for a specific one (e.g. "Download today\'s guests PDF" or "Download donations PDF"):',
        speakText: isMl
            ? 'ഏത് പിഡിഎഫ് റിപ്പോർട്ടാണ് ഡൗൺലോഡ് ചെയ്യേണ്ടത് എന്ന് തിരഞ്ഞെടുക്കുക.'
            : 'Please select which PDF report you would like to download.',
        isMalayalam: isMl,
        actions: actions,
      );
    }

    // Generate & trigger the requested PDF download immediately!
    final result = await executePdfDownloadAction(
      pdfKind: detectedKind,
      guestQuery: guestQuery,
      isSuperAdmin: isSuperAdmin,
      isCro: isCro,
      isMl: isMl,
    );

    if (!result.success) {
      return AiReply(
        text: result.message,
        speakText: result.speakMessage,
        isMalayalam: isMl,
      );
    }

    return AiReply(
      text: result.message,
      speakText: result.speakMessage,
      isMalayalam: isMl,
      actions: [
        AiQuickAction(
          label: isMl ? 'വീണ്ടും ഡൗൺലോഡ്' : 'Download PDF Again',
          type: AiActionType.downloadPdf,
          pdfKind: detectedKind,
          pdfGuestQuery: guestQuery,
        ),
      ],
    );
  }

  static String _extractPdfGuestCandidate(String input) {
    final cleaned = input
        .replaceAll(
          RegExp(
            r'\b(download|export|get|give|me|print|pdf|receipt|report|for|of|guest|the|please)\b',
            caseSensitive: false,
          ),
          ' ',
        )
        .replaceAll(
          RegExp(r'(ഡൗൺലോഡ്|ചെയ്യുക|പിഡിഎഫ്|രസീത്|റിപ്പോർട്ട്|ഗസ്റ്റ്|വേണം|താ)'),
          ' ',
        )
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return cleaned.length >= 2 ? cleaned : '';
  }

  static Future<({bool success, String message, String speakMessage})> executePdfDownloadAction({
    required String pdfKind,
    String? guestQuery,
    required bool isSuperAdmin,
    required bool isCro,
    required bool isMl,
  }) async {
    final now = DateTime.now();
    final todayStr = DateFormat('yyyy-MM-dd').format(now);
    final yesterdayStr = DateFormat('yyyy-MM-dd').format(now.subtract(const Duration(days: 1)));
    final monthStartStr = DateFormat('yyyy-MM-dd').format(DateTime(now.year, now.month, 1));
    final weekStart = now.subtract(Duration(days: now.weekday - 1));
    final weekStartStr = DateFormat('yyyy-MM-dd').format(DateTime(weekStart.year, weekStart.month, weekStart.day));

    final List<String> defaultColumns = isCro
        ? ['name', 'phone', 'place', 'district', 'donation', 'donation_to', 'handled_by', 'date']
        : ['name', 'phone', 'place', 'district', 'purpose', 'donation', 'handled_by', 'date'];

    if (pdfKind == 'events') {
      final events = await EventService.getEvents(isSuperAdmin);
      if (events.isEmpty) {
        return (
          success: false,
          message: isMl ? 'ഇവന്റ് വിവരങ്ങളൊന്നും ലഭ്യമല്ല.' : 'No event records found to export.',
          speakMessage: isMl ? 'ഇവന്റ് വിവരങ്ങൾ ലഭ്യമല്ല.' : 'No event records found.',
        );
      }
      final eventMaps = events
          .map((e) => {
                'event_name': e.eventName,
                'event_place': e.eventPlace,
                'members_count': e.membersCount,
                'event_date': e.eventDate.toIso8601String(),
                'handled_by': e.handledBy,
              })
          .toList();
      final bytes = await PdfService.generateEventReportPdf(
        reportTitle: 'Event Attendance Report',
        events: eventMaps,
      );
      await FileSaverHelper.downloadFile(
        bytes: bytes,
        filename: 'events-report-$todayStr.pdf',
        mimeType: 'application/pdf',
      );
      return (
        success: true,
        message: isMl
            ? 'ഇവന്റ്സ് റിപ്പോർട്ട് PDF ഡൗൺലോഡ് ചെയ്തു (${events.length} ഇവന്റുകൾ).'
            : 'Downloaded Events Report PDF (${events.length} events).',
        speakMessage: isMl
            ? 'ഇവന്റ്സ് പിഡിഎഫ് ഡൗൺലോഡ് ചെയ്തു.'
            : 'Downloaded Events PDF.',
      );
    }

    if (pdfKind == 'cro') {
      final allUsers = isSuperAdmin ? await SupabaseService.getUsers() : <Profile>[];
      final croUsers = isSuperAdmin
          ? allUsers.where((u) => u.isCro).toList()
          : (SupabaseService.currentUser != null
              ? [await SupabaseService.getProfile(SupabaseService.currentUser!.id)]
              : <Profile>[]);
      final allGuests = await GuestService.getAllGuestsForReports(isSuperAdmin: isSuperAdmin);
      List<GuestVisit> croGuests = allGuests;
      if (isSuperAdmin && croUsers.isNotEmpty) {
        final croIds = croUsers.map((u) => u.id).toSet();
        final croNamesLower = croUsers.map((u) => u.name.trim().toLowerCase()).toSet();
        croGuests = allGuests.where((g) {
          if (croIds.contains(g.createdBy)) return true;
          final hb = (g.handledBy ?? '').trim().toLowerCase();
          return hb.isNotEmpty && croNamesLower.contains(hb);
        }).toList();
      }
      if (croGuests.isEmpty) {
        return (
          success: false,
          message: isMl ? 'CRO ഗസ്റ്റ് വിവരങ്ങളൊന്നും ലഭ്യമല്ല.' : 'No CRO guest records found to export.',
          speakMessage: isMl ? 'CRO വിവരങ്ങൾ ലഭ്യമല്ല.' : 'No CRO records found.',
        );
      }
      final bytes = await PdfService.generateCroReportPdf(
        filterLabel: 'All Time',
        guests: croGuests,
        croUsers: croUsers,
        selectedCroNames: const [],
      );
      await FileSaverHelper.downloadFile(
        bytes: bytes,
        filename: 'cro-report-$todayStr.pdf',
        mimeType: 'application/pdf',
      );
      return (
        success: true,
        message: isMl
            ? 'CRO റിപ്പോർട്ട് PDF ഡൗൺലോഡ് ചെയ്തു (${croGuests.length} ഗസ്റ്റുകൾ).'
            : 'Downloaded CRO Report PDF (${croGuests.length} guests).',
        speakMessage: isMl ? 'CRO റിപ്പോർട്ട് പിഡിഎഫ് ഡൗൺലോഡ് ചെയ്തു.' : 'Downloaded CRO Report PDF.',
      );
    }

    if (pdfKind == 'performance' && isSuperAdmin) {
      final guests = await GuestService.getAllGuestsForReports(
        startDate: monthStartStr,
        endDate: todayStr,
        isSuperAdmin: true,
      );
      final events = await EventService.getEvents(true);
      final allUsers = await SupabaseService.getUsers();
      final bytes = await PdfService.generateOutreachDepartmentPdf(
        filterLabel: DateFormat('MMMM yyyy').format(now),
        guests: guests,
        events: events,
        selectedAdminNames: const [],
        allUsers: allUsers,
      );
      await FileSaverHelper.downloadFile(
        bytes: bytes,
        filename: 'admin-performance-$todayStr.pdf',
        mimeType: 'application/pdf',
      );
      return (
        success: true,
        message: isMl
            ? 'അഡ്മിൻ പെർഫോമൻസ് PDF ഡൗൺലോഡ് ചെയ്തു (${guests.length} ഗസ്റ്റുകൾ).'
            : 'Downloaded Admin Performance PDF (${guests.length} guests this month).',
        speakMessage: isMl ? 'അഡ്മിൻ പെർഫോമൻസ് പിഡിഎഫ് ഡൗൺലോഡ് ചെയ്തു.' : 'Downloaded Admin Performance PDF.',
      );
    }

    if (pdfKind == 'guest_receipt' && guestQuery != null && guestQuery.trim().isNotEmpty) {
      final allGuests = await GuestService.getAllGuestsForReports(isSuperAdmin: isSuperAdmin);
      final q = guestQuery.trim().toLowerCase();
      final matches = allGuests.where((g) {
        return g.guestName.toLowerCase().contains(q) || g.phoneNumber.toLowerCase().contains(q);
      }).toList();
      if (matches.isEmpty) {
        return (
          success: false,
          message: isMl
              ? '"$guestQuery" എന്ന ഗസ്റ്റിനെ കണ്ടെത്താനായില്ല.'
              : 'No guest record found matching "$guestQuery".',
          speakMessage: isMl ? 'ഗസ്റ്റിനെ കണ്ടെത്താനായില്ല.' : 'No matching guest found.',
        );
      }
      final g = matches.first;
      final bytes = await PdfService.generateGuestReceipt(g);
      final safeName = g.guestName.replaceAll(RegExp(r'[^a-zA-Z0-9]+'), '_');
      await FileSaverHelper.downloadFile(
        bytes: bytes,
        filename: 'guest_receipt_$safeName.pdf',
        mimeType: 'application/pdf',
      );
      return (
        success: true,
        message: isMl
            ? '${g.guestName} എന്ന ഗസ്റ്റിന്റെ PDF രസീത് ഡൗൺലോഡ് ചെയ്തു.'
            : 'Downloaded PDF receipt for ${g.guestName}.',
        speakMessage: isMl
            ? '${g.guestName} എന്ന ഗസ്റ്റിന്റെ പിഡിഎഫ് ഡൗൺലോഡ് ചെയ്തു.'
            : 'Downloaded PDF receipt for ${g.guestName}.',
      );
    }

    if (pdfKind == 'donations') {
      final guests = await GuestService.getAllGuestsForReports(
        onlyDonations: true,
        isSuperAdmin: isSuperAdmin,
      );
      if (guests.isEmpty) {
        return (
          success: false,
          message: isMl ? 'ഡൊണേഷൻ വിവരങ്ങളൊന്നും ലഭ്യമല്ല.' : 'No donation records found to export.',
          speakMessage: isMl ? 'ഡൊണേഷൻ വിവരങ്ങൾ ലഭ്യമല്ല.' : 'No donation records found.',
        );
      }
      guests.sort((a, b) => b.donationAmount.compareTo(a.donationAmount));
      final bytes = await PdfService.generateDonationsPdfReport(
        reportTitle: 'Donations Report',
        guests: guests,
      );
      await FileSaverHelper.downloadFile(
        bytes: bytes,
        filename: 'donations-report-$todayStr.pdf',
        mimeType: 'application/pdf',
      );
      return (
        success: true,
        message: isMl
            ? 'ഡൊണേഷൻ റിപ്പോർട്ട് PDF ഡൗൺലോഡ് ചെയ്തു (${guests.length} റെക്കോർഡുകൾ).'
            : 'Downloaded Donations Report PDF (${guests.length} records).',
        speakMessage: isMl ? 'ഡൊണേഷൻ പിഡിഎഫ് ഡൗൺലോഡ് ചെയ്തു.' : 'Downloaded Donations Report PDF.',
      );
    }

    // Standard Guest Records PDF: today / yesterday / week / month / all
    String? startDate;
    String? endDate;
    String title = 'All Guest Records Report';
    String filePrefix = 'all-guests';

    if (pdfKind == 'today') {
      startDate = todayStr;
      endDate = todayStr;
      title = "Today's Guest Report ($todayStr)";
      filePrefix = 'todays-guests';
    } else if (pdfKind == 'yesterday') {
      startDate = yesterdayStr;
      endDate = yesterdayStr;
      title = "Yesterday's Guest Report ($yesterdayStr)";
      filePrefix = 'yesterdays-guests';
    } else if (pdfKind == 'week') {
      startDate = weekStartStr;
      endDate = todayStr;
      title = "This Week Guest Report ($weekStartStr to $todayStr)";
      filePrefix = 'weekly-guests';
    } else if (pdfKind == 'month') {
      startDate = monthStartStr;
      endDate = todayStr;
      title = '${DateFormat('MMMM yyyy').format(now)} Guest Report';
      filePrefix = 'monthly-guests';
    }

    final guests = await GuestService.getAllGuestsForReports(
      startDate: startDate,
      endDate: endDate,
      isSuperAdmin: isSuperAdmin,
    );
    if (guests.isEmpty) {
      return (
        success: false,
        message: isMl
            ? 'തിരഞ്ഞെടുത്ത കാലയളവിൽ ഗസ്റ്റ് വിവരങ്ങളൊന്നുമില്ല.'
            : 'No guest records found for $title.',
        speakMessage: isMl ? 'ഗസ്റ്റ് വിവരങ്ങളൊന്നുമില്ല.' : 'No guest records found to download.',
      );
    }

    final bytes = await PdfService.generateGuestRecordsPdf(
      reportTitle: title,
      guests: guests,
      selectedColumns: defaultColumns,
    );
    await FileSaverHelper.downloadFile(
      bytes: bytes,
      filename: '$filePrefix-$todayStr.pdf',
      mimeType: 'application/pdf',
    );
    return (
      success: true,
      message: isMl
          ? '$title PDF ഡൗൺലോഡ് ചെയ്തു (${guests.length} ഗസ്റ്റുകൾ).'
          : 'Downloaded $title PDF (${guests.length} guests).',
      speakMessage: isMl
          ? '${guests.length} ഗസ്റ്റുകളുടെ പിഡിഎഫ് ഡൗൺലോഡ് ചെയ്തു.'
          : 'Downloaded PDF with ${guests.length} guest records.',
    );
  }
}

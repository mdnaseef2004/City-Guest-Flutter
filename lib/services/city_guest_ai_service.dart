import 'package:intl/intl.dart';
import '../core/utils.dart';
import '../models/profile.dart';
import 'assignment_service.dart';
import 'guest_service.dart';

enum AiActionType {
  navigate,
  filterRecords,
  openAddGuestPrefill,
  openGuestSearch,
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

  const AiQuickAction({
    required this.label,
    required this.type,
    this.navId,
    this.startDate,
    this.endDate,
    this.donationFilter,
    this.searchQuery,
    this.draft,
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

/// Built-in bilingual (Malayalam `ml-IN` + Manglish + English) smart assistant
/// scoped strictly to the signed-in user's role & Supabase data.
class CityGuestAiService {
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

    // 2. Quick Navigation commands
    final navReply = _tryHandleNavigation(lower, isSuperAdmin: isSuperAdmin, isCro: isCro, isMl: isMl);
    if (navReply != null) return navReply;

    // 3. Greetings / Help
    if (_containsAny(lower, [
      'hello', 'hi ', 'hey', 'salam', 'assalam', 'namaskaram', 'help', 'what can you do',
      'ഹലോ', 'നമസ്കാരം', 'സലാം', 'സഹായം', 'എന്തൊക്കെ ചെയ്യാം',
    ]) || lower == 'hi') {
      final userName = profile?.name ?? (isCro ? 'CRO' : 'Admin');
      final textMl = 'നമസ്കാരം $userName! ഞാൻ സിറ്റി ഗസ്റ്റ് വോയിസ് അസിസ്റ്റന്റാണ്.\n'
          'നിങ്ങൾക്ക് ചോദിക്കാവുന്നവ:\n'
          '• ഇന്നത്തെ ഗസ്റ്റുകൾ എത്ര?\n'
          '• ഈ മാസത്തെ / ആകെ ഡൊണേഷൻ എത്ര?\n'
          '• ഗസ്റ്റ് <പേര്> സ്ഥലം <സ്ഥലം> ഫോൺ <നമ്പർ> ചേർക്കുക\n'
          '• പ്രധാന സ്ഥലങ്ങൾ / ഇവന്റുകൾ / അസൈൻമെന്റുകൾ കാണിക്കുക';
      final textEn = 'Hello $userName! I am your City Guest Voice Assistant.\n'
          'Try asking:\n'
          '• "How many guests today?"\n'
          '• "What is this month\'s donation?"\n'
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

    // 7. Purpose of visit breakdown
    if (_containsAny(lower, ['purpose', 'reason', 'ഉദ്ദേശ്യം', 'uddesham', 'uddeshyam', 'എന്തിനാണ്'])) {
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

      final perfList = isCro
          ? List<Map<String, dynamic>>.from(stats['croPerf'] ?? [])
          : [
              ...List<Map<String, dynamic>>.from(stats['superAdminPerf'] ?? []),
              ...List<Map<String, dynamic>>.from(stats['subAdminPerf'] ?? []),
            ];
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
    if (isSuperAdmin && _containsAny(lower, ['users', 'user management', 'യൂസേഴ്സ്'])) {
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
}

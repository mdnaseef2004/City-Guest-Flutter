import 'dart:io';
import 'dart:typed_data';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/guest_visit.dart';
import '../models/visited_place.dart';
import 'supabase_service.dart';

class GuestService {
  static final SupabaseClient _client = SupabaseService.client;

  // Helper to resolve current user's profile name cleanly for handled_by matching
  static String? _cachedProfileUserId;
  static String? _cachedProfileName;

  static Future<String?> _getCurrentUserName(String userId) async {
    if (_cachedProfileUserId == userId && _cachedProfileName != null) {
      return _cachedProfileName;
    }
    try {
      final row = await _client
          .from('profiles')
          .select('name')
          .eq('id', userId)
          .maybeSingle();
      final name = row?['name']?.toString().trim();
      _cachedProfileUserId = userId;
      _cachedProfileName = (name != null && name.isNotEmpty) ? name : null;
      return _cachedProfileName;
    } catch (_) {
      return null;
    }
  }

  static String? _buildOwnerOrHandledOrExpr(String userId, String? userName) {
    final cleanName = (userName ?? '')
        .trim()
        .replaceAll('"', '')
        .replaceAll('*', '')
        .replaceAll('(', ' ')
        .replaceAll(')', ' ')
        .trim();
    if (cleanName.isEmpty) return null;
    final quoted = cleanName.contains(',') ? '"$cleanName"' : cleanName;
    return 'created_by.eq.$userId,handled_by.ilike.$quoted';
  }

  // Duplicate Check: Check if same guest name entered today for target user
  static Future<bool> checkDuplicateGuest(String guestName, {String? targetUserId}) async {
    final user = SupabaseService.currentUser;
    if (user == null) return false;
    final effectiveUserId = (targetUserId != null && targetUserId.trim().isNotEmpty)
        ? targetUserId.trim()
        : user.id;

    final today = DateTime.now().toIso8601String().substring(0, 10);
    final response = await _client
        .from('guest_visits')
        .select('id')
        .eq('created_by', effectiveUserId)
        .ilike('guest_name', guestName.trim())
        .gte('created_at', '${today}T00:00:00.000Z')
        .lte('created_at', '${today}T23:59:59.999Z');

    return (response as List).isNotEmpty;
  }

  // Upload Guest Photo Bytes to Supabase Storage (works on Web, Mobile, and Desktop)
  static Future<String> uploadGuestPhotoBytes(
    Uint8List bytes, {
    String ext = 'jpg',
  }) async {
    final cleanExt = ext.toLowerCase().replaceAll('.', '');
    final safeExt = (cleanExt == 'png' || cleanExt == 'webp') ? cleanExt : 'jpg';
    final mime = safeExt == 'png'
        ? 'image/png'
        : (safeExt == 'webp' ? 'image/webp' : 'image/jpeg');
    final fileName = 'photos/guest-photo-${DateTime.now().millisecondsSinceEpoch}.$safeExt';

    await _client.storage.from('guest-pdfs').uploadBinary(
          fileName,
          bytes,
          fileOptions: FileOptions(contentType: mime, upsert: false),
        );
    return _client.storage.from('guest-pdfs').getPublicUrl(fileName);
  }

  // Legacy File wrapper
  static Future<String?> uploadGuestPhoto(File imageFile) async {
    try {
      final bytes = await imageFile.readAsBytes();
      final ext = imageFile.path.contains('.') ? imageFile.path.split('.').last : 'jpg';
      return await uploadGuestPhotoBytes(bytes, ext: ext);
    } catch (e) {
      return null;
    }
  }

  // Add New Guest Visit with Visited Places
  static Future<GuestVisit> addGuest({
    required String guestName,
    required String phoneNumber,
    String? occupation,
    String? photoUrl,
    required String place,
    required String district,
    String? state,
    String? country,
    bool isInternational = false,
    required String purpose,
    double donationAmount = 0.0,
    String? receiptNo,
    String? donationTo,
    String? pickedFrom,
    String? pickedDate,
    String? pickedTime,
    String? guestReturned,
    String? returnDate,
    String? returnTime,
    String? handledBy,
    String? createdByUserId,
    String? remarks,
    String? createdAtDate,
    List<VisitedPlace> visitedPlaces = const [],
  }) async {
    final user = SupabaseService.currentUser;
    if (user == null) throw Exception('User not authenticated');
    final String effectiveCreatorId =
        (createdByUserId != null && createdByUserId.trim().isNotEmpty)
            ? createdByUserId.trim()
            : user.id;

    // Insert guest_visits
    final Map<String, dynamic> insertPayload = {
      'guest_name': guestName.trim(),
      'phone_number': phoneNumber.trim(),
      'occupation': occupation?.trim(),
      'photo_url': photoUrl,
      'place': place.trim(),
      'district': district.trim(),
      'state': isInternational ? null : state,
      'country': isInternational ? country : null,
      'is_international': isInternational,
      'purpose': purpose.trim(),
      'donation_amount': donationAmount,
      'receipt_no': receiptNo?.trim(),
      'donation_to': donationTo?.trim(),
      'picked_from': pickedFrom?.trim(),
      'picked_date': pickedDate,
      'picked_time': pickedTime,
      'guest_returned': guestReturned,
      'return_date': returnDate,
      'return_time': returnTime,
      'handled_by': handledBy?.trim(),
      'remarks': remarks?.trim(),
      'created_by': effectiveCreatorId,
    };

    if (createdAtDate != null && createdAtDate.trim().isNotEmpty) {
      insertPayload['created_at'] = createdAtDate.trim();
    }

    final visitData = await _client.from('guest_visits').insert(insertPayload).select().single();

    final String visitId = visitData['id'].toString();

    // Batch insert visited_places if provided
    if (visitedPlaces.isNotEmpty) {
      final placesToInsert = visitedPlaces
          .where((vp) => vp.visitedPlace.trim().isNotEmpty)
          .map((vp) => {
                'guest_visit_id': visitId,
                'visited_place': vp.visitedPlace.trim(),
                'visit_date': vp.visitDate,
                'time_in': vp.timeIn,
                'time_out': vp.timeOut,
              })
          .toList();

      if (placesToInsert.isNotEmpty) {
        await _client.from('visited_places').insert(placesToInsert);
      }
    }

    return GuestVisit.fromJson(visitData);
  }

  // Update Guest Visit
  static Future<void> updateGuest(String id, Map<String, dynamic> updates, List<VisitedPlace> visitedPlaces) async {
    await _client.from('guest_visits').update(updates).eq('id', id);

    // Replace visited places
    await _client.from('visited_places').delete().eq('guest_visit_id', id);
    if (visitedPlaces.isNotEmpty) {
      final placesToInsert = visitedPlaces
          .where((vp) => vp.visitedPlace.trim().isNotEmpty)
          .map((vp) => {
                'guest_visit_id': id,
                'visited_place': vp.visitedPlace.trim(),
                'visit_date': vp.visitDate,
                'time_in': vp.timeIn,
                'time_out': vp.timeOut,
              })
          .toList();

      if (placesToInsert.isNotEmpty) {
        await _client.from('visited_places').insert(placesToInsert);
      }
    }
  }

  // Bulk Insert Guests from CSV / Excel Import
  static Future<void> bulkAddGuests(List<Map<String, dynamic>> rows) async {
    final user = SupabaseService.currentUser;
    if (user == null) throw Exception('Not authenticated');

    final visitsToInsert = rows.map((r) => {
      'guest_name': r['guest_name'] ?? 'Unknown',
      'phone_number': r['phone_number']?.toString() ?? '',
      'occupation': r['occupation'],
      'place': r['place'] ?? 'Unknown',
      'district': r['district'] ?? 'Unknown',
      'state': r['state'],
      'country': r['country'],
      'is_international': r['country'] != null && r['country'].toString().isNotEmpty,
      'purpose': r['purpose'] ?? 'Visit',
      'donation_amount': double.tryParse(r['donation_amount']?.toString() ?? '0') ?? 0.0,
      'receipt_no': r['receipt_no'],
      'picked_from': r['picked_from'] ?? '',
      'picked_date': r['picked_date'],
      'picked_time': r['picked_time'],
      'guest_returned': r['guest_returned'],
      'return_date': r['return_date'],
      'return_time': r['return_time'],
      'handled_by': r['handled_by'] ?? '',
      'remarks': r['remarks'] ?? '',
      'created_by': user.id,
      'created_at': r['visited_date'] ?? DateTime.now().toIso8601String(),
    }).toList();

    await _client.from('guest_visits').insert(visitsToInsert);
  }

  // Get Today's Guest Visits List
  static Future<List<GuestVisit>> getTodayGuests(bool isSuperAdmin) async {
    final user = SupabaseService.currentUser;
    if (user == null) return [];

    final now = DateTime.now();
    final todayStr = '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    
    dynamic query = _client.from('guest_visits').select('*, profiles!guest_visits_created_by_fkey(name), visited_places(*)');

    if (!isSuperAdmin) {
      final userName = await _getCurrentUserName(user.id);
      final orExpr = _buildOwnerOrHandledOrExpr(user.id, userName);
      if (orExpr != null) {
        query = query.or(orExpr);
      } else {
        query = query.eq('created_by', user.id);
      }
    }

    final data = await query
        .gte('created_at', '${todayStr}T00:00:00.000Z')
        .lte('created_at', '${todayStr}T23:59:59.999Z')
        .order('created_at', ascending: false);

    return (data as List).map((json) => GuestVisit.fromJson(json)).toList();
  }

  // Get All Guests For Reports
  static Future<List<GuestVisit>> getAllGuestsForReports({
    String? startDate,
    String? endDate,
    String? createdBy,
    String? handledBy,
    bool onlyDonations = false,
    bool isSuperAdmin = false,
  }) async {
    final user = SupabaseService.currentUser;
    if (user == null) return [];

    dynamic query = _client.from('guest_visits').select('*, profiles!guest_visits_created_by_fkey(name), visited_places(*)');

    if (!isSuperAdmin) {
      final userName = await _getCurrentUserName(user.id);
      final orExpr = _buildOwnerOrHandledOrExpr(user.id, userName);
      if (orExpr != null) {
        query = query.or(orExpr);
      } else {
        query = query.eq('created_by', user.id);
      }
    }
    if (createdBy != null && createdBy.isNotEmpty) query = query.eq('created_by', createdBy);
    if (handledBy != null && handledBy.isNotEmpty) query = query.eq('handled_by', handledBy);
    if (startDate != null && startDate.isNotEmpty) query = query.gte('created_at', '${startDate}T00:00:00.000Z');
    if (endDate != null && endDate.isNotEmpty) query = query.lte('created_at', '${endDate}T23:59:59.999Z');
    if (onlyDonations) query = query.gt('donation_amount', 0);

    final data = await query.order('created_at', ascending: false);
    return (data as List).map((json) => GuestVisit.fromJson(json)).toList();
  }

  // Fetch Guest Records with Filters & Pagination
  static Future<Map<String, dynamic>> getGuests({
    String? search,
    String? place,
    String? district,
    String? state,
    String? country,
    String? purpose,
    String? occupation,
    dynamic createdBy,
    dynamic handledBy,
    String? startDate,
    String? endDate,
    String? donationFilter,
    String? donationTo,
    int page = 1,
    int perPage = 20,
    bool isSuperAdmin = false,
  }) async {
    final user = SupabaseService.currentUser;
    if (user == null) throw Exception('User not authenticated');

    dynamic query = _client.from('guest_visits').select('*, profiles!guest_visits_created_by_fkey(name), visited_places(*)');

    String? ownerOrHandledExpr;
    if (!isSuperAdmin) {
      final userName = await _getCurrentUserName(user.id);
      ownerOrHandledExpr = _buildOwnerOrHandledOrExpr(user.id, userName);
      if (ownerOrHandledExpr != null && donationFilter != 'no_donation') {
        query = query.or(ownerOrHandledExpr);
      } else if (ownerOrHandledExpr == null) {
        query = query.eq('created_by', user.id);
      }
    }
    if (createdBy != null) {
      if (createdBy is List && createdBy.isNotEmpty) {
        query = query.filter('created_by', 'in', createdBy);
      } else if (createdBy is String && createdBy.isNotEmpty) {
        query = query.eq('created_by', createdBy);
      }
    }
    if (handledBy != null) {
      if (handledBy is List && handledBy.isNotEmpty) {
        query = query.filter('handled_by', 'in', handledBy);
      } else if (handledBy is String && handledBy.isNotEmpty) {
        query = query.eq('handled_by', handledBy);
      }
    }
    if (search != null && search.trim().isNotEmpty) {
      query = query.ilike('guest_name', '%${search.trim()}%');
    }
    if (place != null && place.isNotEmpty) query = query.eq('place', place);
    if (district != null && district.isNotEmpty) query = query.eq('district', district);
    if (state != null && state.isNotEmpty) query = query.eq('state', state);
    if (country != null && country.isNotEmpty) query = query.eq('country', country);
    if (purpose != null && purpose.isNotEmpty) query = query.eq('purpose', purpose);
    if (occupation != null && occupation.isNotEmpty) query = query.eq('occupation', occupation);
    if (donationTo != null && donationTo.isNotEmpty) query = query.eq('donation_to', donationTo);
    if (startDate != null && startDate.isNotEmpty) query = query.gte('created_at', '${startDate}T00:00:00.000Z');
    if (endDate != null && endDate.isNotEmpty) query = query.lte('created_at', '${endDate}T23:59:59.999Z');
    if (donationFilter == 'donations_only') query = query.gt('donation_amount', 0);
    if (donationFilter == 'no_donation') {
      if (!isSuperAdmin && ownerOrHandledExpr != null) {
        query = query.or('and(or($ownerOrHandledExpr),or(donation_amount.eq.0,donation_amount.is.null))');
      } else {
        query = query.or('donation_amount.eq.0,donation_amount.is.null');
      }
    }

    final fromIndex = (page - 1) * perPage;
    final toIndex = page * perPage - 1;

    final response = await query
        .order('created_at', ascending: false)
        .range(fromIndex, toIndex)
        .count(CountOption.exact);

    final List<GuestVisit> guests = (response.data as List)
        .map((json) => GuestVisit.fromJson(json))
        .toList();

    return {
      'data': guests,
      'total': response.count ?? 0,
    };
  }

  // Delete Guest Record
  static Future<void> deleteGuest(String id) async {
    await _client.from('guest_visits').delete().eq('id', id);
  }

  // Unique Dropdown Options
  static Future<List<String>> getUniquePlaces(bool isSuperAdmin) async {
    final user = SupabaseService.currentUser;
    dynamic query = _client.from('guest_visits').select('place');
    if (!isSuperAdmin && user != null) {
      final userName = await _getCurrentUserName(user.id);
      final orExpr = _buildOwnerOrHandledOrExpr(user.id, userName);
      query = orExpr != null ? query.or(orExpr) : query.eq('created_by', user.id);
    }
    final data = await query;
    final set = (data as List).map((e) => e['place']?.toString() ?? '').where((s) => s.isNotEmpty).toSet();
    final list = set.toList()..sort();
    return list;
  }

  static Future<List<String>> getUniquePurposes(bool isSuperAdmin) async {
    final user = SupabaseService.currentUser;
    dynamic query = _client.from('guest_visits').select('purpose');
    if (!isSuperAdmin && user != null) {
      final userName = await _getCurrentUserName(user.id);
      final orExpr = _buildOwnerOrHandledOrExpr(user.id, userName);
      query = orExpr != null ? query.or(orExpr) : query.eq('created_by', user.id);
    }
    final data = await query;
    final set = (data as List).map((e) => e['purpose']?.toString() ?? '').where((s) => s.isNotEmpty).toSet();
    final list = set.toList()..sort();
    return list;
  }

  static Future<List<String>> getUniqueOccupations(bool isSuperAdmin) async {
    final user = SupabaseService.currentUser;
    dynamic query = _client.from('guest_visits').select('occupation');
    if (!isSuperAdmin && user != null) {
      final userName = await _getCurrentUserName(user.id);
      final orExpr = _buildOwnerOrHandledOrExpr(user.id, userName);
      query = orExpr != null ? query.or(orExpr) : query.eq('created_by', user.id);
    }
    final data = await query;
    final set = (data as List).map((e) => e['occupation']?.toString() ?? '').where((s) => s.isNotEmpty).toSet();
    final list = set.toList()..sort();
    return list;
  }

  // Complete Dashboard Stats matching 100% of website data including Profile Pictures (Optimized Parallel Execution)
  static Future<Map<String, dynamic>> getDashboardStats(bool isSuperAdmin) async {
    final user = SupabaseService.currentUser;
    if (user == null) return {};

    final now = DateTime.now();
    final todayStr = '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final monthPrefix = '${now.year}-${now.month.toString().padLeft(2, '0')}';

    // 1. Prepare page 0 query (with exact count included — avoids separate count/today/month queries!)
    //    For Sub Admins, include records where created_by == user.id OR handled_by matches their name.
    const int pageSize = 1000;
    const String dashCols =
        'id, guest_name, phone_number, place, purpose, donation_amount, created_at, created_by, photo_url, handled_by';

    String? scopedOrExpr;
    if (!isSuperAdmin) {
      final userName = await _getCurrentUserName(user.id);
      scopedOrExpr = _buildOwnerOrHandledOrExpr(user.id, userName);
    }

    var firstFilter = _client.from('guest_visits').select(dashCols);
    if (!isSuperAdmin) {
      firstFilter = scopedOrExpr != null
          ? firstFilter.or(scopedOrExpr)
          : firstFilter.eq('created_by', user.id);
    }
    final firstPageQuery = firstFilter
        .order('created_at', ascending: false)
        .range(0, pageSize - 1)
        .count(CountOption.exact);

    var profileFilter = _client
        .from('profiles')
        .select('id, name, role, profile_picture, is_active');
    if (!isSuperAdmin) {
      profileFilter = profileFilter.eq('id', user.id);
    }

    var eventFilter = _client
        .from('events')
        .select('id, event_place, event_name, members_count, event_date, created_at');
    if (!isSuperAdmin) {
      eventFilter = eventFilter.eq('created_by', user.id);
    }

    final results = await Future.wait<dynamic>(<Future<dynamic>>[
      firstPageQuery,
      profileFilter,
      eventFilter,
    ]);
    final PostgrestResponse firstResp = results[0] as PostgrestResponse;
    final List<Map<String, dynamic>> usersList = (results[1] as List).cast<Map<String, dynamic>>();
    final List<Map<String, dynamic>> eventsList = (results[2] as List).cast<Map<String, dynamic>>();

    final List<Map<String, dynamic>> firstPage = (firstResp.data as List).cast<Map<String, dynamic>>();
    final List<Map<String, dynamic>> allRows = List<Map<String, dynamic>>.from(firstPage);
    final int totalRows = firstResp.count;

    // 2. Fetch any remaining pages IN PARALLEL using exact count instead of sequential pagination
    if (firstPage.length == pageSize && totalRows > pageSize) {
      final List<Future<dynamic>> remainingFutures = [];
      for (int offset = pageSize; offset < totalRows; offset += pageSize) {
        var pageFilter = _client.from('guest_visits').select(dashCols);
        if (!isSuperAdmin) {
          pageFilter = scopedOrExpr != null
              ? pageFilter.or(scopedOrExpr)
              : pageFilter.eq('created_by', user.id);
        }
        remainingFutures.add(
          pageFilter
              .order('created_at', ascending: false)
              .range(offset, offset + pageSize - 1),
        );
      }
      final extraPages = await Future.wait<dynamic>(remainingFutures);
      for (final page in extraPages) {
        allRows.addAll((page as List).cast<Map<String, dynamic>>());
      }
    }

    // 3. Process Events Data (Super Admin only)
    final Map<String, int> eventPlaceMap = {};
    int totalEventMembers = 0;
    for (final ev in eventsList) {
      final String place = ev['event_place']?.toString() ?? ev['event_name']?.toString() ?? 'Main Campus';
      final int count = ((ev['members_count'] ?? 1) as num).toInt();
      totalEventMembers += count;
      eventPlaceMap[place] = (eventPlaceMap[place] ?? 0) + (count > 0 ? count : 1);
    }

    final List<Map<String, dynamic>> eventsGraphData = eventPlaceMap.entries
        .map((e) => {'label': e.key, 'count': e.value})
        .toList()
      ..sort((a, b) => (b['count'] as int).compareTo(a['count'] as int));

    // 4. Single-pass aggregation across allRows (already ordered created_at DESC)
    double totalDonations = 0.0;
    double monthlyDonations = 0.0;
    int monthlyGuestsCount = 0;
    int todayCount = 0;
    final List<GuestVisit> todayGuestsList = [];
    final Map<String, int> placeMap = {};
    final Map<String, int> purposeMap = {};
    final List<Map<String, dynamic>> recentPhotos = [];
    final Map<String, int> userCounts = {};
    final Map<String, double> userDonations = {};
    final Map<String, String> userLastEntry = {};

    final Map<String, String> nameToUid = {};
    for (final u in usersList) {
      final String n = (u['name']?.toString() ?? '').trim().toLowerCase();
      final String uid = u['id']?.toString() ?? '';
      if (n.isNotEmpty && uid.isNotEmpty) {
        nameToUid[n] = uid;
      }
    }

    for (final r in allRows) {
      final double don = ((r['donation_amount'] ?? 0) as num).toDouble();
      totalDonations += don;

      final String createdAt = r['created_at']?.toString() ?? '';
      final dt = DateTime.tryParse(createdAt)?.toLocal();
      final String localDateStr = dt != null
          ? '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}'
          : createdAt.split('T').first;

      if (localDateStr == todayStr) {
        todayCount++;
        todayGuestsList.add(GuestVisit.fromJson(r));
      }
      if (localDateStr.startsWith(monthPrefix)) {
        monthlyGuestsCount++;
        monthlyDonations += don;
      }

      final String place = r['place']?.toString() ?? '';
      if (place.isNotEmpty) {
        placeMap[place] = (placeMap[place] ?? 0) + 1;
      }

      final String purpose = r['purpose']?.toString() ?? '';
      if (purpose.isNotEmpty) {
        purposeMap[purpose] = (purposeMap[purpose] ?? 0) + 1;
      }

      final photoUrl = r['photo_url'];
      if (photoUrl != null && photoUrl.toString().trim().isNotEmpty) {
        recentPhotos.add(r);
      }

      final String handledName = (r['handled_by']?.toString() ?? '').trim().toLowerCase();
      final String creator = (handledName.isNotEmpty && nameToUid.containsKey(handledName))
          ? nameToUid[handledName]!
          : (r['created_by']?.toString() ?? '');
      if (creator.isNotEmpty) {
        userCounts[creator] = (userCounts[creator] ?? 0) + 1;
        userDonations[creator] = (userDonations[creator] ?? 0.0) + don;
        userLastEntry.putIfAbsent(creator, () => createdAt);
      }
    }

    final List<Map<String, dynamic>> guestsByPlace = placeMap.entries
        .map((e) => {'place': e.key, 'count': e.value})
        .toList()
      ..sort((a, b) => (b['count'] as int).compareTo(a['count'] as int));
    final List<Map<String, dynamic>> topPlaces = guestsByPlace.take(10).toList();

    final List<Map<String, dynamic>> guestsByPurpose = purposeMap.entries
        .map((e) => {'purpose': e.key, 'count': e.value})
        .toList()
      ..sort((a, b) => (b['count'] as int).compareTo(a['count'] as int));

    // 5. Admin Performance (O(U) lookup via single-pass maps, Super Admin only)
    final List<Map<String, dynamic>> subAdminPerf = [];
    final List<Map<String, dynamic>> superAdminPerf = [];

    for (final u in usersList) {
      final String uid = u['id'].toString();
      final String name = u['name'] ?? 'User';
      final String role = u['role'] ?? 'sub_admin';
      final String? profilePic = u['profile_picture']?.toString();

      final perfItem = {
        'id': uid,
        'name': name,
        'role': role,
        'profile_picture': profilePic,
        'totalEntries': userCounts[uid] ?? 0,
        'totalDonations': userDonations[uid] ?? 0.0,
        'lastEntry': userLastEntry[uid],
      };

      if (role == 'super_admin') {
        superAdminPerf.add(perfItem);
      } else {
        subAdminPerf.add(perfItem);
      }
    }

    subAdminPerf.sort((a, b) => (b['totalEntries'] as int).compareTo(a['totalEntries'] as int));
    superAdminPerf.sort((a, b) => (b['totalEntries'] as int).compareTo(a['totalEntries'] as int));

    return {
      'totalGuests': totalRows,
      'todayGuests': todayCount,
      'todayGuestsList': todayGuestsList,
      'totalDonations': totalDonations,
      'monthlyDonations': monthlyDonations,
      'monthlyGuestsCount': monthlyGuestsCount,
      'guestsByPlace': topPlaces,
      'guestsByPurpose': guestsByPurpose,
      'recentPhotos': recentPhotos.take(20).toList(),
      'allPhotos': recentPhotos,
      'subAdminPerf': subAdminPerf,
      'superAdminPerf': superAdminPerf,
      'rawGuests': allRows,
      'allUsers': usersList,
      'totalEvents': eventsList.length,
      'totalEventMembers': totalEventMembers,
      'eventsGraphData': eventsGraphData,
      'rawEvents': eventsList,
    };
  }

  /// Determines whether a raw guest row belongs to a Customer Relation Officer.
  static bool isCroRow(
    Map<String, dynamic> row,
    Set<String> croIds,
    Set<String> croNamesLower,
  ) {
    final createdBy = row['created_by']?.toString() ?? '';
    if (croIds.contains(createdBy)) return true;
    final handledBy = (row['handled_by']?.toString() ?? '').trim().toLowerCase();
    return handledBy.isNotEmpty && croNamesLower.contains(handledBy);
  }

  /// Loads aggregated stats, officer performance, and entries scoped to CROs.
  static Future<Map<String, dynamic>> getCroDashboardStats(bool isSuperAdmin) async {
    final user = SupabaseService.currentUser;
    if (user == null) return {};

    Future<List<Map<String, dynamic>>> fetchGuestRows({String? orFilter}) async {
      const int pageSize = 1000;
      const String cols =
          'id, guest_name, phone_number, place, purpose, donation_amount, created_at, created_by, photo_url, handled_by';
      var firstFilter = _client.from('guest_visits').select(cols);
      if (!isSuperAdmin) {
        if (orFilter != null && orFilter.isNotEmpty) {
          firstFilter = firstFilter.or(orFilter);
        } else {
          firstFilter = firstFilter.eq('created_by', user.id);
        }
      } else if (orFilter != null && orFilter.isNotEmpty) {
        firstFilter = firstFilter.or(orFilter);
      }

      final firstResp = await firstFilter
          .order('created_at', ascending: false)
          .range(0, pageSize - 1)
          .count(CountOption.exact);
      final List<Map<String, dynamic>> rows = (firstResp.data as List).cast<Map<String, dynamic>>();
      final int total = firstResp.count;

      if (total > pageSize && rows.length == pageSize) {
        final List<Future<dynamic>> pageFutures = [];
        for (int offset = pageSize; offset < total; offset += pageSize) {
          var pageFilter = _client.from('guest_visits').select(cols);
          if (!isSuperAdmin) {
            if (orFilter != null && orFilter.isNotEmpty) {
              pageFilter = pageFilter.or(orFilter);
            } else {
              pageFilter = pageFilter.eq('created_by', user.id);
            }
          } else if (orFilter != null && orFilter.isNotEmpty) {
            pageFilter = pageFilter.or(orFilter);
          }
          pageFutures.add(
            pageFilter
                .order('created_at', ascending: false)
                .range(offset, offset + pageSize - 1),
          );
        }
        final extraPages = await Future.wait(pageFutures);
        for (final page in extraPages) {
          rows.addAll((page as List).cast<Map<String, dynamic>>());
        }
      }
      return rows;
    }

    late final List<Map<String, dynamic>> croUsersRaw;
    late final List<Map<String, dynamic>> allRows;
    late final List<Map<String, dynamic>> eventsList;

    const String eventCols =
        'id, event_place, event_name, members_count, event_date, created_at, created_by';

    var croProfilesQuery = _client
        .from('profiles')
        .select('id, name, email, role, is_active, profile_picture');
    if (!isSuperAdmin) {
      // CRO admins only see their own profile & performance
      croProfilesQuery = croProfilesQuery.eq('id', user.id);
    } else {
      croProfilesQuery = croProfilesQuery.eq('role', 'cro');
    }

    if (!isSuperAdmin) {
      // Non-super-admin CROs strictly see their own entered or handled guests, events & profile
      final userName = await _getCurrentUserName(user.id);
      final croOrExpr = _buildOwnerOrHandledOrExpr(user.id, userName);
      final results = await Future.wait<dynamic>([
        croProfilesQuery,
        fetchGuestRows(orFilter: croOrExpr),
        _client.from('events').select(eventCols).eq('created_by', user.id),
      ]);
      croUsersRaw = (results[0] as List).cast<Map<String, dynamic>>();
      allRows = results[1] as List<Map<String, dynamic>>;
      eventsList = (results[2] as List).cast<Map<String, dynamic>>();
    } else {
      croUsersRaw = (await croProfilesQuery as List).cast<Map<String, dynamic>>();
      if (croUsersRaw.isEmpty) {
        return {
          'totalGuests': 0,
          'todayGuests': 0,
          'totalDonations': 0.0,
          'monthlyDonations': 0.0,
          'monthlyGuestsCount': 0,
          'guestsByPlace': <Map<String, dynamic>>[],
          'guestsByPurpose': <Map<String, dynamic>>[],
          'recentPhotos': <Map<String, dynamic>>[],
          'allPhotos': <Map<String, dynamic>>[],
          'todayGuestsList': <Map<String, dynamic>>[],
          'croPerf': <Map<String, dynamic>>[],
          'croUsers': croUsersRaw,
          'rawGuests': <Map<String, dynamic>>[],
          'eventsGraphData': <Map<String, dynamic>>[],
          'totalEventMembers': 0,
          'rawEvents': <Map<String, dynamic>>[],
        };
      }

      final Set<String> croIdsForFilter = croUsersRaw.map((u) => u['id'].toString()).toSet();
      final List<String> orParts = [];
      if (croIdsForFilter.isNotEmpty) {
        orParts.add('created_by.in.(${croIdsForFilter.join(',')})');
      }
      for (final u in croUsersRaw) {
        final safeName = (u['name']?.toString() ?? '')
            .trim()
            .replaceAll(RegExp(r'["*,()]'), ' ')
            .trim();
        if (safeName.isNotEmpty) {
          orParts.add('handled_by.ilike.*$safeName*');
        }
      }

      Future<List<Map<String, dynamic>>> fetchGuestsSafe() async {
        try {
          return await fetchGuestRows(orFilter: orParts.join(','));
        } catch (_) {
          return await fetchGuestRows();
        }
      }

      final results = await Future.wait<dynamic>([
        fetchGuestsSafe(),
        croIdsForFilter.isNotEmpty
            ? _client.from('events').select(eventCols).inFilter('created_by', croIdsForFilter.toList())
            : Future.value(<Map<String, dynamic>>[]),
      ]);
      allRows = results[0] as List<Map<String, dynamic>>;
      eventsList = (results[1] as List).cast<Map<String, dynamic>>();
    }

    final Set<String> croIds = croUsersRaw.map((u) => u['id'].toString()).toSet();
    final Set<String> croNamesLower = croUsersRaw
        .map((u) => (u['name']?.toString() ?? '').trim().toLowerCase())
        .where((n) => n.isNotEmpty)
        .toSet();

    final List<Map<String, dynamic>> croRows = isSuperAdmin
        ? allRows.where((r) => isCroRow(r, croIds, croNamesLower)).toList()
        : allRows;

    final now = DateTime.now();
    final todayStr = '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final monthPrefix = '${now.year}-${now.month.toString().padLeft(2, '0')}';

    int todayCount = 0;
    int monthlyCount = 0;
    double totalDonations = 0.0;
    double monthlyDonations = 0.0;
    final Map<String, int> placeMap = {};
    final Map<String, int> purposeMap = {};
    final List<Map<String, dynamic>> todayGuests = [];
    final List<Map<String, dynamic>> recentPhotos = [];

    for (final r in croRows) {
      final double don = ((r['donation_amount'] ?? 0) as num).toDouble();
      totalDonations += don;

      final String createdAt = r['created_at']?.toString() ?? '';
      final dt = DateTime.tryParse(createdAt)?.toLocal();
      final String localDateStr = dt != null
          ? '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}'
          : createdAt.split('T').first;

      if (localDateStr == todayStr) {
        todayCount++;
        todayGuests.add(r);
      }
      if (localDateStr.startsWith(monthPrefix)) {
        monthlyCount++;
        monthlyDonations += don;
      }

      final String place = (r['place']?.toString() ?? '').trim();
      if (place.isNotEmpty) {
        placeMap[place] = (placeMap[place] ?? 0) + 1;
      }

      final String purpose = (r['purpose']?.toString() ?? '').trim();
      if (purpose.isNotEmpty) {
        purposeMap[purpose] = (purposeMap[purpose] ?? 0) + 1;
      }

      final String photo = (r['photo_url']?.toString() ?? '').trim();
      if (photo.isNotEmpty) {
        recentPhotos.add(r);
      }
    }

    final List<Map<String, dynamic>> guestsByPlace = placeMap.entries
        .map((e) => {'place': e.key, 'count': e.value})
        .toList()
      ..sort((a, b) => (b['count'] as int).compareTo(a['count'] as int));

    final List<Map<String, dynamic>> guestsByPurpose = purposeMap.entries
        .map((e) => {'purpose': e.key, 'count': e.value})
        .toList()
      ..sort((a, b) => (b['count'] as int).compareTo(a['count'] as int));

    final Map<String, int> eventPlaceMap = {};
    int totalEventMembers = 0;
    for (final ev in eventsList) {
      final String place = ev['event_place']?.toString() ?? ev['event_name']?.toString() ?? 'Main Campus';
      final int count = ((ev['members_count'] ?? 1) as num).toInt();
      totalEventMembers += count;
      eventPlaceMap[place] = (eventPlaceMap[place] ?? 0) + (count > 0 ? count : 1);
    }
    final List<Map<String, dynamic>> eventsGraphData = eventPlaceMap.entries
        .map((e) => {'label': e.key, 'count': e.value})
        .toList()
      ..sort((a, b) => (b['count'] as int).compareTo(a['count'] as int));

    final List<Map<String, dynamic>> croPerf = [];
    for (final u in croUsersRaw) {
      final String uid = u['id'].toString();
      final String name = u['name']?.toString() ?? 'CRO';
      final String nameLower = name.trim().toLowerCase();
      int entryCount = 0;
      double userDonationsSum = 0.0;
      String? lastEntryDate;
      for (final r in croRows) {
        final bool match = r['created_by']?.toString() == uid ||
            (r['handled_by']?.toString() ?? '').trim().toLowerCase() == nameLower;
        if (match) {
          entryCount++;
          userDonationsSum += ((r['donation_amount'] ?? 0) as num).toDouble();
          lastEntryDate ??= r['created_at']?.toString();
        }
      }

      croPerf.add({
        'id': uid,
        'name': name,
        'email': u['email']?.toString() ?? '',
        'role': 'cro',
        'is_active': u['is_active'] ?? true,
        'profile_picture': u['profile_picture']?.toString(),
        'totalEntries': entryCount,
        'totalDonations': userDonationsSum,
        'lastEntry': lastEntryDate,
      });
    }
    croPerf.sort((a, b) => (b['totalEntries'] as int).compareTo(a['totalEntries'] as int));

    return {
      'totalGuests': croRows.length,
      'todayGuests': todayCount,
      'totalDonations': totalDonations,
      'monthlyDonations': monthlyDonations,
      'monthlyGuestsCount': monthlyCount,
      'guestsByPlace': guestsByPlace.take(10).toList(),
      'guestsByPurpose': guestsByPurpose,
      'recentPhotos': recentPhotos.take(20).toList(),
      'allPhotos': recentPhotos,
      'todayGuestsList': todayGuests,
      'croPerf': croPerf,
      'croUsers': croUsersRaw,
      'rawGuests': croRows,
      'eventsGraphData': eventsGraphData,
      'totalEventMembers': totalEventMembers,
      'rawEvents': eventsList,
    };
  }
}

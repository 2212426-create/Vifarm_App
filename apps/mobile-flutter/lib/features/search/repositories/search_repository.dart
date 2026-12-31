import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../core/utils/text_utils.dart';
import '../../auth/models/profile_model.dart';
import '../../products/models/product_model.dart';
import '../../store/models/store_model.dart';
import '../../video_feed/models/video_model.dart';
import '../../video_feed/models/video_access.dart';

/// A bounded portion of the original normalized substring search.
/// A cursor remains available even when this portion has no matches.
class SearchPage<T> {
  final List<T> items;
  final DocumentSnapshot<Map<String, dynamic>>? cursor;
  final bool hasMore;
  const SearchPage(this.items, {this.cursor, this.hasMore = false});
}

class SearchRepository {
  final FirebaseFirestore _firestore;
  SearchRepository({required FirebaseFirestore firestore})
    : _firestore = firestore;
  static const pageSize = 20;

  /// Server-side bounded prefix queries with resilient fallbacks.
  Future<List<QueryDocumentSnapshot<Map<String, dynamic>>>> _search(
    Query<Map<String, dynamic>> query,
    String field,
    String key,
  ) async {
    final normalized = TextUtils.normalizeHashtag(key);
    if (normalized.isEmpty) return [];
    final raw = key.trim().replaceAll('#', '');
    String searchableText(dynamic value) =>
        value is String ? value.toLowerCase() : '';
    final variants = {
      raw,
      raw.toLowerCase(),
      if (raw.isNotEmpty) '${raw[0].toUpperCase()}${raw.substring(1)}',
    };

    final map = <String, QueryDocumentSnapshot<Map<String, dynamic>>>{};

    // Strategy 1: searchPrefixes arrayContains query
    try {
      final snap = await query
          .where('searchPrefixes', arrayContains: normalized)
          .limit(pageSize)
          .get();
      for (final doc in snap.docs) {
        map[doc.id] = doc;
      }
    } on FirebaseException catch (error) {
      if (error.code != 'failed-precondition') rethrow;
    }

    // Strategy 2: orderBy prefix range query
    for (final prefix in variants) {
      if (prefix.isEmpty) continue;
      try {
        final snap = await query
            .orderBy(field)
            .startAt([prefix])
            .endAt(['$prefix\uf8ff'])
            .limit(pageSize)
            .get();
        for (final doc in snap.docs) {
          map[doc.id] = doc;
        }
      } on FirebaseException catch (error) {
        if (error.code != 'failed-precondition') rethrow;
      }
    }

    // Strategy 3: Bounded client-side normalized fallback query if indexed queries return fewer results
    if (map.length < pageSize) {
      try {
        final fallbackSnap = await query.limit(50).get();
        for (final doc in fallbackSnap.docs) {
          if (map.containsKey(doc.id)) continue;
          final data = doc.data();
          final val = searchableText(data[field]);
          final valNorm = TextUtils.removeDiacritics(val);
          final username = searchableText(data['username']);
          final usernameNorm = TextUtils.removeDiacritics(username);
          final fullname = searchableText(data['fullname']);
          final fullnameNorm = TextUtils.removeDiacritics(fullname);

          if (val.contains(raw.toLowerCase()) ||
              valNorm.contains(normalized) ||
              username.contains(raw.toLowerCase()) ||
              usernameNorm.contains(normalized) ||
              fullname.contains(raw.toLowerCase()) ||
              fullnameNorm.contains(normalized)) {
            map[doc.id] = doc;
            if (map.length >= pageSize) break;
          }
        }
      } on FirebaseException catch (error) {
        if (error.code != 'failed-precondition') rethrow;
      }
    }

    return map.values.take(pageSize).toList();
  }

  Query<Map<String, dynamic>> get _publicVideos => _firestore
      .collection('videos')
      .where('isPublic', isEqualTo: true)
      .where('status', isEqualTo: 'active')
      .where('moderationStatus', isEqualTo: 'approved');

  // Restore the historical contains semantics, rather than requiring fields
  // backfilled by a production migration. Walk the authorized collection in
  // bounded, resumable windows instead of silently searching only its first 50.
  Future<SearchPage<T>> _containsPage<T>(
    Query<Map<String, dynamic>> source,
    String key,
    List<String> fields,
    T Function(QueryDocumentSnapshot<Map<String, dynamic>>) decode, {
    DocumentSnapshot<Map<String, dynamic>>? after,
    bool publicVideo = false,
  }) async {
    final term = TextUtils.normalizeHashtag(key);
    if (term.isEmpty) return const SearchPage([]);
    final matches = <T>[];
    var cursor = after;
    const batchSize = 50;
    const batchesPerRequest = 4;
    for (var batch = 0; batch < batchesPerRequest; batch++) {
      var query = source.orderBy(FieldPath.documentId).limit(batchSize);
      if (cursor != null) query = query.startAfterDocument(cursor);
      final snapshot = await query
          .get(const GetOptions(source: Source.server))
          .timeout(const Duration(seconds: 20));
      for (var i = 0; i < snapshot.docs.length; i++) {
        final doc = snapshot.docs[i];
        cursor = doc;
        final data = doc.data();
        if (publicVideo && videoAccess(data, null) != VideoAccess.allowed)
          continue;
        final values = fields.expand((field) {
          final value = data[field];
          return value is String
              ? [value]
              : value is List
              ? value.whereType<String>()
              : <String>[];
        });
        if (values.any(
          (value) => TextUtils.normalizeHashtag(value).contains(term),
        )) {
          matches.add(decode(doc));
        }
        if (matches.length == pageSize) {
          final exhausted =
              i == snapshot.docs.length - 1 && snapshot.docs.length < batchSize;
          return SearchPage(matches, cursor: cursor, hasMore: !exhausted);
        }
      }
      if (snapshot.docs.length < batchSize)
        return SearchPage(matches, cursor: cursor);
    }
    // No false empty result: the UI can continue from this exact cursor.
    return SearchPage(matches, cursor: cursor, hasMore: true);
  }

  Future<SearchPage<ProfileModel>> searchUsersPage(
    String key, {
    DocumentSnapshot<Map<String, dynamic>>? after,
  }) => _containsPage(
    _firestore.collection('profiles'),
    key,
    ['username', 'fullname'],
    (doc) => ProfileModel.fromMap({...doc.data(), 'userId': doc.id}),
    after: after,
  );

  Future<List<ProfileModel>> searchUsers(String key) async =>
      (await searchUsersPage(key)).items;

  Future<List<ProductModel>> searchProducts(String key) async => (await _search(
    _firestore
        .collection('products')
        .where('status', isEqualTo: 'active')
        .where('moderationStatus', isEqualTo: 'approved'),
    'name',
    key,
  )).map((doc) => ProductModel.fromMap(doc.data(), doc.id)).toList();

  Future<List<StoreModel>> searchStores(String key) async => (await _search(
    _firestore
        .collection('stores')
        .where('status', isEqualTo: 'approved')
        .where('operatingStatus', isEqualTo: 'active'),
    'storeName',
    key,
  )).map((doc) => StoreModel.fromMap(doc.data(), doc.id)).toList();

  Future<SearchPage<VideoModel>> searchVideosPage(
    String key, {
    bool techniquesOnly = false,
    DocumentSnapshot<Map<String, dynamic>>? after,
  }) => _containsPage(
    techniquesOnly
        ? _publicVideos.where('topic', isEqualTo: 'farming_experience')
        : _publicVideos,
    key,
    [
      'description',
      'title',
      'hashtags',
      'crop',
      'growthStage',
      'topic',
      'username',
    ],
    (doc) => VideoModel.fromMap(doc.data(), doc.id),
    after: after,
    publicVideo: true,
  );

  Future<List<VideoModel>> searchVideos(
    String key, {
    bool techniquesOnly = false,
  }) async {
    if (techniquesOnly) {
      return (await _search(
            _publicVideos.where('topic', isEqualTo: 'farming_experience'),
            'description',
            key,
          ))
          .where((doc) => videoAccess(doc.data(), null) == VideoAccess.allowed)
          .map((doc) => VideoModel.fromMap(doc.data(), doc.id))
          .toList();
    }
    return (await searchVideosPage(key)).items;
  }

  Future<List<VideoModel>> loadTrendingVideos() async {
    final since = DateTime.now()
        .subtract(const Duration(days: 7))
        .millisecondsSinceEpoch;
    final snapshot = await _publicVideos
        .where('timestamp', isGreaterThanOrEqualTo: since)
        .orderBy('timestamp', descending: true)
        .limit(40)
        .get();
    final videos = snapshot.docs
        .where((doc) => videoAccess(doc.data(), null) == VideoAccess.allowed)
        .map((doc) => VideoModel.fromMap(doc.data(), doc.id))
        .toList();
    videos.sort(
      (a, b) => (b.watchCount + b.totalLikes * 2 + b.totalComments * 3)
          .compareTo(a.watchCount + a.totalLikes * 2 + a.totalComments * 3),
    );
    return videos.take(pageSize).toList();
  }

  Future<List<String>> loadTrendingTags() async {
    final counts = <String, int>{};
    for (final video in await loadTrendingVideos()) {
      for (final tag
          in video.hashtags.map(TextUtils.normalizeHashtag).toSet()) {
        if (tag.isNotEmpty) counts[tag] = (counts[tag] ?? 0) + 1;
      }
    }
    final entries = counts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return entries.take(10).map((entry) => '#${entry.key}').toList();
  }
}

// Transaction contract test double only. It does not emulate or certify Rules.
// FlutterFire's annotation-sealed interfaces are implemented only at this test
// boundary so the actual repository transaction callback can be verified.
// ignore_for_file: subtype_of_sealed_class
import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';

class MemoryFirestore implements FirebaseFirestore {
  final Map<String, Map<String, dynamic>> documents;
  final Stream<void>? queryChanges;
  Future<void> Function()? beforeQuery;
  int queryReads = 0;
  bool rejectCommit = false;
  int commits = 0;
  bool fromCache = false;
  final Future<void> Function(String path)? beforeRead;
  MemoryFirestore(
    this.documents, {
    this.beforeRead,
    this.queryChanges,
    this.beforeQuery,
  });
  @override
  CollectionReference<Map<String, dynamic>> collection(String path) =>
      _Collection(this, path);
  @override
  Future<T> runTransaction<T>(
    TransactionHandler<T> handler, {
    Duration timeout = const Duration(seconds: 30),
    int maxAttempts = 5,
  }) async {
    final tx = _Transaction(this);
    final result = await handler(tx);
    if (rejectCommit) throw StateError('Commit rejected');
    documents.addAll(tx.pending);
    for (final path in tx.deleted) {
      documents.remove(path);
    }
    commits++;
    return result;
  }

  @override
  WriteBatch batch() => _WriteBatch(this);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Reference implements DocumentReference<Map<String, dynamic>> {
  final MemoryFirestore db;
  @override
  final String path;
  _Reference(this.db, this.path);
  @override
  String get id => path.split('/').last;
  @override
  FirebaseFirestore get firestore => db;
  @override
  CollectionReference<Map<String, dynamic>> collection(String collectionPath) =>
      _Collection(db, '$path/$collectionPath');
  @override
  Future<DocumentSnapshot<Map<String, dynamic>>> get([
    GetOptions? options,
  ]) async {
    if (db.beforeRead != null) await db.beforeRead!(path);
    return _Snapshot<Map<String, dynamic>>(this, db.documents[path]);
  }
  @override
  Stream<DocumentSnapshot<Map<String, dynamic>>> snapshots({
    bool includeMetadataChanges = false,
    ListenSource source = ListenSource.defaultSource,
  }) => Stream.fromFuture(get());

  @override
  Future<void> set(Map<String, dynamic> data, [SetOptions? options]) async {
    final current = Map<String, dynamic>.from(db.documents[path] ?? {});
    if (options?.merge == true) {
      current.addAll(data);
    } else {
      current.clear();
      current.addAll(data);
    }
    db.documents[path] = current;
  }

  @override
  Future<void> update(Map<Object, Object?> data) async {
    final current = Map<String, dynamic>.from(db.documents[path] ?? {});
    data.forEach((key, value) {
      if (value is FieldValue) {
        // Handle increment / delete
      } else {
        current[key.toString()] = value;
      }
    });
    db.documents[path] = current;
  }

  @override
  Future<void> delete() async {
    db.documents.remove(path);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _WriteBatch implements WriteBatch {
  final MemoryFirestore db;
  final pending = <String, Map<String, dynamic>>{};
  final deleted = <String>[];
  _WriteBatch(this.db);

  @override
  void set<T>(DocumentReference<T> ref, T value, [SetOptions? options]) {
    final current = Map<String, dynamic>.from(db.documents[ref.path] ?? {});
    final data = Map<String, dynamic>.from(value as Map);
    if (options?.merge == true) {
      current.addAll(data);
    } else {
      current.clear();
      current.addAll(data);
    }
    pending[ref.path] = current;
  }

  @override
  void update<T>(DocumentReference<T> ref, dynamic data) {
    final current = Map<String, dynamic>.from(
      pending[ref.path] ?? db.documents[ref.path] ?? {},
    );
    if (data is Map) {
      data.forEach((key, value) {
        if (value is FieldValue) {
          if (value == FieldValue.delete()) {
            current.remove(key.toString());
          }
        } else {
          current[key.toString()] = value;
        }
      });
    }
    pending[ref.path] = current;
  }

  @override
  void delete(DocumentReference ref) {
    deleted.add(ref.path);
  }

  @override
  Future<void> commit() async {
    if (db.rejectCommit) throw StateError('Commit rejected');
    db.documents.addAll(pending);
    for (final path in deleted) {
      db.documents.remove(path);
    }
    db.commits++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Collection implements CollectionReference<Map<String, dynamic>> {
  final MemoryFirestore db;
  @override
  final String path;
  final List<MapEntry<String, Object?>> filters;
  final int maximum;
  final String? afterId;
  final bool orderById;
  final String? endId;
  _Collection(
    this.db,
    this.path, [
    this.filters = const [],
    this.maximum = 10000,
    this.afterId,
    this.orderById = false,
    this.endId,
  ]);
  @override
  DocumentReference<Map<String, dynamic>> doc([String? id]) =>
      _Reference(db, '$path/${id ?? "generated"}');
  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #where) {
      return _Collection(
        db,
        path,
        [
          ...filters,
          MapEntry(
            invocation.positionalArguments.first == FieldPath.documentId
                ? '__name__'
                : invocation.positionalArguments.first.toString(),
            invocation.namedArguments[#whereIn] ??
                invocation.namedArguments[#isEqualTo],
          ),
        ],
        maximum,
        afterId,
        orderById,
        endId,
      );
    }
    if (invocation.memberName == #limit) {
      return _Collection(
        db,
        path,
        filters,
        invocation.positionalArguments.first as int,
        afterId,
        orderById,
        endId,
      );
    }
    if (invocation.memberName == #orderBy &&
        invocation.positionalArguments.first == FieldPath.documentId) {
      return _Collection(db, path, filters, maximum, afterId, true, endId);
    }
    if (invocation.memberName == #startAfterDocument) {
      return _Collection(
        db,
        path,
        filters,
        maximum,
        (invocation.positionalArguments.first as DocumentSnapshot).id,
        orderById,
        endId,
      );
    }
    if (invocation.memberName == #startAfter ||
        invocation.memberName == #endAt) {
      final id =
          (invocation.positionalArguments.first as List).single as String;
      return _Collection(
        db,
        path,
        filters,
        maximum,
        invocation.memberName == #startAfter ? id : afterId,
        orderById,
        invocation.memberName == #endAt ? id : endId,
      );
    }
    if (invocation.memberName == #snapshots) {
      if (db.queryChanges == null) return get().asStream();
      StreamSubscription<void>? subscription;
      late StreamController<QuerySnapshot<Map<String, dynamic>>> controller;
      Future<void> emit() async {
        try {
          final snapshot = await get();
          if (!controller.isClosed) controller.add(snapshot);
        } catch (e, s) {
          if (!controller.isClosed) controller.addError(e, s);
        }
      }

      controller = StreamController(
        onListen: () {
          subscription = db.queryChanges!.listen((_) {
            unawaited(emit());
          });
          unawaited(emit());
        },
        onCancel: () => subscription?.cancel(),
      );
      return controller.stream;
    }
    if (invocation.memberName == #get) {
      db.queryReads++;
      return Future<QuerySnapshot<Map<String, dynamic>>>(() async {
        if (db.beforeQuery != null) await db.beforeQuery!();
        final entries = db.documents.entries.toList();
        if (orderById) entries.sort((a, b) => a.key.compareTo(b.key));
        return _QueryResult(
          [
            for (final entry in entries)
              if (entry.key.startsWith('$path/') &&
                  (endId == null ||
                      entry.key.split('/').last.compareTo(endId!) <= 0) &&
                  (afterId == null ||
                      entry.key.split('/').last.compareTo(afterId!) > 0) &&
                  entry.key.split('/').length == path.split('/').length + 1 &&
                  filters.every((filter) {
                    final value = filter.key == '__name__'
                        ? entry.key.split('/').last
                        : entry.value[filter.key];
                    return filter.value is List
                        ? (filter.value as List).contains(value)
                        : value == filter.value;
                  }))
                _QueryDocument(_Reference(db, entry.key), entry.value),
          ].take(maximum).toList(),
        );
      });
    }
    return super.noSuchMethod(invocation);
  }
}

class _Snapshot<T> implements DocumentSnapshot<T> {
  final _Reference ref;
  final Map<String, dynamic>? value;
  _Snapshot(this.ref, this.value);
  @override
  String get id => ref.id;
  @override
  bool get exists => value != null;
  @override
  SnapshotMetadata get metadata => _Metadata(ref.db.fromCache);
  @override
  T? data() => value == null ? null : Map<String, dynamic>.from(value!) as T;
  @override
  DocumentReference<T> get reference => ref as DocumentReference<T>;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _QueryDocument extends _Snapshot<Map<String, dynamic>>
    implements QueryDocumentSnapshot<Map<String, dynamic>> {
  _QueryDocument(_Reference ref, Map<String, dynamic> value)
    : super(ref, value);
  @override
  Map<String, dynamic> data() => super.data()!;
}

class _QueryResult implements QuerySnapshot<Map<String, dynamic>> {
  @override
  final List<QueryDocumentSnapshot<Map<String, dynamic>>> docs;
  _QueryResult(this.docs);
  @override
  SnapshotMetadata get metadata => _Metadata(
    docs.isNotEmpty &&
        (docs.first.reference.firestore as MemoryFirestore).fromCache,
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Metadata implements SnapshotMetadata {
  @override
  final bool isFromCache;
  _Metadata(this.isFromCache);
  @override
  bool get hasPendingWrites => false;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Transaction implements Transaction {
  final MemoryFirestore db;
  final pending = <String, Map<String, dynamic>>{};
  final deleted = <String>{};
  _Transaction(this.db);
  @override
  Future<DocumentSnapshot<T>> get<T extends Object?>(
    DocumentReference<T> ref,
  ) async {
    if (pending.isNotEmpty || deleted.isNotEmpty) {
      throw StateError('Transaction read after write');
    }
    if (db.beforeRead != null) await db.beforeRead!(ref.path);
    return _Snapshot<T>(ref as _Reference, db.documents[ref.path]);
  }

  @override
  Transaction set<T>(DocumentReference<T> ref, T data, [SetOptions? options]) {
    pending[ref.path] = {
      if (options?.merge == true) ...?db.documents[ref.path],
      ...data as Map<String, dynamic>,
    };
    return this;
  }

  @override
  Transaction update(DocumentReference ref, Map<Object, Object?> data) {
    pending[ref.path] = {
      ...?pending[ref.path] ?? db.documents[ref.path],
      ...Map<String, dynamic>.from(data),
    };
    return this;
  }

  @override
  Transaction delete(DocumentReference ref) {
    deleted.add(ref.path);
    return this;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

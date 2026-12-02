import 'dart:async';

import 'http_transport.dart';
import 'models.dart';
import 'realtime_module.dart';

/// Builds the exact query string accepted by `GET /v1/docs`.
///
/// Keeps `:` (sort) and `,` (in-list) unencoded to match `corten-server`'s
/// query parser.
String buildDocsQueryString(
  String collection, {
  List<WhereFilter>? filters,
  String? sortField,
  SortDirection sortDirection = SortDirection.asc,
  int? limit,
  int? offset,
}) {
  final parts = <String>['collection=${Uri.encodeQueryComponent(collection)}'];

  if (filters != null) {
    for (final f in filters) {
      final key = _encodeFilterKey(f.field, f.op);
      final value = f.value is Iterable
          ? (f.value as Iterable<dynamic>)
              .map((v) => Uri.encodeQueryComponent(v.toString()))
              .join(',')
          : Uri.encodeQueryComponent(f.value.toString());
      parts.add('$key=$value');
    }
  }

  if (sortField != null) {
    parts.add('sort=${Uri.encodeQueryComponent(sortField)}:${sortDirection.name}');
  }
  if (limit != null) {
    parts.add('limit=$limit');
  }
  if (offset != null) {
    parts.add('offset=$offset');
  }

  return parts.join('&');
}

String _encodeFilterKey(String field, WhereOp op) {
  switch (op) {
    case WhereOp.eq:
      return 'f.$field';
    case WhereOp.inList:
      return 'f.$field.in';
    case WhereOp.lt:
      return 'f.$field.lt';
    case WhereOp.lte:
      return 'f.$field.lte';
    case WhereOp.gt:
      return 'f.$field.gt';
    case WhereOp.gte:
      return 'f.$field.gte';
    case WhereOp.contains:
      return 'f.$field.contains';
  }
}

/// Chainable query builder (`db.collection('todos').where(...).orderBy(...).get()`).
class CollectionQuery {
  CollectionQuery({
    required String collectionName,
    required HttpTransport http,
    required RealtimeModule realtime,
  })  : _collectionName = collectionName,
        _http = http,
        _realtime = realtime;

  final String _collectionName;
  final HttpTransport _http;
  final RealtimeModule _realtime;

  final List<WhereFilter> _filters = <WhereFilter>[];
  String? _sortField;
  SortDirection _sortDirection = SortDirection.asc;
  int? _limit;
  int? _offset;

  CollectionQuery where(String field, WhereOp op, Object value) {
    _filters.add(WhereFilter(field: field, op: op, value: value));
    return this;
  }

  CollectionQuery orderBy(
    String field, {
    SortDirection direction = SortDirection.asc,
  }) {
    _sortField = field;
    _sortDirection = direction;
    return this;
  }

  CollectionQuery limit(int n) {
    _limit = n;
    return this;
  }

  CollectionQuery offset(int n) {
    _offset = n;
    return this;
  }

  Future<List<CortenDocument>> get() async {
    final qs = buildDocsQueryString(
      _collectionName,
      filters: _filters.isEmpty ? null : _filters,
      sortField: _sortField,
      sortDirection: _sortDirection,
      limit: _limit,
      offset: _offset,
    );
    final data = await _http.requestJson(
      method: 'GET',
      path: '/v1/docs?$qs',
    );
    return (data as List<dynamic>)
        .map(
          (e) => CortenDocument.fromJson(Map<String, dynamic>.from(e as Map)),
        )
        .toList();
  }

  /// Emits the initial snapshot followed by live WebSocket updates
  /// (`created`, `updated`, `deleted`) — drop straight into a Flutter `StreamBuilder`.
  Stream<List<CortenDocument>> snapshots() {
    late StreamController<List<CortenDocument>> controller;
    StreamSubscription<RealtimeEvent>? wsSub;
    final docs = <String, CortenDocument>{};
    var active = true;

    void emit() {
      if (active && !controller.isClosed) {
        controller.add(List<CortenDocument>.unmodifiable(docs.values));
      }
    }

    controller = StreamController<List<CortenDocument>>(
      onListen: () {
        wsSub = _realtime.subscribe(_collectionName).listen((ev) {
          if (!active) return;
          if (ev.op == 'created' || ev.op == 'updated') {
            final doc = CortenDocument.fromJson(ev.doc);
            docs[doc.id] = doc;
            emit();
          } else if (ev.op == 'deleted') {
            final id = ev.doc['id']?.toString();
            if (id != null) {
              docs.remove(id);
              emit();
            }
          }
        });

        get().then((initial) {
          if (!active) return;
          for (final doc in initial) {
            docs.putIfAbsent(doc.id, () => doc);
          }
          emit();
        }).catchError((Object err, StackTrace st) {
          if (active && !controller.isClosed) {
            controller.addError(err, st);
          }
        });
      },
      onCancel: () async {
        active = false;
        await wsSub?.cancel();
      },
    );

    return controller.stream;
  }
}

class CollectionRef {
  CollectionRef({
    required this.name,
    required HttpTransport http,
    required RealtimeModule realtime,
  })  : _http = http,
        _realtime = realtime;

  final String name;
  final HttpTransport _http;
  final RealtimeModule _realtime;

  Future<CortenDocument> add(Map<String, dynamic> data) async {
    final res = await _http.requestJson(
      method: 'POST',
      path: '/v1/docs',
      body: {'collection': name, 'data': data},
    );
    return CortenDocument.fromJson(Map<String, dynamic>.from(res as Map));
  }

  Future<CortenDocument> get(String id) async {
    final res = await _http.requestJson(
      method: 'GET',
      path: '/v1/docs/${Uri.encodeComponent(id)}',
    );
    return CortenDocument.fromJson(Map<String, dynamic>.from(res as Map));
  }

  Future<List<CortenDocument>> list({int? limit, int? offset}) {
    final q = _query();
    if (limit != null) q.limit(limit);
    if (offset != null) q.offset(offset);
    return q.get();
  }

  Future<CortenDocument> update(String id, Map<String, dynamic> data) async {
    final res = await _http.requestJson(
      method: 'PUT',
      path: '/v1/docs/${Uri.encodeComponent(id)}',
      body: {'data': data},
    );
    return CortenDocument.fromJson(Map<String, dynamic>.from(res as Map));
  }

  Future<void> delete(String id) async {
    await _http.requestJson(
      method: 'DELETE',
      path: '/v1/docs/${Uri.encodeComponent(id)}',
    );
  }

  CollectionQuery _query() => CollectionQuery(
        collectionName: name,
        http: _http,
        realtime: _realtime,
      );

  CollectionQuery where(String field, WhereOp op, Object value) =>
      _query().where(field, op, value);

  CollectionQuery orderBy(
    String field, {
    SortDirection direction = SortDirection.asc,
  }) =>
      _query().orderBy(field, direction: direction);

  CollectionQuery limit(int n) => _query().limit(n);

  CollectionQuery offset(int n) => _query().offset(n);

  /// Live snapshot stream (`StreamBuilder`-friendly).
  Stream<List<CortenDocument>> snapshots() => _query().snapshots();

  /// Raw real-time event stream (`created`, `updated`, `deleted`).
  Stream<RealtimeEvent> events() => _realtime.subscribe(name);
}

class DataModule {
  DataModule({
    required HttpTransport http,
    required RealtimeModule realtime,
  })  : _http = http,
        _realtime = realtime;

  final HttpTransport _http;
  final RealtimeModule _realtime;

  CollectionRef collection(String name) => CollectionRef(
        name: name,
        http: _http,
        realtime: _realtime,
      );
}

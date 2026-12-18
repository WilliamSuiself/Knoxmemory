import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kIsWeb;

import 'state_hooks.dart';

class KnoxException implements Exception {
  KnoxException(this.message, [this.status]);
  final String message;
  final int? status;
  @override
  String toString() => message;
}

class ChatReply {
  ChatReply(this.text, this.callId, this.meta);
  final String text;
  final String? callId;
  final Map<String, dynamic> meta;

  List<dynamic> get injected {
    for (final k in const ['injected_memories', 'memories', 'injected', 'memory_ids']) {
      final v = meta[k];
      if (v is List) return v;
    }
    return const [];
  }
}

class KnoxClient {
  KnoxClient(String apiKey, {String? baseUrl})
      : _dio = Dio(BaseOptions(
          baseUrl: baseUrl ?? (kIsWeb ? Uri.base.origin : 'https://api.knox.chat'),
          connectTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 90),
          headers: {'Authorization': 'Bearer $apiKey', 'Content-Type': 'application/json'},
        ));

  final Dio _dio;

  // Errors come back either as {"message": "..."} or, from the op-api layer,
  // as {"error": {"message": "...", "type": "..."}}; unwrap both shapes.
  String _errMsg(dynamic d) {
    if (d is Map) {
      final m = d['message'];
      if (m is String && m.isNotEmpty) return m;
      final e = d['error'];
      if (e is Map && e['message'] is String) return e['message'] as String;
      if (e is String && e.isNotEmpty) return e;
    }
    return '$d';
  }

  Future<dynamic> _req(String method, String path, {Object? body, Map<String, dynamic>? query}) async {
    try {
      final r = await _dio.request(path, data: body, queryParameters: query, options: Options(method: method));
      final d = r.data;
      if (d is Map && d['success'] == false) throw KnoxException(_errMsg(d), r.statusCode);
      return d is Map && d.containsKey('data') ? d['data'] : d;
    } on DioException catch (e) {
      final d = e.response?.data;
      final msg = d is Map ? _errMsg(d) : (e.message ?? 'Request failed');
      throw KnoxException(_friendly(e.response?.statusCode, msg), e.response?.statusCode);
    }
  }

  String _friendly(int? s, String m) => switch (s) {
        401 => 'Invalid or expired API key',
        402 => 'Insufficient balance',
        403 => 'Permission denied: $m',
        429 => 'Too many requests, try again shortly',
        _ => m,
      };

  List<Map<String, dynamic>> _list(dynamic d, [List<String> keys = const ['results', 'items', 'memories', 'spaces', 'conflicts', 'reminders', 'members']]) {
    if (d is List) return d.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    if (d is Map) {
      for (final k in keys) {
        if (d[k] is List) return _list(d[k]);
      }
    }
    return [];
  }

  Future<ChatReply> chat(List<Map<String, String>> messages, {required String sessionId, String? projectId, double temperature = 0.8, String memory = 'read_only', DateTime? asOf}) async {
    final r = await _req('POST', '/v1/chat/completions', body: {
      'model': 'knox/knox-ms',
      'messages': messages,
      'temperature': temperature,
      'stream': false,
      'metadata': {
        'session_id': sessionId,
        'memory': memory,
        if (memory == 'on') 'extract_knowledge': true,
        if (projectId != null) 'project_id': projectId,
        if (asOf != null) 'as_of': '${asOf.year.toString().padLeft(4, '0')}-${asOf.month.toString().padLeft(2, '0')}-${asOf.day.toString().padLeft(2, '0')}',
      },
    });
    final m = r as Map;
    final text = (m['choices'] as List?)?.firstOrNull?['message']?['content'] ?? '';
    final meta = Map<String, dynamic>.from((m['knox_ms_meta'] as Map?) ?? {});
    return ChatReply('$text', (meta['call_id'] ?? m['id'])?.toString(), meta);
  }

  Future<Map<String, dynamic>> remember(String content, {int? spaceId, String? category}) async {
    markLocalWrite();
    final r = await _req('POST', '/api/knox-ms/memory/remember', body: {
      'content': content,
      if (spaceId != null) 'space_id': spaceId,
      if (category != null) 'category': category,
    });
    return r is Map ? Map<String, dynamic>.from(r) : {};
  }

  Future<List<Map<String, dynamic>>> search(String query, {int limit = 20}) async =>
      _list(await _req('POST', '/api/knox-ms/memory/lexical-search', body: {'query': query, 'limit': limit}));

  Future<void> forget(Object id, {int? spaceId}) => _req('DELETE', '/api/knox-ms/memory/$id', query: {if (spaceId != null) 'space_id': spaceId});

  Future<dynamic> explain(String callId) => _req('GET', '/api/knox-ms/calls/$callId/explain');

  Future<List<Map<String, dynamic>>> conflicts({int? spaceId}) async =>
      _list(await _req('GET', '/api/knox-ms/memory/conflicts', query: {if (spaceId != null) 'space_id': spaceId}));

  Future<void> resolveConflict(Object id, String action, {int? spaceId}) =>
      _req('POST', '/api/knox-ms/memory/conflicts/$id/resolve', body: {'action': action}, query: {if (spaceId != null) 'space_id': spaceId});

  Future<List<Map<String, dynamic>>> memories({int? spaceId, int limit = 100}) async => _list(await _req('GET', '/api/knox-ms/memory',
      query: {'level': 'long_term', 'limit': limit, if (spaceId != null) 'space_id': spaceId}));

  Future<List<Map<String, dynamic>>> spaces() async => _list(await _req('GET', '/api/knox-ms/spaces'));

  Future<Map<String, dynamic>> createSpace(String name, String projectId) async =>
      Map<String, dynamic>.from(await _req('POST', '/api/knox-ms/spaces', body: {'name': name, 'kind': 'project', 'project_id': projectId}));

  Future<Map<String, dynamic>> space(int id) async => Map<String, dynamic>.from(await _req('GET', '/api/knox-ms/spaces/$id'));

  Future<void> addMember(int spaceId, {String? username, int? userId, String role = 'writer'}) =>
      _req('POST', '/api/knox-ms/spaces/$spaceId/members', body: {if (userId != null) 'user_id': userId else 'username': username, 'role': role});

  Future<int?> myUserId() async {
    final d = await _req('GET', '/api/knox-ms/stats');
    return d is Map && d['user_id'] is int ? d['user_id'] as int : null;
  }

  Future<void> removeMember(int spaceId, int userId) => _req('DELETE', '/api/knox-ms/spaces/$spaceId/members/$userId');

  Future<void> deleteSpace(int id) => _req('DELETE', '/api/knox-ms/spaces/$id');

  Future<Map<String, dynamic>> addReminder(String content, {DateTime? at, String? topic, String? project}) async => Map<String, dynamic>.from(await _req(
      'POST', '/api/knox-ms/memory/reminders',
      body: {
        'content': content,
        'trigger': {if (at != null) 'at': at.toUtc().toIso8601String() else if (topic != null) 'topic': topic else 'project': project},
        if (project != null) 'project_id': project,
      }));

  Future<List<Map<String, dynamic>>> reminders() async => _list(await _req('GET', '/api/knox-ms/memory/reminders'));

  Future<void> cancelReminder(Object id) => _req('DELETE', '/api/knox-ms/memory/reminders/$id');

  Future<Map<String, dynamic>> home() async => Map<String, dynamic>.from(await _req('GET', '/api/knox-ms/memory/home'));

  Future<void> outcome(String callId, String signal) => _req('POST', '/api/knox-ms/calls/$callId/outcome', body: {'signal': signal});

  Future<Map<String, dynamic>> changes(DateTime from) async =>
      Map<String, dynamic>.from(await _req('GET', '/api/knox-ms/memory/changes', query: {'from': from.toUtc().toIso8601String().split('.').first + 'Z', 'limit': 50}));

  Future<Map<String, dynamic>> belief(Object id, {DateTime? asOf}) async => Map<String, dynamic>.from(await _req('GET', '/api/knox-ms/memory/$id/belief',
      query: {if (asOf != null) 'as_of': asOf.toUtc().toIso8601String().split('.').first + 'Z'}));

  Future<String> exportJsonl() async {
    try {
      final r = await _dio.get('/api/knox-ms/memory/export', queryParameters: {'limit': 5000}, options: Options(responseType: ResponseType.plain));
      return '${r.data}';
    } on DioException catch (e) {
      throw KnoxException('${e.message}', e.response?.statusCode);
    }
  }

  Future<Map<String, dynamic>> importJsonl(String body, {bool dryRun = false}) async {
    markLocalWrite();
    return Map<String, dynamic>.from(await _req('POST', '/api/knox-ms/memory/import', body: body, query: {if (dryRun) 'dry_run': true}));
  }
}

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

  Future<dynamic> _req(String method, String path, {Object? body, Map<String, dynamic>? query}) async {
    try {
      final r = await _dio.request(path, data: body, queryParameters: query, options: Options(method: method));
      final d = r.data;
      if (d is Map && d['success'] == false) throw KnoxException('${d['message'] ?? d['error'] ?? 'Request failed'}', r.statusCode);
      return d is Map && d.containsKey('data') ? d['data'] : d;
    } on DioException catch (e) {
      final d = e.response?.data;
      final msg = d is Map ? '${d['message'] ?? d['error'] ?? d}' : '${e.message}';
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

  Future<ChatReply> chat(List<Map<String, String>> messages, {required String sessionId, String? projectId, double temperature = 0.8}) async {
    final r = await _req('POST', '/v1/chat/completions', body: {
      'model': 'knox/knox-ms',
      'messages': messages,
      'temperature': temperature,
      'stream': false,
      'metadata': {'session_id': sessionId, 'memory_mode': 'full', 'extract_knowledge': true, if (projectId != null) 'project_id': projectId},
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

  Future<void> addMember(int spaceId, String username, String role) =>
      _req('POST', '/api/knox-ms/spaces/$spaceId/members', body: {'username': username, 'role': role});

  Future<void> removeMember(int spaceId, int userId) => _req('DELETE', '/api/knox-ms/spaces/$spaceId/members/$userId');

  Future<void> deleteSpace(int id) => _req('DELETE', '/api/knox-ms/spaces/$id');

  Future<Map<String, dynamic>> addReminder(String content, DateTime at) async => Map<String, dynamic>.from(await _req(
      'POST', '/api/knox-ms/memory/reminders',
      body: {'content': content, 'trigger': {'at': at.toUtc().toIso8601String()}}));

  Future<List<Map<String, dynamic>>> reminders() async => _list(await _req('GET', '/api/knox-ms/memory/reminders'));

  Future<void> cancelReminder(Object id) => _req('DELETE', '/api/knox-ms/memory/reminders/$id');

  Future<Map<String, dynamic>> home() async => Map<String, dynamic>.from(await _req('GET', '/api/knox-ms/memory/home'));
}

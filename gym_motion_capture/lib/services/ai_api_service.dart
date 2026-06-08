import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/gymnastics_analysis.dart';
import '../models/motion_template.dart';

class AiApiService {
  static const _defaultApiKey = String.fromEnvironment('AI_API_KEY');
  static const _defaultBaseUrl = String.fromEnvironment(
    'AI_API_BASE_URL',
    defaultValue: 'https://api.deepseek.com',
  );
  static const _defaultModel = String.fromEnvironment(
    'AI_MODEL',
    defaultValue: 'deepseek-chat',
  );

  String _apiKey = _defaultApiKey;
  String _baseUrl = _defaultBaseUrl;
  String _model = _defaultModel;
  String _systemPrompt =
      '你是体操基础训练教练。请只输出 2-3 条简短中文动作建议，每条不超过 28 个字，不要解释评分系统。';

  bool get isEnabled => _apiKey.isNotEmpty;
  String get baseUrl => _baseUrl;
  String get model => _model;
  String get systemPrompt => _systemPrompt;

  void configure({
    required String apiKey,
    required String baseUrl,
    required String model,
  }) {
    if (apiKey.trim().isNotEmpty) {
      _apiKey = apiKey.trim();
    }
    _baseUrl = baseUrl.trim().isEmpty ? _defaultBaseUrl : baseUrl.trim();
    _model = model.trim().isEmpty ? _defaultModel : model.trim();
  }

  void configurePrompt(String prompt) {
    final trimmed = prompt.trim();
    if (trimmed.isNotEmpty) {
      _systemPrompt = trimmed;
    }
  }

  Future<List<String>?> refineSuggestions({
    required MotionTemplate template,
    required MotionComparisonResult comparison,
    List<MotionFeedbackLog> logs = const [],
  }) async {
    if (!isEnabled || comparison.suggestions.isEmpty) return null;

    final uri = Uri.parse('$_baseUrl/chat/completions');
    final payload = {
      'model': _model,
      'temperature': 0.2,
      'messages': [
        {
          'role': 'system',
          'content': _systemPrompt,
        },
        {
          'role': 'user',
          'content': jsonEncode({
            'action': template.title,
            'score': comparison.score.round(),
            'phase': comparison.phaseLabel,
            'local_rule_suggestions': comparison.suggestions,
            'feature_errors': comparison.featureErrors,
            'timeline_logs': _logsForPayload(logs),
          }),
        },
      ],
    };

    try {
      final response = await http
          .post(
            uri,
            headers: {
              'Authorization': 'Bearer $_apiKey',
              'Content-Type': 'application/json',
            },
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 4));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return null;
      }
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      final content = decoded['choices']?[0]?['message']?['content'];
      if (content is! String || content.trim().isEmpty) return null;
      return content
          .split(RegExp(r'[\n\r]+'))
          .map((line) => line.replaceFirst(RegExp(r'^[-*•\d.、\s]+'), '').trim())
          .where((line) => line.isNotEmpty)
          .take(3)
          .toList(growable: false);
    } on TimeoutException {
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<List<String>?> refineRecordSuggestions({
    required String templateName,
    required double score,
    required List<MotionFeedbackLog> logs,
  }) async {
    if (!isEnabled || logs.isEmpty) return null;

    final uri = Uri.parse('$_baseUrl/chat/completions');
    final payload = {
      'model': _model,
      'temperature': 0.2,
      'messages': [
        {
          'role': 'system',
          'content': _systemPrompt,
        },
        {
          'role': 'user',
          'content': jsonEncode({
            'action': templateName,
            'score': score.round(),
            'timeline_logs': _logsForPayload(logs),
            'instruction': '请基于整段动作时间轴日志，输出 2-3 条最关键的训练建议。',
          }),
        },
      ],
    };

    try {
      final response = await http
          .post(
            uri,
            headers: {
              'Authorization': 'Bearer $_apiKey',
              'Content-Type': 'application/json',
            },
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 6));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return null;
      }
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      final content = decoded['choices']?[0]?['message']?['content'];
      if (content is! String || content.trim().isEmpty) return null;
      return _parseSuggestionLines(content);
    } on TimeoutException {
      return null;
    } catch (_) {
      return null;
    }
  }

  List<Map<String, Object>> _logsForPayload(List<MotionFeedbackLog> logs) {
    return logs
        .map((log) => {
              'time': log.timeLabel,
              'score': log.score.round(),
              'phase': log.phase,
              'messages': log.messages,
            })
        .take(80)
        .toList(growable: false);
  }

  List<String> _parseSuggestionLines(String content) {
    return content
        .split(RegExp(r'[\n\r]+'))
        .map((line) => line.replaceFirst(RegExp(r'^[-*•\d.、\s]+'), '').trim())
        .where((line) => line.isNotEmpty)
        .take(3)
        .toList(growable: false);
  }
}

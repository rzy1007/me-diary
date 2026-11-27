import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../util/fmt.dart';
import 'ai_types.dart';
import 'media.dart';
import 'prompt.dart';
import 'store.dart';

export 'ai_types.dart';

const String kDefaultBaseUrl = 'https://dashscope.aliyuncs.com/compatible-mode/v1';
const String kDefaultModel = 'qwen-flash';

/// 单次请求超时
const Duration kAiTimeout = Duration(seconds: 20);

/// 网络层最多尝试次数（含首次）
const int kAiAttempts = 3;

class AiFailure implements Exception {
  AiFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

class AiConfig {
  const AiConfig({required this.baseUrl, required this.apiKey, required this.model});

  final String baseUrl;
  final String apiKey;
  final String model;

  bool get ready => apiKey.trim().isNotEmpty;

  static Future<AiConfig> load() async {
    final r = Repo.i;
    final base = (await r.getSetting('ai_base_url'))?.trim();
    final key = (await r.getSetting('ai_api_key'))?.trim();
    final model = (await r.getSetting('ai_model'))?.trim();
    return AiConfig(
      baseUrl: (base == null || base.isEmpty) ? kDefaultBaseUrl : base,
      apiKey: key ?? '',
      model: (model == null || model.isEmpty) ? kDefaultModel : model,
    );
  }
}

/// AI 调用：整理一条记录。图片只以 [图片] 占位出现，永不外发。
class AiClient {
  AiClient(this.cfg);

  final AiConfig cfg;

  Uri get _endpoint =>
      Uri.parse('${cfg.baseUrl.replaceAll(RegExp(r'/+$'), '')}/chat/completions');

  Future<AiOutcome> organize(Entry entry) async {
    final imageIds = attRefPattern
        .allMatches(entry.rawText)
        .map((m) => m.group(1)!)
        .toList();
    final plain = inlineToPlainForAi(entry.rawText);
    final date = parseDateKey(entry.localDate);
    final userMsg = buildUserMessage(
      entryDate: entry.localDate,
      weekday: weekdayOf(date),
      tzOffsetMin: entry.tzOffsetMin,
      plainText: plain,
    );

    final messages = <Map<String, String>>[
      {'role': 'system', 'content': kOrganizeSystemPrompt},
      {'role': 'user', 'content': kFewShotUser},
      {'role': 'assistant', 'content': kFewShotAssistant},
      {'role': 'user', 'content': userMsg},
    ];

    var raw = await _chat(messages);
    try {
      return _parse(raw, imageIds: imageIds);
    } on AiFailure {
      // 一次修复：把上次输出与要求追加进去
      final repair = <Map<String, String>>[
        ...messages,
        {'role': 'assistant', 'content': _clip(raw, 2000)},
        {'role': 'user', 'content': kRepairSuffix},
      ];
      raw = await _chat(repair);
      return _parse(raw, imageIds: imageIds);
    }
  }

  String _clip(String s, int n) => s.length <= n ? s : s.substring(0, n);

  Future<String> _chat(List<Map<String, String>> messages) async {
    AiFailure? last;
    for (var attempt = 1; attempt <= kAiAttempts; attempt++) {
      try {
        final resp = await http
            .post(
              _endpoint,
              headers: {
                'Content-Type': 'application/json',
                'Authorization': 'Bearer ${cfg.apiKey}',
              },
              body: jsonEncode({
                'model': cfg.model,
                'messages': messages,
                'response_format': {'type': 'json_object'},
                'temperature': 0.2,
                'max_tokens': 1500,
              }),
            )
            .timeout(kAiTimeout);

        if (resp.statusCode == 200) {
          final body = jsonDecode(utf8.decode(resp.bodyBytes));
          final choices = (body is Map) ? body['choices'] : null;
          if (choices is List && choices.isNotEmpty) {
            final msg = choices.first['message'];
            final content = (msg is Map) ? msg['content'] : null;
            if (content is String && content.trim().isNotEmpty) return content;
          }
          throw AiFailure('返回内容为空');
        }
        // 4xx 除了 429 不重试，避免白白消耗额度
        final retryable = resp.statusCode >= 500 || resp.statusCode == 429;
        last = AiFailure('HTTP ${resp.statusCode}：${_clip(utf8.decode(resp.bodyBytes), 160)}');
        if (!retryable) throw last;
      } on AiFailure {
        rethrow;
      } catch (e) {
        last = AiFailure('网络异常：$e');
      }
      if (attempt < kAiAttempts) {
        await Future.delayed(Duration(milliseconds: 1200 * attempt * attempt));
      }
    }
    throw last ?? AiFailure('请求失败');
  }

  // ---------------------------------------------------------------- 校验

  AiOutcome _parse(String raw, {required List<String> imageIds}) {
    var text = raw.trim();
    // 容忍 ```json 围栏，虽然 prompt 明确禁止
    if (text.startsWith('```')) {
      text = text.replaceFirst(RegExp(r'^```[a-zA-Z]*\s*'), '');
      text = text.replaceFirst(RegExp(r'\s*```$'), '');
    }
    final start = text.indexOf('{');
    final end = text.lastIndexOf('}');
    if (start < 0 || end <= start) throw AiFailure('不是 JSON 对象');
    final Object? decoded;
    try {
      decoded = jsonDecode(text.substring(start, end + 1));
    } catch (_) {
      throw AiFailure('JSON 解析失败');
    }
    if (decoded is! Map) throw AiFailure('顶层不是对象');

    final title = (decoded['title'] as Object?)?.toString().trim() ?? '';
    if (title.isEmpty) throw AiFailure('缺少 title');

    final kwRaw = decoded['keywords'];
    final keywords = <String>[];
    if (kwRaw is List) {
      for (final k in kwRaw) {
        final s = k.toString().trim();
        if (s.isEmpty || s.length > 10) continue;
        if (!keywords.contains(s)) keywords.add(s);
        if (keywords.length >= 3) break;
      }
    }
    if (keywords.isEmpty) throw AiFailure('缺少 keywords');

    final summary = (decoded['summary'] as Object?)?.toString().trim() ?? '';
    if (summary.isEmpty) throw AiFailure('缺少 summary');

    var article = (decoded['article_markdown'] as Object?)?.toString().trim() ?? '';
    if (article.isEmpty) throw AiFailure('缺少 article_markdown');

    // 图片占位数量对齐：以原文顺序为准，多余的丢弃、缺少的补到文末
    final want = imageIds.length;
    final have = '[图片]'.allMatches(article).length;
    if (have != want) {
      if (have > want) {
        var used = 0;
        article = article.replaceAllMapped(RegExp(RegExp.escape('[图片]')), (m) {
          used++;
          return used <= want ? m[0]! : '';
        });
      } else {
        final missing = want - have;
        article = '$article${'\n[图片]' * missing}';
      }
    }
    // [图片] → ![](att:id)，按出现顺序一一对应
    var idx = 0;
    article = article.replaceAllMapped(RegExp(RegExp.escape('[图片]')), (m) {
      final id = idx < imageIds.length ? imageIds[idx] : null;
      idx++;
      return id == null ? '' : '![](att:$id)';
    });

    final schedules = <AiScheduleDraft>[];
    final schRaw = decoded['schedules'];
    if (schRaw is List) {
      for (final item in schRaw) {
        if (item is! Map) continue;
        final t = (item['title'] as Object?)?.toString().trim() ?? '';
        if (t.isEmpty) continue;
        final dateStr = _cleanDate(item['date']);
        var gran = (item['granularity'] as Object?)?.toString().trim() ?? 'day';
        if (!const ['exact', 'period', 'day', 'fuzzy'].contains(gran)) gran = 'day';
        var conf = (item['confidence'] as num?)?.toDouble() ?? 0.5;
        if (conf.isNaN) conf = 0.5;
        conf = conf.clamp(0.0, 1.0).toDouble();
        schedules.add(AiScheduleDraft(
          title: t.length > 60 ? t.substring(0, 60) : t,
          date: dateStr,
          startTime: _cleanTime(item['start_time']),
          endTime: _cleanTime(item['end_time']),
          granularity: dateStr == null ? 'fuzzy' : gran,
          location: _cleanText(item['location']),
          detail: _cleanText(item['detail']),
          confidence: conf,
        ));
        if (schedules.length >= 12) break;
      }
    }

    final questions = <String>[];
    final qRaw = decoded['open_questions'];
    if (qRaw is List) {
      for (final q in qRaw) {
        final s = q.toString().trim();
        if (s.isEmpty) continue;
        questions.add(s);
        if (questions.length >= 2) break;
      }
    }

    return AiOutcome(
      title: title.length > 30 ? title.substring(0, 30) : title,
      keywords: keywords,
      summary: summary.length > 80 ? summary.substring(0, 80) : summary,
      article: article,
      schedules: schedules,
      openQuestions: questions,
    );
  }

  static String? _cleanText(Object? v) {
    if (v == null) return null;
    final s = v.toString().trim();
    if (s.isEmpty || s.toLowerCase() == 'null') return null;
    return s.length > 200 ? s.substring(0, 200) : s;
  }

  static String? _cleanDate(Object? v) {
    final s = _cleanText(v);
    if (s == null) return null;
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(s);
    if (m == null) return null;
    final y = int.parse(m.group(1)!);
    final mo = int.parse(m.group(2)!);
    final d = int.parse(m.group(3)!);
    if (mo < 1 || mo > 12 || d < 1 || d > 31 || y < 1900 || y > 2200) return null;
    return s;
  }

  static String? _cleanTime(Object? v) {
    final s = _cleanText(v);
    if (s == null) return null;
    final m = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(s);
    if (m == null) return null;
    final h = int.parse(m.group(1)!);
    final mi = int.parse(m.group(2)!);
    if (h > 23 || mi > 59) return null;
    return '${h.toString().padLeft(2, '0')}:${mi.toString().padLeft(2, '0')}';
  }
}

/// 串行整理队列：一次只跑一条，失败不阻塞后面的。
class AiQueue {
  AiQueue._();
  static final AiQueue i = AiQueue._();

  /// >0 表示正在整理
  final ValueNotifier<int> busy = ValueNotifier<int>(0);

  /// 未读的「整理好了」条数。
  /// 只在内存里计数：切页面、重启 App 都归零，不会像以前那样一直挂在首页。
  final ValueNotifier<int> unread = ValueNotifier<int>(0);

  /// 最近一条错误（详情页可展示）
  final ValueNotifier<String?> lastError = ValueNotifier<String?>(null);

  final List<_Job> _pending = [];
  bool _running = false;
  String? _currentId;

  static const String _unreadKey = 'ai_unread';

  Future<void> boot() async {
    await Repo.i.resetRunningToQueued();
    // 老版本把未读数存进了设置表，升级后先清掉，否则那条「整理好了」永远挂着
    final legacy = await Repo.i.getSetting(_unreadKey);
    if (legacy != null && legacy.isNotEmpty && legacy != '0') {
      await Repo.i.setSetting(_unreadKey, '');
    }
    unread.value = 0;
  }

  bool isBusy(String entryId) =>
      _currentId == entryId || _pending.any((j) => j.entryId == entryId);

  /// 入队。返回 false = 没配置 API Key，静默跳过（不是错误）。
  Future<bool> enqueue(String entryId, {bool force = false}) async {
    final cfg = await AiConfig.load();
    if (!cfg.ready) return false;
    if (_pending.any((j) => j.entryId == entryId && !force)) return true;
    _pending.add(_Job(entryId, force));
    await Repo.i.setAiState(entryId, 'queued');
    unawaited(_pump());
    return true;
  }

  Future<void> _pump() async {
    if (_running) return;
    _running = true;
    busy.value = busy.value + 1;
    try {
      while (_pending.isNotEmpty) {
        final job = _pending.removeAt(0);
        _currentId = job.entryId;
        final entry = await Repo.i.entryById(job.entryId);
        if (entry == null) {
          _currentId = null;
          continue;
        }
        if (entry.rawText.trim().isEmpty) {
          _currentId = null;
          continue;
        }
        await Repo.i.setAiState(entry.id, 'running');
        try {
          final cfg = await AiConfig.load();
          final outcome = await AiClient(cfg).organize(entry);
          final applied = await Repo.i.applyAiOutcome(
            entryId: entry.id,
            outcome: outcome,
            model: cfg.model,
            promptVer: kPromptVersion,
            force: job.force,
          );
          if (applied) {
            await _bumpUnread();
          }
          lastError.value = null;
        } catch (e) {
          debugPrint('AI 整理失败 ${entry.id}: $e');
          lastError.value = e is AiFailure ? e.message : '整理失败：$e';
          await Repo.i.setAiState(entry.id, 'failed');
        }
        _currentId = null;
      }
    } finally {
      _running = false;
      busy.value = busy.value > 0 ? busy.value - 1 : 0;
    }
  }

  Future<void> _bumpUnread() async {
    unread.value = unread.value + 1;
  }

  /// 已经看到内容了（进了时间线或打开了那条记录）就清掉提示
  Future<void> markAllRead() async {
    if (unread.value != 0) unread.value = 0;
  }
}

class _Job {
  _Job(this.entryId, this.force);
  final String entryId;
  final bool force;
}

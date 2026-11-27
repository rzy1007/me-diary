// 同一段 prompt 打不同模型，比延迟 / token / JSON 是否合格。
//   dart run tool/bench_models.dart <apiKey> [model...]
import 'dart:convert';
import 'dart:io';

import 'package:diary_app/data/prompt.dart';
import 'package:http/http.dart' as http;

const String base = 'https://dashscope.aliyuncs.com/compatible-mode/v1';

const String rawText =
    '今天去看了牙医，那个排队排了一个小时，医生说我这智齿得拔，让我下周三再去一次，'
    '还得把上次拍的片子带上，回来路上买了点猫粮，快没了，记得再买';

Future<void> main(List<String> args) async {
  if (args.isEmpty) {
    stderr.writeln('usage: dart run tool/bench_models.dart <apiKey> [model...]');
    exit(2);
  }
  final key = args.first;
  final models = args.length > 1
      ? args.sublist(1)
      : ['qwen-plus', 'qwen-flash', 'qwen3.8-flash', 'deepseek-v4.1-flash'];

  final userMsg = buildUserMessage(
    entryDate: '2026-11-27',
    weekday: '周四',
    tzOffsetMin: 480,
    plainText: rawText,
  );
  final messages = [
    {'role': 'system', 'content': kOrganizeSystemPrompt},
    {'role': 'user', 'content': kFewShotUser},
    {'role': 'assistant', 'content': kFewShotAssistant},
    {'role': 'user', 'content': userMsg},
  ];

  print('${'model'.padRight(28)} ${'ms'.padLeft(6)} ${'in'.padLeft(6)} ${'out'.padLeft(5)}  json  date   kw');
  for (final m in models) {
    final sw = Stopwatch()..start();
    String? content;
    int? inTok, outTok;
    String status = 'ok';
    try {
      final resp = await http
          .post(
            Uri.parse('$base/chat/completions'),
            headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $key'},
            body: jsonEncode({
              'model': m,
              'messages': messages,
              'response_format': {'type': 'json_object'},
              'temperature': 0.2,
              'max_tokens': 1500,
            }),
          )
          .timeout(const Duration(seconds: 60));
      sw.stop();
      if (resp.statusCode != 200) {
        status = 'HTTP${resp.statusCode}';
      } else {
        final body = jsonDecode(utf8.decode(resp.bodyBytes));
        final u = body['usage'];
        inTok = u?['prompt_tokens'] as int?;
        outTok = u?['completion_tokens'] as int?;
        content = body['choices']?[0]?['message']?['content'] as String?;
      }
    } catch (e) {
      sw.stop();
      status = 'ERR';
    }

    var jsonOk = '-';
    var dateOk = '-';
    var kw = '-';
    if (content != null) {
      try {
        final o = jsonDecode(content);
        jsonOk = 'ok';
        final scheds = (o['schedules'] as List?) ?? const [];
        final dental = scheds.firstWhere(
          (s) => (s['title'] as String? ?? '').contains('牙'),
          orElse: () => null,
        );
        dateOk = (dental?['date'] as String?) ?? 'none';
        kw = ((o['keywords'] as List?) ?? const []).join('/');
      } catch (_) {
        jsonOk = 'BAD';
      }
    }
    print('${m.padRight(28)} ${sw.elapsedMilliseconds.toString().padLeft(6)} '
        '${(inTok?.toString() ?? '-').padLeft(6)} ${(outTok?.toString() ?? '-').padLeft(5)}  '
        '$jsonOk  $dateOk  $kw   $status');
  }
}

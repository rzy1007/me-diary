import 'dart:convert';

import 'package:http/http.dart' as http;

import 'ai.dart';

/// 一个可选模型：id 是真正发给接口的名字，name 是给人看的名字。
class AiModelInfo {
  const AiModelInfo({
    required this.id,
    required this.name,
    this.note,
    this.group = '通义千问',
  });

  final String id;
  final String name;
  final String? note;
  final String group;

  bool get hasNote => note != null && note!.isNotEmpty;
}

/// 推荐模型（显示名都是人话，不用记 id）
/// 顺序即推荐顺序：qwen-flash 实测 2.1~2.6s、JSON 稳定、最容易拿到权限、价格最低一档
const List<AiModelInfo> kPresetModels = [
  AiModelInfo(id: 'qwen-flash', name: '通义千问 Flash', note: '推荐：最快最便宜，日常整理够用', group: '通义千问'),
  AiModelInfo(id: 'qwen-plus', name: '通义千问 Plus', note: '更稳一点，慢约 3 倍', group: '通义千问'),
  AiModelInfo(id: 'qwen-turbo', name: '通义千问 Turbo', note: '便宜，容易被限流', group: '通义千问'),
  AiModelInfo(id: 'qwen-max', name: '通义千问 Max', note: '理解力最强，贵且慢', group: '通义千问'),
  AiModelInfo(id: 'qwen-long', name: '通义千问 Long', note: '擅长超长日记', group: '通义千问'),
  AiModelInfo(id: 'qwen3-max', name: '通义千问 3 Max', note: '新一代旗舰', group: '通义千问'),
  AiModelInfo(id: 'xiaomi/mimo-v2.6-pro-ultraspeed', name: '小米 MiMo 极速版', note: '实测 1.4s，第三方便宜档', group: '第三方'),
  AiModelInfo(id: 'deepseek-r1', name: 'DeepSeek R1', note: '推理型，很慢，输出容易超限', group: '第三方'),
];

/// id → 人话名（不含日期后缀的基名）
const Map<String, String> _knownNames = {
  'qwen-plus': '通义千问 Plus',
  'qwen-plus-latest': '通义千问 Plus（最新）',
  'qwen-turbo': '通义千问 Turbo',
  'qwen-turbo-latest': '通义千问 Turbo（最新）',
  'qwen-max': '通义千问 Max',
  'qwen-max-latest': '通义千问 Max（最新）',
  'qwen-flash': '通义千问 Flash',
  'qwen-flash-latest': '通义千问 Flash（最新）',
  'qwen-long': '通义千问 Long',
  'qwen-long-latest': '通义千问 Long（最新）',
  'qwen3-max': '通义千问 3 Max',
  'qwen3-max-preview': '通义千问 3 Max（预览）',
  'qwen3-235b-a22b': '通义千问 3 · 235B',
  'qwen3-32b': '通义千问 3 · 32B',
  'qwen3-30b-a3b': '通义千问 3 · 30B',
  'qwen3-14b': '通义千问 3 · 14B',
  'qwen3-8b': '通义千问 3 · 8B',
  'qwen3-coder-plus': '通义千问 3 Coder Plus',
  'qwen2.5-72b-instruct': '通义千问 2.5 · 72B',
  'qwen2.5-32b-instruct': '通义千问 2.5 · 32B',
  'qwen2.5-14b-instruct': '通义千问 2.5 · 14B',
  'qwen2.5-7b-instruct': '通义千问 2.5 · 7B',
  'deepseek-v3': 'DeepSeek V3',
  'deepseek-v3.1': 'DeepSeek V3.1',
  'deepseek-r1': 'DeepSeek R1',
  'deepseek-r1-distill-qwen-32b': 'DeepSeek R1 蒸馏版 · 32B',
  'glm-4.5': '智谱 GLM-4.5',
  'glm-4.5-air': '智谱 GLM-4.5 Air',
  'glm-4-plus': '智谱 GLM-4 Plus',
  'kimi-k2-instruct': 'Kimi K2',
  'moonshot-v1-8k': 'Kimi · 8K',
  'moonshot-v1-32k': 'Kimi · 32K',
};

/// 这些关键词出现在 id 里就不是聊天模型，不列出来
const List<String> _nonChatHints = [
  'embed',
  'rerank',
  'tts',
  'asr',
  'audio',
  'speech',
  'cosyvoice',
  'sambert',
  'paraformer',
  'ocr',
  'image',
  'video',
  'wanx',
  'wan-',
  'flux',
  'stable-diffusion',
  'mt-',
  'translate',
  '-vl',
  'vl-',
  'qwen-vl',
  'omni',
  'math',
  'coder-1',
];

/// 去掉日期后缀：qwen-plus-2025-09-11 → (qwen-plus, 2025-09-11)
(String, String?) splitModelVersion(String id) {
  final m = RegExp(r'^(.+?)-(\d{4}-\d{2}-\d{2})$').firstMatch(id);
  if (m == null) return (id, null);
  return (m.group(1)!, m.group(2)!);
}

/// 是否像聊天模型
bool looksLikeChatModel(String id) {
  final lower = id.toLowerCase();
  for (final h in _nonChatHints) {
    if (lower.contains(h)) return false;
  }
  return true;
}

/// 把任意模型 id 变成可读名字，读不出来就原样返回
AiModelInfo describeModel(String id, {String? note}) {
  final (base, ver) = splitModelVersion(id);
  final known = _knownNames[id] ?? _knownNames[base];
  if (known != null) {
    return AiModelInfo(
      id: id,
      name: ver == null ? known : '$known · $ver',
      note: note,
      group: known.startsWith('通义千问') ? '通义千问' : '第三方',
    );
  }
  return AiModelInfo(
    id: id,
    name: ver == null ? id : '$id · $ver',
    note: note,
    group: '接口返回',
  );
}

/// 从 {base_url}/models 拉可用模型。失败返回 null（不抛错）。
Future<List<AiModelInfo>?> fetchRemoteModels(AiConfig cfg) async {
  if (!cfg.ready) return null;
  try {
    final base = cfg.baseUrl.replaceAll(RegExp(r'/+$'), '');
    final resp = await http.get(
      Uri.parse('$base/models'),
      headers: {'Authorization': 'Bearer ${cfg.apiKey}'},
    ).timeout(const Duration(seconds: 15));
    if (resp.statusCode != 200) return null;
    final body = jsonDecode(utf8.decode(resp.bodyBytes));
    final data = (body is Map) ? body['data'] : null;
    if (data is! List) return null;
    final ids = <String>[];
    for (final item in data) {
      final id = (item is Map) ? item['id'] : null;
      if (id is String && id.isNotEmpty && !ids.contains(id)) ids.add(id);
    }
    final chat = ids.where(looksLikeChatModel).map((id) => describeModel(id)).toList();
    chat.sort((a, b) {
      final ga = a.group == '通义千问' ? 0 : 1;
      final gb = b.group == '通义千问' ? 0 : 1;
      if (ga != gb) return ga - gb;
      return a.name.compareTo(b.name);
    });
    return chat;
  } catch (_) {
    return null;
  }
}

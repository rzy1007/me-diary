import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../app/notice.dart';
import '../app/theme.dart';
import '../data/ai.dart';
import '../data/ai_models.dart';
import '../data/store.dart';

/// 常用服务商（都是 OpenAI 兼容的 /chat/completions 端点）
const List<(String, String)> kProviderPresets = [
  ('阿里云百炼', 'https://dashscope.aliyuncs.com/compatible-mode/v1'),
  ('DeepSeek', 'https://api.deepseek.com/v1'),
  ('Moonshot', 'https://api.moonshot.cn/v1'),
];

class AiConfigPage extends StatefulWidget {
  const AiConfigPage({super.key});

  @override
  State<AiConfigPage> createState() => _AiConfigPageState();
}

class _AiConfigPageState extends State<AiConfigPage> {
  final _base = TextEditingController(text: kDefaultBaseUrl);
  final _key = TextEditingController();
  final _model = TextEditingController(text: kDefaultModel);

  bool _loading = true;
  bool _testing = false;
  String? _testResult;

  List<AiModelInfo> _remote = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final r = Repo.i;
    final base = await r.getSetting('ai_base_url');
    final key = await r.getSetting('ai_api_key');
    final model = await r.getSetting('ai_model');
    if (!mounted) return;
    setState(() {
      if (base != null && base.isNotEmpty) _base.text = base;
      if (key != null) _key.text = key;
      if (model != null && model.isNotEmpty) _model.text = model;
      _loading = false;
    });
  }

  Future<void> _save() async {
    final r = Repo.i;
    await r.setSetting('ai_base_url', _base.text.trim());
    await r.setSetting('ai_api_key', _key.text.trim());
    await r.setSetting('ai_model', _model.text.trim());
    if (!mounted) return;
    Notice.show('已保存');
  }

  Future<void> _test() async {
    setState(() {
      _testing = true;
      _testResult = null;
    });
    final url = '${_base.text.trim().replaceAll(RegExp(r'/+$'), '')}/chat/completions';
    try {
      final resp = await http
          .post(
            Uri.parse(url),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer ${_key.text.trim()}',
            },
            body: jsonEncode({
              'model': _model.text.trim(),
              'messages': [
                {'role': 'user', 'content': '说句话'}
              ],
              'max_tokens': 8,
            }),
          )
          .timeout(const Duration(seconds: 20));
      if (resp.statusCode == 200) {
        setState(() => _testResult = '连接成功');
      } else {
        setState(() => _testResult = '失败 ${resp.statusCode}：${_short(resp.body)}');
      }
    } catch (e) {
      setState(() => _testResult = '失败：$e');
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  String _short(String s) => s.length > 120 ? '${s.substring(0, 120)}…' : s;

  Future<void> _pickModel() async {
    final chosen = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: paletteOf(context).surface,
      builder: (ctx) => _ModelPickerSheet(
        currentId: _model.text.trim(),
        initialRemote: _remote,
        onFetch: () async {
          final cfg = AiConfig(
            baseUrl: _base.text.trim().isEmpty ? kDefaultBaseUrl : _base.text.trim(),
            apiKey: _key.text.trim(),
            model: _model.text.trim(),
          );
          final list = await fetchRemoteModels(cfg);
          if (list != null && mounted) setState(() => _remote = list);
          return list;
        },
      ),
    );
    if (chosen == null) return;
    setState(() => _model.text = chosen);
    await Repo.i.setSetting('ai_model', chosen);
  }

  @override
  void dispose() {
    _base.dispose();
    _key.dispose();
    _model.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    final current = describeModel(_model.text.trim().isEmpty ? kDefaultModel : _model.text.trim());
    return Scaffold(
      appBar: AppBar(
        title: const Text('AI 整理'),
        actions: [
          TextButton(onPressed: _loading ? null : _save, child: const Text('保存')),
          const SizedBox(width: Gap.s),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
          : ListView(
              padding: const EdgeInsets.all(Gap.l),
              children: [
                Text('接口地址', style: TextStyle(fontSize: 13, color: p.muted)),
                const SizedBox(height: 6),
                TextField(controller: _base, style: const TextStyle(fontSize: 14)),
                const SizedBox(height: Gap.s),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: kProviderPresets
                      .map((kv) => ActionChip(
                            label: Text(kv.$1, style: const TextStyle(fontSize: 12)),
                            onPressed: () => setState(() {
                              _base.text = kv.$2;
                              _remote = const [];
                            }),
                          ))
                      .toList(),
                ),
                const SizedBox(height: Gap.l),
                Text('API Key', style: TextStyle(fontSize: 13, color: p.muted)),
                const SizedBox(height: 6),
                TextField(
                  controller: _key,
                  obscureText: true,
                  style: const TextStyle(fontSize: 14),
                  decoration: const InputDecoration(hintText: 'sk-...'),
                ),
                const SizedBox(height: Gap.l),
                Row(
                  children: [
                    Text('模型', style: TextStyle(fontSize: 13, color: p.muted)),
                    const Spacer(),
                    TextButton(
                      onPressed: _pickModel,
                      style: TextButton.styleFrom(
                          minimumSize: const Size(0, 30), padding: EdgeInsets.zero),
                      child: const Text('更换模型', style: TextStyle(fontSize: 13)),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                InkWell(
                  onTap: _pickModel,
                  borderRadius: BorderRadius.circular(Radii.card),
                  child: Container(
                    padding: const EdgeInsets.all(Gap.m),
                    decoration: BoxDecoration(
                      color: p.bg,
                      borderRadius: BorderRadius.circular(Radii.card),
                      border: Border.all(color: p.line, width: 0.8),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(current.name,
                                  style: const TextStyle(
                                      fontSize: 15, fontWeight: FontWeight.w600)),
                              const SizedBox(height: 2),
                              Text(current.id,
                                  style: TextStyle(fontSize: 11, color: p.muted)),
                            ],
                          ),
                        ),
                        Icon(Icons.expand_more, size: 20, color: p.muted),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: Gap.xl),
                OutlinedButton(
                  onPressed: _testing ? null : _test,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 44),
                    side: BorderSide(color: p.line),
                    foregroundColor: p.text,
                  ),
                  child: _testing
                      ? const SizedBox(
                          width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Text('测试连接'),
                ),
                if (_testResult != null) ...[
                  const SizedBox(height: Gap.m),
                  Text(
                    _testResult!,
                    style: TextStyle(
                      fontSize: 13,
                      color: _testResult == '连接成功' ? p.primary : p.danger,
                    ),
                  ),
                ],
                const SizedBox(height: Gap.xl),
                Text(
                  '密钥按你的要求以明文存放在 App 私有目录，不会被导出或上传。\n'
                  '更换手机或分享 APK 前请先清除密钥。',
                  style: TextStyle(fontSize: 12, color: p.muted, height: 1.6),
                ),
              ],
            ),
    );
  }
}

/// 模型选择面板：推荐（人话名） + 接口返回的列表 + 手动输入
class _ModelPickerSheet extends StatefulWidget {
  const _ModelPickerSheet({
    required this.currentId,
    required this.initialRemote,
    required this.onFetch,
  });

  final String currentId;
  final List<AiModelInfo> initialRemote;
  final Future<List<AiModelInfo>?> Function() onFetch;

  @override
  State<_ModelPickerSheet> createState() => _ModelPickerSheetState();
}

class _ModelPickerSheetState extends State<_ModelPickerSheet> {
  final _manual = TextEditingController();
  late List<AiModelInfo> _remote = widget.initialRemote;
  bool _showRemote = false;
  bool _busy = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    _manual.text = widget.currentId;
    _showRemote = widget.initialRemote.isNotEmpty;
  }

  @override
  void dispose() {
    _manual.dispose();
    super.dispose();
  }

  Future<void> _fetch() async {
    setState(() {
      _busy = true;
      _message = null;
    });
    final list = await widget.onFetch();
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (list == null) {
        _message = '这个接口没返回模型列表（或 Key 不对），用「推荐」或手动填';
      } else if (list.isEmpty) {
        _message = '接口返回的模型里没有可聊天的，用「推荐」';
      } else {
        _remote = list;
        _message = '取到 ${list.length} 个可用模型';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    final maxH = MediaQuery.of(context).size.height * 0.78;
    final presets = kPresetModels;

    return Container(
      constraints: BoxConstraints(maxHeight: maxH),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Gap.l, Gap.l, Gap.s, Gap.s),
            child: Row(
              children: [
                const Text('选择模型',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                const Spacer(),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close, size: 20),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Gap.l),
            child: Row(
              children: [
                Expanded(
                  child: SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: false, label: Text('推荐', style: TextStyle(fontSize: 13))),
                      ButtonSegment(value: true, label: Text('在线列表', style: TextStyle(fontSize: 13))),
                    ],
                    selected: {_showRemote},
                    onSelectionChanged: (s) => setState(() => _showRemote = s.first),
                    style: ButtonStyle(
                      visualDensity: VisualDensity.compact,
                      textStyle: WidgetStatePropertyAll(TextStyle(fontSize: 13, color: p.text)),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: Gap.s),
          Flexible(
            child: _showRemote ? _remoteList(p) : _presetList(p, presets),
          ),
          const Divider(height: 1),
          Padding(
            padding: EdgeInsets.fromLTRB(Gap.l, Gap.m, Gap.l, Gap.m + MediaQuery.of(context).viewInsets.bottom),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _manual,
                    style: const TextStyle(fontSize: 13),
                    decoration: const InputDecoration(
                      hintText: '手动填模型 id，例：qwen-plus',
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: Gap.s),
                FilledButton(
                  onPressed: () {
                    final v = _manual.text.trim();
                    if (v.isEmpty) return;
                    Navigator.pop(context, v);
                  },
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 42)),
                  child: const Text('用这个'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _presetList(Palette p, List<AiModelInfo> presets) {
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: Gap.s),
      children: [
        for (final m in presets)
          ListTile(
            dense: true,
            title: Text(m.name, style: const TextStyle(fontSize: 14)),
            subtitle: Text(
              m.hasNote ? '${m.note} · ${m.id}' : m.id,
              style: TextStyle(fontSize: 11, color: p.muted),
            ),
            trailing: widget.currentId == m.id
                ? Icon(Icons.check, size: 18, color: p.primary)
                : null,
            onTap: () => Navigator.pop(context, m.id),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(Gap.m, Gap.s, Gap.m, Gap.l),
          child: Text(
            '想用接口上别的模型（比如新出的），点到「在线列表」拉一次，或直接在下面手动填。',
            style: TextStyle(fontSize: 11, color: p.muted, height: 1.6),
          ),
        ),
      ],
    );
  }

  Widget _remoteList(Palette p) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Gap.l, 0, Gap.l, Gap.s),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  _message ?? '点右边按钮，从接口拉这个 Key 可用的模型',
                  style: TextStyle(fontSize: 11, color: p.muted),
                ),
              ),
              TextButton(
                onPressed: _busy ? null : _fetch,
                style: TextButton.styleFrom(
                    minimumSize: const Size(0, 32), padding: const EdgeInsets.symmetric(horizontal: 8)),
                child: _busy
                    ? const SizedBox(
                        width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 1.6))
                    : const Text('拉取列表', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
        ),
        Flexible(
          child: _remote.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(Gap.l),
                    child: Text('还没有列表，点上面的「拉取列表」',
                        style: TextStyle(fontSize: 12, color: p.muted)),
                  ),
                )
              : ListView.builder(
                  shrinkWrap: true,
                  itemCount: _remote.length,
                  itemBuilder: (c, i) {
                    final m = _remote[i];
                    return ListTile(
                      dense: true,
                      title: Text(m.name, style: const TextStyle(fontSize: 14)),
                      subtitle: Text(m.id, style: TextStyle(fontSize: 11, color: p.muted)),
                      trailing: widget.currentId == m.id
                          ? Icon(Icons.check, size: 18, color: p.primary)
                          : null,
                      onTap: () => Navigator.pop(context, m.id),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

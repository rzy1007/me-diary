import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../app/notice.dart';
import '../app/theme.dart';
import '../data/ai.dart';
import '../data/media.dart';
import '../data/store.dart';
import '../util/fmt.dart';

class RawEditPage extends StatefulWidget {
  const RawEditPage({super.key, required this.entryId});

  final String entryId;

  @override
  State<RawEditPage> createState() => _RawEditPageState();
}

class _RawEditPageState extends State<RawEditPage> {
  final _controller = TextEditingController();
  Entry? _entry;
  List<Attachment> _atts = const [];
  bool _loading = true;
  bool _changed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final e = await Repo.i.entryById(widget.entryId);
    final atts = await Repo.i.attachmentsOfEntry(widget.entryId);
    if (!mounted) return;
    setState(() {
      _entry = e;
      _atts = atts;
      _controller.text = e == null ? '' : inlineToMarkers(e.rawText, atts);
      _loading = false;
    });
  }

  Future<void> _save({required bool reorganize}) async {
    final e = _entry;
    if (e == null) return;
    e.rawText = markersToInline(_controller.text, _atts);
    e.updatedAt = nowMs();
    if (e.aiArticle != null && e.aiArticle!.isNotEmpty) {
      e.aiState = 'stale';
    }
    await Repo.i.updateEntry(e);
    var noKey = false;
    if (reorganize) {
      final ok = await AiQueue.i.enqueue(e.id, force: true);
      noKey = !ok;
    }
    if (!mounted) return;
    context.pop();
    Notice.show(noKey ? '还没配置 API Key，已保存原文' : '已保存');
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    return Scaffold(
      appBar: AppBar(
        title: Text('原文', style: TextStyle(fontSize: 16, color: p.text)),
        actions: [
          TextButton(
            onPressed: _loading ? null : () => _save(reorganize: false),
            child: const Text('保存'),
          ),
          const SizedBox(width: Gap.s),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
          : Column(
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: Gap.l),
                    child: TextField(
                      controller: _controller,
                      maxLines: null,
                      expands: true,
                      textAlignVertical: TextAlignVertical.top,
                      onChanged: (_) => setState(() => _changed = true),
                      style: const TextStyle(fontSize: 17, height: 1.75),
                      decoration: const InputDecoration(
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        filled: false,
                      ),
                    ),
                  ),
                ),
                if (_changed)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(Gap.m),
                    color: p.surface,
                    child: Row(
                      children: [
                        Icon(Icons.info_outline, size: 14, color: p.pending),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text('修改后整理稿会过期',
                              style: TextStyle(fontSize: 12, color: p.pending)),
                        ),
                        FilledButton(
                          onPressed: () => _save(reorganize: true),
                          style: FilledButton.styleFrom(minimumSize: const Size(0, 38)),
                          child: const Text('保存并重新整理', style: TextStyle(fontSize: 13)),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}

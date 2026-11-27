import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../app/notice.dart';
import '../app/theme.dart';
import '../data/media.dart';
import '../data/store.dart';
import '../util/fmt.dart';

/// 编辑 AI 整理稿（原文不动）。保存后标记 ai_edited_by_user，
/// 之后重跑整理会先询问是否覆盖。
class ArticleEditPage extends StatefulWidget {
  const ArticleEditPage({super.key, required this.entryId});

  final String entryId;

  @override
  State<ArticleEditPage> createState() => _ArticleEditPageState();
}

class _ArticleEditPageState extends State<ArticleEditPage> {
  final _controller = TextEditingController();
  Entry? _entry;
  List<Attachment> _atts = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final e = await Repo.i.entryById(widget.entryId);
    final atts = await Repo.i.attachmentsOfEntry(widget.entryId);
    if (!mounted) return;
    final stored = e?.displayBody ?? '';
    setState(() {
      _entry = e;
      _atts = atts;
      _controller.text = inlineToMarkers(stored, atts);
      _loading = false;
    });
  }

  Future<void> _save() async {
    final e = _entry;
    if (e == null) return;
    final article = markersToInline(_controller.text, _atts).trim();
    if (article.isEmpty) {
      Notice.show('整理稿不能为空');
      return;
    }
    e.aiArticle = article;
    e.aiEditedByUser = 1;
    e.aiState = 'done';
    e.updatedAt = nowMs();
    await Repo.i.updateEntry(e);
    if (!mounted) return;
    context.pop();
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
        title: Text('编辑整理稿', style: TextStyle(fontSize: 16, color: p.text)),
        actions: [
          TextButton(
            onPressed: _loading ? null : _save,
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
                      autofocus: false,
                      style: const TextStyle(fontSize: 16, height: 1.75),
                      decoration: const InputDecoration(
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        filled: false,
                        contentPadding: EdgeInsets.symmetric(vertical: Gap.m),
                      ),
                    ),
                  ),
                ),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(Gap.l, Gap.m, Gap.l, Gap.m),
                  color: p.surface,
                  child: Text(
                    _atts.isEmpty
                        ? '可以用 Markdown：标题、列表、**加粗**'
                        : '可以用 Markdown；图片位置用 [图1] [图2] 这样的占位表示，保存后详情页会按位置显示图片。',
                    style: TextStyle(fontSize: 11, color: p.muted, height: 1.5),
                  ),
                ),
              ],
            ),
    );
  }
}

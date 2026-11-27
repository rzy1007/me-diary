import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../app/notice.dart';
import '../app/theme.dart';
import '../data/media.dart';
import '../data/store.dart';
import '../util/fmt.dart';
import '../widgets/common.dart';

/// 回收站：删除的记录留 30 天，到期自动清除。
class TrashPage extends StatefulWidget {
  const TrashPage({super.key});

  @override
  State<TrashPage> createState() => _TrashPageState();
}

class _TrashPageState extends State<TrashPage> {
  List<Entry> _items = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    dataVersion.addListener(_reload);
    _reload();
  }

  @override
  void dispose() {
    dataVersion.removeListener(_reload);
    super.dispose();
  }

  Future<void> _reload() async {
    final list = await Repo.i.trashedEntries();
    if (!mounted) return;
    setState(() {
      _items = list;
      _loading = false;
    });
  }

  int _daysLeft(Entry e) {
    final dead = e.deletedAt ?? nowMs();
    final left = 30 - (nowMs() - dead) ~/ 86400000;
    return left < 0 ? 0 : left;
  }

  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    return Scaffold(
      appBar: AppBar(
        title: Text('回收站', style: TextStyle(fontSize: 16, color: p.text)),
        actions: [
          if (_items.isNotEmpty)
            TextButton(
              onPressed: _purgeAll,
              child: Text('全部清除', style: TextStyle(fontSize: 13, color: p.danger)),
            ),
          const SizedBox(width: Gap.s),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
          : _items.isEmpty
              ? const EmptyView(text: '回收站是空的', icon: Icons.delete_outline)
              : ListView(
                  padding: const EdgeInsets.only(bottom: Gap.xl),
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(Gap.l, Gap.m, Gap.l, Gap.s),
                      child: Text('删除后保留 30 天，到期自动彻底清除。',
                          style: TextStyle(fontSize: 12, color: p.muted)),
                    ),
                    ..._items.map((e) => _row(e, p)),
                  ],
                ),
    );
  }

  Widget _row(Entry e, Palette p) {
    final created = DateTime.fromMillisecondsSinceEpoch(e.createdAt);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Gap.l, vertical: 4),
      child: PaperCard(
        padding: const EdgeInsets.all(Gap.m),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${monthDay(created)} ${weekdayOf(created)} ${clockOf(e.createdAt)}',
                    style: TextStyle(fontSize: 12, color: p.muted),
                  ),
                ),
                Text('剩 ${_daysLeft(e)} 天',
                    style: TextStyle(fontSize: 11, color: p.muted)),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              e.preview,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 14, height: 1.5, color: p.text),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                TextButton(
                  onPressed: () async {
                    await Repo.i.restoreEntry(e.id);
                    Notice.show('已恢复');
                  },
                  style: TextButton.styleFrom(
                      minimumSize: const Size(0, 32), padding: const EdgeInsets.only(right: 12)),
                  child: const Text('恢复', style: TextStyle(fontSize: 13)),
                ),
                TextButton(
                  onPressed: () async {
                    final ok = await showDialog<bool>(
                      context: context,
                      builder: (c) => AlertDialog(
                        title: const Text('彻底删除这条记录？'),
                        content: const Text('记录和它的图片都会被删掉，无法恢复。'),
                        actions: [
                          TextButton(
                              onPressed: () => Navigator.pop(c, false),
                              child: const Text('取消')),
                          TextButton(
                              onPressed: () => Navigator.pop(c, true),
                              child: const Text('删除',
                                  style: TextStyle(color: Color(0xFFA5453B)))),
                        ],
                      ),
                    );
                    if (ok != true) return;
                    final atts = await Repo.i.purgeEntry(e.id);
                    for (final a in atts) {
                      await MediaService.i.deleteFile(a);
                    }
                  },
                  style: TextButton.styleFrom(
                      minimumSize: const Size(0, 32), padding: EdgeInsets.zero),
                  child: Text('彻底删除',
                      style: TextStyle(fontSize: 13, color: p.danger)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _purgeAll() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('清空回收站？'),
        content: const Text('回收站里的记录和图片会被彻底删除，无法恢复。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('取消')),
          TextButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('清空', style: TextStyle(color: Color(0xFFA5453B)))),
        ],
      ),
    );
    if (ok != true) return;
    for (final e in _items) {
      final atts = await Repo.i.purgeEntry(e.id);
      for (final a in atts) {
        await MediaService.i.deleteFile(a);
      }
    }
    if (!mounted) return;
    context.pop();
  }
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../app/notice.dart';
import '../app/theme.dart';
import '../data/ai.dart';
import '../data/store.dart';
import '../util/fmt.dart';
import '../widgets/common.dart';

class TimelinePage extends StatefulWidget {
  const TimelinePage({super.key});

  @override
  State<TimelinePage> createState() => _TimelinePageState();
}

class _TimelinePageState extends State<TimelinePage> {
  bool _loading = true;
  List<Entry> _entries = const [];

  // 长按进入的多选态
  bool _selecting = false;
  final Set<String> _selected = <String>{};

  @override
  void initState() {
    super.initState();
    dataVersion.addListener(_reload);
    _reload();
    // 进了时间线就算看过了，首页那条「整理好了」清掉
    AiQueue.i.markAllRead();
  }

  @override
  void dispose() {
    dataVersion.removeListener(_reload);
    super.dispose();
  }

  Future<void> _reload() async {
    final list = await Repo.i.timeline();
    if (!mounted) return;
    setState(() {
      _entries = list;
      _loading = false;
      // 选中的记录可能已经不在了（被删掉/回收站里恢复等），顺手清掉
      final alive = list.map((e) => e.id).toSet();
      _selected.removeWhere((id) => !alive.contains(id));
      if (_selected.isEmpty && _selecting) _selecting = false;
    });
  }

  void _enterSelect(Entry e) {
    HapticFeedback.mediumImpact();
    setState(() {
      _selecting = true;
      _selected.add(e.id);
    });
  }

  void _exitSelect() {
    setState(() {
      _selecting = false;
      _selected.clear();
    });
  }

  void _toggle(Entry e) {
    setState(() {
      if (!_selected.remove(e.id)) _selected.add(e.id);
    });
  }

  bool get _allSelected => _entries.isNotEmpty && _selected.length == _entries.length;

  void _toggleAll() {
    setState(() {
      if (_allSelected) {
        _selected.clear();
      } else {
        _selected
          ..clear()
          ..addAll(_entries.map((e) => e.id));
      }
    });
  }

  Future<void> _deleteSelected() async {
    final ids = _selected.toList();
    if (ids.isEmpty) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('删除 ${ids.length} 条记录？'),
        content: const Text('会移入回收站，30 天后彻底清除。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('取消')),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text('删除', style: TextStyle(color: paletteOf(context).danger)),
          ),
        ],
      ),
    );
    if (ok != true) return;
    for (final id in ids) {
      await Repo.i.softDeleteEntry(id);
    }
    if (!mounted) return;
    _exitSelect();
    Notice.undo('已删除 ${ids.length} 条', onUndo: () async {
      for (final id in ids) {
        await Repo.i.restoreEntry(id);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    final groups = <String, List<Entry>>{};
    for (final e in _entries) {
      groups.putIfAbsent(e.localDate, () => []).add(e);
    }

    return PopScope(
      // 多选态下按返回先退出多选，而不是直接退到首页
      canPop: !_selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _selecting) _exitSelect();
      },
      child: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _selecting ? _selectBar(p) : _normalBar(p),
            Expanded(
              child: _loading
                  ? const Center(
                      child: SizedBox(
                          width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)))
                  : _entries.isEmpty
                      ? const EmptyView(text: '还没有记录，回首页记一笔')
                      : ListView.builder(
                          padding: const EdgeInsets.only(bottom: Gap.xl),
                          itemCount: groups.length,
                          itemBuilder: (context, index) {
                            final key = groups.keys.elementAt(index);
                            final items = groups[key]!;
                            final date = parseDateKey(key);
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(Gap.l, Gap.l, Gap.l, Gap.s),
                                  child: Row(
                                    children: [
                                      Text(
                                        '${monthDay(date)} ${weekdayOf(date)}',
                                        style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                            color: p.muted),
                                      ),
                                      const SizedBox(width: 8),
                                      Text('· ${items.length} 条',
                                          style: TextStyle(fontSize: 12, color: p.muted)),
                                    ],
                                  ),
                                ),
                                ...items.map((e) => _EntryCard(
                                      entry: e,
                                      selecting: _selecting,
                                      selected: _selected.contains(e.id),
                                      onTap: () {
                                        if (_selecting) {
                                          _toggle(e);
                                        } else {
                                          context.push('/entry/${e.id}');
                                        }
                                      },
                                      onLongPress: () {
                                        if (_selecting) {
                                          _toggle(e);
                                        } else {
                                          _enterSelect(e);
                                        }
                                      },
                                    )),
                              ],
                            );
                          },
                        ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _normalBar(Palette p) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(Gap.s, Gap.s, Gap.l, Gap.s),
      child: Row(
        children: [
          Builder(
            builder: (ctx) => IconButton(
              onPressed: () => Scaffold.of(ctx).openDrawer(),
              icon: const Icon(Icons.menu, size: 22),
              color: p.text,
            ),
          ),
          const Expanded(
            child: Text('时间线', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
          ),
          IconButton(
            onPressed: () => context.push('/search'),
            icon: const Icon(Icons.search, size: 22),
            color: p.text,
          ),
        ],
      ),
    );
  }

  Widget _selectBar(Palette p) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(Gap.xs, Gap.s, Gap.s, Gap.s),
      child: Row(
        children: [
          IconButton(
            onPressed: _exitSelect,
            icon: const Icon(Icons.close, size: 22),
            color: p.text,
            tooltip: '退出多选',
          ),
          Text(
            _selected.isEmpty ? '选择记录' : '已选 ${_selected.length} 条',
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
          const Spacer(),
          TextButton(
            onPressed: _toggleAll,
            child: Text(_allSelected ? '取消全选' : '全选', style: const TextStyle(fontSize: 13)),
          ),
          IconButton(
            onPressed: _selected.isEmpty ? null : _deleteSelected,
            icon: const Icon(Icons.delete_outline, size: 22),
            color: _selected.isEmpty ? p.line : p.danger,
            tooltip: '删除所选',
          ),
        ],
      ),
    );
  }
}

class _EntryCard extends StatelessWidget {
  const _EntryCard({
    required this.entry,
    required this.selecting,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
  });

  final Entry entry;
  final bool selecting;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: entry.keywords.isEmpty
                  ? Text(
                      entry.organized ? '未命名' : '未整理',
                      style: TextStyle(fontSize: 12, color: p.muted),
                    )
                  : KeywordChips(keywords: entry.keywords, dense: true),
            ),
            Text(clockOf(entry.createdAt), style: TextStyle(fontSize: 12, color: p.muted)),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          entry.preview,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 15, height: 1.5, color: p.text),
        ),
        if (entry.imgCount > 0 || entry.scheduleCount > 0) ...[
          const SizedBox(height: 6),
          Text(
            [
              if (entry.imgCount > 0) '${entry.imgCount} 图',
              if (entry.scheduleCount > 0) '${entry.scheduleCount} 日程',
            ].join(' · '),
            style: TextStyle(fontSize: 11, color: p.muted),
          ),
        ],
      ],
    );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Gap.l, vertical: 4),
      child: PaperCard(
        onTap: onTap,
        onLongPress: onLongPress,
        selected: selecting && selected,
        padding: const EdgeInsets.all(Gap.m),
        child: selecting
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Icon(
                      selected ? Icons.check_circle : Icons.radio_button_unchecked,
                      size: 22,
                      color: selected ? p.primary : p.line,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: content),
                ],
              )
            : content,
      ),
    );
  }
}

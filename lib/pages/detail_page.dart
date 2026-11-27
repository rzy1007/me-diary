import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../app/notice.dart';
import '../app/theme.dart';
import '../data/ai.dart';
import '../data/store.dart';
import '../util/fmt.dart';
import '../widgets/common.dart';
import '../widgets/rich_body.dart';

class DetailPage extends StatefulWidget {
  const DetailPage({super.key, required this.entryId});

  final String entryId;

  @override
  State<DetailPage> createState() => _DetailPageState();
}

class _DetailPageState extends State<DetailPage> {
  bool _loading = true;
  Entry? _entry;
  List<Schedule> _schedules = const [];
  Map<String, Attachment> _atts = const {};

  @override
  void initState() {
    super.initState();
    dataVersion.addListener(_reload);
    _reload();
    // 打开某条记录也算看过了
    AiQueue.i.markAllRead();
  }

  @override
  void dispose() {
    dataVersion.removeListener(_reload);
    super.dispose();
  }

  Future<void> _reload() async {
    final e = await Repo.i.entryById(widget.entryId);
    final s = await Repo.i.schedulesOfEntry(widget.entryId);
    final a = await Repo.i.attachmentMap(widget.entryId);
    if (!mounted) return;
    setState(() {
      _entry = e;
      _schedules = s;
      _atts = a;
      _loading = false;
    });
  }

  Future<void> _reorganize(Entry e) async {
    final cfg = await AiConfig.load();
    if (!mounted) return;
    if (!cfg.ready) {
      Notice.show('还没配置 API Key',
          actionLabel: '去设置', onAction: () => context.push('/settings/ai'));
      return;
    }
    if (e.aiEditedByUser == 1 && e.organized) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('整理稿你改过'),
          content: const Text('重新整理会覆盖你修改过的整理稿，原文不受影响。'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('算了')),
            TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('覆盖')),
          ],
        ),
      );
      if (ok != true) return;
    }
    await AiQueue.i.enqueue(e.id, force: true);
  }

  Future<void> _delete(Entry e) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('删除这条记录？'),
        content: const Text('会移入回收站，30 天后彻底清除。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('取消')),
          TextButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('删除', style: TextStyle(color: Color(0xFFA5453B)))),
        ],
      ),
    );
    if (ok != true) return;
    await Repo.i.softDeleteEntry(e.id);
    if (!mounted) return;
    // 删完只退回上一页（时间线/首页），不要跳回首页
    final router = GoRouter.of(context);
    if (router.canPop()) {
      router.pop();
    } else {
      router.go('/');
    }
    Notice.undo('已移入回收站', onUndo: () => Repo.i.restoreEntry(e.id));
  }

  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator(strokeWidth: 2)));
    }
    final e = _entry;
    if (e == null) {
      return Scaffold(appBar: AppBar(), body: const EmptyView(text: '记录不存在或已删除'));
    }
    final created = DateTime.fromMillisecondsSinceEpoch(e.createdAt);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          '${monthDay(created)} ${weekdayOf(created)} ${clockOf(e.createdAt)}',
          style: TextStyle(fontSize: 14, color: p.muted, fontWeight: FontWeight.w400),
        ),
        actions: [
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_horiz, size: 22),
            onSelected: (v) {
              if (v == 'edit_article') {
                context.push('/entry/${e.id}/article');
              } else if (v == 'delete') {
                _delete(e);
              }
            },
            itemBuilder: (c) => const [
              PopupMenuItem(value: 'edit_article', child: Text('编辑整理稿')),
              PopupMenuItem(value: 'delete', child: Text('删除记录')),
            ],
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: Gap.xl),
        children: [
          if (e.keywords.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(Gap.l, Gap.s, Gap.l, Gap.s),
              child: KeywordChips(keywords: e.keywords),
            ),
          if ((e.aiSummary ?? '').isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(Gap.l, 0, Gap.l, Gap.m),
              child: Text(
                e.aiSummary!,
                style: TextStyle(fontSize: 15, height: 1.6, color: p.muted),
              ),
            ),
          if (e.questions.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(Gap.l, 0, Gap.l, Gap.m),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final q in e.questions)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: Text(
                        '· $q',
                        style: TextStyle(fontSize: 12, color: p.muted, height: 1.5),
                      ),
                    ),
                ],
              ),
            ),
          if (e.aiState == 'queued' || e.aiState == 'running')
            Padding(
              padding: const EdgeInsets.fromLTRB(Gap.l, 0, Gap.l, Gap.m),
              child: Row(
                children: [
                  SizedBox(
                    width: 12,
                    height: 12,
                    child: CircularProgressIndicator(strokeWidth: 1.4, color: p.muted),
                  ),
                  const SizedBox(width: 8),
                  Text('正在整理…', style: TextStyle(fontSize: 12, color: p.muted)),
                ],
              ),
            ),
          if (e.aiState == 'stale' || e.aiState == 'failed')
            Padding(
              padding: const EdgeInsets.fromLTRB(Gap.l, 0, Gap.l, Gap.m),
              child: Row(
                children: [
                  Icon(Icons.info_outline, size: 14, color: p.pending),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      e.aiState == 'stale' ? '原文已修改，整理稿已过期' : '整理失败，可点下方重试',
                      style: TextStyle(fontSize: 12, color: p.pending),
                    ),
                  ),
                ],
              ),
            ),
          if (e.aiState == 'none' && !e.organized)
            Padding(
              padding: const EdgeInsets.fromLTRB(Gap.l, 0, Gap.l, Gap.m),
              child: Text(
                '这条还没整理。配置 API Key 后点「重新整理」，或在设置里配置后自动整理。',
                style: TextStyle(fontSize: 12, color: p.muted, height: 1.5),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(Gap.l, Gap.s, Gap.l, Gap.l),
            child: RichBody(
              text: e.displayBody,
              attachments: _atts,
              onTapImage: (a, ordered) => showImageViewer(context, ordered, a),
            ),
          ),
          SectionHeader(
            title: '日程',
            count: _schedules.length,
            actionLabel: '添加',
            onAction: () => context.push('/schedule/new?entryId=${e.id}'),
          ),
          if (_schedules.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(Gap.l, 0, Gap.l, 0),
              child: Text('还没有日程，点「添加」记一件要做的。',
                  style: TextStyle(fontSize: 12, color: p.muted)),
            )
          else
            ..._schedules.map((s) => ScheduleRow(
                  schedule: s,
                  showActions: s.isPending,
                  onConfirm: () => Repo.i.confirmSchedule(s.id),
                  onIgnore: () => Repo.i.ignoreSchedule(s.id),
                  onToggleDone: s.isPending ? null : () => Repo.i.toggleDone(s),
                  onTap: () => context.push('/schedule/${s.id}'),
                )),
          Padding(
            padding: const EdgeInsets.fromLTRB(Gap.l, Gap.xl, Gap.l, 0),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => context.push('/entry/${e.id}/raw'),
                    icon: const Icon(Icons.description_outlined, size: 16),
                    label: const Text('查看原文'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: p.text,
                      side: BorderSide(color: p.line),
                      minimumSize: const Size(0, 44),
                    ),
                  ),
                ),
                const SizedBox(width: Gap.m),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () => _reorganize(e),
                    icon: const Icon(Icons.auto_awesome, size: 16),
                    label: Text(e.organized ? '重新整理' : '整理这条'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

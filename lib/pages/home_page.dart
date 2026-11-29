import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../app/theme.dart';
import '../data/ai.dart';
import '../data/store.dart';
import '../data/timetable.dart';
import '../data/weather.dart';
import '../util/fmt.dart';
import '../widgets/common.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  bool _loading = true;
  bool _showDone = false;

  List<Schedule> _today = const [];
  List<Schedule> _upcoming = const [];
  List<Schedule> _later = const [];
  List<Schedule> _pending = const [];
  List<Schedule> _dateless = const [];
  List<Schedule> _done = const [];
  List<AgendaDay> _agenda = const [];
  bool _showLater = false;

  @override
  void initState() {
    super.initState();
    dataVersion.addListener(_reload);
    _reload();
    // 天气：缓存立刻显示，过期才联网（30 分钟）
    WeatherService.i.refresh();
  }

  @override
  void dispose() {
    dataVersion.removeListener(_reload);
    super.dispose();
  }

  Future<void> _reload() async {
    final t = todayKey();
    final r = Repo.i;
    // 先清掉过期的同步课表/考试日程（自建日程不动）
    try {
      await TimetableStore.i.purgeExpiredDerived(DateTime.now());
    } catch (_) {}
    final today = await r.schedulesOn(t);
    final upcoming = await r.upcoming(3);
    final later = await r.beyond(3);
    final pending = await r.pending();
    final dateless = await r.dateless();
    final done = await r.doneToday(t);
    List<AgendaDay> agenda = const [];
    try {
      agenda = await TimetableStore.i.buildAgenda(days: 7);
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _today = today;
      _upcoming = upcoming;
      _later = later;
      _pending = pending;
      _dateless = dateless;
      _done = done;
      _agenda = agenda;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    final now = DateTime.now();
    return SafeArea(
      bottom: false,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Gap.s, Gap.s, Gap.l, 0),
            child: Row(
              children: [
                Builder(
                  builder: (ctx) => IconButton(
                    onPressed: () => Scaffold.of(ctx).openDrawer(),
                    icon: const Icon(Icons.menu, size: 22),
                    color: p.text,
                  ),
                ),
                Expanded(
                  child: Row(
                    children: [
                      Text(
                        '${monthDay(now)} ${weekdayOf(now)}',
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                      ),
                      ValueListenableBuilder<int>(
                        valueListenable: AiQueue.i.busy,
                        builder: (c, n, _) => n <= 0
                            ? const SizedBox.shrink()
                            : Padding(
                                padding: const EdgeInsets.only(left: 8),
                                child: Row(
                                  children: [
                                    SizedBox(
                                      width: 10,
                                      height: 10,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 1.4, color: p.muted),
                                    ),
                                    const SizedBox(width: 4),
                                    Text('整理中',
                                        style: TextStyle(fontSize: 11, color: p.muted)),
                                  ],
                                ),
                              ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(right: Gap.xs),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => context.push('/settings/weather'),
                    child: SizedBox(
                      width: 32,
                      height: 40,
                      child: Center(child: WeatherBadge(size: 21, color: p.muted)),
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => context.push('/search'),
                  icon: const Icon(Icons.search, size: 22),
                  color: p.text,
                ),
              ],
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)))
                : ListView(
                    padding: const EdgeInsets.only(bottom: Gap.l),
                    children: [
                      ValueListenableBuilder<int>(
                        valueListenable: AiQueue.i.unread,
                        builder: (c, n, _) =>
                            n <= 0 ? const SizedBox.shrink() : _noticeBanner(p, n),
                      ),
                      _buildToday(p),
                      _buildTimetableAgenda(p),
                      _buildUpcoming(p),
                      _buildLater(p),
                      _buildPending(p),
                      _buildDateless(p),
                    ],
                  ),
          ),
          _RecordBar(onTap: () => context.push('/editor')),
        ],
      ),
    );
  }

  Widget _noticeBanner(Palette p, int n) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(Gap.l, Gap.m, Gap.l, 0),
      child: Material(
        color: p.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(Radii.card),
        child: InkWell(
          borderRadius: BorderRadius.circular(Radii.card),
          onTap: () {
            AiQueue.i.markAllRead();
            context.go('/timeline');
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Gap.m, 10, Gap.s, 10),
            child: Row(
              children: [
                Icon(Icons.auto_awesome, size: 15, color: p.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '$n 条记录整理好了',
                    style: TextStyle(fontSize: 13, color: p.primary, height: 1.3),
                  ),
                ),
                Text('去看看', style: TextStyle(fontSize: 12, color: p.primary)),
                Icon(Icons.chevron_right, size: 16, color: p.primary),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  iconSize: 16,
                  onPressed: () => AiQueue.i.markAllRead(),
                  icon: Icon(Icons.close, size: 16, color: p.primary),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildToday(Palette p) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader(title: '今天'),
        if (_today.isEmpty && _done.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: Gap.l),
            child: Text('今天还没有安排。', style: TextStyle(fontSize: 13, color: Color(0xFF6B675E))),
          ),
        ..._today.map((s) => ScheduleRow(
              schedule: s,
              onToggleDone: () => Repo.i.toggleDone(s),
              onTap: () => _openSchedule(s),
            )),
        if (_done.isNotEmpty) ...[
          InkWell(
            onTap: () => setState(() => _showDone = !_showDone),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(Gap.l, 8, Gap.l, 8),
              child: Row(
                children: [
                  Icon(_showDone ? Icons.expand_less : Icons.expand_more, size: 16, color: p.muted),
                  const SizedBox(width: 4),
                  Text('已完成 ${_done.length} 项', style: TextStyle(fontSize: 13, color: p.muted)),
                ],
              ),
            ),
          ),
          if (_showDone)
            ..._done.map((s) => ScheduleRow(
                  schedule: s,
                  onToggleDone: () => Repo.i.toggleDone(s),
                  onTap: () => _openSchedule(s),
                )),
        ],
      ],
    );
  }

  /// 课表与考试（来自教务系统同步）→ 直接展示在首页，按天分组。
  Widget _buildTimetableAgenda(Palette p) {
    if (_agenda.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(
          title: '课表 · 考试',
          count: _agenda.fold<int>(0, (n, d) => n + d.entries.length),
          actionLabel: '课表',
          onAction: () => context.go('/timetable'),
        ),
        for (final day in _agenda)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(Gap.l, 6, Gap.l, 2),
                child: Text(
                  [
                    if (day.week > 0) '第${day.week}周',
                    relativeDay(dateKey(day.date)),
                    weekdayOf(day.date),
                  ].join(' · '),
                  style: TextStyle(fontSize: 12, color: p.muted),
                ),
              ),
              for (final e in day.entries) _agendaRow(e, p),
            ],
          ),
      ],
    );
  }

  Widget _agendaRow(AgendaEntry e, Palette p) {
    final color = switch (e.kind) {
      'course' => p.primary,
      'exam' => p.danger,
      _ => p.pending,
    };
    final time = e.startMin != null ? minutesToHm(e.startMin) : '—';
    return Padding(
      padding: const EdgeInsets.fromLTRB(Gap.l, 5, Gap.m, 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: 46,
            child: Text(time,
                style: TextStyle(
                    fontSize: 13,
                    color: time == '—' ? p.muted : p.text,
                    fontWeight: FontWeight.w500)),
          ),
          Container(
            width: 7,
            height: 7,
            margin: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(e.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 15, color: p.text)),
                if (e.sub.isNotEmpty)
                  Text(e.sub,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: p.muted)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildUpcoming(Palette p) {
    if (_upcoming.isEmpty) return const SizedBox.shrink();
    final groups = <String, List<Schedule>>{};
    for (final s in _upcoming) {
      groups.putIfAbsent(s.localDate!, () => []).add(s);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader(title: '未来三天'),
        ...groups.entries.expand((e) => [
              Padding(
                padding: const EdgeInsets.fromLTRB(Gap.l, 6, Gap.l, 2),
                child: Text(
                  '${relativeDay(e.key)} · ${monthDay(parseDateKey(e.key))}',
                  style: TextStyle(fontSize: 12, color: p.muted),
                ),
              ),
              ...e.value.map((s) => ScheduleRow(
                    schedule: s,
                    onToggleDone: () => Repo.i.toggleDone(s),
                    onTap: () => _openSchedule(s),
                  )),
            ]),
      ],
    );
  }

  /// 未来三天之后、已确认的日程。默认折叠，避免「确认完就消失」的困惑。
  Widget _buildLater(Palette p) {
    if (_later.isEmpty) return const SizedBox.shrink();
    final groups = <String, List<Schedule>>{};
    for (final s in _later) {
      groups.putIfAbsent(s.localDate!, () => []).add(s);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          onTap: () => setState(() => _showLater = !_showLater),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Gap.l, Gap.xl, Gap.l, Gap.s),
            child: Row(
              children: [
                Icon(_showLater ? Icons.expand_less : Icons.expand_more, size: 16, color: p.muted),
                const SizedBox(width: 4),
                Text(_later.length == 1 ? '更远还有 1 项' : '更远还有 ${_later.length} 项',
                    style: TextStyle(fontSize: 13, color: p.muted)),
              ],
            ),
          ),
        ),
        if (_showLater)
          ...groups.entries.expand((e) {
            final date = parseDateKey(e.key);
            final rel = relativeDay(e.key);
            final md = monthDay(date);
            return [
              Padding(
                padding: const EdgeInsets.fromLTRB(Gap.l, 6, Gap.l, 2),
                child: Text(
                  rel == md ? md : '$rel · $md',
                  style: TextStyle(fontSize: 12, color: p.muted),
                ),
              ),
              ...e.value.map((s) => ScheduleRow(
                    schedule: s,
                    onToggleDone: () => Repo.i.toggleDone(s),
                    onTap: () => _openSchedule(s),
                  )),
            ];
          }),
      ],
    );
  }

  Widget _buildPending(Palette p) {
    if (_pending.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(
          title: '待确认',
          count: _pending.length,
          actionLabel: '全部',
          onAction: () => context.push('/inbox'),
          accent: p.pending,
        ),
        ..._pending.take(4).map((s) => ScheduleRow(
              schedule: s,
              showActions: true,
              onConfirm: () => Repo.i.confirmSchedule(s.id),
              onIgnore: () => Repo.i.ignoreSchedule(s.id),
              onTap: () => _openSchedule(s),
            )),
        if (_pending.length > 4)
          Padding(
            padding: const EdgeInsets.fromLTRB(Gap.l, 4, Gap.l, 0),
            child: Text('还有 ${_pending.length - 4} 条…',
                style: TextStyle(fontSize: 12, color: p.muted)),
          ),
      ],
    );
  }

  Widget _buildDateless(Palette p) {
    if (_dateless.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(
          title: '无日期',
          count: _dateless.length,
          accent: p.muted,
        ),
        ..._dateless.map((s) => ScheduleRow(
              schedule: s,
              showActions: s.isPending,
              onConfirm: () => Repo.i.confirmSchedule(s.id),
              onIgnore: () => Repo.i.ignoreSchedule(s.id),
              onTap: () => _openSchedule(s),
            )),
      ],
    );
  }

  /// 点日程 = 打开这条日程本身（能改时间、能删）。要看它的来源记录，
  /// 编辑页里有「来自哪条记录」的入口。
  void _openSchedule(Schedule s) {
    context.push('/schedule/${s.id}');
  }
}

class _RecordBar extends StatelessWidget {
  const _RecordBar({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(Gap.l, Gap.s, Gap.l, Gap.m),
      child: Material(
        color: p.primary,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 15),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.edit_outlined,
                    size: 18,
                    color: Theme.of(context).brightness == Brightness.dark
                        ? const Color(0xFF12261A)
                        : Colors.white),
                const SizedBox(width: 8),
                Text(
                  '记一笔',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: Theme.of(context).brightness == Brightness.dark
                        ? const Color(0xFF12261A)
                        : Colors.white,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

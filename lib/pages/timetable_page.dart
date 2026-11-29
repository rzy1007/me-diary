import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../app/notice.dart';
import '../app/theme.dart';
import '../data/store.dart';
import '../data/timetable.dart';
import '../util/fmt.dart';
import '../util/ulid.dart';
import '../widgets/common.dart';

/// 课表功能页：教务系统课表 / 考试安排 / 由两者推导的日程。
/// 数据来自「教务系统」同步（右上角按钮），全部保存在本机。
class TimetablePage extends StatefulWidget {
  const TimetablePage({super.key});

  @override
  State<TimetablePage> createState() => _TimetablePageState();
}

class _TimetablePageState extends State<TimetablePage>
    with SingleTickerProviderStateMixin {
  late final TabController _tab = TabController(length: 2, vsync: this);

  bool _loading = true;
  TimetableData? _data;
  List<ExamItem> _exams = const [];
  String _examBatch = ''; // 考试批次筛选：'' = 全部
  DateTime? _start;
  Set<String> _imported = const {};
  int _week = 0;
  final ScrollController _chipCtrl = ScrollController();
  double _dragDx = 0;

  // 周次 chip 固定宽度，便于把选中周滚动到可见范围
  static const _chipW = 64.0;
  static const _chipPitch = _chipW + Gap.s;

  // 课表配色：浅色模式用深一点的色作前景；深色模式用明亮色作前景，
  // 保证两种模式下文字都清晰可读。按课程名哈希稳定取色。
  static const _courseLight = [
    Color(0xFF3F6B54), // 墨绿
    Color(0xFF9A6B2F), // 赭金
    Color(0xFF3E6389), // 藏蓝
    Color(0xFF8A4A72), // 梅紫
    Color(0xFFA05240), // 砖红
    Color(0xFF4A7B7B), // 青灰
    Color(0xFF6B5FA0), // 靛蓝
    Color(0xFF7B7A3A), // 橄榄
  ];

  // 深色模式：同色相但提亮很多，保证在深底上可见。
  static const _courseDark = [
    Color(0xFF7FD1A2), // 墨绿
    Color(0xFFE7C079), // 赭金
    Color(0xFF8FB6E4), // 藏蓝
    Color(0xFFDE9BC2), // 梅紫
    Color(0xFFEBA593), // 砖红
    Color(0xFF8FD6D6), // 青灰
    Color(0xFFB7AEF0), // 靛蓝
    Color(0xFFD6D48A), // 橄榄
  ];

  int _courseIndex(String name) {
    var h = 0;
    for (final c in name.codeUnits) {
      h = (h * 31 + c) & 0x7fffffff;
    }
    return h % _courseLight.length;
  }

  /// 教室拆行：「致知楼B402」→『致知楼』+『B402』，
  /// 「专业实验室316-A」→『专业实验室』+『316-A』，去掉「（电子技术）」这类括注。
  static List<String> _roomLines(String room) {
    final s = room.replaceAll(RegExp(r'[（(][^）)]*[）)]'), '').trim();
    if (s.isEmpty) return const [];
    final m = RegExp(r'^([^\dA-Za-z]+)(.+)$').firstMatch(s);
    if (m != null && m.group(1)!.runes.length >= 2) {
      return [m.group(1)!, m.group(2)!];
    }
    return [s];
  }

  /// 课程格里的一行小字：宽度不够时整体等比缩小，
  /// 保证「楼名 + 门牌 + 老师」都能完整露出来，不被省略号吃掉。
  Widget _gridLine(String text, Color color) {
    return Padding(
      padding: const EdgeInsets.only(top: 1),
      child: FittedBox(
        alignment: Alignment.centerLeft,
        fit: BoxFit.scaleDown,
        child: Text(
          text,
          maxLines: 1,
          style: TextStyle(fontSize: 9, height: 1.15, color: color),
        ),
      ),
    );
  }

  /// 前景色（文字/色条），随亮暗模式切换。
  Color _courseColor(String name, Brightness b) {
    final i = _courseIndex(name);
    return b == Brightness.dark ? _courseDark[i] : _courseLight[i];
  }

  @override
  void initState() {
    super.initState();
    dataVersion.addListener(_reload);
    _reload();
  }

  @override
  void dispose() {
    dataVersion.removeListener(_reload);
    _tab.dispose();
    _chipCtrl.dispose();
    super.dispose();
  }

  /// 周次列表的周末端：至少覆盖课表数据的最大周，也要覆盖「今天所在周」
  /// （学期末今天可能已超过数据最大周，这时仍要能点/显示到今天那一周）。
  int get _maxWeek {
    final dataMax = _data?.maxWeek ?? 1;
    final cur = TimetableStore.i.weekOf(DateTime.now(), _start);
    return cur > dataMax ? cur : dataMax;
  }

  /// 周次排列：当前周排最前，往后顺延到最后一周，再补上前面几周
  List<int> _weekOrder() {
    final maxW = _maxWeek;
    final cur = TimetableStore.i.weekOf(DateTime.now(), _start);
    final out = <int>[];
    if (cur >= 1 && cur <= maxW) {
      for (var w = cur; w <= maxW; w++) {
        out.add(w);
      }
      for (var w = 1; w < cur; w++) {
        out.add(w);
      }
    } else {
      for (var w = 1; w <= maxW; w++) {
        out.add(w);
      }
    }
    return out;
  }

  /// 切到第 w 周，并把周次 chip 滚到可见范围
  void _goWeek(int w) {
    if (w < 1 || w > _maxWeek || w == _week) return;
    setState(() => _week = w);
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollChipIntoView(w));
  }

  void _scrollChipIntoView(int w) {
    if (!_chipCtrl.hasClients) return;
    final i = _weekOrder().indexOf(w);
    if (i < 0) return;
    final pos = _chipCtrl.position;
    final target = (i * _chipPitch + _chipW / 2 - pos.viewportDimension / 2)
        .clamp(0.0, pos.maxScrollExtent);
    _chipCtrl.animateTo(target,
        duration: const Duration(milliseconds: 220), curve: Curves.easeOut);
  }

  /// 第 w 周的日期范围（M/d–M/d），没有学期起点时为空
  String _weekRange(int w) {
    final s = _start;
    if (s == null) return '';
    final a = DateTime(s.year, s.month, s.day).add(Duration(days: (w - 1) * 7));
    final b = a.add(const Duration(days: 6));
    return '${a.month}/${a.day}–${b.month}/${b.day}';
  }

  Future<void> _reload() async {
    final data = await TimetableStore.i.loadSchedule();
    final exams = await TimetableStore.i.loadExams();
    final imported = await TimetableStore.i.importedExams();

    // 学期起点：优先手动值，但若手动值算出的周次明显不合理（设错了），
    // 就回退到按学期标签自动推算，避免"一次设错永远错"。
    // 注意：这里不做 maxWeek 夹取——原版 calculateWeekForDate 就是纯按天数算，
    // 学期末今天可能超过课表数据的最大周，仍应如实显示。
    var start = await TimetableStore.i.effectiveStart(data, DateTime.now());
    if (data != null && data.items.isNotEmpty) {
      final cwManual = await TimetableStore.i.semesterStartManual() &&
              start != null
          ? TimetableStore.i.weekOf(DateTime.now(), start)
          : -1;
      // 只有手动值把「今天」算成 0 周（早于学期开始）或离谱地大（>30 周）才判无效
      if (start == null ||
          (cwManual >= 0 && (cwManual < 1 || cwManual > 60))) {
        final tl = await TimetableStore.i.examTermLabel();
        start = TimetableStore.i.guessSemesterStart(data, DateTime.now(),
            termLabel: tl);
      }
    }

    // 每次重查都按今天重新落到当前周（纯天数除，不夹取）
    int curWeek = 0;
    if (data != null) {
      final cw = TimetableStore.i.weekOf(DateTime.now(), start);
      curWeek = cw >= 1 ? cw : 1;
    }

    if (!mounted) return;
    setState(() {
      _data = data;
      _exams = exams;
      _start = start;
      _imported = imported;
      _loading = false;
      _week = curWeek;
    });
    // 定位到当前周后，把周次 chip 滚到可见处
    WidgetsBinding.instance
        .addPostFrameCallback((_) => _scrollChipIntoView(curWeek));
  }

  Future<void> _pickSemesterStart() async {
    final now = DateTime.now();
    final thisMonday = now.subtract(Duration(days: now.weekday - 1));
    final picked = await showDatePicker(
      context: context,
      initialDate: _start ?? thisMonday.subtract(const Duration(days: 56)),
      firstDate: DateTime(2015),
      lastDate: DateTime(2040),
      helpText: '选择本学期第一周的周一',
    );
    if (picked == null) return;
    await TimetableStore.i.setSemesterStartManual(picked);
    await _reload();
    Notice.show('学期开始日期已设置（可在「校准当前周」里恢复自动）');
  }

  Future<void> _openSync() async {
    final saved = await context.push<bool>('/timetable/sync');
    if (saved == true) {
      setState(() => _week = 0);
      await _reload();
    }
  }

  // ---------------------------------------------------------------- 课表

  Widget _buildScheduleTab() {
    final p = paletteOf(context);
    final brightness = Theme.of(context).brightness;
    final isDark = brightness == Brightness.dark;
    final data = _data;
    if (data == null || data.items.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const EmptyView(text: '还没有课表数据', icon: Icons.table_chart_outlined),
            FilledButton.icon(
              onPressed: _openSync,
              icon: const Icon(Icons.sync, size: 18),
              label: const Text('去教务系统同步'),
            ),
            const SizedBox(height: Gap.xl),
          ],
        ),
      );
    }
    final visible =
        data.items.where((c) => c.coversWeek(_week)).toList();
    // 固定显示 12 节（与「安科课表」/教务系统一致）；该周实际课程超出时再向下扩展，
    // 整块放在可滚动区域里，节次多或格子高时下滑即可看到后面的节次。
    const kBaseSections = kMaxSections;
    final usedMax = visible.fold<int>(
        kBaseSections, (mx, c) => c.endSection > mx ? c.endSection : mx);
    final rowMax = usedMax;
    // 每个节次行高放大一些，保证课程名、教室、老师都看得清
    const rowH = 72.0;

    // 周次顺序：当前周排最前，往后顺延到最后一周，再补上前面几周
    final curWeek = TimetableStore.i.weekOf(DateTime.now(), _start);
    final orderedWeeks = _weekOrder();
    final range = _weekRange(_week);

    return Column(
      children: [
        // 顶部：当前显示的周次 + 日期范围，右侧学期与更新时间
        Padding(
          padding: const EdgeInsets.fromLTRB(Gap.l, Gap.s, Gap.l, 0),
          child: Row(
            children: [
              Text('第$_week周',
                  style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: p.text)),
              if (range.isNotEmpty) ...[
                const SizedBox(width: 6),
                Text(range, style: TextStyle(fontSize: 12, color: p.muted)),
              ],
              const SizedBox(width: Gap.s),
              Expanded(
                child: Text(
                  '${data.semester} · 更新于 ${_fmtUpdated(data.updatedAt)}',
                  style: TextStyle(fontSize: 12, color: p.muted),
                  maxLines: 1,
                  textAlign: TextAlign.right,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
        SizedBox(
          height: 44,
          child: ListView.separated(
            controller: _chipCtrl,
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: Gap.l, vertical: Gap.s),
            itemCount: orderedWeeks.length,
            separatorBuilder: (_, _) => const SizedBox(width: Gap.s),
            itemBuilder: (context, i) {
              final w = orderedWeeks[i];
              final selected = w == _week;
              final isCur = w == curWeek;
              return GestureDetector(
                onTap: () => _goWeek(w),
                child: Container(
                  width: _chipW,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: selected
                        ? p.primary.withValues(alpha: 0.14)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(Radii.chip),
                    border: Border.all(
                      color: selected ? p.primary : p.line,
                      width: selected ? 1.1 : 0.7,
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('第$w周',
                          maxLines: 1,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: selected || isCur
                                ? FontWeight.w600
                                : FontWeight.w400,
                            color: selected
                                ? p.primary
                                : (isCur ? p.text : p.muted),
                          )),
                      // 真实当前周：下方小圆点作标记
                      Container(
                        width: 5,
                        height: 5,
                        margin: const EdgeInsets.only(top: 2),
                        decoration: BoxDecoration(
                          color: isCur ? p.pending : Colors.transparent,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        Expanded(
          child: GestureDetector(
            // 左右滑动切周（不再切到考试 tab）。同时用累计位移 + 速度判断，
            // 慢速拖动也能触发。
            onHorizontalDragUpdate: (d) => _dragDx += d.delta.dx,
            onHorizontalDragStart: (_) => _dragDx = 0,
            onHorizontalDragEnd: (d) {
              final v = d.primaryVelocity ?? 0;
              final dx = _dragDx;
              _dragDx = 0;
              // 速度够快，或累计横向位移够大 → 切周
              final goNext = v < -120 || dx < -32;
              final goPrev = v > 120 || dx > 32;
              if (goNext && !goPrev) {
                _goWeek(_week + 1);
              } else if (goPrev && !goNext) {
                _goWeek(_week - 1);
              }
            },
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(Gap.m, Gap.s, Gap.m, Gap.xl),
              child: LayoutBuilder(builder: (context, cons) {
              const timeColW = 34.0;
              return Column(
                children: [
                  SizedBox(
                    height: 24,
                    child: Row(
                      children: [
                        const SizedBox(width: timeColW),
                        for (var d = 1; d <= 7; d++)
                          Expanded(
                            child: Center(
                              child: Text(
                                weekdayNames[d - 1],
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: d == DateTime.now().weekday
                                      ? p.primary
                                      : p.muted,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  SizedBox(
                    height: rowMax * rowH,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                          width: timeColW,
                          child: Column(
                            children: [
                              for (var s = 1; s <= rowMax; s++)
                                Expanded(
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment
                                        .center,
                                    children: [
                                      Text('$s',
                                          style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w600,
                                              color: p.muted)),
                                      if (sectionStart(s).isNotEmpty)
                                        Text(
                                          sectionStart(s),
                                          style: TextStyle(
                                              fontSize: 8, color: p.muted),
                                        ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ),
                        for (var d = 1; d <= 7; d++)
                          Expanded(
                            child: Container(
                              decoration: BoxDecoration(
                                border: Border(
                                  left: BorderSide(color: p.line, width: 0.6),
                                ),
                              ),
                              child: Stack(
                                children: [
                                  Positioned.fill(
                                    child: Column(
                                      children: [
                                        for (var s = 1; s <= rowMax; s++)
                                          Expanded(
                                            child: Container(
                                              decoration: BoxDecoration(
                                                border: Border(
                                                  bottom: BorderSide(
                                                      color: p.line, width: 0.5),
                                                ),
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  for (final c in visible)
                                    if (c.day == d)
                                      Positioned(
                                        top: (c.startSection - 1) * rowH + 2,
                                        height:
                                            (c.endSection - c.startSection + 1) *
                                                    rowH -
                                                4,
                                        left: 2,
                                        right: 2,
                                        child: Material(
                                          color: Colors.transparent,
                                          child: InkWell(
                                            borderRadius:
                                                BorderRadius.circular(8),
                                            onTap: () => _showCourseSheet(c),
                                            child: Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 3,
                                                      vertical: 3),
                                              decoration: BoxDecoration(
                                                color: Color.alphaBlend(
                                                  _courseColor(c.name, brightness)
                                                      .withValues(alpha: isDark ? 0.22 : 0.13),
                                                  p.surface,
                                                ),
                                                borderRadius:
                                                    BorderRadius.circular(8),
                                                border: Border(
                                                  left: BorderSide(
                                                    color: _courseColor(c.name, brightness),
                                                    width: 2.5,
                                                  ),
                                                ),
                                              ),
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    c.name,
                                                    maxLines: 2,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      fontSize: 10.5,
                                                      height: 1.15,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: _courseColor(
                                                          c.name, brightness),
                                                    ),
                                                  ),
                                                  // 教室：格子窄（7 列塞进手机宽度），
                                                  // 去掉「（电子技术）」这类括注，并把
                                                  // 「致知楼B402」拆成两行，保证楼名和门牌
                                                  // 都完整露出来（FittedBox 兜底缩放）。
                                                  for (final line in _roomLines(c.room))
                                                    _gridLine(
                                                        line,
                                                        _courseColor(
                                                                c.name, brightness)
                                                            .withValues(
                                                                alpha: 0.9)),
                                                  // 老师
                                                  if (c.teacher.isNotEmpty)
                                                    _gridLine(
                                                        c.teacher,
                                                        _courseColor(
                                                                c.name, brightness)
                                                            .withValues(
                                                                alpha: 0.85)),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              );
            }),
            ),
          ),
        ),
      ],
    );
  }

  String _fmtUpdated(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    return '${d.month}/${d.day} ${clockOf(ms)}';
  }

  void _showCourseSheet(CourseItem c) {
    final p = paletteOf(context);
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(Gap.l),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(c.name,
                  style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      color: p.text)),
              const SizedBox(height: Gap.s),
              _sheetRow(ctx, '时间', '${weekdayNames[c.day - 1]} '
                  '第${c.startSection}-${c.endSection}节'
                  '${sectionStart(c.startSection).isEmpty ? '' : '（${sectionStart(c.startSection)}开始）'}'),
              if (c.teacher.isNotEmpty) _sheetRow(ctx, '教师', c.teacher),
              if (c.room.isNotEmpty) _sheetRow(ctx, '教室', c.room),
              _sheetRow(ctx, '周次',
                  c.weeksLabel.isNotEmpty ? c.weeksLabel : c.weeks),
              const SizedBox(height: Gap.s),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sheetRow(BuildContext ctx, String label, String value) {
    final p = paletteOf(ctx);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 40,
            child: Text(label,
                style: TextStyle(fontSize: 13, color: p.muted)),
          ),
          Expanded(
            child: Text(value,
                style: TextStyle(fontSize: 14, color: p.text)),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------- 考试

  Widget _buildExamTab() {
    final p = paletteOf(context);
    if (_exams.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const EmptyView(text: '还没有考试安排', icon: Icons.event_available_outlined),
            FilledButton.icon(
              onPressed: _openSync,
              icon: const Icon(Icons.sync, size: 18),
              label: const Text('去教务系统同步'),
            ),
            const SizedBox(height: Gap.xl),
          ],
        ),
      );
    }
    final now = DateTime.now();
    // 按批次（期中/期末…）分组：同步时会把所有批次一次性导入
    final batches = <String>[];
    for (final e in _exams) {
      if (e.batch.isNotEmpty && !batches.contains(e.batch)) batches.add(e.batch);
    }
    final sel = batches.contains(_examBatch) ? _examBatch : '';
    final shown =
        sel.isEmpty ? _exams : _exams.where((e) => e.batch == sel).toList();
    // 按考试日期排序，日期未知的排最后
    final sorted = [...shown]..sort((a, b) {
        final da = a.parsedDate;
        final db = b.parsedDate;
        if (da == null && db == null) return 0;
        if (da == null) return 1;
        if (db == null) return -1;
        return da.compareTo(db);
      });
    return ListView(
      padding: const EdgeInsets.only(bottom: Gap.xl),
      children: [
        SectionHeader(title: '考试安排', count: sorted.length),
        if (batches.length > 1)
          Padding(
            padding: const EdgeInsets.fromLTRB(Gap.l, 0, Gap.l, Gap.m),
            child: Wrap(
              spacing: Gap.s,
              runSpacing: Gap.s,
              children: [
                _batchChip(p, '', '全部', _exams.length, sel.isEmpty),
                for (final b in batches)
                  _batchChip(p, b, b,
                      _exams.where((e) => e.batch == b).length, sel == b),
              ],
            ),
          ),
        for (final e in sorted)
          Padding(
            padding:
                const EdgeInsets.fromLTRB(Gap.l, 0, Gap.l, Gap.m),
            child: PaperCard(
              padding: const EdgeInsets.all(Gap.m),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          e.name,
                          style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: p.text),
                        ),
                      ),
                      if (e.status.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 1),
                          decoration: BoxDecoration(
                            color: e.status.contains('缓') ||
                                    e.status.contains('缺')
                                ? p.danger.withValues(alpha: 0.12)
                                : p.primary.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(e.status,
                              style: TextStyle(
                                  fontSize: 11, color: p.text)),
                        ),
                    ],
                  ),
                  const SizedBox(height: Gap.s),
                  _examLine(p, Icons.event_outlined,
                      _examDateLabel(e)),
                  if (e.room.isNotEmpty || e.seat.isNotEmpty)
                    _examLine(p, Icons.place_outlined,
                        [if (e.room.isNotEmpty) e.room, if (e.seat.isNotEmpty) '座位 ${e.seat}'].join(' · ')),
                  if (e.time.isNotEmpty)
                    _examLine(p, Icons.schedule_outlined, e.time),
                  if (e.type.isNotEmpty ||
                      (e.batch.isNotEmpty && batches.length > 1 && sel.isEmpty))
                    _examLine(
                        p,
                        Icons.info_outline,
                        [
                          if (e.type.isNotEmpty) e.type,
                          if (e.batch.isNotEmpty &&
                              batches.length > 1 &&
                              sel.isEmpty)
                            e.batch,
                        ].join(' · ')),
                  if (e.note.isNotEmpty)
                    _examLine(p, Icons.notes_outlined, e.note),
                  const SizedBox(height: Gap.s),
                  _examAction(e, now),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _batchChip(
      Palette p, String value, String label, int count, bool active) {
    return GestureDetector(
      onTap: () {
        if (!active) setState(() => _examBatch = value);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: active ? p.primary.withValues(alpha: 0.14) : p.surface,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
              color: active ? p.primary.withValues(alpha: 0.45) : p.line),
        ),
        child: Text(
          count > 0 ? '$label $count' : label,
          style: TextStyle(
            fontSize: 12,
            color: active ? p.primary : p.muted,
            fontWeight: active ? FontWeight.w600 : FontWeight.normal,
          ),
        ),
      ),
    );
  }

  String _examDateLabel(ExamItem e) {
    final d = e.parsedDate;
    if (d == null) return e.date.isEmpty ? '时间待安排' : e.date;
    final prefix =
        e.date.isEmpty ? '' : '${relativeDay(dateKey(d))} · ';
    return '$prefix${dateKey(d)} ${weekdayOf(d)}';
  }

  Widget _examLine(Palette p, IconData icon, String text) {
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Row(
        children: [
          Icon(icon, size: 14, color: p.muted),
          const SizedBox(width: 6),
          Expanded(
            child: Text(text,
                style: TextStyle(fontSize: 13, color: p.text)),
          ),
        ],
      ),
    );
  }

  Widget _examAction(ExamItem e, DateTime now) {
    final p = paletteOf(context);
    final d = e.parsedDate;
    if (_imported.contains(e.importKey)) {
      return Text('已加入日程',
          style: TextStyle(fontSize: 12, color: p.muted));
    }
    if (d == null) {
      // 教务系统里还没排时间（「时间未安排」），卡片上方已显示「时间待安排」，
      // 这里不再重复一行。
      return const SizedBox.shrink();
    }
    final today = DateTime(now.year, now.month, now.day);
    if (d.isBefore(today)) {
      return Text('已结束', style: TextStyle(fontSize: 12, color: p.muted));
    }
    return Align(
      alignment: Alignment.centerRight,
      child: TextButton.icon(
        onPressed: () => _importExam(e),
        icon: const Icon(Icons.add_task, size: 16),
        label: const Text('加入日程'),
      ),
    );
  }

  Future<void> _importExam(ExamItem e) async {
    final d = e.parsedDate!;
    final detail = [
      if (e.time.isNotEmpty) '时间 ${e.time}',
      if (e.seat.isNotEmpty) '座位 ${e.seat}',
      if (e.type.isNotEmpty) e.type,
    ].join(' · ');
    await Repo.i.insertSchedule(Schedule(
      id: newId(),
      localDate: dateKey(d),
      startMin: e.startMin,
      title: '考试：${e.name}',
      location: e.room.isEmpty ? null : e.room,
      detail: detail.isEmpty ? null : detail,
      source: 'exam',
      confirmState: 'suggested',
      createdAt: nowMs(),
      updatedAt: nowMs(),
    ));
    await TimetableStore.i.markExamImported(e.importKey);
    await _reload();
    Notice.show('已加入待确认日程，在「待确认」里确认后进入首页日程');
  }

  // ---------------------------------------------------------------- 校准当前周

  Future<void> _calibrateWeek() async {
    final data = _data;
    if (data == null) return;
    final maxW = data.maxWeek;
    final nowWeek = TimetableStore.i.weekOf(DateTime.now(), _start);
    final isManual = await TimetableStore.i.semesterStartManual();
    if (!mounted) return;
    final picked = await showDialog<int>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('今天是第几周？'),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Gap.l, 0, Gap.l, Gap.s),
            child: Text(
                '选对当前周后，课表会按此校准学期起始日期，日期与周次即对齐。',
                style: TextStyle(
                    fontSize: 12, color: paletteOf(ctx).muted)),
          ),
          SizedBox(
            height: 320,
            width: 300,
            child: GridView.count(
              crossAxisCount: 4,
              childAspectRatio: 1.6,
              children: [
                for (var w = 1; w <= maxW; w++)
                  Padding(
                    padding: const EdgeInsets.all(3),
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        padding: EdgeInsets.zero,
                        backgroundColor: w == nowWeek
                            ? paletteOf(ctx).primary.withValues(alpha: 0.14)
                            : null,
                      ),
                      onPressed: () => Navigator.of(ctx).pop(w),
                      child: Text('第$w周',
                          style: const TextStyle(fontSize: 12)),
                    ),
                  ),
              ],
            ),
          ),
          if (isManual)
            Padding(
              padding: const EdgeInsets.fromLTRB(Gap.l, Gap.s, Gap.l, 0),
              child: TextButton.icon(
                onPressed: () => Navigator.of(ctx).pop(-1),
                icon: const Icon(Icons.auto_fix_high, size: 16),
                label: const Text('恢复自动推算（按学期标签）'),
              ),
            ),
        ],
      ),
    );
    if (picked == null) return;
    if (picked < 0) {
      await TimetableStore.i.clearSemesterStartManual();
      await _reload();
      Notice.show('已恢复自动推算');
      return;
    }
    await TimetableStore.i.setStartForWeek(DateTime.now(), picked);
    await _reload();
    Notice.show('已校准：今天是第$picked周');
  }

  // ---------------------------------------------------------------- 页面

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('课表'),
        actions: [
          IconButton(
            tooltip: '校准当前周',
            icon: const Icon(Icons.flag_outlined),
            onPressed: _calibrateWeek,
          ),
          IconButton(
            tooltip: '学期开始日期',
            icon: const Icon(Icons.date_range_outlined),
            onPressed: _pickSemesterStart,
          ),
          IconButton(
            tooltip: '教务系统同步',
            icon: const Icon(Icons.sync),
            onPressed: _openSync,
          ),
        ],
        bottom: TabBar(
          controller: _tab,
          tabs: const [
            Tab(text: '课表'),
            Tab(text: '考试'),
          ],
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
          : TabBarView(
              controller: _tab,
              // 关闭整页左右滑动切 tab，改由课表区滑动切周
              physics: const NeverScrollableScrollPhysics(),
              children: [
                _buildScheduleTab(),
                _buildExamTab(),
              ],
            ),
    );
  }
}

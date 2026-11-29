import 'dart:convert';

import '../util/fmt.dart';
import 'store.dart';

/// 课表功能数据层。数据全部来自教务系统 WebView 同步（assets/timetable/*.js），
/// 存放在 setting 表的 JSON 字符串里；除登录教务系统外不产生任何网络请求。
///
/// 课表 JSON 结构与安科课表 0.5.1 的 extract_schedule.js 对齐：
/// {ok, semester: '2026-2027学年1学期', items: [{day, startSection, endSection,
///   courseName, teacher, roomName, weeks(bit string), weeksLabel}]}
/// 考试 JSON 结构与 extract_academic.js 的 exams 模式对齐：
/// {ok, exams: [{code, name, type, date, time, room, seat, status, note, batch}]}

// ---------------------------------------------------------------- 节次时间
// 安徽科技学院常规节次 —— 直接取自「安科课表」ExamTimetable.START/END 常量
// （12 节，每节 45 分钟，课间 10/15/20 分钟）。这是原版权威口径，
// 页面上同时显示节号 + 开始时间。
const kSectionStarts = [
  '08:00', '08:55', '10:00', '10:55', '14:00', '14:55',
  '16:00', '16:55', '19:00', '19:55', '21:00', '21:55',
];
const kSectionEnds = [
  '08:45', '09:40', '10:45', '11:40', '14:45', '15:40',
  '16:45', '17:40', '19:45', '20:40', '21:45', '22:40',
];

/// 一门课最多到第几节（原版 sectionStart/sectionEnd 用 Math.min(12,...) 夹取）
const kMaxSections = 12;

String sectionStart(int n) {
  if (n >= 1 && n <= kSectionStarts.length) return kSectionStarts[n - 1];
  return '';
}

String sectionEnd(int n) {
  if (n >= 1 && n <= kSectionEnds.length) return kSectionEnds[n - 1];
  return '';
}

// ---------------------------------------------------------------- 模型

class CourseItem {
  CourseItem({
    required this.day,
    required this.startSection,
    required this.endSection,
    required this.name,
    required this.teacher,
    required this.room,
    required this.weeks,
    required this.weeksLabel,
  });

  /// 1..7 = 周一..周日
  final int day;
  final int startSection;
  final int endSection;
  final String name;
  final String teacher;
  final String room;

  /// 单元格 week bits：'010011…'，第 index 位（从 1 起）为 '1' 表示该周上课
  final String weeks;
  final String weeksLabel;

  bool coversWeek(int w) => w >= 1 && w < weeks.length && weeks[w] == '1';

  static CourseItem fromMap(Map<String, dynamic> m) => CourseItem(
        day: (m['day'] as num?)?.toInt() ?? 1,
        startSection: (m['startSection'] as num?)?.toInt() ?? 1,
        endSection: (m['endSection'] as num?)?.toInt() ?? 1,
        name: (m['courseName'] as String?) ?? '',
        teacher: (m['teacher'] as String?) ?? '',
        room: (m['roomName'] as String?) ?? '',
        weeks: (m['weeks'] as String?) ?? '',
        weeksLabel: (m['weeksLabel'] as String?) ?? '',
      );

  Map<String, dynamic> toMap() => {
        'day': day,
        'startSection': startSection,
        'endSection': endSection,
        'courseName': name,
        'teacher': teacher,
        'roomName': room,
        'weeks': weeks,
        'weeksLabel': weeksLabel,
      };
}

class ExamItem {
  ExamItem({
    required this.name,
    required this.code,
    required this.type,
    required this.date,
    required this.time,
    required this.room,
    required this.seat,
    required this.status,
    required this.note,
    required this.batch,
  });

  final String name;
  final String code;
  final String type;
  final String date;
  final String time;
  final String room;
  final String seat;
  final String status;
  final String note;
  final String batch;

  /// 「考试名|日期」，用于防重复导入
  String get importKey => '$name|$date';

  /// 解析考试日期。教务系统常见格式：2027-01-15 / 2027.1.15 / 01-15 / 1月15日
  DateTime? get parsedDate {
    final s = date.trim();
    if (s.isEmpty) return null;
    final full =
        RegExp(r'(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})').firstMatch(s);
    if (full != null) {
      return DateTime(int.parse(full.group(1)!), int.parse(full.group(2)!),
          int.parse(full.group(3)!));
    }
    final short = RegExp(r'^(\d{1,2})[-/.](\d{1,2})$').firstMatch(s);
    final cn = RegExp(r'(\d{1,2})月(\d{1,2})日?').firstMatch(s);
    RegExpMatch? m = short ?? cn;
    if (m == null) return null;
    final month = int.parse(m.group(1)!);
    final day = int.parse(m.group(2)!);
    if (month < 1 || month > 12 || day < 1 || day > 31) return null;
    final now = DateTime.now();
    var year = now.year;
    // 无年份时取最近的合理年份：往前最多看 2 个月，往后最多看 10 个月
    final guess = DateTime(year, month, day);
    if (guess.isBefore(now.subtract(const Duration(days: 60)))) year += 1;
    return DateTime(year, month, day);
  }

  /// 考试开始分钟数（能解析出 '9:00-11:00' 这类才返回）
  int? get startMin {
    final m = RegExp(r'(\d{1,2}):(\d{2})').firstMatch(time);
    if (m == null) return null;
    return hmToMinutes('${m.group(1)}:${m.group(2)}');
  }

  static ExamItem fromMap(Map<String, dynamic> m) => ExamItem(
        name: (m['name'] as String?) ?? '',
        code: (m['code'] as String?) ?? '',
        type: (m['type'] as String?) ?? '',
        date: (m['date'] as String?) ?? '',
        time: (m['time'] as String?) ?? '',
        room: (m['room'] as String?) ?? '',
        seat: (m['seat'] as String?) ?? '',
        status: (m['status'] as String?) ?? '',
        note: (m['note'] as String?) ?? '',
        batch: (m['batch'] as String?) ?? '',
      );
}

class TimetableData {
  TimetableData({
    required this.semester,
    required this.items,
    required this.updatedAt,
  });

  final String semester;
  final List<CourseItem> items;
  final int updatedAt;

  int get maxWeek {
    var mx = 0;
    for (final it in items) {
      for (var i = 1; i < it.weeks.length; i++) {
        if (it.weeks[i] == '1' && i > mx) mx = i;
      }
    }
    return mx == 0 ? 1 : mx;
  }

  int get maxSection {
    var mx = 1;
    for (final it in items) {
      if (it.endSection > mx) mx = it.endSection;
    }
    return mx;
  }
}

// ---------------------------------------------------------------- 日程推导

class AgendaEntry {
  AgendaEntry({
    required this.kind,
    required this.title,
    required this.sub,
    this.startMin,
  });

  final String kind; // course / exam / note
  final String title;
  final String sub;
  final int? startMin;
}

class AgendaDay {
  AgendaDay({
    required this.date,
    required this.week,
    required this.entries,
  });

  final DateTime date;
  final int week; // 0 = 学期未开始或已结束
  final List<AgendaEntry> entries;
}

// ---------------------------------------------------------------- 存取

class TimetableStore {
  TimetableStore._();
  static final TimetableStore i = TimetableStore._();

  static const _kSchedule = 'tt_schedule';
  static const _kExams = 'tt_exams';
  static const _kSemStart = 'tt_semester_start';
  static const _kCred = 'tt_credentials';
  static const _kImported = 'tt_imported_exams';

  Future<String?> _get(String key) => Repo.i.getSetting(key);
  Future<void> _set(String key, String value) => Repo.i.setSetting(key, value);

  // ---- 课表

  Future<TimetableData?> loadSchedule() async {
    final raw = await _get(_kSchedule);
    if (raw == null || raw.isEmpty) return null;
    try {
      final obj = jsonDecode(raw) as Map<String, dynamic>;
      final items = (obj['items'] as List? ?? const [])
          .map((e) => CourseItem.fromMap(Map<String, dynamic>.from(e as Map)))
          .toList();
      return TimetableData(
        semester: (obj['semester'] as String?) ?? '',
        items: items,
        updatedAt: (obj['updatedAt'] as num?)?.toInt() ?? 0,
      );
    } catch (_) {
      return null;
    }
  }

  /// raw 为 extract_schedule.js 的完整返回值（JSON 字符串）
  Future<int> saveScheduleJson(String raw) async {
    final obj = jsonDecode(raw) as Map<String, dynamic>;
    final items = (obj['items'] as List? ?? const []);
    final wrapped = jsonEncode({
      'semester': obj['semester'] ?? '',
      'updatedAt': nowMs(),
      'items': items,
    });
    await _set(_kSchedule, wrapped);
    return items.length;
  }

  // ---- 考试

  Future<List<ExamItem>> loadExams() async {
    final raw = await _get(_kExams);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final obj = jsonDecode(raw) as Map<String, dynamic>;
      return (obj['exams'] as List? ?? const [])
          .map((e) => ExamItem.fromMap(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  /// raw 为 extract_academic.js（exams 模式）的完整返回值。
  /// 按「批次」合并：本次同步到的批次覆盖旧数据，其它批次的考试保留，
  /// 这样先同步期末、再同步期中不会互相冲掉。
  Future<int> saveExamsJson(String raw) async {
    final obj = jsonDecode(raw) as Map<String, dynamic>;
    final incoming = (obj['exams'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final incomingBatches = incoming
        .map((e) => (e['batch'] ?? '').toString())
        .where((b) => b.isNotEmpty)
        .toSet();

    final kept = <Map<String, dynamic>>[];
    final prev = await _get(_kExams);
    if (prev != null && prev.isNotEmpty) {
      try {
        final old = jsonDecode(prev) as Map<String, dynamic>;
        for (final e in (old['exams'] as List? ?? const [])) {
          if (e is! Map) continue;
          final b = (e['batch'] ?? '').toString();
          // 没有批次信息的旧条目，或批次不在本次范围内 → 保留
          if (b.isEmpty || !incomingBatches.contains(b)) {
            kept.add(Map<String, dynamic>.from(e));
          }
        }
      } catch (_) {}
    }

    final merged = [...kept, ...incoming];
    await _set(
        _kExams,
        jsonEncode({
          'updatedAt': nowMs(),
          'exams': merged,
          'termLabel': obj['termLabel'] ?? '',
        }));
    return incoming.length;
  }

  /// 考试数据里记录的学期标签（如「2026-2027学年第一学期」）
  Future<String> examTermLabel() async {
    final raw = await _get(_kExams);
    if (raw == null || raw.isEmpty) return '';
    try {
      final obj = jsonDecode(raw) as Map<String, dynamic>;
      return (obj['termLabel'] as String?) ?? '';
    } catch (_) {
      return '';
    }
  }

  // ---- 学期开始日期（周一）
  // 两种来源：用户手动校准/设置（带 tt_semester_start_manual=1 标记，落库）；
  // 否则按学期标签自动推算（不落库，随日期随时重算，避免存过一次错误值就永远错下去）。

  static const _kSemStartManual = 'tt_semester_start_manual';

  Future<DateTime?> semesterStart() async {
    final v = await _get(_kSemStart);
    if (v == null || v.isEmpty) return null;
    try {
      return parseDateKey(v);
    } catch (_) {
      return null;
    }
  }

  Future<void> setSemesterStart(DateTime d) => _set(_kSemStart, dateKey(d));

  /// 用户手动设置学期开始日期（优先级最高）
  Future<void> setSemesterStartManual(DateTime d) async {
    await setSemesterStart(d);
    await _set(_kSemStartManual, '1');
  }

  /// 恢复自动推算（清掉手动标记；旧版存过的日期一并失效）
  Future<void> clearSemesterStartManual() async {
    await _set(_kSemStartManual, '');
  }

  Future<bool> semesterStartManual() async =>
      (await _get(_kSemStartManual)) == '1';

  /// 实际使用的学期起点：手动设过 → 用手动值；否则按学期标签推算。
  Future<DateTime?> effectiveStart(TimetableData? data, DateTime today) async {
    if (await semesterStartManual()) {
      final s = await semesterStart();
      if (s != null) return s;
    }
    if (data == null || data.items.isEmpty) return null;
    final tl = await examTermLabel();
    return guessSemesterStart(data, today, termLabel: tl);
  }

  /// 由「今天是第几周」反推学期起始日（该周的周一）并落库（视为手动校准）。
  /// start = 今天所在周的周一 - (week-1)*7。
  Future<DateTime> setStartForWeek(DateTime today, int week) async {
    final d = DateTime(today.year, today.month, today.day);
    final thisMonday = d.subtract(Duration(days: d.weekday - 1));
    final start = thisMonday.subtract(Duration(days: (week - 1) * 7));
    await setSemesterStartManual(start);
    return start;
  }

  /// 按学期开始日期算 date 所在的教学周；学期外返回 0。
  /// 与原版 calculateWeekForDate 一致：floor((今天0点-开学0点)/7天)+1，不做周数上限夹取
  /// （这里只兜一个 60 周的合理上界，防止开学日设错时算出天文数字）。
  int weekOf(DateTime date, DateTime? start) {
    if (start == null) return 0;
    final s = DateTime(start.year, start.month, start.day);
    final d = DateTime(date.year, date.month, date.day);
    final diff = d.difference(s).inDays;
    if (diff < 0) return 0;
    final w = diff ~/ 7 + 1;
    return w <= 60 ? w : 0;
  }

  /// 把课表 + 考试 + 已有日程合成按天的日程视图（供首页使用）。
  /// 不再单独维护「日程 tab」，首页直接消费。
  Future<List<AgendaDay>> buildAgenda({int days = 7}) async {
    final data = await loadSchedule();
    final exams = await loadExams();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final start = await effectiveStart(data, today);
    final out = <AgendaDay>[];
    for (var i = 0; i < days; i++) {
      final d = today.add(Duration(days: i));
      final week = weekOf(d, start);
      final entries = <AgendaEntry>[];
      if (data != null && week > 0) {
        for (final c in data.items) {
          if (!c.coversWeek(week) || c.day != d.weekday) continue;
          entries.add(AgendaEntry(
            kind: 'course',
            title: c.name,
            sub: [
              if (c.room.isNotEmpty) c.room,
              '第${c.startSection}-${c.endSection}节',
            ].join(' · '),
            startMin: hmToMinutes(sectionStart(c.startSection)),
          ));
        }
      }
      for (final e in exams) {
        final ed = e.parsedDate;
        if (ed == null || dateKey(ed) != dateKey(d)) continue;
        entries.add(AgendaEntry(
          kind: 'exam',
          title: '考试：${e.name}',
          sub: [
            if (e.time.isNotEmpty) e.time,
            if (e.room.isNotEmpty) e.room,
            if (e.seat.isNotEmpty) '座位${e.seat}',
          ].join(' · '),
          startMin: e.startMin,
        ));
      }
      if (entries.isNotEmpty) {
        entries.sort((a, b) =>
            (a.startMin ?? 9999).compareTo(b.startMin ?? 9999));
        out.add(AgendaDay(date: d, week: week, entries: entries));
      }
    }
    return out;
  }

  /// 已同步的课表/考试派生出的日程清理：
  /// 删掉标题为「考试：」或来源属于同步派生的、今天之前的日程记录（自建日程不动）。
  Future<int> purgeExpiredDerived(DateTime today) async {
    final key = dateKey(DateTime(today.year, today.month, today.day));
    var removed = 0;
    final all = await Repo.i.dumpSchedules();
    for (final row in all) {
      final dateStr = row['local_date'] as String?;
      final source = (row['source'] as String?) ?? 'manual';
      final title = (row['title'] as String?) ?? '';
      if (dateStr == null) continue;
      if (dateStr.compareTo(key) >= 0) continue; // 今天及以后保留
      final isExamImport = title.startsWith('考试：');
      if (source != 'course' && source != 'exam' && !isExamImport) continue;
      await Repo.i.hardDeleteSchedule(row['id'] as String);
      removed++;
    }
    return removed;
  }

  /// 自动推算学期起点 —— 严格照搬「安科课表」0.5.1 的
  /// `MainActivity.guessSemesterStartForName` / `guessSemesterStart`：
  ///
  /// 1) 先从标签里用 `(20\d{2})` 抓第一个 20xx 年份（这就是原版做法，注意是
  ///    「第一次出现 20xx」，而不是解析「2026-2027」区间）。
  /// 2) 若含「第二 / 第2 / 春 / 下学期」→ 取「年+1 年 3 月 1 日」向后对齐周一；
  ///    否则 → 取「当年 9 月 1 日」向前对齐周一。
  /// 3) 抓不到年份时，退回原版 `guessSemesterStart(now)` 的按月估算：
  ///    month>=6（7~12 月，Calendar 的 month 从 0 起即 >=6 是 7 月）→ 当年 9/1 向前；
  ///    month!=0（2~6 月，即 3~6 月）→ 当年 3/1 向后；month==0（1 月）→ 上一年 9/1 向前。
  DateTime guessSemesterStart(TimetableData data, DateTime today,
      {String termLabel = ''}) {
    final label = termLabel.isNotEmpty ? termLabel : data.semester;

    // —— 原版：Pattern.compile("(20\\d{2})") 抓第一个 20xx 年份
    final ym = RegExp(r'20\d{2}').firstMatch(label);
    if (ym != null) {
      final y1 = int.parse(ym.group(0)!);
      final second = label.contains('第二') ||
          label.contains('第2') ||
          label.contains('春') ||
          label.contains('下学期');
      if (second) {
        final anchor = DateTime(y1 + 1, 3, 1);
        return _mondayOnOrAfter(anchor);
      }
      final anchor = DateTime(y1, 9, 1);
      return _mondayOnOrBefore(anchor);
    }

    // —— 原版：guessSemesterStart(long) 按月估算
    final month = today.month;
    if (month >= 7) {
      return _mondayOnOrBefore(DateTime(today.year, 9, 1));
    } else if (month != 1) {
      return _mondayOnOrAfter(DateTime(today.year, 3, 1));
    } else {
      return _mondayOnOrBefore(DateTime(today.year - 1, 9, 1));
    }
  }

  /// 对齐到「当天或之前的周一」（等价原版 moveToMondayOnOrBefore）
  DateTime _mondayOnOrBefore(DateTime d) {
    final day = DateTime(d.year, d.month, d.day);
    return day.subtract(Duration(days: day.weekday - 1));
  }

  /// 对齐到「当天或之后的周一」（等价原版 moveToMondayOnOrAfter）
  DateTime _mondayOnOrAfter(DateTime d) {
    final day = DateTime(d.year, d.month, d.day);
    final add = day.weekday == 1 ? 0 : 8 - day.weekday;
    return day.add(Duration(days: add));
  }

  // ---- 同步账号（自动填充用）

  Future<(String, String)?> credentials() async {
    final raw = await _get(_kCred);
    if (raw == null || raw.isEmpty) return null;
    try {
      final obj = jsonDecode(raw) as Map<String, dynamic>;
      final a = (obj['account'] as String?) ?? '';
      final p = (obj['password'] as String?) ?? '';
      if (a.isEmpty || p.isEmpty) return null;
      return (a, p);
    } catch (_) {
      return null;
    }
  }

  Future<void> saveCredentials(String account, String password) =>
      _set(_kCred, jsonEncode({'account': account, 'password': password}));

  Future<void> clearCredentials() async {
    final d = await Repo.i.getSetting(_kCred);
    if (d != null) await _set(_kCred, '');
  }

  // ---- 已导入考试（防重复）

  Future<Set<String>> importedExams() async {
    final raw = await _get(_kImported);
    if (raw == null || raw.isEmpty) return const {};
    try {
      final list = jsonDecode(raw) as List? ?? const [];
      return list.map((e) => e.toString()).toSet();
    } catch (_) {
      return const {};
    }
  }

  Future<void> markExamImported(String key) async {
    final cur = await importedExams();
    final next = {...cur, key}.toList();
    await _set(_kImported, jsonEncode(next));
  }
}

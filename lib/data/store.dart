import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import '../util/ulid.dart';
import 'ai_types.dart';

/// 全局刷新信号：任何写操作后 bump，页面监听后重查。
final ValueNotifier<int> dataVersion = ValueNotifier<int>(0);

void bumpData() => dataVersion.value++;

// ---------------------------------------------------------------- 模型

class Entry {
  Entry({
    required this.id,
    required this.localDate,
    required this.createdAt,
    required this.updatedAt,
    required this.rawText,
    this.tzOffsetMin = 480,
    this.aiState = 'none',
    this.aiTitle,
    this.aiSummary,
    this.aiKeywords,
    this.aiArticle,
    this.aiEditedByUser = 0,
    this.aiModel,
    this.aiPromptVer,
    this.aiQuestions,
    this.imgCount = 0,
    this.scheduleCount = 0,
    this.deletedAt,
  });

  final String id;
  String localDate;
  final int createdAt;
  int updatedAt;
  String rawText;
  int tzOffsetMin;
  String aiState;
  String? aiTitle;
  String? aiSummary;
  String? aiKeywords; // JSON array
  String? aiArticle;
  int aiEditedByUser;
  String? aiModel;
  int? aiPromptVer;

  /// 整理时 AI 提出的疑问（JSON 数组，最多 2 条），只展示不弹窗
  String? aiQuestions;
  int imgCount;
  int scheduleCount;
  int? deletedAt;

  List<String> get keywords {
    final raw = aiKeywords;
    if (raw == null || raw.isEmpty) return const [];
    try {
      final list = jsonDecode(raw);
      if (list is List) {
        return list.map((e) => e.toString()).where((e) => e.isNotEmpty).toList();
      }
    } catch (_) {}
    return const [];
  }

  /// AI 提出的疑问（最多 2 条），详情页灰字展示
  List<String> get questions {
    final raw = aiQuestions;
    if (raw == null || raw.isEmpty) return const [];
    try {
      final list = jsonDecode(raw);
      if (list is List) {
        return list.map((e) => e.toString()).where((e) => e.isNotEmpty).toList();
      }
    } catch (_) {}
    return const [];
  }

  /// 列表/详情优先展示的正文
  String get displayBody {
    final a = aiArticle;
    if (a != null && a.trim().isNotEmpty) return a;
    return rawText;
  }

  bool get organized => aiArticle != null && aiArticle!.trim().isNotEmpty;

  String get preview {
    final s = aiSummary;
    if (s != null && s.trim().isNotEmpty) return s;
    final line = rawText.replaceAll('\n', ' ').trim();
    return line.length > 40 ? '${line.substring(0, 40)}…' : line;
  }

  Map<String, Object?> toMap() => {
        'id': id,
        'local_date': localDate,
        'tz_offset_min': tzOffsetMin,
        'created_at': createdAt,
        'updated_at': updatedAt,
        'raw_text': rawText,
        'ai_state': aiState,
        'ai_title': aiTitle,
        'ai_summary': aiSummary,
        'ai_keywords': aiKeywords,
        'ai_article': aiArticle,
        'ai_edited_by_user': aiEditedByUser,
        'ai_model': aiModel,
        'ai_prompt_ver': aiPromptVer,
        'ai_questions': aiQuestions,
        'img_count': imgCount,
        'schedule_count': scheduleCount,
        'deleted_at': deletedAt,
      };

  static Entry fromMap(Map<String, Object?> m) => Entry(
        id: m['id'] as String,
        localDate: m['local_date'] as String,
        createdAt: m['created_at'] as int,
        updatedAt: m['updated_at'] as int,
        rawText: (m['raw_text'] as String?) ?? '',
        tzOffsetMin: (m['tz_offset_min'] as int?) ?? 480,
        aiState: (m['ai_state'] as String?) ?? 'none',
        aiTitle: m['ai_title'] as String?,
        aiSummary: m['ai_summary'] as String?,
        aiKeywords: m['ai_keywords'] as String?,
        aiArticle: m['ai_article'] as String?,
        aiEditedByUser: (m['ai_edited_by_user'] as int?) ?? 0,
        aiModel: m['ai_model'] as String?,
        aiPromptVer: m['ai_prompt_ver'] as int?,
        aiQuestions: m['ai_questions'] as String?,
        imgCount: (m['img_count'] as int?) ?? 0,
        scheduleCount: (m['schedule_count'] as int?) ?? 0,
        deletedAt: m['deleted_at'] as int?,
      );
}

class Schedule {
  Schedule({
    required this.id,
    this.entryId,
    this.localDate,
    this.startMin,
    this.endMin,
    this.granularity = 'day',
    required this.title,
    this.detail,
    this.location,
    this.confirmState = 'suggested',
    this.source = 'ai',
    this.confidence = 0.5,
    this.status = 'pending',
    required this.createdAt,
    required this.updatedAt,
    this.confirmedAt,
  });

  final String id;
  final String? entryId;
  String? localDate; // null = 无日期
  int? startMin;
  int? endMin;
  String granularity;
  String title;
  String? detail;
  String? location;
  String confirmState; // suggested / confirmed / ignored
  String source; // ai / manual
  double confidence;
  String status; // pending / done
  int createdAt;
  int updatedAt;
  int? confirmedAt;

  bool get isPending => confirmState == 'suggested';
  bool get isDone => status == 'done';

  static Schedule fromMap(Map<String, Object?> m) => Schedule(
        id: m['id'] as String,
        entryId: m['entry_id'] as String?,
        localDate: m['local_date'] as String?,
        startMin: m['start_min'] as int?,
        endMin: m['end_min'] as int?,
        granularity: (m['granularity'] as String?) ?? 'day',
        title: (m['title'] as String?) ?? '',
        detail: m['detail'] as String?,
        location: m['location'] as String?,
        confirmState: (m['confirm_state'] as String?) ?? 'suggested',
        source: (m['source'] as String?) ?? 'ai',
        confidence: (m['confidence'] as num?)?.toDouble() ?? 0.5,
        status: (m['status'] as String?) ?? 'pending',
        createdAt: (m['created_at'] as int?) ?? 0,
        updatedAt: (m['updated_at'] as int?) ?? 0,
        confirmedAt: m['confirmed_at'] as int?,
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'entry_id': entryId,
        'local_date': localDate,
        'start_min': startMin,
        'end_min': endMin,
        'granularity': granularity,
        'title': title,
        'detail': detail,
        'location': location,
        'confirm_state': confirmState,
        'source': source,
        'confidence': confidence,
        'status': status,
        'created_at': createdAt,
        'confirmed_at': confirmedAt,
        'updated_at': updatedAt,
      };
}

class Attachment {
  Attachment({
    required this.id,
    required this.entryId,
    required this.relPath,
    required this.mime,
    required this.bytes,
    required this.width,
    required this.height,
    required this.sha256,
    this.inline = 1,
    this.sortKey = 0,
    this.broken = 0,
    required this.createdAt,
    this.deletedAt,
  });

  final String id;
  final String entryId;
  final String relPath;
  final String mime;
  final int bytes;
  final int width;
  final int height;
  final String sha256;
  final int inline;
  final int sortKey;
  final int broken;
  final int createdAt;
  final int? deletedAt;

  static Attachment fromMap(Map<String, Object?> m) => Attachment(
        id: m['id'] as String,
        entryId: (m['entry_id'] as String?) ?? '',
        relPath: (m['rel_path'] as String?) ?? '',
        mime: (m['mime'] as String?) ?? 'image/jpeg',
        bytes: (m['bytes'] as int?) ?? 0,
        width: (m['width'] as int?) ?? 0,
        height: (m['height'] as int?) ?? 0,
        sha256: (m['sha256'] as String?) ?? '',
        inline: (m['inline'] as int?) ?? 1,
        sortKey: (m['sort_key'] as int?) ?? 0,
        broken: (m['broken'] as int?) ?? 0,
        createdAt: (m['created_at'] as int?) ?? 0,
        deletedAt: m['deleted_at'] as int?,
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'entry_id': entryId,
        'rel_path': relPath,
        'mime': mime,
        'bytes': bytes,
        'width': width,
        'height': height,
        'sha256': sha256,
        'inline': inline,
        'sort_key': sortKey,
        'broken': broken,
        'created_at': createdAt,
        'deleted_at': deletedAt,
      };
}

// ---------------------------------------------------------------- 数据库

class AppDb {
  AppDb._();
  static final AppDb instance = AppDb._();

  Database? _db;

  Future<Database> get db async => _db ??= await _open();

  Future<void> ensureOpen() async {
    await db;
  }

  Future<Database> _open() async {
    final dir = await getApplicationDocumentsDirectory();
    final file = p.join(dir.path, 'diary.db');
    return openDatabase(
      file,
      version: 2,
      onConfigure: (d) async {
        await d.execute('PRAGMA foreign_keys = ON');
      },
      onUpgrade: (d, oldVersion, newVersion) async {
        // 每次改表结构都在这里加一段，按版本顺序执行，不许回头改老段
        if (oldVersion < 2) {
          await d.execute('ALTER TABLE entry ADD COLUMN ai_questions TEXT');
        }
      },
      onCreate: (d, version) async {
        await d.execute('''
CREATE TABLE entry (
  id TEXT PRIMARY KEY,
  local_date TEXT NOT NULL,
  tz_offset_min INTEGER NOT NULL DEFAULT 480,
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL,
  raw_text TEXT NOT NULL DEFAULT '',
  ai_state TEXT NOT NULL DEFAULT 'none',
  ai_title TEXT,
  ai_summary TEXT,
  ai_keywords TEXT,
  ai_article TEXT,
  ai_edited_by_user INTEGER NOT NULL DEFAULT 0,
  ai_model TEXT,
  ai_prompt_ver INTEGER,
  ai_questions TEXT,
  ai_tokens_in INTEGER NOT NULL DEFAULT 0,
  ai_tokens_out INTEGER NOT NULL DEFAULT 0,
  ai_updated_at INTEGER,
  img_count INTEGER NOT NULL DEFAULT 0,
  schedule_count INTEGER NOT NULL DEFAULT 0,
  deleted_at INTEGER,
  rev INTEGER NOT NULL DEFAULT 0
)''');
        await d.execute('''
CREATE TABLE schedule (
  id TEXT PRIMARY KEY,
  entry_id TEXT REFERENCES entry(id) ON DELETE SET NULL,
  local_date TEXT,
  start_min INTEGER,
  end_min INTEGER,
  granularity TEXT NOT NULL DEFAULT 'day',
  title TEXT NOT NULL,
  detail TEXT,
  location TEXT,
  confirm_state TEXT NOT NULL DEFAULT 'suggested',
  source TEXT NOT NULL DEFAULT 'ai',
  confidence REAL NOT NULL DEFAULT 0.5,
  status TEXT NOT NULL DEFAULT 'pending',
  created_at INTEGER NOT NULL,
  confirmed_at INTEGER,
  updated_at INTEGER NOT NULL,
  deleted_at INTEGER
)''');
        await d.execute('''
CREATE TABLE attachment (
  id TEXT PRIMARY KEY,
  entry_id TEXT NOT NULL,
  rel_path TEXT NOT NULL,
  mime TEXT NOT NULL DEFAULT 'image/jpeg',
  bytes INTEGER NOT NULL,
  width INTEGER NOT NULL,
  height INTEGER NOT NULL,
  sha256 TEXT NOT NULL,
  inline INTEGER NOT NULL DEFAULT 1,
  sort_key INTEGER NOT NULL DEFAULT 0,
  broken INTEGER NOT NULL DEFAULT 0,
  created_at INTEGER NOT NULL,
  deleted_at INTEGER
)''');
        await d.execute('''
CREATE TABLE draft (
  id TEXT PRIMARY KEY,
  entry_id TEXT,
  body TEXT NOT NULL DEFAULT '',
  attachment_ids TEXT,
  local_date TEXT NOT NULL,
  updated_at INTEGER NOT NULL
)''');
        await d.execute('''
CREATE TABLE setting (
  key TEXT PRIMARY KEY,
  value TEXT
)''');
        await d.execute(
            'CREATE INDEX idx_entry_date ON entry(local_date DESC, created_at DESC)');
        await d.execute('CREATE INDEX idx_sch_date ON schedule(local_date, start_min)');
        await d.execute('CREATE INDEX idx_sch_state ON schedule(confirm_state, status)');
      },
    );
  }
}

// ---------------------------------------------------------------- 仓库

class Repo {
  Repo._();
  static final Repo i = Repo._();

  Future<Database> get _db => AppDb.instance.db;

  // ---- entry

  Future<void> insertEntry(Entry e) async {
    final d = await _db;
    await d.insert('entry', e.toMap());
    bumpData();
  }

  Future<void> updateEntry(Entry e) async {
    final d = await _db;
    await d.update('entry', e.toMap(), where: 'id = ?', whereArgs: [e.id]);
    bumpData();
  }

  Future<void> softDeleteEntry(String id) async {
    final d = await _db;
    final now = DateTime.now().millisecondsSinceEpoch;
    await d.update('entry', {'deleted_at': now, 'updated_at': now},
        where: 'id = ?', whereArgs: [id]);
    await d.update('schedule', {'deleted_at': now},
        where: 'entry_id = ?', whereArgs: [id]);
    bumpData();
  }

  Future<Entry?> entryById(String id) async {
    final d = await _db;
    final rows = await d.query('entry', where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) return null;
    return Entry.fromMap(rows.first);
  }

  Future<List<Entry>> timeline({int limit = 200, int offset = 0}) async {
    final d = await _db;
    final rows = await d.query('entry',
        where: 'deleted_at IS NULL',
        orderBy: 'local_date DESC, created_at DESC',
        limit: limit,
        offset: offset);
    return rows.map(Entry.fromMap).toList();
  }

  Future<List<Entry>> entriesOn(String date) async {
    final d = await _db;
    final rows = await d.query('entry',
        where: 'deleted_at IS NULL AND local_date = ?',
        whereArgs: [date],
        orderBy: 'created_at ASC');
    return rows.map(Entry.fromMap).toList();
  }

  Future<List<Entry>> search(String q) async {
    final d = await _db;
    final like = '%$q%';
    final rows = await d.rawQuery('''
SELECT DISTINCT e.* FROM entry e
LEFT JOIN schedule s ON s.entry_id = e.id AND s.deleted_at IS NULL
WHERE e.deleted_at IS NULL
  AND (e.raw_text LIKE ? OR e.ai_article LIKE ? OR e.ai_title LIKE ?
       OR s.title LIKE ?)
ORDER BY e.local_date DESC, e.created_at DESC
LIMIT 100
''', [like, like, like, like]);
    return rows.map(Entry.fromMap).toList();
  }

  // ---- schedule

  Future<void> insertSchedule(Schedule s) async {
    final d = await _db;
    await d.insert('schedule', s.toMap());
    await _recount(s.entryId);
    bumpData();
  }

  Future<List<Schedule>> schedulesOn(String date, {bool onlyConfirmed = true}) async {
    final d = await _db;
    final rows = await d.query(
        'schedule',
        where: "deleted_at IS NULL AND local_date = ?"
            "${onlyConfirmed ? " AND confirm_state = 'confirmed' AND status = 'pending'" : ''}",
        whereArgs: [date],
        orderBy: 'start_min IS NULL, start_min');
    return rows.map(Schedule.fromMap).toList();
  }

  Future<List<Schedule>> upcoming(int days) async {
    final d = await _db;
    final now = DateTime.now();
    final start = DateTime(now.year, now.month, now.day).add(const Duration(days: 1));
    final end = start.add(Duration(days: days));
    String k(DateTime x) =>
        '${x.year.toString().padLeft(4, '0')}-${x.month.toString().padLeft(2, '0')}-${x.day.toString().padLeft(2, '0')}';
    final rows = await d.query(
        'schedule',
        where: "deleted_at IS NULL AND confirm_state = 'confirmed' AND status = 'pending' "
            'AND local_date >= ? AND local_date <= ?',
        whereArgs: [k(start), k(end)],
        orderBy: 'local_date, start_min IS NULL, start_min');
    return rows.map(Schedule.fromMap).toList();
  }

  Future<List<Schedule>> pending() async {
    final d = await _db;
    final rows = await d.query('schedule',
        where: "deleted_at IS NULL AND confirm_state = 'suggested'",
        orderBy:
            'local_date IS NULL, local_date, start_min IS NULL, start_min, confidence DESC');
    return rows.map(Schedule.fromMap).toList();
  }

  Future<List<Schedule>> dateless() async {
    final d = await _db;
    // 只放「已确认但没有日期」的；待确认的已经在「待确认」里，别再重复出现
    final rows = await d.query('schedule',
        where: "deleted_at IS NULL AND local_date IS NULL AND confirm_state = 'confirmed'",
        orderBy: 'created_at DESC');
    return rows.map(Schedule.fromMap).toList();
  }

  /// 未来第 days 天之后、已确认且未完成的日程（首页折叠区「更远」）
  Future<List<Schedule>> beyond(int days) async {
    final d = await _db;
    final base = DateTime.now();
    final edge = DateTime(base.year, base.month, base.day).add(Duration(days: days));
    final key =
        '${edge.year.toString().padLeft(4, '0')}-${edge.month.toString().padLeft(2, '0')}-${edge.day.toString().padLeft(2, '0')}';
    final rows = await d.query(
        'schedule',
        where: "deleted_at IS NULL AND confirm_state = 'confirmed' AND status = 'pending' "
            'AND local_date IS NOT NULL AND local_date > ?',
        whereArgs: [key],
        orderBy: 'local_date, start_min IS NULL, start_min');
    return rows.map(Schedule.fromMap).toList();
  }

  Future<List<Schedule>> doneToday(String date) async {
    final d = await _db;
    final rows = await d.query('schedule',
        where: "deleted_at IS NULL AND local_date = ? AND status = 'done'",
        whereArgs: [date]);
    return rows.map(Schedule.fromMap).toList();
  }

  Future<List<Schedule>> schedulesOfEntry(String entryId) async {
    final d = await _db;
    final rows = await d.query('schedule',
        where: 'deleted_at IS NULL AND entry_id = ?',
        whereArgs: [entryId],
        orderBy: 'local_date IS NULL, local_date, start_min IS NULL, start_min');
    return rows.map(Schedule.fromMap).toList();
  }

  Future<void> confirmSchedule(String id) async {
    final d = await _db;
    final now = DateTime.now().millisecondsSinceEpoch;
    await d.update(
        'schedule',
        {
          'confirm_state': 'confirmed',
          'confirmed_at': now,
          'updated_at': now,
        },
        where: 'id = ?',
        whereArgs: [id]);
    bumpData();
  }

  Future<void> ignoreSchedule(String id) async {
    final d = await _db;
    final now = DateTime.now().millisecondsSinceEpoch;
    await d.update('schedule', {'confirm_state': 'ignored', 'updated_at': now},
        where: 'id = ?', whereArgs: [id]);
    bumpData();
  }

  Future<void> toggleDone(Schedule s) async {
    final d = await _db;
    final now = DateTime.now().millisecondsSinceEpoch;
    await d.update('schedule', {'status': s.isDone ? 'pending' : 'done', 'updated_at': now},
        where: 'id = ?', whereArgs: [s.id]);
    bumpData();
  }

  Future<void> deleteSchedule(String id) async {
    final d = await _db;
    final now = DateTime.now().millisecondsSinceEpoch;
    await d.update('schedule', {'deleted_at': now, 'updated_at': now},
        where: 'id = ?', whereArgs: [id]);
    bumpData();
  }

  /// 彻底删除一条日程（用于清理过期同步日程，不进回收站）
  Future<void> hardDeleteSchedule(String id) async {
    final d = await _db;
    await d.delete('schedule', where: 'id = ?', whereArgs: [id]);
    bumpData();
  }

  /// 「撤销删除」用：把软删的日程放回来。
  Future<void> restoreSchedule(String id) async {
    final d = await _db;
    await d.update('schedule',
        {'deleted_at': null, 'updated_at': DateTime.now().millisecondsSinceEpoch},
        where: 'id = ?', whereArgs: [id]);
    bumpData();
  }

  Future<Schedule?> scheduleById(String id) async {
    final d = await _db;
    final rows = await d.query('schedule', where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) return null;
    return Schedule.fromMap(rows.first);
  }

  Future<void> updateScheduleRow(Schedule s) async {
    final d = await _db;
    s.updatedAt = DateTime.now().millisecondsSinceEpoch;
    await d.update('schedule', s.toMap(), where: 'id = ?', whereArgs: [s.id]);
    bumpData();
  }

  // ---- 回收站

  Future<List<Entry>> trashedEntries() async {
    final d = await _db;
    final rows = await d.query('entry',
        where: 'deleted_at IS NOT NULL', orderBy: 'deleted_at DESC');
    return rows.map(Entry.fromMap).toList();
  }

  Future<void> restoreEntry(String id) async {
    final d = await _db;
    await d.update('entry', {'deleted_at': null}, where: 'id = ?', whereArgs: [id]);
    await d.update('schedule', {'deleted_at': null},
        where: "entry_id = ? AND deleted_at IS NOT NULL", whereArgs: [id]);
    bumpData();
  }

  /// 立即彻底删除（记录 + 它的日程 + 附件行；图片文件交给 MediaService）
  Future<List<Attachment>> purgeEntry(String id) async {
    final d = await _db;
    final atts = await attachmentsOfEntry(id);
    await d.transaction((txn) async {
      await txn.delete('schedule', where: 'entry_id = ?', whereArgs: [id]);
      await txn.delete('attachment', where: 'entry_id = ?', whereArgs: [id]);
      await txn.delete('entry', where: 'id = ?', whereArgs: [id]);
    });
    bumpData();
    return atts;
  }

  /// 回收站超期清理，返回需要删文件的附件
  Future<List<Attachment>> purgeExpiredTrash({int days = 30}) async {
    final d = await _db;
    final cutoff = DateTime.now().subtract(Duration(days: days)).millisecondsSinceEpoch;
    final rows = await d.query('entry',
        columns: ['id'], where: 'deleted_at IS NOT NULL AND deleted_at < ?', whereArgs: [cutoff]);
    final ids = rows.map((r) => r['id'] as String).toList();
    final atts = <Attachment>[];
    for (final id in ids) {
      atts.addAll(await purgeEntry(id));
    }
    return atts;
  }

  Future<void> _recount(String? entryId) async {
    if (entryId == null) return;
    final d = await _db;
    final r = await d.rawQuery(
        'SELECT COUNT(*) AS c FROM schedule WHERE entry_id = ? AND deleted_at IS NULL',
        [entryId]);
    final c = (r.first['c'] as int?) ?? 0;
    await d.update('entry', {'schedule_count': c}, where: 'id = ?', whereArgs: [entryId]);
  }

  // ---- attachment

  Future<void> insertAttachment(Attachment a) async {
    final d = await _db;
    await d.insert('attachment', a.toMap());
    await recountImages(a.entryId);
    bumpData();
  }

  Future<List<Attachment>> attachmentsOfEntry(String entryId) async {
    final d = await _db;
    final rows = await d.query('attachment',
        where: 'entry_id = ? AND deleted_at IS NULL',
        whereArgs: [entryId],
        orderBy: 'sort_key ASC, created_at ASC');
    return rows.map(Attachment.fromMap).toList();
  }

  Future<Attachment?> attachmentById(String id) async {
    final d = await _db;
    final rows = await d.query('attachment', where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) return null;
    return Attachment.fromMap(rows.first);
  }

  Future<Map<String, Attachment>> attachmentMap(String entryId) async {
    final list = await attachmentsOfEntry(entryId);
    return {for (final a in list) a.id: a};
  }

  Future<void> deleteAttachment(String id) async {
    final d = await _db;
    final now = DateTime.now().millisecondsSinceEpoch;
    final rows = await d.query('attachment', where: 'id = ?', whereArgs: [id], limit: 1);
    await d.update('attachment', {'deleted_at': now, 'broken': 0},
        where: 'id = ?', whereArgs: [id]);
    if (rows.isNotEmpty) {
      await recountImages((rows.first['entry_id'] as String?) ?? '');
    }
    bumpData();
  }

  Future<void> recountImages(String entryId) async {
    if (entryId.isEmpty) return;
    final d = await _db;
    final r = await d.rawQuery(
        'SELECT COUNT(*) AS c FROM attachment WHERE entry_id = ? AND deleted_at IS NULL',
        [entryId]);
    await d.update('entry', {'img_count': (r.first['c'] as int?) ?? 0},
        where: 'id = ?', whereArgs: [entryId]);
  }

  /// 待真删附件：已标记删除、孤儿（草稿放弃超过 3 天）、回收站超 30 天。
  Future<List<Attachment>> purgeableAttachments({int trashDays = 30, int orphanDays = 3}) async {
    final d = await _db;
    final now = DateTime.now().millisecondsSinceEpoch;
    final trashCut = now - trashDays * 86400000;
    final orphanCut = now - orphanDays * 86400000;
    final rows = await d.rawQuery('''
SELECT a.* FROM attachment a
LEFT JOIN entry e ON e.id = a.entry_id
WHERE a.deleted_at IS NOT NULL
   OR (e.id IS NULL AND a.created_at < ?)
   OR (e.deleted_at IS NOT NULL AND e.deleted_at < ?)
''', [orphanCut, trashCut]);
    return rows.map(Attachment.fromMap).toList();
  }

  Future<void> hardDeleteAttachment(String id) async {
    final d = await _db;
    await d.delete('attachment', where: 'id = ?', whereArgs: [id]);
  }

  // ---- draft

  Future<Map<String, Object?>?> latestDraft() async {
    final d = await _db;
    final rows = await d.query('draft', orderBy: 'updated_at DESC', limit: 1);
    return rows.isEmpty ? null : rows.first;
  }

  Future<void> saveDraft(String id, String body, String localDate, {String? entryId}) async {
    final d = await _db;
    await d.insert(
        'draft',
        {
          'id': id,
          'entry_id': entryId,
          'body': body,
          'local_date': localDate,
          'updated_at': DateTime.now().millisecondsSinceEpoch,
        },
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> clearDraft(String id) async {
    final d = await _db;
    await d.delete('draft', where: 'id = ?', whereArgs: [id]);
  }

  /// 只保留当前草稿，避免历史草稿堆在表里
  Future<void> keepOnlyDraft(String id) async {
    final d = await _db;
    await d.delete('draft', where: 'id != ?', whereArgs: [id]);
  }

  // ---- setting

  Future<String?> getSetting(String key) async {
    final d = await _db;
    final rows = await d.query('setting', where: 'key = ?', whereArgs: [key], limit: 1);
    return rows.isEmpty ? null : rows.first['value'] as String?;
  }

  Future<void> setSetting(String key, String value) async {
    final d = await _db;
    await d.insert('setting', {'key': key, 'value': value},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  // ---- AI 落库

  Future<void> setAiState(String entryId, String state) async {
    final d = await _db;
    await d.update('entry', {'ai_state': state}, where: 'id = ?', whereArgs: [entryId]);
    bumpData();
  }

  /// App 被杀时可能留下 running 状态，启动时退回 queued（不自动重跑，避免偷偷花钱）
  Future<void> resetRunningToQueued() async {
    final d = await _db;
    await d.update('entry', {'ai_state': 'queued'},
        where: "ai_state = 'running'");
    bumpData();
  }

  /// 把一条 AI 结果写进 entry 与 schedule。
  /// 返回 true = 已覆盖；false = 因为用户改过整理稿而跳过（只标 stale）。
  Future<bool> applyAiOutcome({
    required String entryId,
    required AiOutcome outcome,
    required String model,
    required int promptVer,
    bool force = false,
  }) async {
    final d = await _db;
    final now = DateTime.now().millisecondsSinceEpoch;
    final rows = await d.query('entry', where: 'id = ?', whereArgs: [entryId], limit: 1);
    if (rows.isEmpty) return false;
    final edited = ((rows.first['ai_edited_by_user'] as int?) ?? 0) == 1;

    if (edited && !force) {
      await d.update('entry', {'ai_state': 'stale'}, where: 'id = ?', whereArgs: [entryId]);
      bumpData();
      return false;
    }

    await d.transaction((txn) async {
      await txn.update(
        'entry',
        {
          'ai_state': 'done',
          'ai_title': outcome.title,
          'ai_keywords': jsonEncode(outcome.keywords),
          'ai_summary': outcome.summary,
          'ai_article': outcome.article,
          'ai_model': model,
          'ai_prompt_ver': promptVer,
          'ai_questions': outcome.openQuestions.isEmpty
              ? null
              : jsonEncode(outcome.openQuestions),
          'ai_updated_at': now,
          'updated_at': now,
        },
        where: 'id = ?',
        whereArgs: [entryId],
      );

      // 重跑时只替换「AI 生成且仍待确认」的日程；用户已确认/忽略/手建的一律保留
      await txn.delete(
        'schedule',
        where: "entry_id = ? AND source = 'ai' AND confirm_state = 'suggested'",
        whereArgs: [entryId],
      );

      final seen = <String>{};
      for (final s in outcome.schedules) {
        final key = '${s.title}|${s.date ?? ''}';
        if (!seen.add(key)) continue;
        await txn.insert('schedule', {
          'id': newId(),
          'entry_id': entryId,
          'local_date': s.date,
          'start_min': s.startMin,
          'end_min': s.endMin,
          'granularity': s.granularity,
          'title': s.title,
          'detail': s.detail,
          'location': s.location,
          'confirm_state': 'suggested',
          'source': 'ai',
          'confidence': s.confidence,
          'status': 'pending',
          'created_at': now,
          'confirmed_at': null,
          'updated_at': now,
          'deleted_at': null,
        });
      }
    });

    await _recount(entryId);
    bumpData();
    return true;
  }

  // ---- 备份用原始访问

  Future<List<Map<String, Object?>>> dumpEntries() async {
    final d = await _db;
    return d.query('entry', where: 'deleted_at IS NULL', orderBy: 'local_date, created_at');
  }

  Future<List<Map<String, Object?>>> dumpSchedules() async {
    final d = await _db;
    return d.query('schedule', where: 'deleted_at IS NULL', orderBy: 'local_date, start_min');
  }

  Future<List<Map<String, Object?>>> dumpAttachments() async {
    final d = await _db;
    return d.query('attachment', where: 'deleted_at IS NULL', orderBy: 'created_at');
  }

  Future<bool> entryExists(String id) async {
    final d = await _db;
    final r = await d.query('entry', columns: ['id'], where: 'id = ?', whereArgs: [id], limit: 1);
    return r.isNotEmpty;
  }

  Future<void> insertRaw(String table, Map<String, Object?> row) async {
    final d = await _db;
    await d.insert(table, row, conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  // ---- stats

  Future<Map<String, int>> stats() async {
    final d = await _db;
    final a = await d.rawQuery(
        'SELECT COUNT(DISTINCT local_date) AS days, COUNT(*) AS entries FROM entry WHERE deleted_at IS NULL');
    final b = await d
        .rawQuery('SELECT COUNT(*) AS images FROM attachment WHERE deleted_at IS NULL');
    return {
      'days': (a.first['days'] as int?) ?? 0,
      'entries': (a.first['entries'] as int?) ?? 0,
      'images': (b.first['images'] as int?) ?? 0,
    };
  }

  Future<void> wipeAll() async {
    final d = await _db;
    await d.delete('schedule');
    await d.delete('attachment');
    await d.delete('entry');
    await d.delete('draft');
    bumpData();
  }
}

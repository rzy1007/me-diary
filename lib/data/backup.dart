import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../app/version.dart';
import '../util/fmt.dart';
import 'backup_codec.dart';
import 'media.dart';
import 'store.dart';

class ExportResult {
  ExportResult({
    required this.path,
    required this.entries,
    required this.images,
    required this.bytes,
    required this.encrypted,
  });

  final String path;
  final int entries;
  final int images;
  final int bytes;
  final bool encrypted;

  String get sizeLabel {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
  }
}

class ImportResult {
  ImportResult({
    required this.entries,
    required this.schedules,
    required this.images,
    required this.skipped,
  });

  final int entries;
  final int schedules;
  final int images;
  final int skipped;
}

/// 导出 / 导入：打包成 zip（可选 AES 密码），markdown 按天一份，图片原样带走。
class BackupService {
  BackupService._();

  static const String _jsonName = 'diary.json';
  static const String _schema = 'diary-app/1';

  /// 导出目录：App 私有目录 exports/，配合系统分享发送出去
  static Future<Directory> exportDir() async {
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(base.path, 'exports'));
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  static Future<ExportResult> export({String? password}) async {
    final entries = await Repo.i.dumpEntries();
    final schedules = await Repo.i.dumpSchedules();
    final attachments = await Repo.i.dumpAttachments();

    final attById = <String, Map<String, Object?>>{
      for (final a in attachments) (a['id'] as String): a,
    };

    // ---- 图片字节
    final files = <String, List<int>>{};
    var imageCount = 0;
    for (final a in attachments) {
      final rel = (a['rel_path'] as String?) ?? '';
      if (rel.isEmpty) continue;
      final bytes = await MediaService.i.readAttachmentBytes(Attachment.fromMap(a));
      if (bytes == null) continue;
      files['media/$rel'] = bytes;
      imageCount++;
    }

    // ---- markdown：一天一文件，Obsidian 可直接丢进 vault
    final byDate = <String, List<Map<String, Object?>>>{};
    for (final e in entries) {
      final d = (e['local_date'] as String?) ?? '';
      if (d.isEmpty) continue;
      byDate.putIfAbsent(d, () => []).add(e);
    }
    final schByEntry = <String, List<Map<String, Object?>>>{};
    for (final s in schedules) {
      final id = s['entry_id'] as String?;
      if (id == null) continue;
      schByEntry.putIfAbsent(id, () => []).add(s);
    }
    for (final kv in byDate.entries) {
      files['markdown/${kv.key}.md'] =
          utf8.encode(_dayMarkdown(kv.key, kv.value, schByEntry, attById));
    }

    // ---- 结构化备份（不含 API Key）
    final settings = <String, Object?>{};
    for (final k in ['ai_base_url', 'ai_model', 'weather_city', 'weather_enabled']) {
      final v = await Repo.i.getSetting(k);
      if (v != null && v.isNotEmpty) settings[k] = v;
    }
    final payload = <String, Object?>{
      'schema': _schema,
      'exportedAt': nowMs(),
      'appVersion': kAppVersion,
      'counts': {
        'entries': entries.length,
        'schedules': schedules.length,
        'attachments': attachments.length,
      },
      'entries': entries,
      'schedules': schedules,
      'attachments': attachments,
      'settings': settings,
    };
    files[_jsonName] = utf8.encode(const JsonEncoder.withIndent('  ').convert(payload));
    files['README.txt'] = utf8.encode(_readme(entries.length, imageCount, password != null));

    final zip = BackupCodec.buildZip(files);
    final sealed = BackupCodec.seal(zip, password);
    final encrypted = BackupCodec.isEncrypted(sealed);

    final dir = await exportDir();
    final stamp = _stamp();
    final name = 'diary-$stamp.${encrypted ? 'diaryx' : 'zip'}';
    final file = File(p.join(dir.path, name));
    await file.writeAsBytes(sealed, flush: true);

    return ExportResult(
      path: file.path,
      entries: entries.length,
      images: imageCount,
      bytes: sealed.length,
      encrypted: encrypted,
    );
  }

  /// 导入：只补缺，不改已有的同 id 记录（避免覆盖你现在手改过的内容）
  static Future<ImportResult> importBytes(Uint8List bytes, {String? password}) async {
    final zipBytes = BackupCodec.open(bytes, password);
    final files = BackupCodec.readZip(zipBytes);

    final jsonBytes = files[_jsonName];
    if (jsonBytes == null) {
      throw BackupError('这个文件里没有 $_jsonName，不像是日记导出包');
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(jsonBytes));
    } catch (_) {
      throw BackupError('数据文件坏了，读不出来');
    }
    if (decoded is! Map) throw BackupError('数据文件格式不对');
    final schema = decoded['schema']?.toString() ?? '';
    if (!schema.startsWith('diary-app/')) {
      throw BackupError('不是这个 App 的备份（schema=$schema）');
    }

    var newEntries = 0;
    var skipped = 0;
    var newImages = 0;

    // 图片先落盘，再插行
    for (final kv in files.entries) {
      if (!kv.key.startsWith('media/')) continue;
      final rel = kv.key.substring('media/'.length);
      if (rel.isEmpty) continue;
      await MediaService.i.writeBytesAt(rel, kv.value);
      newImages++;
    }

    final entryRows = (decoded['entries'] as List?) ?? const [];
    for (final row in entryRows) {
      if (row is! Map) continue;
      final m = row.map((k, v) => MapEntry(k.toString(), v));
      final id = m['id']?.toString() ?? '';
      if (id.isEmpty) continue;
      if (await Repo.i.entryExists(id)) {
        skipped++;
        continue;
      }
      await Repo.i.insertRaw('entry', m);
      newEntries++;
    }

    var newSchedules = 0;
    final schRows = (decoded['schedules'] as List?) ?? const [];
    for (final row in schRows) {
      if (row is! Map) continue;
      final m = row.map((k, v) => MapEntry(k.toString(), v));
      final id = m['id']?.toString() ?? '';
      if (id.isEmpty) continue;
      await Repo.i.insertRaw('schedule', m);
      newSchedules++;
    }

    final attRows = (decoded['attachments'] as List?) ?? const [];
    for (final row in attRows) {
      if (row is! Map) continue;
      final m = row.map((k, v) => MapEntry(k.toString(), v));
      final id = m['id']?.toString() ?? '';
      if (id.isEmpty) continue;
      await Repo.i.insertRaw('attachment', m);
    }

    // 设置只在本地为空时补，不覆盖现有配置
    final st = decoded['settings'];
    if (st is Map) {
      for (final kv in st.entries) {
        final key = kv.key.toString();
        if (kv.value == null) continue;
        final cur = await Repo.i.getSetting(key);
        if (cur == null || cur.isEmpty) {
          await Repo.i.setSetting(key, kv.value.toString());
        }
      }
    }

    // 计数回填
    for (final row in entryRows) {
      if (row is! Map) continue;
      final id = row['id']?.toString() ?? '';
      if (id.isEmpty) continue;
      await Repo.i.recountImages(id);
    }

    bumpData();
    return ImportResult(
      entries: newEntries,
      schedules: newSchedules,
      images: newImages,
      skipped: skipped,
    );
  }

  static String _stamp() {
    final d = DateTime.now();
    return '${d.year}${two(d.month)}${two(d.day)}-${two(d.hour)}${two(d.minute)}${two(d.second)}';
  }

  static String _dayMarkdown(
    String date,
    List<Map<String, Object?>> entries,
    Map<String, List<Map<String, Object?>>> schByEntry,
    Map<String, Map<String, Object?>> attById,
  ) {
    final d = parseDateKey(date);
    final b = StringBuffer();
    b.writeln('---');
    b.writeln('date: $date');
    b.writeln('weekday: ${weekdayOf(d)}');
    b.writeln('tags:');
    b.writeln('  - 日记');
    b.writeln('---');
    b.writeln();
    b.writeln('# $date ${weekdayOf(d)}');
    b.writeln();

    for (final e in entries) {
      final created = (e['created_at'] as int?) ?? 0;
      final title = (e['ai_title'] as String?)?.trim();
      final time = clockOf(created);
      b.writeln('## ${time}${title == null || title.isEmpty ? '' : ' $title'}');
      b.writeln();

      final kw = _keywords(e['ai_keywords'] as String?);
      if (kw.isNotEmpty) {
        b.writeln('关键词：${kw.join(' / ')}');
        b.writeln();
      }
      final summary = (e['ai_summary'] as String?)?.trim();
      if (summary != null && summary.isNotEmpty) {
        b.writeln('> $summary');
        b.writeln();
      }

      final article = (e['ai_article'] as String?)?.trim();
      final raw = (e['raw_text'] as String?) ?? '';
      final body = (article == null || article.isEmpty) ? raw : article;
      b.writeln(_withImageLinks(body, attById));
      b.writeln();
      if (article != null && article.isNotEmpty) {
        b.writeln('<details><summary>原文</summary>');
        b.writeln();
        // 原文里的图片引用换成 [图片]：整理稿里已经贴过图了，别重复贴
        b.writeln(_stripImages(raw));
        b.writeln();
        b.writeln('</details>');
        b.writeln();
      }

      final sch = schByEntry[e['id']] ?? const [];
      if (sch.isNotEmpty) {
        b.writeln('### 日程');
        b.writeln();
        for (final s in sch) {
          final done = s['status'] == 'done';
          final state = s['confirm_state'] == 'confirmed' ? '已确认' : '待确认';
          final dateStr = (s['local_date'] as String?) ?? '无日期';
          final start = (s['start_min'] as int?) == null ? '' : ' ${minutesToHm(s['start_min'] as int?)}';
          final loc = (s['location'] as String?)?.trim();
          final detail = (s['detail'] as String?)?.trim();
          final extra = [
            if (loc != null && loc.isNotEmpty) loc,
            if (detail != null && detail.isNotEmpty) detail,
          ].join(' · ');
          b.writeln(
              '- [${done ? 'x' : ' '}] $dateStr$start ${s['title']}${extra.isEmpty ? '' : '（$extra）'} · $state');
        }
        b.writeln();
      }
    }
    return b.toString();
  }

  static List<String> _keywords(String? rawJson) {
    if (rawJson == null || rawJson.isEmpty) return const [];
    try {
      final v = jsonDecode(rawJson);
      if (v is List) {
        return v.map((e) => e.toString()).where((e) => e.isNotEmpty).toList();
      }
    } catch (_) {}
    return const [];
  }

  /// ![](att:xxx) → ![](media/...)（相对路径，Obsidian 也能直接显示）
  static String _withImageLinks(String text, Map<String, Map<String, Object?>> attById) {
    return text.replaceAllMapped(RegExp(r'!\[[^\]]*\]\(att:([A-Za-z0-9]+)\)'), (m) {
      final rel = attById[m[1]]?['rel_path'] as String?;
      if (rel == null || rel.isEmpty) return '';
      return '![](media/$rel)';
    });
  }

  /// 原文区的图片只留占位，避免 markdown 里重复贴同一张图
  static String _stripImages(String text) =>
      text.replaceAll(RegExp(r'!\[[^\]]*\]\(att:[A-Za-z0-9]+\)'), '[图片]');

  static String _readme(int entries, int images, bool encrypted) {
    final b = StringBuffer();
    b.writeln('Me 备份包');
    b.writeln();
    b.writeln('条目：$entries 条，图片：$images 张');
    b.writeln('格式：$_schema${encrypted ? '（AES-256 加密，需要密码）' : '（未加密）'}');
    b.writeln();
    b.writeln('内容说明：');
    b.writeln('  diary.json        全部结构化数据（记录、日程、附件索引）。不含 API Key。');
    b.writeln('  markdown/<日期>.md 一天一份，可直接放进 Obsidian vault。');
    b.writeln('  media/            原图，markdown 里的图片路径指向这里。');
    b.writeln();
    b.writeln('放进 Obsidian：把 markdown/ 与 media/ 一起拷进 vault 的同一个目录即可。');
    return b.toString();
  }
}

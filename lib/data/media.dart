import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../util/ulid.dart';
import 'store.dart';

/// 每条记录最多几张图
const int kMaxImagesPerEntry = 9;

/// 压缩目标：长边 2048 / JPEG 85 / 去 EXIF
const int kMaxLongEdge = 2048;
const int kJpegQuality = 85;

/// 正文里的图片引用：![](att:<id>)
final RegExp attRefPattern = RegExp(r'!\[[^\]]*\]\(att:([A-Za-z0-9]+)\)');

/// 编辑态里的可读占位（不参与存库）：[图1] [图2] …
final RegExp markerPattern = RegExp(r'\[图([0-9]{1,2})\]');

/// 存库正文 → 编辑态正文：![](att:id) 换成 [图N]，N = 附件的 sort_key。
String inlineToMarkers(String text, List<Attachment> atts) {
  final byId = {for (final a in atts) a.id: a.sortKey};
  return text.replaceAllMapped(attRefPattern, (m) {
    final n = byId[m[1]];
    return n == null ? '' : '[图$n]';
  });
}

/// 编辑态正文 → 存库正文：[图N] 换成 ![](att:id)。
String markersToInline(String text, List<Attachment> atts) {
  final bySlot = {for (final a in atts) a.sortKey: a.id};
  return text.replaceAllMapped(markerPattern, (m) {
    final n = int.tryParse(m[1] ?? '');
    final id = n == null ? null : bySlot[n];
    return id == null ? '' : '![](att:$id)';
  });
}

/// 发 AI 前的净化：图片引用换成 [图片]，避免模型复述路径。
String inlineToPlainForAi(String text) =>
    text.replaceAll(attRefPattern, '[图片]').replaceAll(markerPattern, '[图片]');

/// 正文是否含图片引用
bool hasInlineImage(String text) => attRefPattern.hasMatch(text);

class MediaService {
  MediaService._();
  static final MediaService i = MediaService._();

  Directory? _root;

  Future<Directory> root() async {
    final cached = _root;
    if (cached != null) return cached;
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(base.path, 'media'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    _root = dir;
    return dir;
  }

  /// 相对路径 → 绝对路径
  Future<String> absolutePath(String relPath) async {
    final r = await root();
    return p.join(r.path, relPath);
  }

  /// 相对路径对应的文件
  Future<File> fileOf(String relPath) async => File(await absolutePath(relPath));

  /// 备份恢复用：把字节写回 media/<relPath>，必要时建目录
  Future<File> writeBytesAt(String relPath, List<int> bytes) async {
    final r = await root();
    final f = File(p.join(r.path, relPath));
    await f.parent.create(recursive: true);
    await f.writeAsBytes(bytes, flush: true);
    return f;
  }

  /// 读附件文件字节（用于打包导出）
  Future<Uint8List?> readAttachmentBytes(Attachment a) async {
    try {
      final f = await fileOf(a.relPath);
      if (!await f.exists()) return null;
      return await f.readAsBytes();
    } catch (_) {
      return null;
    }
  }

  /// 选图后调用：压缩落盘 + 写 attachment 行。返回 null 表示失败。
  Future<Attachment?> addImage({
    required String entryId,
    required String sourcePath,
    required int sortKey,
  }) async {
    final r = await root();
    final id = newId();
    final relDir = p.join('entries', entryId);
    final dir = Directory(p.join(r.path, relDir));
    if (!await dir.exists()) await dir.create(recursive: true);
    final relPath = p.join(relDir, 'img_$id.jpg');
    final destPath = p.join(r.path, relPath);

    final meta = await compute(_compressImage, <String>[sourcePath, destPath]);
    if (meta == null) return null;

    final a = Attachment(
      id: id,
      entryId: entryId,
      relPath: relPath,
      mime: 'image/jpeg',
      bytes: meta['bytes'] as int,
      width: meta['width'] as int,
      height: meta['height'] as int,
      sha256: meta['sha256'] as String,
      inline: 1,
      sortKey: sortKey,
      createdAt: DateTime.now().millisecondsSinceEpoch,
    );
    await Repo.i.insertAttachment(a);
    return a;
  }

  /// 物理删除一个附件文件
  Future<void> deleteFile(Attachment a) async {
    try {
      final f = await fileOf(a.relPath);
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }

  /// 清掉待真删附件（行 + 文件），返回清理数量
  Future<int> cleanupOrphans() async {
    final list = await Repo.i.purgeableAttachments();
    var n = 0;
    for (final a in list) {
      await deleteFile(a);
      await Repo.i.hardDeleteAttachment(a.id);
      n++;
    }
    // 顺手删掉 entries/ 下已经没有对应附件的空目录
    try {
      final r = await root();
      final entriesDir = Directory(p.join(r.path, 'entries'));
      if (await entriesDir.exists()) {
        await for (final d in entriesDir.list()) {
          if (d is Directory && await d.list().isEmpty) {
            await d.delete();
          }
        }
      }
    } catch (_) {}
    return n;
  }

  /// 图片总占用字节
  Future<int> totalBytes() async {
    final r = await root();
    var total = 0;
    try {
      await for (final f in r.list(recursive: true)) {
        if (f is File) total += await f.length();
      }
    } catch (_) {}
    return total;
  }

  /// 清空全部图片文件（配合「清空全部数据」）
  Future<void> wipeMedia() async {
    try {
      final r = await root();
      if (await r.exists()) await r.delete(recursive: true);
      _root = null;
    } catch (_) {}
  }

  /// 找一个没被占用的槽位（1..9）
  int nextSlot(Iterable<int> used) {
    final set = used.toSet();
    for (var i = 1; i <= kMaxImagesPerEntry; i++) {
      if (!set.contains(i)) return i;
    }
    return -1;
  }
}

/// 后台 isolate：解码 → 应用 EXIF 方向 → 缩到长边 2048 → JPEG 85（encodeJpg 不写 EXIF）
Map<String, Object?>? _compressImage(List<String> args) {
  try {
    final src = File(args[0]);
    if (!src.existsSync()) return null;
    final raw = src.readAsBytesSync();
    var image = img.decodeImage(raw);
    if (image == null) return null;
    image = img.bakeOrientation(image);
    final longEdge = image.width >= image.height ? image.width : image.height;
    if (longEdge > kMaxLongEdge) {
      final scale = kMaxLongEdge / longEdge;
      image = img.copyResize(
        image,
        width: (image.width * scale).round(),
        height: (image.height * scale).round(),
        interpolation: img.Interpolation.average,
      );
    }
    final Uint8List jpg = img.encodeJpg(image, quality: kJpegQuality);
    File(args[1]).writeAsBytesSync(jpg);
    return <String, Object?>{
      'width': image.width,
      'height': image.height,
      'bytes': jpg.length,
      'sha256': sha256.convert(jpg).toString(),
    };
  } catch (e) {
    debugPrint('compress failed: $e');
    return null;
  }
}

import 'dart:io';

import 'package:flutter/material.dart';

import '../app/theme.dart';
import '../data/media.dart';
import '../data/store.dart';

/// 展示正文：极简 Markdown（标题 / 列表 / 引用 / 粗体）+ 内联图片。
/// 图片引用 ![](att:<id>) 会被替换成真实照片块，正文因此可读。
class RichBody extends StatelessWidget {
  const RichBody({
    super.key,
    required this.text,
    required this.attachments,
    this.fontSize = 17,
    this.lineHeight = 1.75,
    this.selectable = true,
    this.onTapImage,
  });

  final String text;
  /// id → 附件
  final Map<String, Attachment> attachments;
  final double fontSize;
  final double lineHeight;
  final bool selectable;
  final void Function(Attachment a, List<Attachment> ordered)? onTapImage;

  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    final blocks = _parse(text);
    final ordered = attachments.values.toList()..sort((a, b) => a.sortKey - b.sortKey);

    final children = <Widget>[];
    for (final b in blocks) {
      switch (b.kind) {
        case _BlockKind.heading:
          children.add(Padding(
            padding: const EdgeInsets.only(top: 10, bottom: 4),
            child: _text(b.text, b.level == 1 ? 20.0 : 18.0, 1.45, FontWeight.w600),
          ));
          break;
        case _BlockKind.bullet:
          children.add(Padding(
            padding: const EdgeInsets.only(left: 2, bottom: 2),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 14,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text('·',
                        style: TextStyle(fontSize: fontSize, height: lineHeight, color: p.muted)),
                  ),
                ),
                Expanded(child: _text(b.text, fontSize, lineHeight, null)),
              ],
            ),
          ));
          break;
        case _BlockKind.quote:
          children.add(Container(
            margin: const EdgeInsets.symmetric(vertical: 4),
            padding: const EdgeInsets.only(left: 10),
            decoration: BoxDecoration(
              border: Border(left: BorderSide(color: p.line, width: 2)),
            ),
            child: _text(b.text, fontSize - 1, lineHeight, null, color: p.muted),
          ));
          break;
        case _BlockKind.image:
          final a = attachments[b.imageId];
          if (a == null) {
            children.add(Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(children: [
                Icon(Icons.image_not_supported_outlined, size: 14, color: p.muted),
                const SizedBox(width: 6),
                Text('图片已删除', style: TextStyle(fontSize: 12, color: p.muted)),
              ]),
            ));
          } else {
            children.add(Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: AttachmentImage(
                attachment: a,
                onTap: onTapImage == null ? null : () => onTapImage!(a, ordered),
              ),
            ));
          }
          break;
        case _BlockKind.paragraph:
          children.add(Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: _text(b.text, fontSize, lineHeight, null),
          ));
          break;
        case _BlockKind.gap:
          children.add(const SizedBox(height: 8));
          break;
      }
    }

    // 正文里没被引用的图片（用户把占位符删了）追加在末尾，避免图丢失
    final referenced = blocks.where((b) => b.kind == _BlockKind.image).map((b) => b.imageId).toSet();
    final unreferenced = ordered.where((a) => !referenced.contains(a.id)).toList();
    if (unreferenced.isNotEmpty) {
      children.add(const SizedBox(height: 8));
      children.add(Wrap(
        spacing: 6,
        runSpacing: 6,
        children: unreferenced
            .map((a) => SizedBox(
                  width: 96,
                  height: 96,
                  child: AttachmentImage(
                    attachment: a,
                    onTap: onTapImage == null ? null : () => onTapImage!(a, ordered),
                  ),
                ))
            .toList(),
      ));
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: children);
  }

  Widget _text(String s, double size, double height, FontWeight? weight, {Color? color}) {
    final span = TextSpan(
      children: _inline(s, size, height, color, weight),
    );
    final style = TextStyle(fontSize: size, height: height, color: color, fontWeight: weight);
    if (!selectable) {
      return Text.rich(span, style: style);
    }
    return SelectableText.rich(span, style: style);
  }

  /// 只处理 **粗体** 与 *斜体*，其余原样
  List<InlineSpan> _inline(String s, double size, double height, Color? color, FontWeight? weight) {
    final out = <InlineSpan>[];
    final re = RegExp(r'\*\*([^*]+)\*\*|\*([^*]+)\*');
    var last = 0;
    for (final m in re.allMatches(s)) {
      if (m.start > last) out.add(TextSpan(text: s.substring(last, m.start)));
      if (m.group(1) != null) {
        out.add(TextSpan(text: m.group(1), style: const TextStyle(fontWeight: FontWeight.w600)));
      } else {
        out.add(TextSpan(text: m.group(2), style: const TextStyle(fontStyle: FontStyle.italic)));
      }
      last = m.end;
    }
    if (last < s.length) out.add(TextSpan(text: s.substring(last)));
    return out;
  }
}

enum _BlockKind { paragraph, heading, bullet, quote, image, gap }

class _Block {
  _Block(this.kind, {this.text = '', this.level = 2, this.imageId = ''});
  final _BlockKind kind;
  final String text;
  final int level;
  final String imageId;
}

List<_Block> _parse(String src) {
  final out = <_Block>[];
  final lines = src.split('\n');
  for (var raw in lines) {
    final line = raw.replaceAll('\r', '');
    final t = line.trim();
    if (t.isEmpty) {
      out.add(_Block(_BlockKind.gap));
      continue;
    }
    // 整行就是一个图片引用
    final only = RegExp(r'^!\[[^\]]*\]\(att:([A-Za-z0-9]+)\)$').firstMatch(t);
    if (only != null) {
      out.add(_Block(_BlockKind.image, imageId: only.group(1)!));
      continue;
    }
    // 行内夹着图片引用：拆成 文本段 + 图 + 文本段
    final refs = attRefPattern.allMatches(line).toList();
    if (refs.isNotEmpty) {
      var cursor = 0;
      for (final m in refs) {
        final before = line.substring(cursor, m.start).trim();
        if (before.isNotEmpty) out.add(_Block(_BlockKind.paragraph, text: before));
        out.add(_Block(_BlockKind.image, imageId: m.group(1)!));
        cursor = m.end;
      }
      final after = line.substring(cursor).trim();
      if (after.isNotEmpty) out.add(_Block(_BlockKind.paragraph, text: after));
      continue;
    }
    if (t.startsWith('### ')) {
      out.add(_Block(_BlockKind.heading, level: 3, text: t.substring(4)));
    } else if (t.startsWith('## ')) {
      out.add(_Block(_BlockKind.heading, level: 2, text: t.substring(3)));
    } else if (t.startsWith('# ')) {
      out.add(_Block(_BlockKind.heading, level: 1, text: t.substring(2)));
    } else if (t.startsWith('> ')) {
      out.add(_Block(_BlockKind.quote, text: t.substring(2)));
    } else if (t.startsWith('- ') || t.startsWith('* ') || t.startsWith('• ')) {
      out.add(_Block(_BlockKind.bullet, text: t.substring(2)));
    } else {
      out.add(_Block(_BlockKind.paragraph, text: t));
    }
  }
  return out;
}

/// 一张本地附件图片，自动解析绝对路径；文件缺失时显示破图占位。
class AttachmentImage extends StatefulWidget {
  const AttachmentImage({super.key, required this.attachment, this.onTap, this.fit});

  final Attachment attachment;
  final VoidCallback? onTap;
  final BoxFit? fit;

  @override
  State<AttachmentImage> createState() => _AttachmentImageState();
}

class _AttachmentImageState extends State<AttachmentImage> {
  static final Map<String, String> _pathCache = {};
  String? _path;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  Future<void> _resolve() async {
    final cached = _pathCache[widget.attachment.relPath];
    if (cached != null) {
      if (mounted) setState(() => _path = cached);
      return;
    }
    final abs = await MediaService.i.absolutePath(widget.attachment.relPath);
    _pathCache[widget.attachment.relPath] = abs;
    if (mounted) setState(() => _path = abs);
  }

  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    final path = _path;
    if (path == null) {
      return AspectRatio(
        aspectRatio: 4 / 3,
        child: Container(
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(Radii.card),
            border: Border.all(color: p.line, width: 0.7),
          ),
          child: Center(
            child: SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 1.6, color: p.line),
            ),
          ),
        ),
      );
    }
    final file = File(path);
    final clip = ClipRRect(
      borderRadius: BorderRadius.circular(Radii.card),
      child: Image.file(
        file,
        fit: widget.fit ?? BoxFit.cover,
        width: double.infinity,
        errorBuilder: (c, e, s) => AspectRatio(
          aspectRatio: 4 / 3,
          child: Container(
            color: p.surface,
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.broken_image_outlined, size: 22, color: p.line),
                  const SizedBox(height: 4),
                  Text('图片丢失', style: TextStyle(fontSize: 11, color: p.muted)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    final tapped = widget.onTap == null
        ? clip
        : GestureDetector(onTap: widget.onTap, child: clip);
    return tapped;
  }
}

/// 全屏看图：左右滑动在本文所有图片间切换。
Future<void> showImageViewer(
  BuildContext context,
  List<Attachment> ordered,
  Attachment start,
) async {
  var index = ordered.indexWhere((a) => a.id == start.id);
  if (index < 0) index = 0;
  final controller = PageController(initialPage: index);
  await showDialog<void>(
    context: context,
    barrierColor: Colors.black87,
    builder: (ctx) {
      var current = index;
      return Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: EdgeInsets.zero,
        child: StatefulBuilder(
          builder: (c, setLocal) => Stack(
            children: [
              PageView.builder(
                controller: controller,
                itemCount: ordered.length,
                onPageChanged: (i) => setLocal(() => current = i),
                itemBuilder: (c2, i) => InteractiveViewer(
                  maxScale: 4,
                  child: Center(
                    child: _FullImage(attachment: ordered[i]),
                  ),
                ),
              ),
              Positioned(
                top: 40,
                right: 12,
                child: IconButton(
                  onPressed: () => Navigator.pop(ctx),
                  icon: const Icon(Icons.close, color: Colors.white),
                ),
              ),
              if (ordered.length > 1)
                Positioned(
                  bottom: 40,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: Text('${current + 1} / ${ordered.length}',
                        style: const TextStyle(color: Colors.white70, fontSize: 12)),
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
  controller.dispose();
}

class _FullImage extends StatefulWidget {
  const _FullImage({required this.attachment});
  final Attachment attachment;

  @override
  State<_FullImage> createState() => _FullImageState();
}

class _FullImageState extends State<_FullImage> {
  String? _path;

  @override
  void initState() {
    super.initState();
    MediaService.i.absolutePath(widget.attachment.relPath).then((v) {
      if (mounted) setState(() => _path = v);
    });
  }

  @override
  Widget build(BuildContext context) {
    final path = _path;
    if (path == null) {
      return const SizedBox(
        width: 40,
        height: 40,
        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white38),
      );
    }
    return Image.file(File(path), fit: BoxFit.contain);
  }
}

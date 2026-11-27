import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../app/theme.dart';
import '../data/backup.dart';
import '../data/backup_codec.dart';

class BackupPage extends StatefulWidget {
  const BackupPage({super.key});

  @override
  State<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends State<BackupPage> {
  final _pwd = TextEditingController();
  final _pwd2 = TextEditingController();
  bool _withPassword = false;
  bool _busy = false;
  String? _message;
  ExportResult? _last;

  @override
  void dispose() {
    _pwd.dispose();
    _pwd2.dispose();
    super.dispose();
  }

  Future<void> _export() async {
    if (_withPassword) {
      final a = _pwd.text.trim();
      if (a.length < 4) {
        setState(() => _message = '密码至少 4 位，忘了就打不开了');
        return;
      }
      if (a != _pwd2.text.trim()) {
        setState(() => _message = '两次密码不一样');
        return;
      }
    }
    setState(() {
      _busy = true;
      _message = null;
      _last = null;
    });
    try {
      final r = await BackupService.export(password: _withPassword ? _pwd.text.trim() : null);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _last = r;
        _message = '导出完成：${r.entries} 条记录、${r.images} 张图片，${r.sizeLabel}';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _message = '导出失败：$e';
      });
    }
  }

  Future<void> _share() async {
    final r = _last;
    if (r == null) return;
    try {
      await SharePlus.instance.share(ShareParams(
        files: [XFile(r.path)],
        subject: '日记备份',
      ));
    } catch (e) {
      if (!mounted) return;
      setState(() => _message = '这个系统分享不了文件：$e');
    }
  }

  Future<void> _import() async {
    setState(() {
      _busy = true;
      _message = null;
      _last = null;
    });
    try {
      final picked = await FilePicker.pickFile(type: FileType.any);
      if (picked == null) {
        setState(() => _busy = false);
        return;
      }
      Uint8List bytes;
      try {
        bytes = await picked.xFile.readAsBytes();
      } catch (_) {
        setState(() {
          _busy = false;
          _message = '这个文件读不出来（${picked.name}）';
        });
        return;
      }

      String? password;
      if (BackupCodec.isEncrypted(bytes)) {
        password = await _askPassword();
        if (password == null) {
          setState(() => _busy = false);
          return;
        }
      }

      final r = await BackupService.importBytes(bytes, password: password);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _message = '导入完成：新增 ${r.entries} 条记录、${r.schedules} 条日程、${r.images} 张图片'
            '${r.skipped > 0 ? '；跳过 ${r.skipped} 条已存在的记录' : ''}';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _message = e is BackupError ? e.message : '导入失败：$e';
      });
    }
  }

  Future<String?> _askPassword() async {
    final c = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('备份包有密码'),
        content: TextField(
          controller: c,
          autofocus: true,
          obscureText: true,
          decoration: const InputDecoration(hintText: '输入密码'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('确定')),
        ],
      ),
    );
    final v = c.text.trim();
    c.dispose();
    if (ok != true || v.isEmpty) return null;
    return v;
  }

  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    return Scaffold(
      appBar: AppBar(title: const Text('备份与导出')),
      body: ListView(
        padding: const EdgeInsets.all(Gap.l),
        children: [
          Text('导出', style: TextStyle(fontSize: 13, color: p.muted)),
          const SizedBox(height: Gap.s),
          Container(
            padding: const EdgeInsets.all(Gap.m),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(Radii.card),
              border: Border.all(color: p.line, width: 0.8),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '一个压缩包带走全部：结构化数据 diary.json、一天一份的 Markdown、原图。'
                  'Markdown 可以直接放进 Obsidian。API Key 不会被打包。',
                  style: TextStyle(fontSize: 12, color: p.muted, height: 1.6),
                ),
                const SizedBox(height: Gap.m),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _withPassword,
                  onChanged: _busy
                      ? null
                      : (v) => setState(() {
                            _withPassword = v;
                            _message = null;
                          }),
                  title: const Text('用密码加密', style: TextStyle(fontSize: 14)),
                  subtitle: Text('AES-256；密码丢了就打不开，没有找回',
                      style: TextStyle(fontSize: 11, color: p.muted)),
                ),
                if (_withPassword) ...[
                  TextField(
                    controller: _pwd,
                    obscureText: true,
                    style: const TextStyle(fontSize: 14),
                    decoration: const InputDecoration(hintText: '密码（至少 4 位）', isDense: true),
                  ),
                  const SizedBox(height: Gap.s),
                  TextField(
                    controller: _pwd2,
                    obscureText: true,
                    style: const TextStyle(fontSize: 14),
                    decoration: const InputDecoration(hintText: '再输一次', isDense: true),
                  ),
                ],
                const SizedBox(height: Gap.m),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _busy ? null : _export,
                        icon: const Icon(Icons.archive_outlined, size: 16),
                        label: Text(_busy ? '正在打包…' : '导出备份包'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (_last != null) ...[
            const SizedBox(height: Gap.m),
            OutlinedButton.icon(
              onPressed: _share,
              icon: const Icon(Icons.ios_share, size: 16),
              label: const Text('分享 / 保存到别处'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(double.infinity, 44),
                foregroundColor: p.text,
                side: BorderSide(color: p.line),
              ),
            ),
            const SizedBox(height: Gap.xs),
            Text(
              _last!.path.split(RegExp(r'[\\/]')).last,
              style: TextStyle(fontSize: 11, color: p.muted),
            ),
          ],
          const SizedBox(height: Gap.xl),
          Text('恢复', style: TextStyle(fontSize: 13, color: p.muted)),
          const SizedBox(height: Gap.s),
          Container(
            padding: const EdgeInsets.all(Gap.m),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(Radii.card),
              border: Border.all(color: p.line, width: 0.8),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '选一个备份包（.diaryx 或 .zip）导回来。只补不覆盖：'
                  '手机里已有同一条记录时跳过，不会冲掉你现在的内容。',
                  style: TextStyle(fontSize: 12, color: p.muted, height: 1.6),
                ),
                const SizedBox(height: Gap.m),
                OutlinedButton.icon(
                  onPressed: _busy ? null : _import,
                  icon: const Icon(Icons.unarchive_outlined, size: 16),
                  label: const Text('选择文件导入'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(double.infinity, 44),
                    foregroundColor: p.text,
                    side: BorderSide(color: p.line),
                  ),
                ),
              ],
            ),
          ),
          if (_message != null)
            Padding(
              padding: const EdgeInsets.only(top: Gap.m),
              child: Text(
                _message!,
                style: TextStyle(fontSize: 12, color: p.text, height: 1.6),
              ),
            ),
          const SizedBox(height: Gap.xl),
          Text(
            '导出文件先存在 App 私有目录，点「分享」再发到网盘、微信或电脑。'
            '备份包里有你的原文、图片和日程，别随手发给别人。',
            style: TextStyle(fontSize: 11, color: p.muted, height: 1.7),
          ),
        ],
      ),
    );
  }
}

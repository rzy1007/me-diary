import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../app/notice.dart';
import '../app/theme.dart';
import '../app/version.dart';
import '../data/media.dart';
import '../data/store.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  int _imageBytes = 0;

  @override
  void initState() {
    super.initState();
    dataVersion.addListener(_refreshUsage);
    _refreshUsage();
  }

  @override
  void dispose() {
    dataVersion.removeListener(_refreshUsage);
    super.dispose();
  }

  Future<void> _refreshUsage() async {
    final b = await MediaService.i.totalBytes();
    if (!mounted) return;
    setState(() => _imageBytes = b);
  }

  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: ListView(
        children: [
          _Tile(
            icon: Icons.auto_awesome,
            title: 'AI 整理',
            subtitle: 'API 地址、密钥、模型',
            onTap: () => context.push('/settings/ai'),
          ),
          _Tile(
            icon: Icons.archive_outlined,
            title: '备份与导出',
            subtitle: '打包成 zip（可加密）· Markdown 可进 Obsidian · 也能导回来',
            onTap: () => context.push('/settings/backup'),
          ),
          _Tile(
            icon: Icons.wb_sunny_outlined,
            title: '天气',
            subtitle: '首页右上角的天气图标 · 选城市',
            onTap: () => context.push('/settings/weather'),
          ),
          _Tile(
            icon: Icons.insights_outlined,
            title: '统计',
            onTap: () => context.push('/stats'),
          ),
          _Tile(
            icon: Icons.search,
            title: '搜索',
            onTap: () => context.push('/search'),
          ),
          _Tile(
            icon: Icons.photo_library_outlined,
            title: '本地图片占用',
            subtitle: '${_fmtBytes(_imageBytes)} · 点击清理回收站与草稿遗留图片',
            onTap: () => _cleanup(context),
          ),
          const Divider(indent: Gap.l, endIndent: Gap.l),
          _Tile(
            icon: Icons.privacy_tip_outlined,
            title: '数据与隐私',
            subtitle: '全部数据只存在本机，图片永不上传',
            onTap: () => showDialog(
              context: context,
              builder: (c) => AlertDialog(
                title: const Text('数据与隐私'),
                content: const Text(
                  'App 没有自己的服务器，不做账号、不做云同步、不接统计 SDK。\n\n'
                  '唯一的外发点：当你点击「AI 整理」时，这一条记录的正文（图片替换成「[图片]」）会发送到你自己配置的阿里云百炼接口。图片文件、日程、其它记录都不会离开设备。\n\n'
                  '卸载 App 即清除全部数据。',
                  style: TextStyle(fontSize: 14, height: 1.6),
                ),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(c), child: const Text('知道了')),
                ],
              ),
            ),
          ),
          _Tile(
            icon: Icons.delete_outline,
            title: '清空全部数据',
            danger: true,
            onTap: () => _confirmWipe(context),
          ),
          const SizedBox(height: Gap.xl),
          Center(
            child: Text('Me v$kAppVersion', style: TextStyle(fontSize: 12, color: p.muted)),
          ),
          const SizedBox(height: Gap.xl),
        ],
      ),
    );
  }

  static String _fmtBytes(int b) {
    if (b < 1024) return '$b B';
    if (b < 1024 * 1024) return '${(b / 1024).toStringAsFixed(0)} KB';
    return '${(b / 1024 / 1024).toStringAsFixed(1)} MB';
  }

  Future<void> _cleanup(BuildContext context) async {
    final before = _imageBytes;
    final n = await MediaService.i.cleanupOrphans();
    await _refreshUsage();
    if (!context.mounted) return;
    Notice.show(n == 0
        ? '没有可清理的图片（${_fmtBytes(before)}）'
        : '清理了 $n 张图片，释放 ${_fmtBytes(before - _imageBytes)}');
  }

  Future<void> _confirmWipe(BuildContext context) async {
    final controller = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('清空全部数据？'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('所有记录、日程、图片都会被删除，无法恢复。请输入「删除」确认。'),
            const SizedBox(height: Gap.m),
            TextField(
              controller: controller,
              autofocus: true,
              decoration: const InputDecoration(hintText: '删除'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('取消')),
          TextButton(
            onPressed: () => Navigator.pop(c, controller.text.trim() == '删除'),
            child: const Text('确认清空', style: TextStyle(color: Color(0xFFA5453B))),
          ),
        ],
      ),
    );
    if (ok == true) {
      await Repo.i.wipeAll();
      await MediaService.i.wipeMedia();
      await _refreshUsage();
    }
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.icon,
    required this.title,
    this.subtitle,
    this.onTap,
    this.danger = false,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    return ListTile(
      leading: Icon(icon, size: 20, color: danger ? p.danger : p.muted),
      title: Text(title,
          style: TextStyle(fontSize: 15, color: danger ? p.danger : p.text)),
      subtitle: subtitle == null
          ? null
          : Text(subtitle!, style: TextStyle(fontSize: 12, color: p.muted)),
      trailing: Icon(Icons.chevron_right, size: 18, color: p.line),
      onTap: onTap,
    );
  }
}

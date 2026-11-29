import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'theme.dart';

class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.location, required this.child});

  final String location;
  final Widget child;

  int get _index {
    if (location.startsWith('/timeline')) return 1;
    if (location.startsWith('/timetable')) return 2;
    return 0;
  }

  void _openDrawerItem(BuildContext context, String route) {
    Navigator.of(context).pop();
    context.push(route);
  }

  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    return Scaffold(
      drawer: Drawer(
        backgroundColor: p.bg,
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.symmetric(vertical: Gap.l),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(Gap.l, Gap.s, Gap.l, Gap.l),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Me', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: p.text)),
                    const SizedBox(height: 2),
                    Text('记录 · 整理 · 日程',
                        style: TextStyle(fontSize: 12, color: p.muted, letterSpacing: 0.5)),
                  ],
                ),
              ),
              _DrawerTile(icon: Icons.search, label: '搜索', onTap: () => _openDrawerItem(context, '/search')),
              _DrawerTile(icon: Icons.insights_outlined, label: '统计', onTap: () => _openDrawerItem(context, '/stats')),
              _DrawerTile(icon: Icons.settings_outlined, label: '设置', onTap: () => _openDrawerItem(context, '/settings')),
              const Divider(indent: Gap.l, endIndent: Gap.l),
              _DrawerTile(
                icon: Icons.inbox_outlined,
                label: '待确认日程',
                onTap: () => _openDrawerItem(context, '/inbox'),
              ),
              _DrawerTile(
                icon: Icons.add_task,
                label: '添加日程',
                onTap: () => _openDrawerItem(context, '/schedule/new'),
              ),
              _DrawerTile(
                icon: Icons.delete_outline,
                label: '回收站',
                onTap: () => _openDrawerItem(context, '/trash'),
              ),
            ],
          ),
        ),
      ),
      body: child,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) =>
            context.go(const ['/', '/timeline', '/timetable'][i]),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.today_outlined), selectedIcon: Icon(Icons.today), label: '首页'),
          NavigationDestination(icon: Icon(Icons.view_agenda_outlined), selectedIcon: Icon(Icons.view_agenda), label: '时间线'),
          NavigationDestination(icon: Icon(Icons.calendar_view_week_outlined), selectedIcon: Icon(Icons.calendar_view_week), label: '课表'),
        ],
      ),
    );
  }
}

class _DrawerTile extends StatelessWidget {
  const _DrawerTile({required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    return ListTile(
      dense: true,
      leading: Icon(icon, size: 20, color: p.muted),
      title: Text(label, style: TextStyle(fontSize: 15, color: p.text)),
      onTap: onTap,
      contentPadding: const EdgeInsets.symmetric(horizontal: Gap.l),
    );
  }
}

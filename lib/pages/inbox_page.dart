import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../app/theme.dart';
import '../data/store.dart';
import '../util/fmt.dart';
import '../widgets/common.dart';

class InboxPage extends StatefulWidget {
  const InboxPage({super.key});

  @override
  State<InboxPage> createState() => _InboxPageState();
}

class _InboxPageState extends State<InboxPage> {
  bool _loading = true;
  List<Schedule> _items = const [];

  @override
  void initState() {
    super.initState();
    dataVersion.addListener(_reload);
    _reload();
  }

  @override
  void dispose() {
    dataVersion.removeListener(_reload);
    super.dispose();
  }

  Future<void> _reload() async {
    final list = await Repo.i.pending();
    if (!mounted) return;
    setState(() {
      _items = list;
      _loading = false;
    });
  }

  Future<void> _confirmAllOf(String? date) async {
    for (final s in _items.where((e) => e.localDate == date)) {
      await Repo.i.confirmSchedule(s.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    final groups = <String, List<Schedule>>{};
    for (final s in _items) {
      groups.putIfAbsent(s.localDate ?? '无日期', () => []).add(s);
    }
    final keys = groups.keys.toList();

    return Scaffold(
      appBar: AppBar(title: const Text('待确认')),
      body: _loading
          ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
          : _items.isEmpty
              ? const EmptyView(text: '没有待确认的日程', icon: Icons.done_all)
              : ListView(
                  padding: const EdgeInsets.only(bottom: Gap.xl),
                  children: [
                    for (final k in keys) ...[
                      SectionHeader(
                        title: k == '无日期' ? '无日期' : relativeDay(k),
                        count: groups[k]!.length,
                        actionLabel: '全部确认',
                        accent: p.pending,
                        onAction: () => _confirmAllOf(k == '无日期' ? null : k),
                      ),
                      ...groups[k]!.map((s) => ScheduleRow(
                            schedule: s,
                            showActions: true,
                            onConfirm: () => Repo.i.confirmSchedule(s.id),
                            onIgnore: () => Repo.i.ignoreSchedule(s.id),
                            onTap: () => context.push('/schedule/${s.id}'),
                          )),
                    ],
                  ],
                ),
    );
  }
}

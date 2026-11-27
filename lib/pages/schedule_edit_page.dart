import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../app/notice.dart';
import '../app/theme.dart';
import '../data/store.dart';
import '../util/fmt.dart';
import '../util/ulid.dart';

/// 新建 / 编辑一条日程。手动添加的日程直接是「已确认」，
/// 因为它不是 AI 猜的；AI 抽出来的一律还是待确认。
class ScheduleEditPage extends StatefulWidget {
  const ScheduleEditPage({super.key, this.scheduleId, this.entryId});

  final String? scheduleId;
  final String? entryId;

  @override
  State<ScheduleEditPage> createState() => _ScheduleEditPageState();
}

class _ScheduleEditPageState extends State<ScheduleEditPage> {
  final _title = TextEditingController();
  final _location = TextEditingController();
  final _detail = TextEditingController();

  Schedule? _existing;
  bool _loading = true;
  String? _date; // null = 无日期
  int? _startMin;
  int? _endMin;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final id = widget.scheduleId;
    if (id != null) {
      final s = await Repo.i.scheduleById(id);
      if (s != null) {
        _existing = s;
        _title.text = s.title;
        _location.text = s.location ?? '';
        _detail.text = s.detail ?? '';
        _date = s.localDate;
        _startMin = s.startMin;
        _endMin = s.endMin;
      }
    } else {
      _date = todayKey();
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date == null ? DateTime.now() : parseDateKey(_date!),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null) setState(() => _date = dateKey(picked));
  }

  Future<void> _pickTime({required bool isStart}) async {
    final initial = isStart ? _startMin : _endMin;
    final picked = await showTimePicker(
      context: context,
      initialTime: initial == null
          ? const TimeOfDay(hour: 9, minute: 0)
          : TimeOfDay(hour: initial ~/ 60, minute: initial % 60),
    );
    if (picked == null) return;
    setState(() {
      final m = picked.hour * 60 + picked.minute;
      if (isStart) {
        _startMin = m;
        if (_endMin != null && _endMin! <= m) _endMin = null;
      } else {
        _endMin = m;
      }
    });
  }

  Future<void> _save() async {
    final t = _title.text.trim();
    if (t.isEmpty) {
      Notice.show('先写个事项名');
      return;
    }
    final now = nowMs();
    final existing = _existing;
    final String gran;
    if (_date == null) {
      gran = 'fuzzy';
    } else if (_startMin != null) {
      gran = 'exact';
    } else {
      gran = 'day';
    }

    if (existing == null) {
      await Repo.i.insertSchedule(Schedule(
        id: newId(),
        entryId: widget.entryId,
        localDate: _date,
        startMin: _startMin,
        endMin: _endMin,
        granularity: gran,
        title: t,
        detail: _opt(_detail.text),
        location: _opt(_location.text),
        confirmState: 'confirmed',
        source: 'manual',
        confidence: 1.0,
        status: 'pending',
        createdAt: now,
        updatedAt: now,
        confirmedAt: now,
      ));
    } else {
      existing
        ..title = t
        ..localDate = _date
        ..startMin = _startMin
        ..endMin = _endMin
        ..granularity = gran
        ..detail = _opt(_detail.text)
        ..location = _opt(_location.text);
      await Repo.i.updateScheduleRow(existing);
    }
    if (!mounted) return;
    context.pop();
  }

  Future<void> _delete() async {
    final id = widget.scheduleId;
    if (id == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('删除这条日程？'),
        content: const Text('只删这条日程，记录本身还在。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('取消')),
          TextButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text('删除', style: TextStyle(color: paletteOf(context).danger))),
        ],
      ),
    );
    if (ok != true) return;
    await Repo.i.deleteSchedule(id);
    if (!mounted) return;
    context.pop();
    Notice.undo('日程已删除', onUndo: () => Repo.i.restoreSchedule(id));
  }

  static String? _opt(String s) {
    final t = s.trim();
    return t.isEmpty ? null : t;
  }

  @override
  void dispose() {
    _title.dispose();
    _location.dispose();
    _detail.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    final isEdit = widget.scheduleId != null;
    return Scaffold(
      appBar: AppBar(
        title: Text(isEdit ? '编辑日程' : '添加日程',
            style: TextStyle(fontSize: 16, color: p.text)),
        actions: [
          TextButton(
            onPressed: _loading ? null : _save,
            child: const Text('保存'),
          ),
          const SizedBox(width: Gap.s),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
          : ListView(
              padding: const EdgeInsets.all(Gap.l),
              children: [
                TextField(
                  controller: _title,
                  autofocus: !isEdit,
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                  decoration: const InputDecoration(
                    hintText: '要做什么',
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                  ),
                ),
                const Divider(),
                const SizedBox(height: Gap.s),
                _rowLabel('日期', p),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _chip('今天', _date == todayKey(), () {
                      setState(() => _date = todayKey());
                    }),
                    _chip('明天', _date == _tomorrow(), () {
                      setState(() => _date = _tomorrow());
                    }),
                    _chip(
                      _date == null ? '选择日期' : '${monthDay(parseDateKey(_date!))}',
                      _date != null && _date != todayKey() && _date != _tomorrow(),
                      _pickDate,
                    ),
                    _chip('无日期', _date == null, () {
                      setState(() => _date = null);
                    }),
                  ],
                ),
                const SizedBox(height: Gap.l),
                _rowLabel('时间', p),
                const SizedBox(height: 6),
                Row(
                  children: [
                    _chip(_startMin == null ? '开始' : minutesToHm(_startMin),
                        _startMin != null, () => _pickTime(isStart: true)),
                    const SizedBox(width: 8),
                    _chip(_endMin == null ? '结束（可选）' : minutesToHm(_endMin),
                        _endMin != null, () => _pickTime(isStart: false)),
                    if (_startMin != null)
                      TextButton(
                        onPressed: () => setState(() {
                          _startMin = null;
                          _endMin = null;
                        }),
                        child: const Text('清除', style: TextStyle(fontSize: 12)),
                      ),
                  ],
                ),
                const SizedBox(height: Gap.l),
                TextField(
                  controller: _location,
                  style: const TextStyle(fontSize: 15),
                  decoration: const InputDecoration(hintText: '地点（可选）'),
                ),
                const SizedBox(height: Gap.m),
                TextField(
                  controller: _detail,
                  style: const TextStyle(fontSize: 15),
                  maxLines: 3,
                  minLines: 1,
                  decoration: const InputDecoration(hintText: '补充（可选）'),
                ),
                const SizedBox(height: Gap.xl),
                Text(
                  '手动添加的日程直接生效；AI 从记录里抽出来的日程会先进「待确认」。',
                  style: TextStyle(fontSize: 11, color: p.muted, height: 1.6),
                ),
                if (isEdit && _existing?.entryId != null) ...[
                  const SizedBox(height: Gap.m),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => context.push('/entry/${_existing!.entryId}'),
                      icon: const Icon(Icons.notes_outlined, size: 15),
                      label: const Text('来自哪条记录', style: TextStyle(fontSize: 13)),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(0, 36),
                        padding: EdgeInsets.zero,
                      ),
                    ),
                  ),
                ],
                if (isEdit) ...[
                  const SizedBox(height: Gap.xl),
                  TextButton.icon(
                    onPressed: _delete,
                    icon: const Icon(Icons.delete_outline, size: 17),
                    label: const Text('删除这条日程', style: TextStyle(fontSize: 14)),
                    style: TextButton.styleFrom(
                      foregroundColor: p.danger,
                      minimumSize: const Size(0, 44),
                      alignment: Alignment.centerLeft,
                      padding: EdgeInsets.zero,
                    ),
                  ),
                ],
              ],
            ),
    );
  }

  String _tomorrow() {
    final d = DateTime.now().add(const Duration(days: 1));
    return dateKey(d);
  }

  Widget _rowLabel(String s, Palette p) =>
      Text(s, style: TextStyle(fontSize: 13, color: p.muted));

  Widget _chip(String label, bool active, VoidCallback onTap) {
    final p = paletteOf(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(Radii.chip),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: active ? p.primary.withValues(alpha: 0.12) : p.surface,
          borderRadius: BorderRadius.circular(Radii.chip),
          border: Border.all(color: active ? p.primary : p.line, width: 0.8),
        ),
        child: Text(
          label,
          style: TextStyle(fontSize: 13, color: active ? p.primary : p.text),
        ),
      ),
    );
  }
}

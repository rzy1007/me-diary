import 'package:flutter/material.dart';

import '../app/theme.dart';
import '../data/store.dart';
import '../util/fmt.dart';

class PaperCard extends StatelessWidget {
  const PaperCard({
    super.key,
    required this.child,
    this.padding,
    this.onTap,
    this.onLongPress,
    this.selected = false,
  });

  final Widget child;
  final EdgeInsets? padding;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// 多选态下被选中：描边换成主色、底色淡淡染一层。
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    final inner = Container(
      width: double.infinity,
      padding: padding ?? const EdgeInsets.all(Gap.l),
      decoration: BoxDecoration(
        color: selected ? Color.alphaBlend(p.primary.withValues(alpha: 0.07), p.surface) : p.surface,
        borderRadius: BorderRadius.circular(Radii.card),
        border: Border.all(color: selected ? p.primary : p.line, width: selected ? 1.2 : 0.7),
      ),
      child: child,
    );
    if (onTap == null && onLongPress == null) return inner;
    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      borderRadius: BorderRadius.circular(Radii.card),
      child: inner,
    );
  }
}

class KeywordChips extends StatelessWidget {
  const KeywordChips({super.key, required this.keywords, this.dense = false});

  final List<String> keywords;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    if (keywords.isEmpty) return const SizedBox.shrink();
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: keywords.take(3).map((k) {
        return Container(
          padding: EdgeInsets.symmetric(horizontal: dense ? 6 : 8, vertical: dense ? 2 : 3),
          decoration: BoxDecoration(
            color: p.primary.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(Radii.chip),
          ),
          child: Text(
            k,
            style: TextStyle(fontSize: dense ? 11 : 12, color: p.primary, height: 1.3),
          ),
        );
      }).toList(),
    );
  }
}

class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    required this.title,
    this.count,
    this.actionLabel,
    this.onAction,
    this.accent,
  });

  final String title;
  final int? count;
  final String? actionLabel;
  final VoidCallback? onAction;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(Gap.l, Gap.xl, Gap.m, Gap.s),
      child: Row(
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.6,
              color: accent ?? p.muted,
            ),
          ),
          if (count != null && count! > 0) ...[
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: (accent ?? p.primary).withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text('$count',
                  style: TextStyle(fontSize: 11, color: accent ?? p.primary, height: 1.4)),
            ),
          ],
          const Spacer(),
          if (actionLabel != null)
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(
                minimumSize: const Size(0, 32),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                foregroundColor: p.primary,
              ),
              child: Text(actionLabel!, style: const TextStyle(fontSize: 13)),
            ),
        ],
      ),
    );
  }
}

/// 两态日程行：已确认（实线 ●） / 待确认（虚线 ┊）
class ScheduleRow extends StatelessWidget {
  const ScheduleRow({
    super.key,
    required this.schedule,
    this.onTap,
    this.onToggleDone,
    this.onConfirm,
    this.onIgnore,
    this.showActions = false,
  });

  final Schedule schedule;
  final VoidCallback? onTap;
  final VoidCallback? onToggleDone;
  final VoidCallback? onConfirm;
  final VoidCallback? onIgnore;
  final bool showActions;

  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    final confirmed = schedule.confirmState == 'confirmed';
    final accent = confirmed ? p.primary : p.pending;
    final time = minutesToHm(schedule.startMin);
    final done = schedule.isDone;

    // 左列：今天/无日期显示钟点，其它日子显示「12/2」，都没有就显示破折号
    final isToday = schedule.localDate == todayKey();
    var dateShort = '';
    if (schedule.localDate != null && !isToday) {
      final d = parseDateKey(schedule.localDate!);
      dateShort = '${d.month}/${d.day}';
    }
    final leftLabel = time.isNotEmpty ? time : (dateShort.isNotEmpty ? dateShort : '—');
    // 左边已经显示钟点、但日子不是今天时，把日期补到副标题
    final showDateInSub = time.isNotEmpty && dateShort.isNotEmpty;

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Gap.l, 10, Gap.s, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            SizedBox(
              width: 46,
              child: Text(
                leftLabel,
                style: TextStyle(
                  fontSize: 13,
                  color: leftLabel == '—' ? p.muted : p.text,
                  fontWeight: FontWeight.w500,
                  decoration: done ? TextDecoration.lineThrough : null,
                ),
              ),
            ),
            Container(
              width: 6,
              height: 6,
              margin: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(
                color: confirmed ? accent : Colors.transparent,
                shape: BoxShape.circle,
                border: confirmed ? null : Border.all(color: accent, width: 1.2),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    schedule.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      color: done ? p.muted : p.text,
                      decoration: done ? TextDecoration.lineThrough : null,
                    ),
                  ),
                  if (showDateInSub ||
                      (schedule.location ?? '').isNotEmpty ||
                      (schedule.detail ?? '').isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        [
                          if (showDateInSub) dateShort,
                          if ((schedule.location ?? '').isNotEmpty) schedule.location,
                          if ((schedule.detail ?? '').isNotEmpty) schedule.detail,
                        ].whereType<String>().where((e) => e.isNotEmpty).join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: p.muted),
                      ),
                    ),
                ],
              ),
            ),
            if (showActions && !confirmed) ...[
              _MiniAction(label: '确认', onTap: onConfirm, color: p.primary),
              _MiniAction(label: '忽略', onTap: onIgnore, color: p.muted),
            ] else if (onToggleDone != null)
              IconButton(
                visualDensity: VisualDensity.compact,
                iconSize: 20,
                onPressed: onToggleDone,
                icon: Icon(
                  done ? Icons.check_circle : Icons.radio_button_unchecked,
                  color: done ? p.primary : p.muted,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _MiniAction extends StatelessWidget {
  const _MiniAction({required this.label, this.onTap, required this.color});

  final String label;
  final VoidCallback? onTap;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        foregroundColor: color,
        minimumSize: const Size(0, 34),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      child: Text(label, style: const TextStyle(fontSize: 13)),
    );
  }
}

class EmptyView extends StatelessWidget {
  const EmptyView({super.key, required this.text, this.icon});

  final String text;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40),
      child: Column(
        children: [
          Icon(icon ?? Icons.notes_outlined, size: 28, color: p.line),
          const SizedBox(height: Gap.s),
          Text(text, style: TextStyle(fontSize: 13, color: p.muted)),
        ],
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../app/theme.dart';
import '../data/store.dart';

class StatsPage extends StatefulWidget {
  const StatsPage({super.key});

  @override
  State<StatsPage> createState() => _StatsPageState();
}

class _StatsPageState extends State<StatsPage> {
  Map<String, int> _s = const {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final s = await Repo.i.stats();
    if (!mounted) return;
    setState(() {
      _s = s;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    return Scaffold(
      appBar: AppBar(title: const Text('统计')),
      body: _loading
          ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
          : ListView(
              padding: const EdgeInsets.all(Gap.l),
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _StatCard(label: '写作天数', value: _s['days'] ?? 0, p: p),
                    const SizedBox(width: Gap.m),
                    _StatCard(label: '记录条数', value: _s['entries'] ?? 0, p: p),
                    const SizedBox(width: Gap.m),
                    _StatCard(label: '图片张数', value: _s['images'] ?? 0, p: p),
                  ],
                ),
              ],
            ),
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({required this.label, required this.value, required this.p});

  final String label;
  final int value;
  final Palette p;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 22),
        decoration: BoxDecoration(
          color: p.surface,
          borderRadius: BorderRadius.circular(Radii.card),
          border: Border.all(color: p.line, width: 0.7),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('$value',
                style: TextStyle(fontSize: 26, fontWeight: FontWeight.w600, color: p.primary)),
            const SizedBox(height: 4),
            Text(label, style: TextStyle(fontSize: 12, color: p.muted)),
          ],
        ),
      ),
    );
  }
}

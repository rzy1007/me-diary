import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../app/theme.dart';
import '../data/store.dart';
import '../util/fmt.dart';
import '../widgets/common.dart';

class SearchPage extends StatefulWidget {
  const SearchPage({super.key});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final _controller = TextEditingController();
  Timer? _debounce;
  List<Entry> _results = const [];
  bool _searched = false;

  void _onChanged(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () => _run(v));
  }

  Future<void> _run(String q) async {
    if (q.trim().isEmpty) {
      setState(() {
        _results = const [];
        _searched = false;
      });
      return;
    }
    final r = await Repo.i.search(q.trim());
    if (!mounted) return;
    setState(() {
      _results = r;
      _searched = true;
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    return Scaffold(
      appBar: AppBar(title: const Text('搜索')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Gap.l, 0, Gap.l, Gap.s),
            child: TextField(
              controller: _controller,
              autofocus: true,
              onChanged: _onChanged,
              textInputAction: TextInputAction.search,
              decoration: const InputDecoration(hintText: '搜原文、整理稿、日程标题'),
            ),
          ),
          Expanded(
            child: !_searched
                ? const EmptyView(text: '输入关键词开始搜索', icon: Icons.search)
                : _results.isEmpty
                    ? const EmptyView(text: '没有找到相关记录', icon: Icons.search_off)
                    : ListView.builder(
                        padding: const EdgeInsets.only(bottom: Gap.xl),
                        itemCount: _results.length,
                        itemBuilder: (context, i) {
                          final e = _results[i];
                          final d = parseDateKey(e.localDate);
                          return ListTile(
                            title: Text(e.preview, maxLines: 1, overflow: TextOverflow.ellipsis),
                            subtitle: Text('${monthDay(d)} ${weekdayOf(d)} ${clockOf(e.createdAt)}',
                                style: TextStyle(fontSize: 12, color: p.muted)),
                            onTap: () => context.push('/entry/${e.id}'),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}

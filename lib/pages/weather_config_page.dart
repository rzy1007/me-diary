import 'package:flutter/material.dart';

import '../app/theme.dart';
import '../data/weather.dart';

class WeatherConfigPage extends StatefulWidget {
  const WeatherConfigPage({super.key});

  @override
  State<WeatherConfigPage> createState() => _WeatherConfigPageState();
}

class _WeatherConfigPageState extends State<WeatherConfigPage> {
  final _query = TextEditingController();
  final _lat = TextEditingController();
  final _lon = TextEditingController();

  bool _enabled = true;
  bool _searching = false;
  bool _applying = false;
  List<City> _results = const [];
  String? _message;

  City? get _current => WeatherService.i.city;

  @override
  void initState() {
    super.initState();
    _enabled = WeatherService.i.enabled;
    final c = _current;
    if (c != null) {
      _lat.text = c.lat.toStringAsFixed(4);
      _lon.text = c.lon.toStringAsFixed(4);
      _query.text = c.name;
    }
  }

  @override
  void dispose() {
    _query.dispose();
    _lat.dispose();
    _lon.dispose();
    super.dispose();
  }

  Future<void> _toggle(bool v) async {
    setState(() => _enabled = v);
    await WeatherService.i.setEnabled(v);
    if (!mounted) return;
    setState(() {});
  }

  Future<void> _search() async {
    final q = _query.text.trim();
    if (q.isEmpty) {
      setState(() => _message = '先输入城市名，比如「宁波」「长沙」');
      return;
    }
    setState(() {
      _searching = true;
      _message = null;
      _results = const [];
    });
    final list = await WeatherService.i.searchCities(q);
    if (!mounted) return;
    setState(() {
      _searching = false;
      _results = list;
      if (list.isEmpty) {
        _message = '没搜到「$q」，换个写法（去掉「市」试试），或直接从下面选';
      }
    });
  }

  Future<void> _apply(City c) async {
    setState(() {
      _applying = true;
      _message = null;
    });
    await WeatherService.i.setCity(c);
    if (!mounted) return;
    setState(() {
      _applying = false;
      _results = const [];
      _query.text = c.name;
      _lat.text = c.lat.toStringAsFixed(4);
      _lon.text = c.lon.toStringAsFixed(4);
      _message = WeatherService.i.current.value == null
          ? '已设为 ${c.label}，但这次没取到天气，检查网络后再试'
          : '天气已更新：${c.label}';
    });
  }

  Future<void> _applyManual() async {
    final lat = double.tryParse(_lat.text.trim());
    final lon = double.tryParse(_lon.text.trim());
    if (lat == null || lon == null || lat.abs() > 90 || lon.abs() > 180) {
      setState(() => _message = '经纬度不对：纬度 -90~90，经度 -180~180');
      return;
    }
    await _apply(City('自定义位置', lat, lon));
  }

  Future<void> _clear() async {
    await WeatherService.i.clearCity();
    if (!mounted) return;
    setState(() {
      _query.clear();
      _lat.clear();
      _lon.clear();
      _results = const [];
      _message = '已清除地点，首页不再显示天气';
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    final c = _current;
    return Scaffold(
      appBar: AppBar(title: const Text('天气')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: Gap.xl),
        children: [
          SwitchListTile(
            value: _enabled,
            onChanged: _toggle,
            title: const Text('在首页显示天气图标', style: TextStyle(fontSize: 15)),
            subtitle: Text('只有一个图标，不带文字和温度',
                style: TextStyle(fontSize: 12, color: p.muted)),
          ),
          const Divider(indent: Gap.l, endIndent: Gap.l),
          Padding(
            padding: const EdgeInsets.fromLTRB(Gap.l, Gap.m, Gap.l, Gap.s),
            child: Row(
              children: [
                Icon(Icons.place_outlined, size: 15, color: p.muted),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    c == null ? '还没设置地点' : '当前：${c.label}',
                    style: TextStyle(fontSize: 13, color: c == null ? p.pending : p.text),
                  ),
                ),
                if (c != null)
                  TextButton(
                    onPressed: _applying ? null : _clear,
                    style: TextButton.styleFrom(
                        minimumSize: const Size(0, 30), padding: EdgeInsets.zero),
                    child: const Text('清除', style: TextStyle(fontSize: 12)),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Gap.l),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _query,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => _search(),
                    style: const TextStyle(fontSize: 14),
                    decoration: const InputDecoration(
                      hintText: '输入城市名，例如：宁波 / 大理 / 长沙',
                      isDense: true,
                      prefixIcon: Icon(Icons.search, size: 18),
                    ),
                  ),
                ),
                const SizedBox(width: Gap.s),
                FilledButton(
                  onPressed: _searching ? null : _search,
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 46)),
                  child: _searching
                      ? const SizedBox(
                          width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 1.6))
                      : const Text('搜索'),
                ),
              ],
            ),
          ),
          if (_results.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(Gap.l, Gap.s, Gap.l, 0),
              child: Container(
                decoration: BoxDecoration(
                  color: p.surface,
                  borderRadius: BorderRadius.circular(Radii.card),
                  border: Border.all(color: p.line, width: 0.8),
                ),
                child: Column(
                  children: _results
                      .map((r) => ListTile(
                            dense: true,
                            title: Text(r.name, style: const TextStyle(fontSize: 14)),
                            subtitle: Text(
                              r.region ?? '${r.lat.toStringAsFixed(2)}, ${r.lon.toStringAsFixed(2)}',
                              style: TextStyle(fontSize: 11, color: p.muted),
                            ),
                            trailing: _applying
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(strokeWidth: 1.6))
                                : Icon(Icons.check_circle_outline,
                                    size: 18, color: p.muted),
                            onTap: _applying ? null : () => _apply(r),
                          ))
                      .toList(),
                ),
              ),
            ),
          if (_message != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(Gap.l, Gap.m, Gap.l, 0),
              child: Text(_message!, style: TextStyle(fontSize: 12, color: p.muted)),
            ),
          const SizedBox(height: Gap.l),
          Padding(
            padding: const EdgeInsets.fromLTRB(Gap.l, Gap.m, Gap.l, Gap.s),
            child: Text('常用城市', style: TextStyle(fontSize: 13, color: p.muted)),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Gap.l),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: kCities.map((x) {
                final active = c?.name == x.name && c?.region == x.region;
                return InkWell(
                  onTap: _applying ? null : () => _apply(x),
                  borderRadius: BorderRadius.circular(Radii.chip),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: active ? p.primary.withValues(alpha: 0.12) : p.surface,
                      borderRadius: BorderRadius.circular(Radii.chip),
                      border: Border.all(color: active ? p.primary : p.line, width: 0.8),
                    ),
                    child: Text(x.name,
                        style: TextStyle(fontSize: 13, color: active ? p.primary : p.text)),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: Gap.xl),
          Padding(
            padding: const EdgeInsets.fromLTRB(Gap.l, 0, Gap.l, Gap.s),
            child: Text('精确坐标（可选）', style: TextStyle(fontSize: 13, color: p.muted)),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Gap.l),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _lat,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true, signed: true),
                    style: const TextStyle(fontSize: 14),
                    decoration: const InputDecoration(hintText: '纬度', isDense: true),
                  ),
                ),
                const SizedBox(width: Gap.s),
                Expanded(
                  child: TextField(
                    controller: _lon,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true, signed: true),
                    style: const TextStyle(fontSize: 14),
                    decoration: const InputDecoration(hintText: '经度', isDense: true),
                  ),
                ),
                const SizedBox(width: Gap.s),
                FilledButton(
                  onPressed: _applying ? null : _applyManual,
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 46)),
                  child: const Text('用'),
                ),
              ],
            ),
          ),
          const SizedBox(height: Gap.xl),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Gap.l),
            child: Text(
              '上一次版本用网络 IP 猜城市，手机流量常被运营商归到外省，所以猜不准，已经去掉。'
              '现在只按你选的城市取天气。\n\n'
              '数据来自 open-meteo.com（免费、无需密钥），只传经纬度。城市搜索用的是它的官方地理编码，'
              '也不会把你的 IP 或位置发给第三方。关掉上面的开关就完全不联网。',
              style: TextStyle(fontSize: 11, color: p.muted, height: 1.7),
            ),
          ),
        ],
      ),
    );
  }
}

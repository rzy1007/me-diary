import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'store.dart';

/// 城市/地点：经纬度用于 Open-Meteo 免费天气接口，不需要密钥
class City {
  const City(this.name, this.lat, this.lon, {this.region});

  final String name;
  final double lat;
  final double lon;

  /// 省 / 国家，用来区分同名城市
  final String? region;

  String get label => region == null || region!.isEmpty ? name : '$name · $region';

  Map<String, Object?> toJson() =>
      {'name': name, 'lat': lat, 'lon': lon, 'region': region};

  static City? fromJson(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final m = jsonDecode(raw);
      if (m is! Map) return null;
      return City(
        m['name'] as String,
        (m['lat'] as num).toDouble(),
        (m['lon'] as num).toDouble(),
        region: m['region'] as String?,
      );
    } catch (_) {
      return null;
    }
  }
}

const List<City> kCities = [
  City('北京', 39.9042, 116.4074, region: '北京市'),
  City('上海', 31.2304, 121.4737, region: '上海市'),
  City('广州', 23.1291, 113.2644, region: '广东省'),
  City('深圳', 22.5431, 114.0579, region: '广东省'),
  City('杭州', 30.2741, 120.1551, region: '浙江省'),
  City('南京', 32.0603, 118.7969, region: '江苏省'),
  City('苏州', 31.2989, 120.5853, region: '江苏省'),
  City('成都', 30.5728, 104.0668, region: '四川省'),
  City('重庆', 29.5630, 106.5516, region: '重庆市'),
  City('武汉', 30.5928, 114.3055, region: '湖北省'),
  City('西安', 34.3416, 108.9398, region: '陕西省'),
  City('天津', 39.3434, 117.3616, region: '天津市'),
  City('长沙', 28.2282, 112.9388, region: '湖南省'),
  City('郑州', 34.7466, 113.6254, region: '河南省'),
  City('青岛', 36.0671, 120.3826, region: '山东省'),
  City('沈阳', 41.8057, 123.4315, region: '辽宁省'),
  City('大连', 38.9140, 121.6147, region: '辽宁省'),
  City('厦门', 24.4798, 118.0894, region: '福建省'),
  City('福州', 26.0745, 119.2965, region: '福建省'),
  City('昆明', 25.0389, 102.7183, region: '云南省'),
  City('合肥', 31.8206, 117.2272, region: '安徽省'),
  City('济南', 36.6512, 117.1201, region: '山东省'),
  City('哈尔滨', 45.8038, 126.5349, region: '黑龙江省'),
  City('长春', 43.8171, 125.3235, region: '吉林省'),
  City('石家庄', 38.0428, 114.5149, region: '河北省'),
  City('太原', 37.8706, 112.5489, region: '山西省'),
  City('南昌', 28.6820, 115.8579, region: '江西省'),
  City('贵阳', 26.6470, 106.6302, region: '贵州省'),
  City('南宁', 22.8170, 108.3665, region: '广西'),
  City('海口', 20.0444, 110.1999, region: '海南省'),
  City('兰州', 36.0611, 103.8343, region: '甘肃省'),
  City('乌鲁木齐', 43.8256, 87.6168, region: '新疆'),
  City('拉萨', 29.6520, 91.1721, region: '西藏'),
  City('呼和浩特', 40.8414, 111.7519, region: '内蒙古'),
  City('银川', 38.4872, 106.2309, region: '宁夏'),
  City('西宁', 36.6171, 101.7782, region: '青海省'),
  City('香港', 22.3193, 114.1694, region: '香港'),
  City('台北', 25.0330, 121.5654, region: '台湾'),
  City('澳门', 22.1987, 113.5439, region: '澳门'),
  City('东莞', 23.0207, 113.7518, region: '广东省'),
  City('佛山', 23.0218, 113.1219, region: '广东省'),
  City('无锡', 31.4912, 120.3119, region: '江苏省'),
  City('宁波', 29.8683, 121.5440, region: '浙江省'),
  City('温州', 27.9938, 120.6994, region: '浙江省'),
  City('常州', 31.8107, 119.9740, region: '江苏省'),
  City('徐州', 34.2058, 117.2840, region: '江苏省'),
  City('洛阳', 34.6197, 112.4540, region: '河南省'),
  City('烟台', 37.4638, 121.4479, region: '山东省'),
  City('保定', 38.8671, 115.4845, region: '河北省'),
  City('唐山', 39.6304, 118.1802, region: '河北省'),
  City('珠海', 22.2707, 113.5767, region: '广东省'),
  City('中山', 22.5176, 113.3926, region: '广东省'),
  City('惠州', 23.1115, 114.4162, region: '广东省'),
  City('兰州新区', 36.4789, 103.7301, region: '甘肃省'),
];

/// 当前天气（只用来画一个图标）
class WeatherSnapshot {
  const WeatherSnapshot({
    required this.code,
    required this.isDay,
    required this.updatedAt,
    this.tempC,
    this.city = '',
  });

  final int code;
  final bool isDay;
  final int updatedAt;
  final double? tempC;
  final String city;

  String toJson() => jsonEncode({
        'code': code,
        'isDay': isDay,
        'updatedAt': updatedAt,
        'tempC': tempC,
        'city': city,
      });

  static WeatherSnapshot? fromJson(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final m = jsonDecode(raw);
      if (m is! Map) return null;
      return WeatherSnapshot(
        code: (m['code'] as num?)?.toInt() ?? 0,
        isDay: (m['isDay'] as bool?) ?? true,
        updatedAt: (m['updatedAt'] as num?)?.toInt() ?? 0,
        tempC: (m['tempC'] as num?)?.toDouble(),
        city: (m['city'] as String?) ?? '',
      );
    } catch (_) {
      return null;
    }
  }
}

class WeatherService {
  WeatherService._();
  static final WeatherService i = WeatherService._();

  static const _kEnabled = 'weather_enabled';
  static const _kCache = 'weather_cache';
  static const _kCity = 'weather_city';

  /// 30 分钟刷新一次
  static const Duration _ttl = Duration(minutes: 30);

  final ValueNotifier<WeatherSnapshot?> current = ValueNotifier<WeatherSnapshot?>(null);

  bool enabled = true;
  City? _city;
  bool _busy = false;

  City? get city => _city;

  /// 启动时只读缓存，不发网络请求（首帧不卡）
  Future<void> boot() async {
    enabled = (await Repo.i.getSetting(_kEnabled)) != '0';
    _city = City.fromJson(await Repo.i.getSetting(_kCity));
    current.value = WeatherSnapshot.fromJson(await Repo.i.getSetting(_kCache));
  }

  Future<void> setEnabled(bool v) async {
    enabled = v;
    await Repo.i.setSetting(_kEnabled, v ? '1' : '0');
    if (v) {
      await refresh(force: true);
    } else {
      current.value = null;
    }
  }

  Future<void> setCity(City c) async {
    _city = c;
    await Repo.i.setSetting(_kCity, jsonEncode(c.toJson()));
    await refresh(force: true);
  }

  Future<void> clearCity() async {
    _city = null;
    current.value = null;
    await Repo.i.setSetting(_kCity, '');
    await Repo.i.setSetting(_kCache, '');
  }

  /// 按关键词查城市（Open-Meteo 官方地理编码，返回的就是你输入的那个地方）
  Future<List<City>> searchCities(String keyword) async {
    final q = keyword.trim();
    if (q.isEmpty) return const [];
    try {
      final uri = Uri.parse(
        'https://geocoding-api.open-meteo.com/v1/search'
        '?name=${Uri.encodeQueryComponent(q)}&count=8&language=zh&format=json',
      );
      final resp = await http.get(uri).timeout(const Duration(seconds: 8));
      if (resp.statusCode != 200) return const [];
      final body = jsonDecode(utf8.decode(resp.bodyBytes));
      final results = (body is Map) ? body['results'] : null;
      if (results is! List) return const [];
      final out = <City>[];
      for (final r in results) {
        if (r is! Map) continue;
        final lat = (r['latitude'] as num?)?.toDouble();
        final lon = (r['longitude'] as num?)?.toDouble();
        final name = (r['name'] as String?) ?? '';
        if (lat == null || lon == null || name.isEmpty) continue;
        final admin1 = (r['admin1'] as String?) ?? '';
        final country = (r['country'] as String?) ?? '';
        final region = admin1.isNotEmpty ? admin1 : country;
        out.add(City(name, lat, lon, region: region));
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  Future<bool> refresh({bool force = false}) async {
    if (!enabled || _busy) return false;
    final c = _city;
    // 没选城市就什么都不显示，绝不猜
    if (c == null) return false;
    final snap = current.value;
    if (!force &&
        snap != null &&
        DateTime.now().millisecondsSinceEpoch - snap.updatedAt < _ttl.inMilliseconds) {
      return true;
    }
    _busy = true;
    try {
      final uri = Uri.parse(
        'https://api.open-meteo.com/v1/forecast'
        '?latitude=${c.lat}&longitude=${c.lon}'
        '&current=weather_code,is_day,temperature_2m&timezone=auto',
      );
      final resp = await http.get(uri).timeout(const Duration(seconds: 8));
      if (resp.statusCode != 200) return false;
      final body = jsonDecode(utf8.decode(resp.bodyBytes));
      final cur = (body is Map) ? body['current'] : null;
      if (cur is! Map) return false;
      final s = WeatherSnapshot(
        code: (cur['weather_code'] as num?)?.toInt() ?? 0,
        isDay: ((cur['is_day'] as num?)?.toInt() ?? 1) == 1,
        tempC: (cur['temperature_2m'] as num?)?.toDouble(),
        city: c.name,
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      );
      current.value = s;
      await Repo.i.setSetting(_kCache, s.toJson());
      return true;
    } catch (_) {
      return false;
    } finally {
      _busy = false;
    }
  }
}

/// WMO 天气码 → 线性图标（只用图标，不带任何文字）
IconData weatherIcon(int code, bool isDay) {
  if (code == 0) return isDay ? Icons.wb_sunny_outlined : Icons.nightlight_outlined;
  if (code <= 2) return isDay ? Icons.wb_cloudy_outlined : Icons.cloud_outlined;
  if (code == 3) return Icons.cloud_outlined;
  if (code == 45 || code == 48) return Icons.foggy;
  if (code >= 51 && code <= 57) return Icons.grain;
  if (code >= 61 && code <= 67) return Icons.water_drop_outlined;
  if (code >= 71 && code <= 77) return Icons.ac_unit;
  if (code >= 80 && code <= 82) return Icons.grain;
  if (code == 85 || code == 86) return Icons.ac_unit;
  if (code >= 95) return Icons.flash_on_outlined;
  return Icons.cloud_outlined;
}

/// 首页右上角：有城市显示天气图标，没城市显示一个「加地点」的图标。
class WeatherBadge extends StatelessWidget {
  const WeatherBadge({super.key, this.size = 20, this.color});

  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<WeatherSnapshot?>(
      valueListenable: WeatherService.i.current,
      builder: (c, s, _) {
        if (!WeatherService.i.enabled) return SizedBox(width: size, height: size);
        if (s == null) {
          return Icon(
            WeatherService.i.city == null
                ? Icons.add_location_alt_outlined
                : Icons.cloud_queue,
            size: size,
            color: color,
          );
        }
        return Icon(weatherIcon(s.code, s.isDay), size: size, color: color);
      },
    );
  }
}

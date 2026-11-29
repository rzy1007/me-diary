/// 日期/时间格式化。不依赖 intl，避免 locale 初始化问题。
const weekdayNames = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];

String two(int n) => n.toString().padLeft(2, '0');

/// 'yyyy-MM-dd'
String dateKey(DateTime d) => '${d.year}-${two(d.month)}-${two(d.day)}';

String todayKey() => dateKey(DateTime.now());

DateTime parseDateKey(String s) {
  final p = s.split('-');
  return DateTime(int.parse(p[0]), int.parse(p[1]), int.parse(p[2]));
}

/// '11月27日'
String monthDay(DateTime d) => '${d.month}月${d.day}日';

/// '周四'
String weekdayOf(DateTime d) => weekdayNames[d.weekday - 1];

/// 0..1439 -> '09:30'
String minutesToHm(int? m) {
  if (m == null) return '';
  return '${two(m ~/ 60)}:${two(m % 60)}';
}

/// '09:30' -> 570
int? hmToMinutes(String s) {
  final parts = s.split(':');
  if (parts.length != 2) return null;
  final h = int.tryParse(parts[0]);
  final m = int.tryParse(parts[1]);
  if (h == null || m == null) return null;
  if (h < 0 || h > 23 || m < 0 || m > 59) return null;
  return h * 60 + m;
}

/// 相对日期标签：今天/明天/昨天/11月28日
String relativeDay(String dateKeyStr) {
  final d = parseDateKey(dateKeyStr);
  final now = DateTime.now();
  final t = DateTime(now.year, now.month, now.day);
  final diff = d.difference(t).inDays;
  if (diff == 0) return '今天';
  if (diff == 1) return '明天';
  if (diff == 2) return '后天';
  if (diff == -1) return '昨天';
  return monthDay(d);
}

/// '20:14' 记录时间
String clockOf(int epochMs) {
  final d = DateTime.fromMillisecondsSinceEpoch(epochMs);
  return '${two(d.hour)}:${two(d.minute)}';
}

int nowMs() => DateTime.now().millisecondsSinceEpoch;

/// 字数统计：算「字」，不算「字符」。
///
/// - 汉字、假名等非 ASCII 文字每个算 1 字
/// - 连续的英文字母/数字算 1 个词（不计每个字母）
/// - 空格、换行、标点（半角与全角）、emoji 都不计
/// - 编辑器里的 `[图N]` 占位不计
int countWords(String text) {
  if (text.isEmpty) return 0;
  final s = text.replaceAll(RegExp(r'\[图\d+\]'), ' ');
  var n = 0;
  var inLatin = false;
  for (final r in s.runes) {
    final isAsciiAlnum = (r >= 0x30 && r <= 0x39) ||
        (r >= 0x41 && r <= 0x5A) ||
        (r >= 0x61 && r <= 0x7A);
    if (isAsciiAlnum) {
      if (!inLatin) {
        n++;
        inLatin = true;
      }
      continue;
    }
    inLatin = false;
    if (r < 0x80) continue; // 半角空格/换行/ASCII 标点
    if (r == 0x200B || r == 0xFEFF) continue; // 零宽字符
    if (r >= 0x2000 && r <= 0x206F) continue; // 通用标点（—…“”等）
    if (r >= 0x3000 && r <= 0x303F) continue; // 中文标点（、。「」等）
    if (r >= 0xFF00 && r <= 0xFF65) continue; // 全角标点/全角字母数字
    if (r >= 0x1F000 && r <= 0x1FAFF) continue; // emoji
    if (r >= 0x2600 && r <= 0x27BF) continue; // 杂项符号/丁巴特
    n++;
  }
  return n;
}

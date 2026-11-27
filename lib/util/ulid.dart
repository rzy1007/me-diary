import 'dart:math';

/// 极简 ULID：26 字符，前 10 位时间戳，后 16 位随机，Crockford Base32。
/// 离线可生成、按时间有序，为将来可能的同步留路。
const _alphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

final _rand = Random.secure();

String newId() {
  final now = DateTime.now().millisecondsSinceEpoch;
  final time = _encode(now, 10);
  final buf = StringBuffer(time);
  for (var i = 0; i < 16; i++) {
    buf.write(_alphabet[_rand.nextInt(32)]);
  }
  return buf.toString();
}

String _encode(int value, int length) {
  var v = value;
  final out = List<String>.filled(length, '0');
  for (var i = length - 1; i >= 0; i--) {
    out[i] = _alphabet[v % 32];
    v ~/= 32;
  }
  return out.join();
}

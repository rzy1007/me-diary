// 备份编解码的本机往返测试（纯 Dart，不碰 Flutter）：
//   dart run tool/backup_roundtrip.dart
import 'dart:convert';
import 'dart:typed_data';

import 'package:diary_app/data/backup_codec.dart';

void main() {
  final files = <String, List<int>>{
    'diary.json': utf8.encode(jsonEncode({'schema': 'diary-app/1', 'entries': []})),
    'markdown/2026-11-27.md': utf8.encode('# 2026-11-27\n\n今天去看了牙医，戴上了片子。'),
    'media/entries/x/img_1.jpg': List<int>.generate(2048, (i) => i % 256),
  };

  // 1. 不加密
  final zip = BackupCodec.buildZip(files);
  _check('zip 非空', zip.isNotEmpty);
  _check('非加密包没被识别成加密', !BackupCodec.isEncrypted(zip));
  final plain = BackupCodec.readZip(BackupCodec.open(zip, null));
  _check('无密码还原文件数', plain.length == files.length);
  _check('中文 markdown 还原', utf8.decode(plain['markdown/2026-11-27.md']!).contains('牙医'));
  _check('二进制还原一致',
      _sameBytes(plain['media/entries/x/img_1.jpg']!, files['media/entries/x/img_1.jpg']!));

  // 2. 有密码
  final sealed = BackupCodec.seal(zip, 'diary2026');
  _check('识别为加密包', BackupCodec.isEncrypted(sealed));
  _check('加密后比原文大', sealed.length > zip.length);
  final reopened = BackupCodec.readZip(BackupCodec.open(sealed, 'diary2026'));
  _check('密码正确能还原', reopened.length == files.length);
  _check('密码正确二进制一致',
      _sameBytes(reopened['media/entries/x/img_1.jpg']!, files['media/entries/x/img_1.jpg']!));

  // 3. 错密码 / 空密码要报错
  var wrong = false;
  try {
    BackupCodec.open(sealed, 'wrong-password');
  } on BackupError {
    wrong = true;
  }
  _check('错密码报错', wrong);

  var noPwd = false;
  try {
    BackupCodec.open(sealed, null);
  } on BackupError {
    noPwd = true;
  }
  _check('空密码报错', noPwd);

  // 4. 两次加密的密文不同（有随机 salt/iv）
  final sealed2 = BackupCodec.seal(zip, 'diary2026');
  _check('两次密文不同', !_sameBytes(sealed, sealed2));

  // 5. 篡改一个字节要被发现
  final tampered = Uint8List.fromList(sealed);
  tampered[tampered.length - 5] ^= 0xFF;
  var tamperCaught = false;
  try {
    BackupCodec.readZip(BackupCodec.open(tampered, 'diary2026'));
  } catch (_) {
    tamperCaught = true;
  }
  _check('篡改能被发现', tamperCaught);

  print(failures == 0 ? 'ALL OK ($checks checks)' : '$failures FAILED / $checks');
}

int checks = 0;
int failures = 0;

void _check(String name, bool ok) {
  checks++;
  if (!ok) failures++;
  print('${ok ? 'ok  ' : 'FAIL'} $name');
}

bool _sameBytes(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

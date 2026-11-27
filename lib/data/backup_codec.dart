import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:pointycastle/api.dart';
import 'package:pointycastle/block/aes.dart';
import 'package:pointycastle/block/modes/cbc.dart';
import 'package:pointycastle/digests/sha256.dart';
import 'package:pointycastle/key_derivators/api.dart';
import 'package:pointycastle/key_derivators/pbkdf2.dart';
import 'package:pointycastle/macs/hmac.dart';

/// 备份文件格式（纯 Dart，不依赖 Flutter，可在命令行里跑往返测试）
///
/// 有密码时：magic(5) + salt(16) + iv(16) + AES-256-CBC(PKCS7) 的 zip 字节
/// 无密码时：直接就是 zip 字节
class BackupCodec {
  static const List<int> magic = [0x44, 0x45, 0x58, 0x50, 0x31]; // DEXP1
  static const int saltLen = 16;
  static const int ivLen = 16;
  static const int pbkdf2Iterations = 60000;
  static const int keyLen = 32;

  static bool isEncrypted(List<int> bytes) {
    if (bytes.length < magic.length) return false;
    for (var i = 0; i < magic.length; i++) {
      if (bytes[i] != magic[i]) return false;
    }
    return true;
  }

  /// 打包成 zip（内存）
  static Uint8List buildZip(Map<String, List<int>> files) {
    final archive = Archive();
    for (final e in files.entries) {
      archive.addFile(ArchiveFile(e.key, e.value.length, e.value));
    }
    return ZipEncoder().encodeBytes(archive);
  }

  /// 解 zip 成 路径 → 字节
  static Map<String, Uint8List> readZip(List<int> zipBytes) {
    final archive = ZipDecoder().decodeBytes(zipBytes);
    final out = <String, Uint8List>{};
    for (final f in archive.files) {
      if (!f.isFile) continue;
      out[f.name] = f.content;
    }
    return out;
  }

  /// 加密码。password 为空则原样返回。
  static Uint8List seal(Uint8List zipBytes, String? password) {
    final pw = (password ?? '').trim();
    if (pw.isEmpty) return zipBytes;
    final rnd = Random.secure();
    final salt = Uint8List.fromList(List<int>.generate(saltLen, (_) => rnd.nextInt(256)));
    final iv = Uint8List.fromList(List<int>.generate(ivLen, (_) => rnd.nextInt(256)));
    final key = _deriveKey(pw, salt);
    final body = _aesCbc(true, zipBytes, key, iv);
    final out = BytesBuilder(copy: false)
      ..add(magic)
      ..add(salt)
      ..add(iv)
      ..add(body);
    return out.toBytes();
  }

  /// 去密码。没有 magic 就当作普通 zip。
  static Uint8List open(Uint8List bytes, String? password) {
    if (!isEncrypted(bytes)) return bytes;
    final pw = (password ?? '').trim();
    if (pw.isEmpty) throw BackupError('这个文件有密码，先输入密码');
    if (bytes.length < magic.length + saltLen + ivLen) {
      throw BackupError('文件不完整');
    }
    var off = magic.length;
    final salt = Uint8List.sublistView(bytes, off, off + saltLen);
    off += saltLen;
    final iv = Uint8List.sublistView(bytes, off, off + ivLen);
    off += ivLen;
    final body = Uint8List.sublistView(bytes, off);
    final key = _deriveKey(pw, salt);
    try {
      return _aesCbc(false, body, key, iv);
    } catch (_) {
      throw BackupError('密码不对，或者文件损坏');
    }
  }

  static Uint8List _deriveKey(String password, Uint8List salt) {
    final d = PBKDF2KeyDerivator(HMac(SHA256Digest(), 64))
      ..init(Pbkdf2Parameters(salt, pbkdf2Iterations, keyLen));
    return d.process(Uint8List.fromList(utf8.encode(password)));
  }

  /// AES-256-CBC + PKCS7（自己补位，避免 PaddedBlockCipher 的泛型参数变动）
  static Uint8List _aesCbc(bool encrypt, Uint8List input, Uint8List key, Uint8List iv) {
    final cipher = CBCBlockCipher(AESEngine())
      ..init(encrypt, ParametersWithIV<KeyParameter>(KeyParameter(key), iv));
    if (encrypt) {
      final pad = 16 - (input.length % 16);
      final padded = Uint8List(input.length + pad)..setRange(0, input.length, input);
      for (var i = input.length; i < padded.length; i++) {
        padded[i] = pad;
      }
      final out = Uint8List(padded.length);
      for (var off = 0; off < padded.length; off += 16) {
        cipher.processBlock(padded, off, out, off);
      }
      return out;
    }
    if (input.isEmpty || input.length % 16 != 0) {
      throw BackupError('密文长度不对');
    }
    final out = Uint8List(input.length);
    for (var off = 0; off < input.length; off += 16) {
      cipher.processBlock(input, off, out, off);
    }
    final pad = out[out.length - 1];
    if (pad < 1 || pad > 16 || pad > out.length) throw BackupError('密文填充不合法');
    for (var i = out.length - pad; i < out.length; i++) {
      if (out[i] != pad) throw BackupError('密文填充不合法');
    }
    return Uint8List.sublistView(out, 0, out.length - pad);
  }
}

class BackupError implements Exception {
  BackupError(this.message);
  final String message;
  @override
  String toString() => message;
}

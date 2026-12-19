import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';

// ASCII "TSCHED" followed by a NUL byte and the container format version.
const _magic = [0x54, 0x53, 0x43, 0x48, 0x45, 0x44, 0];
const _localVersion = 1;
const _portableVersion = 2;
const _headerSize = 8;
const _digestLength = 32;
const _cryptProtectUiForbidden = 0x1;

Uint8List encodeTaskFile(Uint8List plaintext) =>
    _pack(_portableVersion, zlib.encode(plaintext));

Uint8List decodeTaskFile(Uint8List bytes) {
  final (version, payload) = _unpack(bytes);
  return switch (version) {
    _localVersion => _dpapi(payload, encrypt: false),
    _portableVersion => Uint8List.fromList(zlib.decode(payload)),
    _ => throw FormatException(
      'Unsupported task file container version: $version.',
    ),
  };
}

// Crash recovery drafts and version 1 task files use the local Windows profile.
Uint8List protectTaskFile(Uint8List plaintext) {
  return _pack(_localVersion, _dpapi(plaintext, encrypt: true));
}

Uint8List unprotectTaskFile(Uint8List bytes) {
  final (version, payload) = _unpack(bytes);
  if (version != _localVersion) {
    throw const FormatException(
      'Unsupported recovery draft protection version.',
    );
  }
  return _dpapi(payload, encrypt: false);
}

Uint8List _pack(int version, List<int> payload) {
  final header = [..._magic, version];
  return (BytesBuilder(copy: false)
        ..add(header)
        ..add(_digest(version, header, payload))
        ..add(payload))
      .takeBytes();
}

(int, Uint8List) _unpack(Uint8List bytes) {
  const payloadOffset = _headerSize + _digestLength;
  const damaged = FormatException('File integrity check failed.');
  if (bytes.length <= payloadOffset) throw damaged;
  for (var i = 0; i < _magic.length; i++) {
    if (bytes[i] != _magic[i]) throw damaged;
  }
  final version = bytes[_magic.length];
  final payload = Uint8List.sublistView(bytes, payloadOffset);
  final digest = _digest(
    version,
    Uint8List.sublistView(bytes, 0, _headerSize),
    payload,
  );
  for (var i = 0; i < _digestLength; i++) {
    if (bytes[_headerSize + i] != digest[i]) throw damaged;
  }
  return (version, payload);
}

List<int> _digest(int version, List<int> header, List<int> payload) {
  if (version == _localVersion) return sha256.convert(payload).bytes;
  final source = Uint8List(header.length + payload.length)
    ..setRange(0, header.length, header)
    ..setRange(header.length, header.length + payload.length, payload);
  return sha256.convert(source).bytes;
}

Uint8List _dpapi(Uint8List bytes, {required bool encrypt}) {
  if (!Platform.isWindows) {
    throw const FormatException('Protected task files require Windows.');
  }
  return using((arena) {
    final inputBytes = arena<Uint8>(bytes.length);
    final input = arena<CRYPT_INTEGER_BLOB>();
    final output = arena<CRYPT_INTEGER_BLOB>();
    inputBytes.asTypedList(bytes.length).setAll(0, bytes);
    input.ref
      ..cbData = bytes.length
      ..pbData = inputBytes;
    output.ref
      ..cbData = 0
      ..pbData = nullptr;
    try {
      final result = encrypt
          ? CryptProtectData(
              input,
              null,
              null,
              null,
              _cryptProtectUiForbidden,
              output,
            )
          : CryptUnprotectData(
              input,
              null,
              null,
              null,
              _cryptProtectUiForbidden,
              output,
            );
      if (!result.value) {
        throw FormatException(
          encrypt
              ? 'Windows could not encrypt the task file (error ${result.error}).'
              : 'File integrity verification or decryption failed for the '
                    'current Windows account.',
        );
      }
      return Uint8List.fromList(
        output.ref.pbData.asTypedList(output.ref.cbData),
      );
    } finally {
      if (encrypt) {
        inputBytes.asTypedList(bytes.length).fillRange(0, bytes.length, 0);
      }
      if (output.ref.pbData != nullptr) {
        if (!encrypt) {
          final length = output.ref.cbData;
          output.ref.pbData.asTypedList(length).fillRange(0, length, 0);
        }
        LocalFree(HLOCAL(output.ref.pbData.cast()));
      }
    }
  });
}

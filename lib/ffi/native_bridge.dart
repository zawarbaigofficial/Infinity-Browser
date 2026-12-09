import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

import '../models/download_item.dart';

// ---- Native signatures -----------------------------------------------------

typedef _InitNative = Bool Function(Pointer<Utf8>);
typedef _Init = bool Function(Pointer<Utf8>);

typedef _BlockNative = Bool Function(
    Pointer<Utf8>, Pointer<Utf8>, Pointer<Utf8>);
typedef _Block = bool Function(Pointer<Utf8>, Pointer<Utf8>, Pointer<Utf8>);

typedef _StringNative = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _StringCall = Pointer<Utf8> Function(Pointer<Utf8>);

typedef _NoArgBoolNative = Bool Function();
typedef _NoArgBool = bool Function();

typedef _BoolNative = Bool Function(Bool);
typedef _BoolArg = bool Function(bool);

typedef _CounterNative = Uint64 Function();
typedef _Counter = int Function();

typedef _FreeNative = Void Function(Pointer<Utf8>);
typedef _Free = void Function(Pointer<Utf8>);

typedef _StartNative = Int64 Function(
    Pointer<Utf8>, Pointer<Utf8>, Pointer<Utf8>);
typedef _Start = int Function(Pointer<Utf8>, Pointer<Utf8>, Pointer<Utf8>);

typedef _IdNative = Int64 Function(Int64);
typedef _IdCall = int Function(int);

typedef _IdBoolNative = Int64 Function(Int64, Bool);
typedef _IdBool = int Function(int, bool);

typedef _JsonNative = Pointer<Utf8> Function();
typedef _JsonIdNative = Pointer<Utf8> Function(Int64);
typedef _JsonIdCall = Pointer<Utf8> Function(int);

/// Thin dart:ffi binding for `rust_core`.
///
/// Every method is safe to call when the native library is missing: the call
/// returns a neutral value and [isAvailable] stays false.
class NativeBridge {
  NativeBridge._();

  static final NativeBridge instance = NativeBridge._();

  DynamicLibrary? _lib;
  bool _initialized = false;
  String _dataDir = '';

  late final _Init _init;
  late final _Block _block;
  late final _StringCall _cosmeticCss;
  late final _StringCall _version;
  late final _Free _free;
  late final _Start _startDownload;
  late final _IdCall _pause;
  late final _IdCall _resume;
  late final _IdCall _cancel;
  late final _IdBool _delete;
  late final _JsonNative _downloadsJson;
  late final _JsonIdCall _downloadJson;
  late final _Counter _blockedCount;
  late final _BoolArg _setAdblock;
  late final _NoArgBool _reloadFilters;

  bool get isAvailable => _initialized;
  String get dataDir => _dataDir;

  /// Loads the library and initializes the Rust core. Returns false if the
  /// native library is not bundled (for example on a desktop dev build).
  Future<bool> init(String dataDir) async {
    _dataDir = dataDir;
    if (_initialized) return true;

    try {
      _lib = _openLibrary();
      final lib = _lib!;

      _init = lib.lookupFunction<_InitNative, _Init>('browser_init');
      _block = lib.lookupFunction<_BlockNative, _Block>('browser_should_block');
      _cosmeticCss = lib
          .lookupFunction<_StringNative, _StringCall>('browser_cosmetic_css');
      _version =
          lib.lookupFunction<_StringNative, _StringCall>('browser_version');
      _free = lib.lookupFunction<_FreeNative, _Free>('browser_free_string');
      _startDownload =
          lib.lookupFunction<_StartNative, _Start>('browser_start_download');
      _pause = lib.lookupFunction<_IdNative, _IdCall>('browser_pause_download');
      _resume =
          lib.lookupFunction<_IdNative, _IdCall>('browser_resume_download');
      _cancel =
          lib.lookupFunction<_IdNative, _IdCall>('browser_cancel_download');
      _delete =
          lib.lookupFunction<_IdBoolNative, _IdBool>('browser_delete_download');
      _downloadsJson = lib
          .lookupFunction<_JsonNative, _JsonNative>('browser_downloads_json');
      _downloadJson = lib
          .lookupFunction<_JsonIdNative, _JsonIdCall>('browser_download_json');
      _blockedCount =
          lib.lookupFunction<_CounterNative, _Counter>('browser_blocked_count');
      _setAdblock = lib
          .lookupFunction<_BoolNative, _BoolArg>('browser_set_adblock_enabled');
      _reloadFilters = lib.lookupFunction<_NoArgBoolNative, _NoArgBool>(
          'browser_reload_filters');

      final dirPtr = dataDir.toNativeUtf8();
      try {
        _initialized = _init(dirPtr);
      } finally {
        malloc.free(dirPtr);
      }
      return _initialized;
    } catch (_) {
      _initialized = false;
      return false;
    }
  }

  static DynamicLibrary _openLibrary() {
    if (Platform.isAndroid) return DynamicLibrary.open('librust_core.so');
    if (Platform.isIOS) return DynamicLibrary.process();
    if (Platform.isMacOS) return DynamicLibrary.open('librust_core.dylib');
    if (Platform.isWindows) return DynamicLibrary.open('rust_core.dll');
    return DynamicLibrary.open('librust_core.so');
  }

  bool shouldBlock({
    required String url,
    required String sourceUrl,
    required String resourceType,
  }) {
    if (!_initialized) return false;
    final u = url.toNativeUtf8();
    final s = sourceUrl.toNativeUtf8();
    final t = resourceType.toNativeUtf8();
    try {
      return _block(u, s, t);
    } finally {
      malloc.free(u);
      malloc.free(s);
      malloc.free(t);
    }
  }

  String cosmeticCss(String url) {
    if (!_initialized) return '';
    final u = url.toNativeUtf8();
    try {
      final ptr = _cosmeticCss(u);
      if (ptr == nullptr) return '';
      try {
        return ptr.toDartString();
      } finally {
        _free(ptr);
      }
    } finally {
      malloc.free(u);
    }
  }

  int startDownload({
    required String url,
    required String fileName,
    String destDir = '',
  }) {
    if (!_initialized) return -1;
    final u = url.toNativeUtf8();
    final n = fileName.toNativeUtf8();
    final d = destDir.toNativeUtf8();
    try {
      return _startDownload(u, n, d);
    } finally {
      malloc.free(u);
      malloc.free(n);
      malloc.free(d);
    }
  }

  List<DownloadItem> listDownloads() {
    if (!_initialized) return const [];
    final ptr = _downloadsJson();
    if (ptr == nullptr) return const [];
    try {
      return DownloadItem.listFromJson(ptr.toDartString());
    } finally {
      _free(ptr);
    }
  }

  DownloadItem? getDownload(int id) {
    if (!_initialized) return null;
    final ptr = _downloadJson(id);
    if (ptr == nullptr) return null;
    try {
      final raw = ptr.toDartString();
      if (raw == 'null' || raw.isEmpty) return null;
      final list = DownloadItem.listFromJson('[$raw]');
      return list.isEmpty ? null : list.first;
    } finally {
      _free(ptr);
    }
  }

  bool pauseDownload(int id) => _initialized && _pause(id) != 0;
  bool resumeDownload(int id) => _initialized && _resume(id) != 0;
  bool cancelDownload(int id) => _initialized && _cancel(id) != 0;
  bool deleteDownload(int id, {bool deleteFile = true}) =>
      _initialized && _delete(id, deleteFile) != 0;

  int blockedCount() => _initialized ? _blockedCount() : 0;

  bool setAdblockEnabled(bool enabled) => _initialized && _setAdblock(enabled);

  bool reloadFilters() => _initialized && _reloadFilters();

  String version() {
    if (!_initialized) return 'offline';
    final ptr = _version(''.toNativeUtf8());
    if (ptr == nullptr) return 'offline';
    try {
      return ptr.toDartString();
    } finally {
      _free(ptr);
    }
  }
}

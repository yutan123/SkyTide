import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

typedef MarketIconDownload = Future<Uint8List> Function(List<Uri> routes);

/// Icons are immutable for a particular repository, commit and asset path.
class PluginMarketIconCache {
  PluginMarketIconCache({
    required Future<Directory> Function() directory,
    required MarketIconDownload download,
    required Future<void> Function(Uint8List) validate,
  }) : _directory = directory,
       _download = download,
       _validate = validate;

  static const _diskEntries = 64;
  static const _memoryBudget = 4 * 1024 * 1024;
  static const maxIconBytes = 1024 * 1024;
  static const _workers = 4;
  final Future<Directory> Function() _directory;
  final MarketIconDownload _download;
  final Future<void> Function(Uint8List) _validate;
  final _memory = <Uri, Uint8List>{};
  final _requests = <Uri, _IconRequest>{};
  final _queue = Queue<_IconRequest>();
  final _failedAt = <Uri, DateTime>{};
  Future<Directory?>? _disk;
  int _memoryBytes = 0;
  int _active = 0;

  Uint8List? peek(Uri key) {
    final bytes = _memory.remove(key);
    if (bytes != null) _memory[key] = bytes;
    return bytes;
  }

  Future<Uint8List?> get(Uri key, List<Uri> routes, {bool priority = true}) {
    final cached = peek(key);
    if (cached != null) return SynchronousFuture(cached);
    if (routes.isEmpty) return SynchronousFuture(null);
    final existing = _requests[key];
    if (existing != null) {
      if (priority && _queue.remove(existing)) _queue.addFirst(existing);
      return existing.result.future;
    }
    final failure = _failedAt[key];
    if (failure != null &&
        DateTime.now().difference(failure) < const Duration(seconds: 10)) {
      return SynchronousFuture(null);
    }
    final request = _IconRequest(key, routes);
    _requests[key] = request;
    if (priority) {
      _queue.addFirst(request);
    } else {
      _queue.addLast(request);
    }
    _drain();
    return request.result.future;
  }

  void _drain() {
    while (_active < _workers && _queue.isNotEmpty) {
      _active++;
      unawaited(_run(_queue.removeFirst()));
    }
  }

  Future<void> _run(_IconRequest request) async {
    final key = request.key;
    Uint8List? bytes;
    try {
      final opening = _disk ??= _openDisk();
      final directory = await opening;
      if (directory == null && identical(_disk, opening)) _disk = null;
      final name = sha256.convert(key.toString().codeUnits).toString();
      final file = directory == null
          ? null
          : File(p.join(directory.path, name));
      if (file != null) bytes = await _read(file);
      if (bytes == null) {
        bytes = await _download(request.routes);
        if (file != null) await _write(file, bytes);
      }
      _failedAt.remove(key);
      _memory[key] = bytes;
      _memoryBytes += bytes.length;
      while (_memoryBytes > _memoryBudget || _memory.length > _diskEntries) {
        _memoryBytes -= _memory.remove(_memory.keys.first)!.length;
      }
    } catch (_) {
      _failedAt[key] = DateTime.now();
      if (_failedAt.length > _diskEntries)
        _failedAt.remove(_failedAt.keys.first);
    } finally {
      _active--;
      _requests.remove(key);
      request.result.complete(bytes);
      _drain();
    }
  }

  Future<Directory?> _openDisk() async {
    try {
      return await (await _directory()).create(recursive: true);
    } catch (_) {
      return null; // Without disk storage, still share and prewarm memory.
    }
  }

  Future<Uint8List?> _read(File file) async {
    try {
      if (!await file.exists()) return null;
      if (await file.length() > maxIconBytes) {
        throw const FormatException('Cached market icon too large');
      }
      final bytes = await file.readAsBytes();
      await _validate(bytes);
      try {
        await file.setLastModified(DateTime.now());
      } on FileSystemException {
        // Updating the eviction order is best-effort.
      }
      return bytes;
    } catch (_) {
      try {
        await file.delete();
      } on FileSystemException {
        // Another engine or the OS may already have evicted it.
      }
      return null;
    }
  }

  Future<void> _write(File file, Uint8List bytes) async {
    Directory? staging;
    try {
      // Keep partial files out of the cache namespace, including when another
      // Flutter engine is reading the same immutable icon.
      final parent = await file.parent.create(recursive: true);
      staging = await parent.createTemp('write-');
      final temp = File(p.join(staging.path, 'icon'));
      await temp.writeAsBytes(bytes, flush: true);
      await temp.rename(file.path);
      final entries = await parent
          .list()
          .where((entry) => entry is File)
          .toList();
      if (entries.length <= _diskEntries) return;
      final dates = await Future.wait(
        entries.map((entry) async => (entry, (await entry.stat()).modified)),
      );
      dates.sort((a, b) => b.$2.compareTo(a.$2));
      for (final (entry, _) in dates.skip(_diskEntries)) {
        try {
          await entry.delete();
        } on FileSystemException {
          // Concurrent cache maintenance is harmless.
        }
      }
    } catch (_) {
      // A disk failure must not prevent displaying the downloaded image.
    } finally {
      if (staging != null) {
        try {
          await staging.delete(recursive: true);
        } on FileSystemException {
          // Best-effort cleanup of the staging directory.
        }
      }
    }
  }
}

class _IconRequest {
  _IconRequest(this.key, this.routes);
  final Uri key;
  final List<Uri> routes;
  final result = Completer<Uint8List?>();
}

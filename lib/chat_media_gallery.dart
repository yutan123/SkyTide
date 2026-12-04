import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import 'device_capability_service.dart';
import 'global_notice.dart';
import 'media_storage_service.dart';

enum ChatGalleryMedia { image, video }

class ChatMediaGallery {
  const ChatMediaGallery({this.withSource = _withStoredSource});

  static const _channel = MethodChannel('skytide.native.channel');

  final Future<String> Function(
    String path,
    Future<String> Function(String source) publish,
  )
  withSource;

  static Future<String> _withStoredSource(
    String path,
    Future<String> Function(String source) publish,
  ) => MediaStorageService.instance.withMediaUse(
    () async => publish(await MediaStorageService.instance.resolve(path)),
  );

  Future<String> save(String path, ChatGalleryMedia media) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      throw UnsupportedError('当前平台不支持保存到系统相册');
    }
    final state = await DeviceCapabilityService.instance.capabilityState();
    if ((state['sdkInt'] as int? ?? 29) < 29 &&
        !(await Permission.storage.request()).isGranted) {
      throw PlatformException(code: 'GALLERY_PERMISSION_DENIED');
    }
    return withSource(path, (source) async {
      final uri = await _channel.invokeMethod<String>(
        'saveChatMediaToGallery',
        {'path': source, 'kind': media.name},
      );
      if (uri == null || Uri.tryParse(uri)?.scheme != 'content') {
        throw StateError('Android 未确认媒体已入库');
      }
      return uri;
    });
  }

  static Future<void> saveWithNotice(
    String path,
    ChatGalleryMedia media,
  ) async {
    final label = media == ChatGalleryMedia.image ? '图片' : '视频';
    try {
      await const ChatMediaGallery().save(path, media);
      GlobalNotice.show('$label已保存到手机相册');
    } on UnsupportedError {
      GlobalNotice.show('当前平台不支持保存到系统相册');
    } catch (error) {
      if (error is PlatformException &&
          error.code == 'GALLERY_PERMISSION_DENIED') {
        GlobalNotice.show('需要存储权限才能保存到相册');
        return;
      }
      debugPrint('[ChatMediaGallery] $error');
      GlobalNotice.show('保存$label到相册失败');
    }
  }
}

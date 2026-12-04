import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skytide/chat_media_gallery.dart';

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const native = MethodChannel('skytide.native.channel');
  const permissions = MethodChannel('flutter.baseflow.com/permissions/methods');
  const path = '/chat/media/original';
  const contentUri = 'content://media/external_primary/images/media/42';

  final gallery = ChatMediaGallery(
    withSource: (path, publish) => publish('$path.resolved'),
  );

  setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.android);

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    messenger.setMockMethodCallHandler(native, null);
    messenger.setMockMethodCallHandler(permissions, null);
  });

  for (final kind in ChatGalleryMedia.values) {
    test('publishes resolved ${kind.name} without read permission', () async {
      messenger.setMockMethodCallHandler(permissions, (call) async {
        fail('Modern Android should not request storage permission');
      });
      messenger.setMockMethodCallHandler(native, (call) async {
        if (call.method == 'capabilityState') return {'sdkInt': 29};
        expect(call.method, 'saveChatMediaToGallery');
        expect(call.arguments, {'path': '$path.resolved', 'kind': kind.name});
        return contentUri;
      });
      expect(await gallery.save(path, kind), contentUri);
    });
  }

  test('holds media use until native publication returns', () async {
    final enteredNative = Completer<void>();
    final published = Completer<String>();
    var inUse = false;
    final guardedGallery = ChatMediaGallery(
      withSource: (path, publish) async {
        inUse = true;
        try {
          return await publish(path);
        } finally {
          inUse = false;
        }
      },
    );
    messenger.setMockMethodCallHandler(native, (call) async {
      if (call.method == 'capabilityState') return {'sdkInt': 33};
      enteredNative.complete();
      return published.future;
    });

    final save = guardedGallery.save(path, ChatGalleryMedia.image);
    await enteredNative.future;
    expect(inUse, isTrue);
    published.complete(contentUri);
    expect(await save, contentUri);
    expect(inUse, isFalse);
  });

  test('rejects a copy that was not confirmed by the media library', () async {
    messenger.setMockMethodCallHandler(native, (call) async {
      if (call.method == 'capabilityState') return {'sdkInt': 35};
      return 'file:///storage/Pictures/SkyTide/copied.jpg';
    });
    await expectLater(
      gallery.save(path, ChatGalleryMedia.image),
      throwsStateError,
    );
  });

  test('legacy denial stops before writing to the gallery', () async {
    messenger.setMockMethodCallHandler(native, (call) async {
      expect(call.method, 'capabilityState');
      return {'sdkInt': 28};
    });
    messenger.setMockMethodCallHandler(permissions, (call) async {
      expect(call.method, 'requestPermissions');
      final requested = call.arguments as List<dynamic>;
      expect(requested, hasLength(1));
      return {requested.single: 0}; // PermissionStatus.denied
    });
    await expectLater(
      gallery.save(path, ChatGalleryMedia.video),
      throwsA(
        isA<PlatformException>().having(
          (error) => error.code,
          'code',
          'GALLERY_PERMISSION_DENIED',
        ),
      ),
    );
  });

  test('legacy grant still surfaces a native scanner failure', () async {
    var granted = false;
    messenger.setMockMethodCallHandler(permissions, (call) async {
      expect(call.method, 'requestPermissions');
      granted = true;
      return {(call.arguments as List<dynamic>).single: 1};
    });
    messenger.setMockMethodCallHandler(native, (call) async {
      if (call.method == 'capabilityState') return {'sdkInt': 28};
      expect(granted, isTrue);
      expect(call.method, 'saveChatMediaToGallery');
      throw PlatformException(code: 'GALLERY_SAVE_FAILED');
    });
    await expectLater(
      gallery.save(path, ChatGalleryMedia.video),
      throwsA(
        isA<PlatformException>().having(
          (error) => error.code,
          'code',
          'GALLERY_SAVE_FAILED',
        ),
      ),
    );
  });
}

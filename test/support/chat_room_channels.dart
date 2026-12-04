import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Lets a real ChatRoomPage mount without native recording or playback.
void mockChatRoomAudioChannels() {
  const audio = MethodChannel('xyz.luan/audioplayers');
  const globalAudio = MethodChannel('xyz.luan/audioplayers.global');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const globalAudioEvents = MethodChannel(
    'xyz.luan/audioplayers.global/events',
  );
  const record = MethodChannel('com.llfbandit.record/messages');
  for (final channel in [audio, globalAudio, globalAudioEvents, record]) {
    messenger.setMockMethodCallHandler(channel, (_) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  }
  messenger.setMockMethodCallHandler(audio, (call) async {
    if (call.method == 'create') {
      final events = MethodChannel(
        'xyz.luan/audioplayers/events/${call.arguments['playerId']}',
      );
      messenger.setMockMethodCallHandler(events, (_) async => null);
      addTearDown(() => messenger.setMockMethodCallHandler(events, null));
    }
    return null;
  });
}

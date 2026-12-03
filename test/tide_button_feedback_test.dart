import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:skytide/theme.dart';
import 'package:skytide/tide_button_feedback.dart';
import 'package:skytide/tide_haptics.dart';
import 'package:skytide/tide_popover.dart';

double _scale(WidgetTester tester, Finder target) => tester
    .widget<Transform>(
      find.ancestor(of: target, matching: find.byType(Transform)).first,
    )
    .transform
    .entry(0, 0);

Widget _app(Widget body, {bool reduceMotion = false}) => SkyTideThemeProvider(
  theme: TideTheme(),
  child: MaterialApp(
    theme: ThemeData(useMaterial3: true).withTideButtons(),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
      child: child!,
    ),
    home: Scaffold(body: Center(child: body)),
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const native = MethodChannel('skytide.native.channel');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<MethodCall> nativeCalls;
  late List<MethodCall> flutterHaptics;
  late bool nativeHandlesHaptics;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await TideHaptics.setEnabled(true);
    nativeCalls = [];
    flutterHaptics = [];
    nativeHandlesHaptics = true;
    messenger.setMockMethodCallHandler(native, (call) async {
      nativeCalls.add(call);
      return nativeHandlesHaptics;
    });
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') flutterHaptics.add(call);
      return null;
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(native, null);
    messenger.setMockMethodCallHandler(SystemChannels.platform, null);
  });

  testWidgets('shared Material style keeps press ink off but preserves focus', (
    tester,
  ) async {
    var taps = 0;
    final label = find.text('操作');
    await tester.pumpWidget(
      _app(FilledButton(onPressed: () => taps++, child: const Text('操作'))),
    );
    final ink = tester.widget<InkWell>(find.byType(InkWell).first);
    expect(ink.splashFactory, NoSplash.splashFactory);
    expect(
      ink.overlayColor!.resolve({WidgetState.pressed}),
      Colors.transparent,
    );
    expect(
      ink.overlayColor!.resolve({WidgetState.focused}),
      isNot(Colors.transparent),
    );

    final gesture = await tester.startGesture(tester.getCenter(label));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));
    expect(_scale(tester, label), closeTo(.95, .001));
    expect(taps, 0);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(_scale(tester, label), 1);
    expect(taps, 1);

    await tester.tap(label);
    await tester.pump();
    expect(_scale(tester, label), lessThan(1));
    await tester.pumpAndSettle();
    expect(taps, 2);
  });

  testWidgets('scroll cancellation and disabled buttons do not vibrate', (
    tester,
  ) async {
    var taps = 0;
    final active = find.text('操作');
    final disabled = find.text('禁用');
    await tester.pumpWidget(
      _app(
        SizedBox(
          height: 240,
          child: ListView(
            children: [
              const TideInkButton(child: Text('禁用')),
              const SizedBox(height: 70),
              TideInkButton(
                haptic: true,
                onTap: () => taps++,
                child: const Text('操作'),
              ),
              const SizedBox(height: 400),
            ],
          ),
        ),
      ),
    );
    await tester.tap(disabled);
    final finger = await tester.startGesture(tester.getCenter(active));
    await tester.pump(const Duration(milliseconds: 125));
    await finger.moveBy(const Offset(0, -50));
    await finger.up();
    await tester.pumpAndSettle();
    expect(taps, 0);
    expect(nativeCalls, isEmpty);
    expect(flutterHaptics, isEmpty);
    expect(_scale(tester, active), 1);
  });

  testWidgets('wide cards use a small, short rebound even on a quick tap', (
    tester,
  ) async {
    final label = find.text('小天');
    var taps = 0;
    await tester.pumpWidget(
      _app(
        TideTapGesture(
          scaleAmount: TidePressScale.card,
          onTap: () => taps++,
          child: const SizedBox(
            width: 360,
            height: 84,
            child: Center(child: Text('小天')),
          ),
        ),
      ),
    );
    final finger = await tester.startGesture(tester.getCenter(label));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));
    expect(_scale(tester, label), closeTo(.982, .001));
    await finger.up();
    await tester.pumpAndSettle();

    await tester.tap(label);
    await tester.pump();
    expect(_scale(tester, label), closeTo(.982, .001));
    var peak = 1.0;
    for (var i = 0; i < 15; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      final current = _scale(tester, label);
      if (current > peak) peak = current;
    }
    expect(peak, inExclusiveRange(1, 1.01));
    expect(_scale(tester, label), 1);
    expect(taps, 2);
  });

  testWidgets('nested buttons alone animate inside a tappable card', (
    tester,
  ) async {
    var cardTaps = 0;
    var buttonTaps = 0;
    final title = find.text('卡片');
    final actions = [
      find.text('自定义'),
      find.byIcon(Icons.favorite_border),
      find.text('普通手势'),
    ];
    await tester.pumpWidget(
      _app(
        TideInkButton(
          scaleAmount: TidePressScale.card,
          onTap: () => cardTaps++,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('卡片'),
              TideInkButton(
                onTap: () => buttonTaps++,
                child: const Text('自定义'),
              ),
              IconButton(
                onPressed: () => buttonTaps++,
                icon: const Icon(Icons.favorite_border),
              ),
              TideTapGesture(
                onTap: () => buttonTaps++,
                child: const Text('普通手势'),
              ),
            ],
          ),
        ),
      ),
    );
    for (final action in actions) {
      final finger = await tester.startGesture(tester.getCenter(action));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 110));
      expect(_scale(tester, action), lessThan(.98));
      expect(_scale(tester, title), 1);
      await finger.up();
      await tester.pumpAndSettle();
    }
    expect(cardTaps, 0);
    expect(buttonTaps, actions.length);
    await tester.tap(title);
    await tester.pump();
    expect(_scale(tester, title), lessThan(1));
    expect(cardTaps, 1);
    await tester.pumpAndSettle();
  });

  testWidgets('busy action keeps its release animation after disabling', (
    tester,
  ) async {
    var busy = false;
    final button = find.text('插件开关');
    await tester.pumpWidget(
      _app(
        StatefulBuilder(
          builder: (_, setState) => TideInkButton(
            onTap: busy ? null : () => setState(() => busy = true),
            child: const Text('插件开关'),
          ),
        ),
      ),
    );
    await tester.tap(button);
    await tester.pump();
    expect(busy, isTrue);
    expect(_scale(tester, button), lessThan(1));
    await tester.pumpAndSettle();
    expect(_scale(tester, button), 1);
  });

  testWidgets('each activation uses native vibration OR fallback, never both', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(TideInkButton(haptic: true, onTap: () {}, child: const Text('操作'))),
    );
    final target = find.text('操作');
    await tester.tap(target);
    await tester.pumpAndSettle();
    expect(nativeCalls, hasLength(1));
    expect(flutterHaptics, isEmpty);

    nativeHandlesHaptics = false;
    await tester.tap(target);
    await tester.pumpAndSettle();
    expect(nativeCalls, hasLength(2));
    expect(flutterHaptics, hasLength(1));

    await TideHaptics.setEnabled(false);
    await tester.tap(target);
    await tester.pumpAndSettle();
    expect(nativeCalls, hasLength(2));
    expect(flutterHaptics, hasLength(1));
  });

  testWidgets('keyboard activation retains InkWell semantics and one haptic', (
    tester,
  ) async {
    var taps = 0;
    final label = find.text('键盘操作');
    await tester.pumpWidget(
      _app(
        TideInkButton(
          haptic: true,
          onTap: () => taps++,
          child: const Text('键盘操作'),
        ),
      ),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(taps, 1);
    expect(_scale(tester, label), lessThan(1));
    await tester.pumpAndSettle();
    expect(nativeCalls, hasLength(1));
  });

  testWidgets(
    'popover trigger starts recoiling while the menu is still closing',
    (tester) async {
      await tester.pumpWidget(
        _app(
          TidePopoverAnchor(
            builder: (context) => TextButton(
              onPressed: () => showTidePopover<void>(
                context: context,
                duration: const Duration(milliseconds: 200),
                builder: (_) => const TidePopoverItem<void>(
                  icon: Icons.close,
                  label: '收起',
                  value: null,
                ),
              ),
              child: const Text('打开'),
            ),
          ),
        ),
      );
      final recoil = find
          .descendant(
            of: find.byType(TideRecoilSurface),
            matching: find.byType(Transform),
          )
          .first;
      double scale() => tester.widget<Transform>(recoil).transform.entry(0, 0);

      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      expect(scale(), 1);
      await tester.tapAt(const Offset(12, 12));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 45));
      expect(scale(), 1);
      await tester.pump(const Duration(milliseconds: 35));
      await tester.pump(const Duration(milliseconds: 16));
      expect(find.text('收起'), findsOneWidget);
      expect(scale(), lessThan(.99));

      final samples = <double>[scale()];
      for (var i = 0; i < 26; i++) {
        await tester.pump(const Duration(milliseconds: 10));
        samples.add(scale());
      }
      final peaks = [
        for (var i = 1; i < samples.length - 1; i++)
          if (samples[i] > 1.01 &&
              samples[i] > samples[i - 1] &&
              samples[i] > samples[i + 1])
            samples[i],
      ];
      expect(peaks, hasLength(2));
      expect(scale(), 1);
      expect(nativeCalls, isEmpty);
    },
  );

  testWidgets('reduced motion skips tap and recoil transforms', (tester) async {
    final recoil = TideButtonRecoil();
    addTearDown(recoil.dispose);
    var taps = 0;
    final label = find.text('操作');
    await tester.pumpWidget(
      _app(
        TideInkButton(
          recoil: recoil,
          onTap: () => taps++,
          child: const Text('操作'),
        ),
        reduceMotion: true,
      ),
    );
    final finger = await tester.startGesture(tester.getCenter(label));
    await tester.pump(const Duration(milliseconds: 200));
    expect(_scale(tester, label), 1);
    await finger.up();
    recoil.play();
    await tester.pump(const Duration(milliseconds: 80));
    expect(_scale(tester, label), 1);
    expect(taps, 1);
  });
}

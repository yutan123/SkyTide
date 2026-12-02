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

  testWidgets('popover trigger recoils twice only after the route closes', (
    tester,
  ) async {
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
    await tester.pump(const Duration(milliseconds: 120));
    expect(scale(), 1);
    await tester.pump(const Duration(milliseconds: 90));
    await tester.pump();

    final samples = <double>[scale()];
    for (var i = 0; i < 40; i++) {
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
  });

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

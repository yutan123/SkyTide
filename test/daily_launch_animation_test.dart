import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skytide/daily_launch_animation.dart';

void main() {
  const curtain = ValueKey('builtin-launch-curtain');
  const scene = ValueKey('builtin-launch-slash');

  testWidgets('tapping the opening skips without tapping the hidden home', (
    tester,
  ) async {
    String? savedDate;
    var taps = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DailyLaunchAnimation(
            lastPlayedDate: null,
            savePlayedDate: (date) async {
              savedDate = date;
            },
            child: Center(
              child: TextButton(
                onPressed: () => taps++,
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.byKey(scene), findsOneWidget);
    final home = tester.element(find.text('打开'));
    await tester.tapAt(tester.getCenter(find.text('打开')));
    await tester.pump();

    expect(taps, 0);
    expect(find.byKey(scene), findsNothing);
    expect(tester.element(find.text('打开')), same(home));
    expect(savedDate, isNotNull);
    await tester.tap(find.text('打开'));
    expect(taps, 1);
  });

  for (final brightness in Brightness.values) {
    testWidgets('the ${brightness.name} opening is opaque until the reveal', (
      tester,
    ) async {
      var saveCalls = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: brightness),
          home: DailyLaunchAnimation(
            lastPlayedDate: null,
            savePlayedDate: (_) async {
              saveCalls++;
            },
            child: const ColoredBox(color: Colors.red),
          ),
        ),
      );

      final overlay = find.byKey(curtain);
      double opacity() => tester.widget<Opacity>(overlay).opacity;
      expect(opacity(), 1);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1344));
      expect(opacity(), 1);
      await tester.pump(const Duration(milliseconds: 53));
      expect(opacity(), allOf(greaterThan(0), lessThan(1)));
      await tester.pump(const Duration(milliseconds: 48));
      expect(overlay, findsNothing);
      expect(saveCalls, 1);
    });
  }

  testWidgets('reduced motion shows a short static opening', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: DailyLaunchAnimation(
          lastPlayedDate: null,
          savePlayedDate: (_) async {},
          child: const Center(child: Text('首页')),
        ),
      ),
    );

    expect(find.byKey(curtain), findsOneWidget);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byKey(curtain), findsNothing);
    expect(find.text('首页'), findsOneWidget);
  });

  testWidgets('daily mode skips an already played day', (tester) async {
    final now = DateTime.now();
    var saveCalls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: DailyLaunchAnimation(
          lastPlayedDate: '${now.year}-${now.month}-${now.day}',
          savePlayedDate: (_) async {
            saveCalls++;
          },
          child: const Center(child: Text('首页')),
        ),
      ),
    );

    expect(find.text('首页'), findsOneWidget);
    expect(find.byKey(scene), findsNothing);
    expect(saveCalls, 0);
  });

  testWidgets(
    'plays once on a fresh launch after the saved day, not on resume or relaunch',
    (tester) async {
      final binding = tester.binding;
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      addTearDown(
        () => binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed),
      );
      final today = DateTime.now();
      final yesterday = DateTime(today.year, today.month, today.day - 1);
      var lastPlayed = '${yesterday.year}-${yesterday.month}-${yesterday.day}';
      var saved = 0;
      Widget launch() => MaterialApp(
        home: DailyLaunchAnimation(
          lastPlayedDate: lastPlayed,
          savePlayedDate: (date) async {
            saved++;
            lastPlayed = date;
          },
          child: const Center(child: Text('首页')),
        ),
      );
      await tester.pumpWidget(launch());
      final overlay = find.byKey(curtain);
      final home = tester.element(find.text('首页'));
      expect(overlay, findsOneWidget);

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 528));
      binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(overlay, findsNothing);

      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(overlay, findsNothing);
      expect(tester.element(find.text('首页')), same(home));
      expect(saved, 1);
      expect(lastPlayed, '${today.year}-${today.month}-${today.day}');

      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(overlay, findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(launch());
      expect(overlay, findsNothing);
      expect(tester.element(find.text('首页')), isNot(same(home)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1450));
      await tester.pump();
      expect(overlay, findsNothing);
      expect(saved, 1);
    },
  );

  testWidgets('resuming leaves the existing subpage visible and tappable', (
    tester,
  ) async {
    final binding = tester.binding;
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    addTearDown(
      () => binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed),
    );
    var presses = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: DailyLaunchAnimation(
          lastPlayedDate: null,
          savePlayedDate: (_) async {},
          child: Builder(
            builder: (context) => Center(
              child: TextButton(
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => Scaffold(
                      body: Center(
                        child: TextButton(
                          onPressed: () => presses++,
                          child: const Text('子页面按钮'),
                        ),
                      ),
                    ),
                  ),
                ),
                child: const Text('打开子页面'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tapAt(const Offset(400, 300)); // Skip the cold opening.
    await tester.pumpAndSettle();
    await tester.tap(find.text('打开子页面'));
    await tester.pumpAndSettle();
    final button = find.text('子页面按钮');
    final item = tester.element(button);

    binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(find.byKey(curtain), findsNothing);
    expect(tester.element(button), same(item));
    await tester.tap(button);
    expect(presses, 1);
  });

  testWidgets('one slash sweeps from the edge and reveals the blurred page', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const capture = ValueKey('opening-capture');
    await tester.pumpWidget(
      MaterialApp(
        home: RepaintBoundary(
          key: capture,
          child: DailyLaunchAnimation(
            lastPlayedDate: null,
            savePlayedDate: (_) async {},
            child: const Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: ColoredBox(color: Color(0xFFFF0000))),
                Expanded(child: ColoredBox(color: Color(0xFF00FF00))),
              ],
            ),
          ),
        ),
      ),
    );
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(capture),
    );

    Future<Uint8List> pixels() async => (await tester.runAsync(() async {
      final image = await boundary.toImage();
      try {
        return (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!.buffer.asUint8List();
      } finally {
        image.dispose();
      }
    }))!;
    int channel(Uint8List frame, int x, int y, int index) =>
        frame[(y * 360 + x) * 4 + index];

    await tester.pump();
    final black = await pixels();
    expect(channel(black, 180, 320, 0), 0);

    await tester.pump(const Duration(milliseconds: 240));
    final leading = await pixels();
    expect(channel(leading, 45, 397, 2), greaterThan(70));
    expect(channel(leading, 180, 320, 2), 0);

    await tester.pump(const Duration(milliseconds: 322));
    final slash = await pixels();
    expect(channel(slash, 180, 320, 2), greaterThan(120));
    // The two faces are broad but lie on opposite sides of one diagonal.
    expect(channel(slash, 305, 286, 2), greaterThan(40));
    expect(channel(slash, 55, 354, 2), greaterThan(40));
    expect(channel(slash, 305, 235, 2), 0);
    expect(channel(slash, 55, 405, 2), 0);

    await tester.pump(const Duration(milliseconds: 360));
    final opening = await pixels();
    // A hard red/green divider is a blend while exposed through the slit.
    expect(channel(opening, 180, 320, 0), greaterThan(60));
    expect(channel(opening, 180, 320, 1), greaterThan(55));
    expect(channel(opening, 40, 45, 0), 0);

    await tester.pump(const Duration(milliseconds: 528));
    expect(find.byKey(curtain), findsNothing);
    final revealed = await pixels();
    expect(channel(revealed, 180, 320, 0), 0);
    expect(channel(revealed, 180, 320, 1), 255);
    expect(channel(revealed, 40, 45, 0), 255);
  });
}

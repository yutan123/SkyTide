import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skytide/daily_launch_animation.dart';

void main() {
  const curtain = ValueKey('builtin-launch-curtain');
  const stars = ValueKey('builtin-launch-stars');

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

    expect(find.byKey(stars), findsOneWidget);
    final home = tester.element(find.text('打开'));
    await tester.tapAt(tester.getCenter(find.text('打开')));
    await tester.pump();

    expect(taps, 0);
    expect(find.byKey(stars), findsNothing);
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
      expect(
        tester
            .widget<ColoredBox>(
              find.descendant(of: overlay, matching: find.byType(ColoredBox)),
            )
            .color,
        Colors.black,
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 2550));
      expect(opacity(), 1);
      await tester.pump(const Duration(milliseconds: 260));
      expect(opacity(), allOf(greaterThan(0), lessThan(1)));
      await tester.pump(const Duration(milliseconds: 300));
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
    expect(find.byKey(stars), findsNothing);
    expect(saveCalls, 0);
  });

  testWidgets(
    'tuning mode plays on same-day launch and real foreground returns',
    (tester) async {
      final binding = tester.binding;
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      addTearDown(
        () => binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed),
      );
      final today = DateTime.now();
      var saved = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: DailyLaunchAnimation(
            lastPlayedDate: '${today.year}-${today.month}-${today.day}',
            savePlayedDate: (_) async {
              saved++;
            },
            playEveryOpen: true,
            child: const Center(child: Text('首页')),
          ),
        ),
      );
      final overlay = find.byKey(curtain);
      final home = tester.element(find.text('首页'));
      expect(overlay, findsOneWidget);

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1100));
      binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(overlay, findsNothing);

      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(tester.widget<Opacity>(overlay).opacity, 1);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 3010));
      await tester.pump();
      expect(overlay, findsNothing);
      expect(tester.element(find.text('首页')), same(home));
      expect(saved, 0);

      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(overlay, findsNothing);
    },
  );

  testWidgets('foreground playback covers an open subpage and preserves it', (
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
          playEveryOpen: true,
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
    expect(find.byKey(curtain), findsOneWidget);
    await tester.tapAt(tester.getCenter(button));
    await tester.pumpAndSettle();
    expect(presses, 0);
    expect(find.byKey(curtain), findsNothing);
    expect(tester.element(button), same(item));
    await tester.tap(button);
    expect(presses, 1);
  });

  testWidgets('star field expands, contracts and keeps animating late', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: DailyLaunchAnimation(
          lastPlayedDate: null,
          savePlayedDate: (_) async {},
          child: const ColoredBox(color: Colors.red),
        ),
      ),
    );
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(stars),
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

    ({int width, int lit}) extent(Uint8List frame) {
      var left = 360;
      var right = 0;
      var lit = 0;
      for (var y = 0; y < 392; y++) {
        for (var x = 0; x < 360; x++) {
          final i = (y * 360 + x) * 4;
          if (frame[i + 2] < 90) continue;
          if (x < left) left = x;
          if (x > right) right = x;
          lit++;
        }
      }
      return (width: right - left, lit: lit);
    }

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 360));
    final early = extent(await pixels());
    await tester.pump(const Duration(milliseconds: 1560));
    final spread = extent(await pixels());
    expect(spread.lit, greaterThan(early.lit));
    expect(spread.width, greaterThan(early.width + 90));

    await tester.pump(const Duration(milliseconds: 735));
    final compact = await pixels();
    expect(extent(compact).width, lessThan(spread.width * .65));
    expect(extent(compact).lit, greaterThan(25));
    await tester.pump(const Duration(milliseconds: 40));
    final moving = await pixels();
    // Compare only the constellation area, not the title or curtain fade.
    var different = 0;
    for (var i = 0; i < 360 * 392 * 4; i += 4) {
      if ((compact[i + 2] - moving[i + 2]).abs() > 12) different++;
    }
    expect(different, greaterThan(25));
  });
}

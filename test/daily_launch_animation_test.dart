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
      await tester.pump(const Duration(milliseconds: 2800));
      expect(opacity(), 1);
      await tester.pump(const Duration(milliseconds: 110));
      expect(opacity(), allOf(greaterThan(0), lessThan(1)));
      await tester.pump(const Duration(milliseconds: 100));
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
    'tuning mode plays on same-day fresh launches but not on resume',
    (tester) async {
      final binding = tester.binding;
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      addTearDown(
        () => binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed),
      );
      final today = DateTime.now();
      var saved = 0;
      Widget launch() => MaterialApp(
        home: DailyLaunchAnimation(
          lastPlayedDate: '${today.year}-${today.month}-${today.day}',
          savePlayedDate: (_) async {
            saved++;
          },
          playEveryLaunch: true,
          child: const Center(child: Text('首页')),
        ),
      );
      await tester.pumpWidget(launch());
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
      expect(overlay, findsNothing);
      expect(tester.element(find.text('首页')), same(home));
      expect(saved, 0);

      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(overlay, findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(launch());
      expect(overlay, findsOneWidget);
      expect(tester.element(find.text('首页')), isNot(same(home)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 3010));
      await tester.pump();
      expect(overlay, findsNothing);
      expect(saved, 0);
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
          playEveryLaunch: true,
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

  testWidgets('star field pulls back sharply, then grows outward faster', (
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

    ({int dots, int edges}) compactGeometry() {
      final paint = tester.widget<CustomPaint>(
        find.descendant(
          of: find.byKey(stars),
          matching: find.byType(CustomPaint),
        ),
      );
      final canvas = TestRecordingCanvas();
      paint.painter!.paint(canvas, boundary.size);
      final calls = canvas.invocations
          .map((entry) => entry.invocation)
          .toList();
      expect(calls.any((call) => call.memberName == #drawParagraph), isFalse);
      final lastLine = calls.lastIndexWhere(
        (call) => call.memberName == #drawLine,
      );
      final circles = calls
          .skip(lastLine + 1)
          .where((call) => call.memberName == #drawCircle)
          .length;
      final trailingPulse =
          lastLine > 0 &&
          (calls[lastLine].positionalArguments[2] as Paint).strokeWidth > 2.5;
      final edges = calls
          .where(
            (call) =>
                call.memberName == #drawLine &&
                (call.positionalArguments[2] as Paint).strokeWidth < 2.5,
          )
          .length;
      return (dots: (circles - (trailingPulse ? 1 : 0)) ~/ 3, edges: edges);
    }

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

    ({int width, int lit, int left, int right, int top, int bottom}) extent(
      Uint8List frame,
    ) {
      var left = 360;
      var right = 0;
      var top = 640;
      var bottom = 0;
      var lit = 0;
      for (var y = 0; y < 640; y++) {
        for (var x = 0; x < 360; x++) {
          final i = (y * 360 + x) * 4;
          if (frame[i + 2] < 90) continue;
          if (x < left) left = x;
          if (x > right) right = x;
          if (y < top) top = y;
          if (y > bottom) bottom = y;
          lit++;
        }
      }
      return (
        width: right - left,
        lit: lit,
        left: left,
        right: right,
        top: top,
        bottom: bottom,
      );
    }

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 360));
    final early = extent(await pixels());
    await tester.pump(const Duration(milliseconds: 1110));
    final spread = extent(await pixels());
    expect(spread.lit, greaterThan(early.lit));
    expect(spread.width, greaterThan(early.width + 90));

    await tester.pump(const Duration(milliseconds: 630));
    final compact = await pixels();
    final compactExtent = extent(compact);
    final firstGeometry = compactGeometry();
    expect(compactExtent.width, greaterThan(spread.width * .35));
    expect(compactExtent.width, lessThan(spread.width * .65));

    await tester.pump(const Duration(milliseconds: 260));
    final midGeometry = compactGeometry();
    final firstWave = midGeometry.dots - firstGeometry.dots;
    expect(firstWave, greaterThan(7));
    expect(midGeometry.edges, greaterThan(firstGeometry.edges + 10));

    await tester.pump(const Duration(milliseconds: 260));
    final nextGeometry = compactGeometry();
    final secondWave = nextGeometry.dots - midGeometry.dots;
    expect(secondWave, greaterThan(firstWave));

    await tester.pump(const Duration(milliseconds: 260));
    final lateGeometry = compactGeometry();
    expect(lateGeometry.dots - nextGeometry.dots, greaterThan(secondWave));
    expect(lateGeometry.edges, greaterThan(midGeometry.edges + 20));
    final late = extent(await pixels());
    expect(late.left, lessThan(compactExtent.left - 30));
    expect(late.right, greaterThan(compactExtent.right + 30));
    expect(late.top, lessThan(compactExtent.top - 35));
    expect(late.bottom, greaterThan(compactExtent.bottom + 35));
    expect(late.lit, greaterThan(compactExtent.lit * 1.5));

    // New stars must still appear during the final fade, not just pulse.
    await tester.pump(const Duration(milliseconds: 70)); // 2950 ms
    final fadeLate = compactGeometry();
    expect(fadeLate.dots, greaterThan(lateGeometry.dots));
    await tester.pump(const Duration(milliseconds: 35)); // 2985 ms
    final lastFrame = compactGeometry();
    expect(lastFrame.dots, greaterThan(fadeLate.dots));
    expect(
      tester.widget<Opacity>(find.byKey(curtain)).opacity,
      greaterThan(.2),
    );
    await tester.pump(const Duration(milliseconds: 31));
    expect(find.byKey(curtain), findsNothing);
  });
}

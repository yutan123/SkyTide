import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skytide/app_log_service.dart';
import 'package:skytide/log_session_detail_page.dart';
import 'package:skytide/tide_glass_island.dart';

void main() {
  testWidgets('log detail has a sliding title and pinned back island', (
    tester,
  ) async {
    final time = DateTime(2026);
    final session = AppLogSession(
      id: 'detail',
      startedAt: time,
      endedAt: time,
      entries: List.generate(30, (i) => AppLogEntry(time, 'INFO', 'Entry $i')),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => LogSessionDetailPage(session: session),
                ),
              ),
              child: const Text('打开日志'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开日志'));
    await tester.pumpAndSettle();
    expect(find.byType(AppBar), findsNothing);
    final title = find.text('日志详情');
    final back = find.widgetWithIcon(
      TideGlassIsland,
      Icons.arrow_back_ios_new_rounded,
    );
    final titleY = tester.getCenter(title).dy;
    final backY = tester.getCenter(back).dy;
    await tester.drag(find.byType(ListView), const Offset(0, -150));
    await tester.pumpAndSettle();
    expect(tester.getCenter(title).dy, lessThan(titleY));
    expect(tester.getCenter(back).dy, backY);
    await tester.tap(back);
    await tester.pumpAndSettle();
    expect(title, findsNothing);
  });

  testWidgets(
    'native focus reveal does not move history but dragging still does',
    (tester) async {
      final controller = ScrollController(initialScrollOffset: 250);
      final tallRow = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          home: ListView(
            controller: controller,
            physics: const HistoryLogScrollPhysics(),
            children: [
              SizedBox(key: tallRow, height: 2000),
              const SizedBox(height: 1000),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      final before = controller.offset;
      tallRow.currentContext!.findRenderObject()!.showOnScreen(
        duration: const Duration(milliseconds: 100),
      );
      await tester.pumpAndSettle();
      expect(controller.offset, before);
      await tester.drag(find.byType(ListView), const Offset(0, -150));
      await tester.pumpAndSettle();
      expect(controller.offset, greaterThan(before));
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );
}

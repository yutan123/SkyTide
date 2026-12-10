import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:skytide/bot_today_schedule_page.dart';
import 'package:skytide/db.dart';
import 'package:skytide/life_schedule_service.dart';
import 'package:skytide/theme.dart';
import 'package:skytide/tide_live_glass.dart';
import 'package:skytide/wallpaper_readability.dart';

import 'support/sqlite_bridge.dart';

class _GlassTheme extends TideTheme {
  bool wallpaper = false;

  void showWallpaper() {
    wallpaper = true;
    notifyListeners();
  }

  @override
  bool get hasGlobalBackground => wallpaper;

  @override
  bool get isGlobalBackgroundReady => true;

  @override
  ImageProvider<Object> get globalBackgroundImage =>
      const AssetImage('assets/images/logo.png');
}

Map<String, dynamic> slot(
  String start,
  String end,
  String activity, {
  bool rigid = false,
}) => {
  'time': start,
  'end_time': end,
  'activity': activity,
  'rigid': rigid,
  'steps': 500,
};

void main() {
  final past = slot('09:00', '10:00', '读书');
  final current = slot('10:00', '13:00', '写稿');
  final future = slot('13:00', '16:00', '跑步');
  final fixed = slot('16:00', '17:00', '就医', rigid: true);
  final sleep = slot('22:00', '次日06:00', '睡觉');
  final old = [past, current, future, fixed, sleep];
  final replacement = slot('13:00', '16:00', '看电影');
  const longTitle = '整理书桌上的书和笔记然后给朋友写一封信';
  final changedPast = slot('09:00', '13:00', '上课');

  test(
    'future merge protects current, elapsed and rigid slots at save time',
    () {
      final generated = [changedPast, replacement, sleep];
      List<Map<String, dynamic>>? merge(int hour, LifeScheduleRewrite mode) =>
          mergeLifeScheduleRewrite(
            day: '2026-12-08',
            cutoff: DateTime(2026, 12, 8, hour),
            mode: mode,
            existing: old,
            generated: generated,
          );
      expect(merge(12, LifeScheduleRewrite.futureOnly), [
        past,
        current,
        replacement,
        fixed,
        sleep,
      ]);
      expect(merge(13, LifeScheduleRewrite.futureOnly), old);
      expect(merge(12, LifeScheduleRewrite.wholeDay), [
        changedPast,
        replacement,
        fixed,
        sleep,
      ]);
    },
  );

  test('invalid, overlapping and incomplete replacements are rejected', () {
    for (final entries in [
      [slot('13:00', '12:00', '无效'), sleep],
      [slot('13:00', '15:00', '重叠'), slot('14:00', '16:00', '冲突'), sleep],
      [slot('14:00', '16:00', '漏掉一小时'), sleep],
    ]) {
      expect(
        mergeLifeScheduleRewrite(
          day: '2026-12-08',
          cutoff: DateTime(2026, 12, 8, 12),
          mode: LifeScheduleRewrite.futureOnly,
          existing: old,
          generated: entries,
        ),
        isNull,
      );
    }
  });

  testWidgets(
    'calendar edits history and running progress survives route reopen',
    (tester) async {
      final theme = _GlassTheme();
      addTearDown(theme.dispose);
      await tester.binding.setSurfaceSize(const Size(380, 780));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final service = LifeScheduleService.instance;
      final now = DateTime.now();
      final noon = DateTime(now.year, now.month, now.day, 12);
      final day = service.dateKey(now);
      final yesterday = DateTime(now.year, now.month, now.day - 1);
      final historicalDay = service.dateKey(yesterday);
      final db = DBManager();
      final sqlite = SqliteBridge();
      Map<String, dynamic> row(List<Map<String, dynamic>> entries) => {
        'id': 'test-schedule',
        'bot_id': 'test-bot',
        'date_key': day,
        'outfit': '日常穿搭',
        'timeline_json': jsonEncode(entries),
        'generated_at': 1,
        'updated_at': 1,
      };
      await tester.runAsync(() async {
        SharedPreferences.setMockInitialValues({});
        await sqlite.open();
        addTearDown(sqlite.close);
        await db.insertBot({'id': 'test-bot', 'name': '小天', 'chat_model': 'p'});
        await db.setKV(
          'provider_list',
          jsonEncode([
            {
              'id': 'p',
              'name': '测试',
              'url': 'https://schedule.invalid/v1',
              'key': 'test',
              'model': 'test-model',
            },
          ]),
        );
        await db.upsertLifeSchedule(
          row([
            ...old.reversed,
            slot('11:00', '11:01', longTitle),
            slot('11:01', '11:02', '喝水'),
            slot('12:00', '13:00', longTitle),
            slot('23:59', '次日00:00', '最后一分钟'),
          ]),
        );
        await db.upsertLifeSchedule({
          ...row([slot('08:00', '09:00', '晨跑'), slot('09:00', '10:00', '看报')]),
          'id': 'test-history',
          'date_key': historicalDay,
        });
        expect(
          await db.replaceLifeScheduleIfUnchanged(row([]), previous: row(old)),
          isFalse,
        );
      });
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        SkyTideThemeProvider(
          theme: theme,
          child: MaterialApp(
            navigatorKey: navigator,
            home: const Scaffold(body: Text('首页')),
          ),
        ),
      );
      Future<void> waitFor(Finder finder) async {
        for (var i = 0; i < 100; i++) {
          await tester.pump(const Duration(milliseconds: 25));
          if (finder.evaluate().isNotEmpty) return;
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 15)),
          );
        }
        expect(finder, findsOneWidget);
      }

      Future<void> open() async {
        navigator.currentState!.push<void>(
          MaterialPageRoute(
            builder: (_) => BotTodaySchedulePage(
              botId: 'test-bot',
              botName: '小天',
              clock: () => noon,
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));
        await waitFor(find.text('写稿'));
      }

      await open();
      void expectButtonContrast(String key, {bool enabled = true}) {
        final button = tester.widget<FilledButton>(find.byKey(ValueKey(key)));
        final states = {if (!enabled) WidgetState.disabled};
        expect(button.enabled, enabled);
        final foreground = button.style!.foregroundColor!.resolve(states)!;
        final fill = button.style!.backgroundColor!.resolve(states)!;
        expect(foreground.a, 1);
        expect(fill.a, 1);
        expect(wallpaperContrast(foreground, fill), greaterThanOrEqualTo(4.5));
      }

      expectButtonContrast('schedule-regenerate');
      expect(find.byType(TideLiveGlass), findsNothing);
      final titles = find.text(longTitle);
      expect(titles, findsNWidgets(2));
      final shortTile = find.ancestor(
        of: titles.first,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is PositionedDirectional &&
              widget.key.toString().contains('schedule-event-'),
        ),
      );
      expect(tester.getSize(shortTile).height, greaterThanOrEqualTo(36));
      expect(tester.widget<Text>(titles.first).overflow, TextOverflow.ellipsis);
      expect(tester.widget<Text>(titles.last).overflow, TextOverflow.clip);
      expect(
        tester.getSize(titles.last).height,
        greaterThan(tester.getSize(titles.first).height),
      );
      expect(
        tester.getRect(shortTile).contains(tester.getCenter(find.text('喝水'))),
        isFalse,
      );

      await tester.tap(shortTile);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextField, '11:00'), findsOneWidget);
      expect(find.widgetWithText(TextField, '11:01'), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      theme.showWallpaper();
      await tester.pump();
      expectButtonContrast('schedule-regenerate');
      expect(find.text('读书'), findsOneWidget);
      expect(find.textContaining('进行中'), findsOneWidget);
      expect(find.text('跑步').hitTestable(), findsOneWidget);
      expect(find.byType(TideBackground), findsOneWidget);
      expect(find.byType(TideLiveGlass), findsWidgets);
      final scroll = tester
          .widget<SingleChildScrollView>(
            find.byKey(const ValueKey('schedule-hour-grid')),
          )
          .controller!;
      final initialOffset = scroll.offset;
      scroll.jumpTo(scroll.position.maxScrollExtent);
      await tester.pump();
      final lastMinute = find.text('最后一分钟').hitTestable();
      expect(lastMinute, findsOneWidget);
      await tester.longPress(lastMinute);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextField, '23:59'), findsOneWidget);
      expect(find.widgetWithText(TextField, '00:00'), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      scroll.jumpTo(initialOffset);
      await tester.pump();
      final calendar = find.byKey(const ValueKey('schedule-open-month'));
      final historicalDate = find.byKey(
        ValueKey('schedule-date-$historicalDay'),
      );
      Future<void> openHistoricalMonth() async {
        await tester.tap(calendar);
        await tester.pumpAndSettle();
        if (yesterday.month != now.month) {
          await tester.tap(find.byTooltip('上个月'));
          await tester.pumpAndSettle();
        }
        await waitFor(historicalDate);
        for (var i = 0; i < 80; i++) {
          final cell = tester.widget<InkWell>(historicalDate);
          if (cell.onLongPress != null) break;
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
        }
        expect(tester.widget<InkWell>(historicalDate).onLongPress, isNotNull);
      }

      await openHistoricalMonth();
      expect(
        find
            .byKey(
              ValueKey(
                'schedule-date-${historicalDay.substring(0, 7)}-${DateUtils.getDaysInMonth(yesterday.year, yesterday.month)}',
              ),
            )
            .hitTestable(),
        findsOneWidget,
      );
      await tester.tap(historicalDate);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      await waitFor(find.text('晨跑'));
      expect(find.byKey(const ValueKey('schedule-regenerate')), findsNothing);
      await tester.longPress(find.text('晨跑'));
      await tester.pumpAndSettle();
      expect(find.text('编辑日程'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, '晨间散步');
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      final editedTile = find
          .descendant(
            of: find.byKey(const ValueKey('schedule-hour-grid')),
            matching: find.text('晨间散步'),
          )
          .hitTestable();
      await waitFor(editedTile);
      await tester.longPress(editedTile);
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除日程'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('确认删除'));
      await tester.pumpAndSettle();
      for (var i = 0; i < 80 && find.text('晨间散步').evaluate().isNotEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      expect(find.text('晨间散步'), findsNothing);
      expect(find.text('看报'), findsOneWidget);
      await openHistoricalMonth();
      await tester.longPress(historicalDate);
      await waitFor(find.text('确认删除'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('确认删除'));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        for (var i = 0; i < 80; i++) {
          if (await db.getLifeSchedule('test-bot', historicalDay) == null)
            break;
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        expect(await db.getLifeSchedule('test-bot', historicalDay), isNull);
        expect(await db.getLifeSchedule('test-bot', day), isNotNull);
      });
      for (var i = 0; i < 100 && find.text('看报').evaluate().isNotEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      expect(find.text('看报'), findsNothing);
      await tester.tap(find.text('关闭'));
      await tester.pumpAndSettle();
      final hour = find.byKey(const ValueKey('schedule-hour-8'));
      await waitFor(hour.hitTestable());
      await tester.tap(hour);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextField, '08:00'), findsOneWidget);
      expect(find.widgetWithText(TextField, '08:30'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, '补记事项');
      await tester.tap(find.text('保存'));
      Finder tile(String title) => find
          .descendant(
            of: find.byKey(const ValueKey('schedule-hour-grid')),
            matching: find.text(title),
          )
          .hitTestable();
      await waitFor(tile('补记事项'));
      await tester.pumpAndSettle();
      final firstLane = tester.getCenter(find.text('补记事项')).dx;
      for (final title in ['第二项', '第三项', '第四项']) {
        // Choose the free space far to the right, or the ruler if all lanes
        // are already occupied. Both use the selected hour as the start.
        if (title == '第二项') {
          final y = tester.getCenter(hour).dy + 3;
          final bg = find.byKey(const ValueKey('schedule-grid-background'));
          final offset = Offset(tester.getTopRight(bg).dx - 18, y + 5);
          expect(tester.getRect(bg).contains(offset), isTrue);
          await tester.tapAt(offset);
        } else {
          await tester.tap(hour);
        }
        await tester.pumpAndSettle();
        expect(
          tester
              .widgetList<TextField>(find.byType(TextField))
              .map((f) => f.controller!.text),
          ['', '08:00', '08:30'],
          reason: title,
        );
        await tester.enterText(find.byType(TextField).first, title);
        await tester.tap(find.text('保存'));
        if (title == '第四项') {
          await waitFor(find.textContaining('同一时间最多安排 3 条'));
          await tester.tap(find.text('取消'));
        } else {
          await waitFor(tile(title));
          await tester.pumpAndSettle();
          expect(tester.getCenter(find.text(title)).dx, greaterThan(firstLane));
        }
        await tester.pumpAndSettle();
      }
      await tester.runAsync(() async {
        final saved = await db.getLifeSchedule('test-bot', historicalDay);
        expect(decodeLifeScheduleTimeline(saved!).map((e) => e['activity']), [
          '补记事项',
          '第二项',
          '第三项',
        ]);
        expect(
          await db.getLifeScheduleControl('test-bot', historicalDay),
          'edited',
        );
      });
      await tester.tap(find.text('回到今天'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      await waitFor(find.text('写稿'));
      await tester.tap(find.text('重新生成日程'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<RadioGroup<LifeScheduleRewrite>>(
              find.byType(RadioGroup<LifeScheduleRewrite>),
            )
            .groupValue,
        LifeScheduleRewrite.futureOnly,
      );
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();

      final requested = Completer<void>();
      final reply = Completer<http.Response>();
      late Future<bool> result;
      await tester.runAsync(() async {
        result = http.runWithClient(
          () =>
              service.regenerateToday('test-bot', LifeScheduleRewrite.wholeDay),
          () => MockClient((_) {
            if (!requested.isCompleted) requested.complete();
            return reply.future;
          }),
        );
      });
      for (var i = 0; !requested.isCompleted && i < 400; i++) {
        await tester.pump(const Duration(milliseconds: 10));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
      }
      expect(requested.isCompleted, isTrue);
      const progress = ValueKey('schedule-generation-progress');
      await tester.pump();
      expect(find.byKey(progress), findsOneWidget);
      expectButtonContrast('schedule-regenerate', enabled: false);
      navigator.currentState!.pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      await open();
      expect(find.text('跑步').hitTestable(), findsOneWidget);
      expect(find.byKey(progress), findsOneWidget);
      await tester.runAsync(() async {
        reply.complete(
          http.Response(
            jsonEncode({
              'choices': [
                {
                  'message': {
                    'content': jsonEncode({
                      'outfit': '新穿搭',
                      'timeline': [changedPast, replacement, fixed, sleep],
                    }),
                  },
                  'finish_reason': 'stop',
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          ),
        );
        expect(await result, isTrue);
      });
      await waitFor(find.text('上课'));
      expect(find.byKey(progress), findsNothing);
      expectButtonContrast('schedule-regenerate');
      expect(find.text('读书'), findsNothing);
      await tester.runAsync(() async {
        final before = await db.getLifeSchedule('test-bot', day);
        final failed = await http.runWithClient(
          () =>
              service.regenerateToday('test-bot', LifeScheduleRewrite.wholeDay),
          () => MockClient((_) async => http.Response('invalid', 400)),
        );
        expect(failed, isFalse);
        expect(service.isRewriting('test-bot', day), isFalse);
        expect(await db.getLifeSchedule('test-bot', day), before);
        expect(await service.saveCalendarEdit(before!, null), isTrue);
        expect(await service.ensureToday('test-bot'), isNull);
        expect(await db.getLifeSchedule('test-bot', day), isNull);
        expect(
          await db.replaceLifeScheduleIfUnchanged(
            before,
            previous: null,
            automated: true,
          ),
          isFalse,
        );
      });
      await tester.pumpWidget(const SizedBox());
    },
  );
}

import 'dart:async';

import 'package:flutter/material.dart';

import 'db.dart';
import 'life_schedule_service.dart';
import 'theme.dart';
import 'tide_appearance_surface.dart';
import 'tide_glass_island.dart';
import 'ui_components.dart';

class BotTodaySchedulePage extends StatefulWidget {
  const BotTodaySchedulePage({
    super.key,
    required this.botId,
    required this.botName,
    this.clock = DateTime.now,
  });

  final String botId;
  final String botName;
  final DateTime Function() clock;

  @override
  State<BotTodaySchedulePage> createState() => _BotTodaySchedulePageState();
}

class _BotTodaySchedulePageState extends State<BotTodaySchedulePage> {
  final _service = LifeScheduleService.instance;
  final _scroll = ScrollController();
  late final Timer _clock;
  late DateTime _now = widget.clock();
  late String _day = _service.dateKey(_now);
  List<LifeScheduleSlot> _slots = [];
  bool _revealFuture = false;
  bool _loading = true;
  bool _readFailed = false;
  bool _enabled = true;
  int _read = 0;

  @override
  void initState() {
    super.initState();
    _service.revision.addListener(_refresh);
    _clock = Timer.periodic(const Duration(seconds: 15), (_) => _refresh());
    _refresh();
  }

  @override
  void dispose() {
    _clock.cancel();
    _service.revision.removeListener(_refresh);
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    final now = widget.clock();
    final day = _service.dateKey(now);
    final read = ++_read;
    setState(() {
      _now = now;
      if (day != _day) {
        _day = day;
        _slots = [];
        _revealFuture = false;
        _loading = true;
        _readFailed = false;
      }
    });
    try {
      final db = DBManager();
      final row = await db.getLifeSchedule(widget.botId, day);
      final enabled = await _service.enabled();
      final today = lifeScheduleSlots(
        day,
        row == null ? [] : decodeLifeScheduleTimeline(row),
      );
      // Include sleep (or another overnight slot) that started yesterday but
      // continued into today, without duplicating today's own entries.
      final midnight = DateTime(now.year, now.month, now.day);
      final yesterday = _service.dateKey(
        DateTime(now.year, now.month, now.day - 1),
      );
      final previous = await db.getLifeSchedule(widget.botId, yesterday);
      final carry = lifeScheduleSlots(
        yesterday,
        previous == null ? [] : decodeLifeScheduleTimeline(previous),
      ).where((slot) => slot.end.isAfter(midnight)).lastOrNull;
      if (!mounted || read != _read) return;
      setState(() {
        _slots = [
          if (carry != null &&
              (today.isEmpty || today.first.start.isAfter(midnight)))
            (
              entry: carry.entry,
              start: midnight,
              end: today.isNotEmpty && today.first.start.isBefore(carry.end)
                  ? today.first.start
                  : carry.end,
            ),
          ...today,
        ];
        _enabled = enabled;
        _loading = false;
        _readFailed = false;
      });
    } catch (_) {
      if (!mounted || read != _read) return;
      setState(() {
        _loading = false;
        _readFailed = true;
      });
    }
  }

  Future<void> _regenerate() async {
    var choice = LifeScheduleRewrite.futureOnly;
    final day = _day;
    final mode = await showTideDialog<LifeScheduleRewrite>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setChoice) => TideAlertDialog(
          kind: TideDialogKind.choice,
          title: const Text('重新生成日程'),
          scrollable: true,
          content: RadioGroup<LifeScheduleRewrite>(
            groupValue: choice,
            onChanged: (value) {
              if (value != null) setChoice(() => choice = value);
            },
            child: const Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                RadioListTile(
                  value: LifeScheduleRewrite.futureOnly,
                  title: Text('仅覆盖未开始的日程'),
                  subtitle: Text('保留已结束和正在进行的事项。'),
                  contentPadding: EdgeInsets.zero,
                ),
                RadioListTile(
                  value: LifeScheduleRewrite.wholeDay,
                  title: Text('覆盖全天日程'),
                  subtitle: Text('也会重排已开始的事项，固定事项除外。'),
                  contentPadding: EdgeInsets.zero,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, choice),
              child: const Text('开始生成'),
            ),
          ],
        ),
      ),
    );
    if (!mounted ||
        mode == null ||
        day != _service.dateKey() ||
        _service.isRewriting(widget.botId, day))
      return;
    final success = await _service.regenerateToday(widget.botId, mode);
    if (!mounted || _day != day || ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(success ? '今日日程已更新' : '未能重新生成，原日程已保留')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = TideTheme.of(context);
    final floating = !theme.usesMessagingLayout;
    return TideBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: floating ? null : AppBar(title: const Text('今日日程')),
        bottomNavigationBar: _generationBar(theme),
        body: floating
            ? TideGlassIslandViewport(
                header: TideGlassIslandHeader(
                  title: '今日日程',
                  scrollController: _scroll,
                  onBack: () => Navigator.maybePop(context),
                ),
                builder: _body,
              )
            : _body(0),
      ),
    );
  }

  Widget _generationBar(TideTheme theme) {
    final running = _service.isRewriting(widget.botId, _day);
    final actionColor = theme.readableWallpaperTint(theme.primary);
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(16, 2, 16, 8),
      child: TideMaterialCard(
        child: Row(
          children: [
            TextButton.icon(
              onPressed: running || !_enabled ? null : _regenerate,
              style: TextButton.styleFrom(foregroundColor: actionColor),
              icon: const Icon(Icons.auto_awesome_rounded, size: 18),
              label: Text(running ? '正在生成' : '重新生成日程'),
            ),
            if (running)
              Expanded(
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(start: 10, end: 12),
                  child: LinearProgressIndicator(
                    key: const ValueKey('schedule-generation-progress'),
                    semanticsLabel: '正在生成今日日程',
                    borderRadius: BorderRadius.circular(8),
                    color: actionColor,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _body(double inset) {
    final theme = TideTheme.of(context);
    final futureCount = _slots.where((s) => s.start.isAfter(_now)).length;
    final visible = _revealFuture
        ? _slots
        : _slots.where((s) => !s.start.isAfter(_now)).toList();
    final actionColor = theme.readableWallpaperTint(theme.primary);
    return ListView(
      controller: _scroll,
      padding: EdgeInsets.fromLTRB(16, inset + 10, 16, 16),
      children: [
        Text(
          '${widget.botName} 的一天',
          style: TextStyle(
            color: theme.onBackgroundStrong,
            fontSize: 24,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 4),
        Text(_day, style: TextStyle(color: theme.onBackgroundWeak)),
        const SizedBox(height: 10),
        const SizedBox(height: 12),
        if (_loading)
          const Center(child: CircularProgressIndicator())
        else if (_readFailed && _slots.isEmpty)
          Center(
            child: TextButton(
              onPressed: _refresh,
              child: const Text('读取失败，点击重试'),
            ),
          )
        else if (visible.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 18),
            child: Text(
              !_enabled && _slots.isEmpty
                  ? '日程功能未开启'
                  : _slots.isEmpty
                  ? '今天还没有日程'
                  : '今天的日程还未开始',
              style: TextStyle(color: theme.onBackgroundWeak),
            ),
          ),
        for (final (index, slot) in visible.indexed)
          _ScheduleTimelineRow(
            slot: slot,
            now: _now,
            first: index == 0,
            last: index == visible.length - 1,
          ),
        if (futureCount > 0)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: () => setState(() => _revealFuture = !_revealFuture),
              style: TextButton.styleFrom(foregroundColor: actionColor),
              icon: Icon(_revealFuture ? Icons.expand_less : Icons.expand_more),
              label: Text(
                _revealFuture ? '收起未开始的日程' : '展开未开始的日程（$futureCount）',
              ),
            ),
          ),
      ],
    );
  }
}

class _ScheduleTimelineRow extends StatelessWidget {
  const _ScheduleTimelineRow({
    required this.slot,
    required this.now,
    required this.first,
    required this.last,
  });
  final LifeScheduleSlot slot;
  final DateTime now;
  final bool first;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final theme = TideTheme.of(context);
    final future = slot.start.isAfter(now);
    final current = !future && slot.end.isAfter(now);
    final accent = theme.readableWallpaperTint(theme.primary);
    final dot = current ? accent : theme.onBackgroundWeak;
    final clock = MaterialLocalizations.of(context);
    String time(DateTime t) => clock.formatTimeOfDay(
      TimeOfDay.fromDateTime(t),
      alwaysUse24HourFormat: true,
    );
    final end =
        '${slot.end.day == slot.start.day ? '' : '次日 '}${time(slot.end)}';
    final weather = '${slot.entry['weather'] ?? ''}'.trim();
    return Stack(
      children: [
        PositionedDirectional(
          start: 8,
          top: first ? 28 : 0,
          bottom: last ? null : 0,
          height: last ? (first ? 0 : 28) : null,
          child: ColoredBox(
            color: theme.onBackgroundWeak.withValues(alpha: .32),
            child: const SizedBox(width: 2),
          ),
        ),
        PositionedDirectional(
          start: current ? 3 : 5,
          top: current ? 22 : 24,
          child: DecoratedBox(
            decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
            child: SizedBox.square(dimension: current ? 12 : 8),
          ),
        ),
        Padding(
          padding: const EdgeInsetsDirectional.only(start: 24, bottom: 8),
          child: TideMaterialCard(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: 10,
                    runSpacing: 4,
                    children: [
                      Text(
                        '${time(slot.start)} – $end',
                        style: TextStyle(
                          color: theme.onGlassWeak,
                          fontSize: 12,
                        ),
                      ),
                      Text(
                        current
                            ? '进行中'
                            : future
                            ? '未开始'
                            : '已结束',
                        style: TextStyle(
                          color: current
                              ? theme.readableWallpaperTint(
                                  theme.primary,
                                  target: 4.5,
                                )
                              : theme.onGlassWeak,
                          fontSize: 12,
                          fontWeight: current
                              ? FontWeight.w700
                              : FontWeight.normal,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Text(
                    '${slot.entry['activity']}',
                    style: TextStyle(
                      color: theme.onGlassStrong,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (weather.isNotEmpty || slot.entry['rigid'] == true) ...[
                    const SizedBox(height: 6),
                    Text(
                      [
                        if (weather.isNotEmpty) weather,
                        if (slot.entry['rigid'] == true) '固定事项',
                      ].join(' · '),
                      style: TextStyle(color: theme.onGlassWeak, fontSize: 12),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

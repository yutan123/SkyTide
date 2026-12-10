import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'db.dart';
import 'life_schedule_service.dart';
import 'theme.dart';
import 'tide_appearance_surface.dart';
import 'tide_glass_island.dart';
import 'tide_button_feedback.dart';
import 'ui_components.dart';
import 'wallpaper_readability.dart';

typedef _CalendarEvent = ({
  LifeScheduleSlot slot,
  Map<String, dynamic> row,
  List<Map<String, dynamic>> entries,
  int index,
});

const _scheduleColors = [
  Color(0xff3e886e),
  Color(0xff4c7fae),
  Color(0xff8963ac),
  Color(0xffb56d86),
  Color(0xffad733c),
  Color(0xff3c8b97),
  Color(0xff81843d),
  Color(0xff9f655c),
  Color(0xff626ab2),
  Color(0xffa15c98),
  Color(0xffa58329),
  Color(0xff528558),
];

int _scheduleColorSeed(String value) {
  var hash = 0;
  for (final unit in value.codeUnits) {
    hash = (hash * 31 + unit) & 0x7fffffff;
  }
  return hash;
}

String _clockLabel(DateTime time) =>
    '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';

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
  static const _hourHeight = 76.0;
  static const _gridTop = 16.0;
  static const _rulerWidth = 56.0;
  final _service = LifeScheduleService.instance;
  final _scroll = ScrollController();
  late final Timer _clock;
  late DateTime _now = widget.clock();
  late DateTime _selected = DateUtils.dateOnly(_now);
  String get _day => _service.dateKey(_selected);
  bool get _isToday => DateUtils.isSameDay(_selected, _now);
  List<_CalendarEvent> _events = [];
  bool _loading = true;
  bool _readFailed = false;
  bool _enabled = true;
  Map<String, dynamic>? _selectedRow;
  int _read = 0;

  @override
  void initState() {
    super.initState();
    _service.revision.addListener(_refresh);
    _clock = Timer.periodic(const Duration(seconds: 30), (_) => _refresh());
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
    final selected = _selected;
    final day = _day;
    final read = ++_read;
    if (DateUtils.isSameDay(now, _now) == false && _isToday) {
      _select(now);
      return;
    }
    try {
      final db = DBManager();
      final row = await db.getLifeSchedule(widget.botId, day);
      final deleted =
          await db.getLifeScheduleControl(widget.botId, day) == 'deleted';
      final enabled = await _service.enabled();
      final yesterday = DateTime(
        selected.year,
        selected.month,
        selected.day - 1,
      );
      final previous = await db.getLifeSchedule(
        widget.botId,
        _service.dateKey(yesterday),
      );
      List<_CalendarEvent> events(Map<String, dynamic>? from) {
        if (from == null) return [];
        final entries = decodeLifeScheduleTimeline(from);
        return [
          for (final slot in lifeScheduleSlots(
            from['date_key'] as String,
            entries,
          ))
            (
              slot: slot,
              row: from,
              entries: entries,
              index: entries.indexOf(slot.entry),
            ),
        ];
      }

      final own = events(row);
      final carried = events(
        previous,
      ).where((e) => e.slot.end.isAfter(selected));
      if (!mounted || read != _read) return;
      final firstLoad = _loading;
      setState(() {
        _now = now;
        _selectedRow = row;
        _events =
            [
              if (!deleted)
                for (final carry in carried)
                  (
                    slot: (
                      entry: carry.slot.entry,
                      start: selected,
                      end: carry.slot.end,
                    ),
                    row: carry.row,
                    entries: carry.entries,
                    index: carry.index,
                  ),
              ...own,
            ]..sort((a, b) {
              final start = a.slot.start.compareTo(b.slot.start);
              return start != 0 ? start : a.slot.end.compareTo(b.slot.end);
            });
        _enabled = enabled;
        _loading = false;
        _readFailed = false;
      });
      if (firstLoad) {
        final base = _isToday ? math.max(0, now.hour - 4) : 8;
        final recent = own.where((e) => e.slot.start.hour >= 5).firstOrNull;
        final hour = _isToday
            ? (recent == null ? base : math.min(base, recent.slot.start.hour))
            : recent?.slot.start.hour ?? (own.isEmpty ? base : 0);
        final initialOffset = hour * _hourHeight;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && day == _day && _scroll.hasClients) {
            _scroll.jumpTo(
              initialOffset.clamp(0, _scroll.position.maxScrollExtent),
            );
          }
        });
      }
    } catch (_) {
      if (!mounted || read != _read) return;
      setState(() {
        _now = now;
        _loading = false;
        _readFailed = true;
      });
    }
  }

  void _select(DateTime date) {
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() {
      _now = widget.clock();
      _selected = DateUtils.dateOnly(date);
      _events = [];
      _loading = true;
      _readFailed = false;
      _selectedRow = null;
    });
    _refresh();
  }

  Future<void> _openCalendar() async {
    final picked = await showTideDialog<DateTime>(
      context: context,
      builder: (_) => _ScheduleMonthDialog(
        botId: widget.botId,
        selected: _selected,
        today: DateUtils.dateOnly(_now),
        onDelete: _deleteDay,
      ),
    );
    if (mounted && picked != null) _select(picked);
  }

  Future<bool> _deleteDay(BuildContext dialogContext, DateTime date) async {
    final day = _service.dateKey(date);
    try {
      final row = await DBManager().getLifeSchedule(widget.botId, day);
      if (!dialogContext.mounted || row == null) return false;
      if (!await _confirm(
        dialogContext,
        '删除 $day 的日程？',
        '当天的全部事项都会删除，不影响其他日期和日记。',
      )) {
        return false;
      }
      final saved = await _service.saveCalendarEdit(row, null);
      if (saved && mounted && day == _day) await _refresh();
      _notify(saved ? '已删除当天日程' : '日程已发生变化，请重试');
      return saved;
    } catch (_) {
      _notify('删除失败，原日程未修改');
      return false;
    }
  }

  Future<void> _edit({
    _CalendarEvent? event,
    DateTime? start,
    DateTime? end,
  }) async {
    final row = event?.row ?? _selectedRow;
    final day = row?['date_key'] as String? ?? _day;
    final entries = event != null
        ? List<Map<String, dynamic>>.of(event.entries)
        : row == null
        ? <Map<String, dynamic>>[]
        : decodeLifeScheduleTimeline(row);
    final index = event?.index;
    final entry = index == null ? null : entries[index];
    final dayStart = DateTime.parse(day);
    final defaultStart =
        start ?? DateTime(dayStart.year, dayStart.month, dayStart.day, 9);
    final defaultEnd = end ?? defaultStart.add(const Duration(minutes: 30));
    final change =
        await showTideDialog<({Map<String, dynamic>? entry, bool delete})>(
          context: context,
          builder: (_) => _ScheduleEditDialog(
            day: day,
            entry: entry,
            start: _clockLabel(defaultStart),
            end:
                '${DateUtils.isSameDay(dayStart, defaultEnd) ? '' : '次日'}${_clockLabel(defaultEnd)}',
            others: [
              for (final (i, item) in entries.indexed)
                if (i != index) item,
            ],
            loadAdjacent: () async {
              final db = DBManager();
              final result = <LifeScheduleSlot>[];
              for (final offset in [-1, 1]) {
                final adjacent = _service.dateKey(
                  DateTime(
                    dayStart.year,
                    dayStart.month,
                    dayStart.day + offset,
                  ),
                );
                final row = await db.getLifeSchedule(widget.botId, adjacent);
                if (row != null) {
                  result.addAll(
                    lifeScheduleSlots(
                      adjacent,
                      decodeLifeScheduleTimeline(row),
                    ),
                  );
                }
              }
              return result;
            },
          ),
        );
    if (!mounted || change == null) return;
    if (change.delete && index != null) {
      entries.removeAt(index);
    } else if (change.entry case final item?) {
      if (index == null) {
        entries.add(item);
      } else {
        entries[index] = item;
      }
      entries.sort((a, b) => '${a['time']}'.compareTo('${b['time']}'));
    } else {
      return;
    }
    try {
      final saved = await _service.saveCalendarDay(
        widget.botId,
        day,
        previous: row,
        timeline: entries.isEmpty ? null : entries,
      );
      _notify(
        saved
            ? (change.delete
                  ? '已删除这条日程'
                  : index == null
                  ? '已添加日程'
                  : '日程已修改')
            : '日程已发生变化，请重试',
      );
    } catch (_) {
      _notify('保存失败，原日程未修改');
    }
  }

  Future<bool> _confirm(
    BuildContext context,
    String title,
    String detail,
  ) async =>
      await showTideDialog<bool>(
        context: context,
        builder: (context) => TideAlertDialog(
          title: Text(title),
          content: Text(detail),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(
                '确认删除',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          ],
        ),
      ) ??
      false;

  void _notify(String message) {
    if (mounted)
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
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
        _service.isRewriting(widget.botId, day)) {
      return;
    }
    final success = await _service.regenerateToday(widget.botId, mode);
    if (!mounted || _day != day || ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(success ? '今日日程已更新' : '未能重新生成，原日程已保留')),
    );
  }

  @override
  Widget build(BuildContext context) => TideBackground(
    child: Scaffold(
      backgroundColor: Colors.transparent,
      body: TideGlassIslandViewport(
        header: TideGlassIslandHeader(
          title: '日程',
          onBack: () => Navigator.maybePop(context),
          trailing: _isToday ? _generateButton() : null,
          pinTrailing: true,
        ),
        builder: (inset) => Padding(
          padding: EdgeInsets.only(top: inset),
          child: Column(
            children: [
              _dateStrip(),
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _readFailed
                    ? Center(
                        child: TextButton(
                          onPressed: _refresh,
                          child: const Text('读取失败，点此重试'),
                        ),
                      )
                    : _timeline(),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _generateButton() {
    final scheme = ColorScheme.of(context);
    final dark = scheme.brightness == Brightness.dark;
    final fill = dark ? const Color(0xff244239) : const Color(0xffe0f1e8);
    final ink = dark ? const Color(0xffbcebd4) : const Color(0xff19563f);
    final running = _service.isRewriting(widget.botId, _day);
    return FilledButton(
      key: const ValueKey('schedule-regenerate'),
      onPressed: running || _loading || !_enabled ? null : _regenerate,
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 42),
        textStyle: const TextStyle(
          fontFamily: 'TideFont',
          fontSize: 13,
          fontWeight: FontWeight.w700,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 13),
        backgroundColor: fill,
        foregroundColor: ink,
        disabledBackgroundColor: fill,
        disabledForegroundColor: ink,
        side: BorderSide(color: ink.withValues(alpha: .15)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (running)
            SizedBox.square(
              dimension: 13,
              child: CircularProgressIndicator(
                key: const ValueKey('schedule-generation-progress'),
                semanticsLabel: '正在重新生成今日日程',
                color: ink,
                strokeWidth: 2,
              ),
            )
          else
            const Icon(Icons.auto_awesome_rounded, size: 15),
          const SizedBox(width: 6),
          const Flexible(
            child: Text('重新生成日程', maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
        ],
      ),
    );
  }

  Widget _dateStrip() {
    final theme = TideTheme.of(context);
    final ink = theme.onBackgroundStrong;
    final accent = theme.isDark
        ? const Color(0xffa8e6c8)
        : const Color(0xff226849);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
      child: Column(
        children: [
          Row(
            children: [
              TextButton.icon(
                key: const ValueKey('schedule-open-month'),
                onPressed: _openCalendar,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  foregroundColor: ink,
                  textStyle: const TextStyle(
                    fontFamily: 'TideFont',
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                iconAlignment: IconAlignment.end,
                icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 18),
                label: Text('${_selected.year}年${_selected.month}月'),
              ),
              const Spacer(),
              if (!_isToday)
                TextButton(
                  onPressed: () => _select(_now),
                  style: TextButton.styleFrom(foregroundColor: ink),
                  child: const Text('回到今天'),
                )
              else
                Text(
                  '今日日程',
                  style: TextStyle(
                    color: ink.withValues(alpha: .72),
                    fontSize: 12,
                  ),
                ),
              const SizedBox(width: 5),
            ],
          ),
          Row(
            children: [
              for (final offset in [-1, 0, 1])
                Expanded(child: _dayChip(offset, ink, accent)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _dayChip(int offset, Color ink, Color accent) {
    final day = DateTime(
      _selected.year,
      _selected.month,
      _selected.day + offset,
    );
    final selected = offset == 0;
    final weekday = '一二三四五六日'[day.weekday - 1];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      child: Material(
        color: selected ? accent.withValues(alpha: .11) : Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: TideInkButton(
          onTap: selected ? _openCalendar : () => _select(day),
          borderRadius: BorderRadius.circular(16),
          haptic: true,
          child: Semantics(
            selected: selected,
            label: '${day.month}月${day.day}日',
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                children: [
                  Text(
                    '周$weekday',
                    style: TextStyle(
                      fontSize: 11,
                      color: selected ? accent : ink.withValues(alpha: .75),
                    ),
                  ),
                  Text(
                    '${day.day}',
                    style: TextStyle(
                      fontSize: 21,
                      height: 1.2,
                      color: selected ? accent : ink,
                      fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  DateTime _atMinute(int minute) => DateTime(
    _selected.year,
    _selected.month,
    _selected.day,
    minute ~/ 60,
    minute % 60,
  );

  void _addAt(int minute) {
    final start = minute.clamp(0, 1439);
    _edit(start: _atMinute(start), end: _atMinute(math.min(1440, start + 30)));
  }

  Widget _timeline() {
    final theme = TideTheme.of(context);
    final ink = theme.onBackgroundStrong;
    final gridInk = ink.withValues(alpha: .11);
    final dayEnd = _atMinute(1440);
    const timelineHeight = 24 * _hourHeight;
    double minute(DateTime time) =>
        time.isBefore(dayEnd) ? time.hour * 60 + time.minute.toDouble() : 1440;
    double y(double minute) => _gridTop + minute * _hourHeight / 60;
    const minimumTileHeight = 36.0;
    final laneEnds = <double>[];
    final placements =
        <
          ({
            _CalendarEvent event,
            int lane,
            Color accent,
            double top,
            double height,
          })
        >[];
    final used = <int>{};
    int? last;
    var gridBottom = y(1440) + 16;

    for (final event in _events) {
      final top = y(minute(event.slot.start)) + .5;
      final height = math.max(
        minimumTileHeight,
        y(minute(event.slot.end)) - top - .5,
      );
      // Place using the painted bounds so consecutive short events don't
      // cover each other's hit targets. The saved times and the validation
      // of up to three simultaneous events still use the actual interval.
      final bottom = top + height;
      gridBottom = math.max(gridBottom, bottom + 8);
      var lane = laneEnds.indexWhere((end) => end <= top);
      if (lane < 0) {
        lane = laneEnds.length;
        laneEnds.add(bottom);
      } else {
        laneEnds[lane] = bottom;
      }
      if (used.length == _scheduleColors.length) used.clear();
      final entry = event.slot.entry;
      var color =
          _scheduleColorSeed(
            '${event.row['date_key']}|${entry['time']}|${entry['end_time']}|${entry['activity']}',
          ) %
          _scheduleColors.length;
      while (used.contains(color) || (used.isEmpty && color == last)) {
        color = (color + 1) % _scheduleColors.length;
      }
      used.add(color);
      last = color;
      placements.add((
        event: event,
        lane: lane,
        accent: _scheduleColors[color],
        top: top,
        height: height,
      ));
    }

    return LayoutBuilder(
      builder: (context, box) {
        final laneCount = math.max(3, laneEnds.length);
        final width = laneCount > 3
            ? math.max(box.maxWidth, _rulerWidth + 12 + laneCount * 76.0)
            : box.maxWidth;
        final laneWidth = (width - _rulerWidth - 12) / laneCount;
        final timeline = SingleChildScrollView(
          key: const ValueKey('schedule-hour-grid'),
          controller: _scroll,
          child: SizedBox(
            height: gridBottom + MediaQuery.paddingOf(context).bottom,
            width: width,
            child: Stack(
              children: [
                PositionedDirectional(
                  start: _rulerWidth,
                  end: 12,
                  top: _gridTop,
                  height: timelineHeight,
                  child: GestureDetector(
                    key: const ValueKey('schedule-grid-background'),
                    behavior: HitTestBehavior.opaque,
                    onTapUp: (details) {
                      final tapped =
                          details.localPosition.dy / _hourHeight * 60;
                      _addAt((tapped / 15).floor() * 15);
                    },
                    child: const SizedBox.expand(),
                  ),
                ),
                for (var hour = 0; hour <= 24; hour++)
                  PositionedDirectional(
                    start: _rulerWidth,
                    end: 12,
                    top: y(hour * 60.0),
                    child: IgnorePointer(
                      child: Divider(height: 1, color: gridInk),
                    ),
                  ),
                for (var lane = 0; lane <= laneCount; lane++)
                  PositionedDirectional(
                    start: _rulerWidth + lane * laneWidth,
                    top: _gridTop,
                    height: timelineHeight,
                    child: IgnorePointer(
                      child: ColoredBox(
                        color: gridInk.withValues(alpha: .065),
                        child: const SizedBox(width: 1),
                      ),
                    ),
                  ),
                for (var hour = 0; hour <= 24; hour++)
                  PositionedDirectional(
                    top: y(hour * 60.0) - 15,
                    start: 0,
                    width: _rulerWidth,
                    child: Semantics(
                      button: hour < 24,
                      label: hour < 24 ? '$hour 点，添加日程' : null,
                      child: GestureDetector(
                        key: ValueKey('schedule-hour-$hour'),
                        behavior: HitTestBehavior.opaque,
                        onTap: hour < 24 ? () => _addAt(hour * 60) : null,
                        child: SizedBox(
                          height: 30,
                          child: Align(
                            alignment: AlignmentDirectional.centerEnd,
                            child: Padding(
                              padding: const EdgeInsetsDirectional.only(end: 6),
                              child: Text(
                                '${hour.toString().padLeft(2, '0')}:00',
                                style: TextStyle(
                                  color: ink.withValues(alpha: .78),
                                  fontSize: 11,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                if (_isToday)
                  PositionedDirectional(
                    top: y(minute(_now)) - 3,
                    start: _rulerWidth - 3,
                    end: 12,
                    child: IgnorePointer(
                      child: Row(
                        children: [
                          const DecoratedBox(
                            decoration: BoxDecoration(
                              color: Color(0xff4c9b79),
                              shape: BoxShape.circle,
                            ),
                            child: SizedBox.square(dimension: 6),
                          ),
                          Expanded(
                            child: Container(
                              height: 1,
                              color: const Color(0x994c9b79),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                for (final item in placements)
                  PositionedDirectional(
                    key: ValueKey(
                      'schedule-event-${item.event.row['date_key']}-${item.event.index}',
                    ),
                    start: _rulerWidth + item.lane * laneWidth + 2,
                    top: item.top,
                    width: laneWidth - 4,
                    height: item.height,
                    child: _ScheduleTile(
                      event: item.event,
                      accent: item.accent,
                      current:
                          _isToday &&
                          !item.event.slot.start.isAfter(_now) &&
                          item.event.slot.end.isAfter(_now),
                      onEdit: () => _edit(event: item.event),
                    ),
                  ),
              ],
            ),
          ),
        );
        if (width == box.maxWidth) return timeline;
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(width: width, child: timeline),
        );
      },
    );
  }
}

class _ScheduleTile extends StatelessWidget {
  const _ScheduleTile({
    required this.event,
    required this.accent,
    required this.current,
    required this.onEdit,
  });

  final _CalendarEvent event;
  final Color accent;
  final bool current;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final tide = TideTheme.of(context);
    final scheme = ColorScheme.of(context);
    final entry = event.slot.entry;
    final title = '${entry['activity']}';
    final time = '${entry['time']}–${entry['end_time']}';
    final accent = tide.isDark
        ? Color.lerp(this.accent, Colors.white, .21)!
        : this.accent;
    return Semantics(
      label: '$title，$time',
      button: true,
      onTap: onEdit,
      onLongPress: onEdit,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTap: onEdit,
        onLongPress: onEdit,
        child: CardTheme(
          data: CardTheme.of(context).copyWith(
            margin: EdgeInsets.zero,
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: BorderSide(color: accent.withValues(alpha: .13)),
            ),
          ),
          child: TideMaterialCard(
            color: Color.alphaBlend(
              accent.withValues(alpha: current ? .23 : .14),
              scheme.surface,
            ),
            child: ClipRect(
              child: LayoutBuilder(
                builder: (context, size) => Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        4,
                        math.min(5, size.maxHeight / 4),
                        0,
                        math.min(5, size.maxHeight / 4),
                      ),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: accent,
                          borderRadius: BorderRadius.circular(3),
                        ),
                        child: const SizedBox(width: 3),
                      ),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 4,
                        ),
                        child: _ScheduleTileLabel(
                          title: title,
                          time: time,
                          current: current,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ScheduleTileLabel extends StatelessWidget {
  const _ScheduleTileLabel({
    required this.title,
    required this.time,
    required this.current,
  });

  final String title, time;
  final bool current;

  @override
  Widget build(BuildContext context) {
    final tide = TideTheme.of(context);
    final direction = Directionality.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final base = DefaultTextStyle.of(context).style;
    final heading = base.merge(
      TextStyle(
        fontSize: 12,
        height: 1.15,
        fontWeight: FontWeight.w700,
        color: wallpaperRoleColor(context, tide.textStrong),
      ),
    );
    final detail = base.merge(
      TextStyle(
        fontSize: 10,
        height: 1.15,
        color: wallpaperRoleColor(context, tide.textWeak, secondary: true),
      ),
    );
    // Measure the real paragraph at the lane width and current text scale.
    // Optional metadata never bumps an otherwise fitting title off the tile.
    ({double height, List<LineMetrics> lines}) measure(
      String value,
      TextStyle style,
      double maxWidth, {
      int? maxLines,
    }) {
      final painter = TextPainter(
        text: TextSpan(text: value, style: style),
        textDirection: direction,
        textScaler: scaler,
        maxLines: maxLines,
      )..layout(maxWidth: maxWidth);
      final metrics = (
        height: painter.height,
        lines: painter.computeLineMetrics(),
      );
      painter.dispose();
      return metrics;
    }

    return LayoutBuilder(
      builder: (context, size) {
        final titleSize = measure(title, heading, size.maxWidth);
        final rowHeight = measure(
          time,
          detail,
          size.maxWidth,
          maxLines: 1,
        ).height;
        final currentHeight = current
            ? measure('进行中', detail, size.maxWidth, maxLines: 1).height
            : 0.0;
        final spare = size.maxHeight - titleSize.height;
        final showTime = spare >= rowHeight;
        final showCurrent = current && spare >= rowHeight + currentHeight;
        var usedHeight = 0.0;
        var lines = 0;
        for (final line in titleSize.lines) {
          usedHeight += line.height;
          if (usedHeight > size.maxHeight) break;
          lines++;
        }
        final fits = spare >= 0;
        return Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Flexible(
              child: Text(
                title,
                maxLines: fits
                    ? math.max(1, titleSize.lines.length)
                    : math.max(1, lines),
                overflow: fits ? TextOverflow.clip : TextOverflow.ellipsis,
                style: heading,
              ),
            ),
            if (showTime)
              Text(
                time,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: detail,
              ),
            if (showCurrent)
              Text(
                '进行中',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: detail,
              ),
          ],
        );
      },
    );
  }
}

class _ScheduleMonthDialog extends StatefulWidget {
  const _ScheduleMonthDialog({
    required this.botId,
    required this.selected,
    required this.today,
    required this.onDelete,
  });
  final String botId;
  final DateTime selected, today;
  final Future<bool> Function(BuildContext context, DateTime day) onDelete;

  @override
  State<_ScheduleMonthDialog> createState() => _ScheduleMonthDialogState();
}

class _ScheduleMonthDialogState extends State<_ScheduleMonthDialog> {
  late DateTime _month = DateTime(widget.selected.year, widget.selected.month);
  late Future<Set<String>> _dates = _load();
  String _key(DateTime date) => LifeScheduleService.instance.dateKey(date);

  Future<Set<String>> _load() => DBManager().lifeScheduleDates(
    widget.botId,
    _key(_month),
    _key(DateTime(_month.year, _month.month + 1)),
  );

  void _reloadDates() {
    final dates = _load();
    setState(() {
      _dates = dates;
    });
  }

  void _changeMonth(int step) => setState(() {
    _month = DateTime(_month.year, _month.month + step);
    _dates = _load();
  });

  @override
  Widget build(BuildContext context) {
    final days = DateUtils.getDaysInMonth(_month.year, _month.month);
    final leading = _month.weekday - 1;
    final scheme = ColorScheme.of(context);
    return TideAlertDialog(
      title: const Text('日程日历'),
      scrollable: true,
      content: SizedBox(
        width: 320,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                IconButton(
                  tooltip: '上个月',
                  onPressed: () => _changeMonth(-1),
                  icon: const Icon(Icons.chevron_left_rounded),
                ),
                Expanded(
                  child: Text(
                    '${_month.year}年${_month.month}月',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                IconButton(
                  tooltip: '下个月',
                  onPressed: () => _changeMonth(1),
                  icon: const Icon(Icons.chevron_right_rounded),
                ),
              ],
            ),
            Row(
              children: [
                for (final letter in '一二三四五六日'.split(''))
                  Expanded(
                    child: Center(
                      child: Text(
                        letter,
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 5),
            FutureBuilder<Set<String>>(
              future: _dates,
              builder: (context, snapshot) => Column(
                children: [
                  if (snapshot.hasError)
                    TextButton(
                      onPressed: () => _reloadDates(),
                      child: const Text('读取记录失败，点此重试'),
                    ),
                  SizedBox(
                    width: 320,
                    height: ((leading + days + 6) ~/ 7) * 42.0,
                    child: GridView.builder(
                      padding: EdgeInsets.zero,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: leading + days,
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 7,
                            mainAxisExtent: 42,
                          ),
                      itemBuilder: (context, index) {
                        final number = index - leading + 1;
                        if (number <= 0) return const SizedBox.shrink();
                        final date = DateTime(
                          _month.year,
                          _month.month,
                          number,
                        );
                        final key = _key(date);
                        final hasData = snapshot.data?.contains(key) == true;
                        final selected = DateUtils.isSameDay(
                          date,
                          widget.selected,
                        );
                        final today = DateUtils.isSameDay(date, widget.today);
                        final ink = selected
                            ? wallpaperForeground(
                                scheme.onPrimaryContainer,
                                scheme.primaryContainer,
                              )
                            : scheme.onSurface;
                        return Semantics(
                          label: '$key${hasData ? '，有日程' : ''}',
                          selected: selected,
                          child: Material(
                            color: selected
                                ? scheme.primaryContainer
                                : Colors.transparent,
                            shape: const CircleBorder(),
                            child: InkWell(
                              key: ValueKey('schedule-date-$key'),
                              customBorder: const CircleBorder(),
                              onTap: () => Navigator.pop(context, date),
                              onLongPress: !hasData
                                  ? null
                                  : () async {
                                      if (await widget.onDelete(
                                            context,
                                            date,
                                          ) &&
                                          mounted) {
                                        _reloadDates();
                                      }
                                    },
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    '$number',
                                    style: TextStyle(
                                      color: ink,
                                      fontWeight: selected || today
                                          ? FontWeight.w800
                                          : FontWeight.w400,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: hasData
                                          ? const Color(0xff31956b)
                                          : Colors.transparent,
                                      shape: BoxShape.circle,
                                    ),
                                    child: const SizedBox.square(dimension: 4),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 5),
            const Text('圆点表示有日程，长按日期可删除全天日程。', style: TextStyle(fontSize: 12)),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('关闭'),
        ),
      ],
    );
  }
}

class _ScheduleEditDialog extends StatefulWidget {
  const _ScheduleEditDialog({
    required this.day,
    required this.entry,
    required this.start,
    required this.end,
    required this.others,
    required this.loadAdjacent,
  });

  final String day, start, end;
  final Map<String, dynamic>? entry;
  final List<Map<String, dynamic>> others;
  final Future<List<LifeScheduleSlot>> Function() loadAdjacent;

  @override
  State<_ScheduleEditDialog> createState() => _ScheduleEditDialogState();
}

class _ScheduleEditDialogState extends State<_ScheduleEditDialog> {
  late final _activity = TextEditingController(
    text: '${widget.entry?['activity'] ?? ''}',
  );
  late final _start = TextEditingController(
    text: '${widget.entry?['time'] ?? widget.start}',
  );
  late final _end = TextEditingController(
    text: '${widget.entry?['end_time'] ?? widget.end}'.replaceFirst('次日', ''),
  );
  late bool _nextDay = '${widget.entry?['end_time'] ?? widget.end}'.startsWith(
    '次日',
  );
  String? _error;
  bool _validating = false;

  @override
  void dispose() {
    _activity.dispose();
    _start.dispose();
    _end.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_validating) return;
    final entry = <String, dynamic>{
      ...?widget.entry,
      'activity': _activity.text.trim(),
      'time': _start.text.trim(),
      'end_time': '${_nextDay ? '次日' : ''}${_end.text.trim()}',
    };
    final slot = lifeScheduleSlots(widget.day, [entry]).firstOrNull;
    if (slot == null || slot.end.difference(slot.start).inMinutes > 24 * 60) {
      setState(() => _error = '请填写事项和有效时间（如 09:00）。');
      return;
    }
    setState(() {
      _validating = true;
      _error = null;
    });
    try {
      final others = [
        ...lifeScheduleSlots(widget.day, widget.others),
        ...await widget.loadAdjacent(),
      ];
      if (!mounted) return;
      final overlapping = others
          .where(
            (other) =>
                other.start.isBefore(slot.end) &&
                slot.start.isBefore(other.end),
          )
          .toList();
      // A new maximum can only start at the candidate's start or at an
      // overlapping item's start. Adjacent intervals sharing an edge are valid.
      final starts = [
        slot.start,
        for (final other in overlapping)
          if (other.start.isAfter(slot.start)) other.start,
      ];
      if (starts.any(
        (at) =>
            overlapping
                .where(
                  (other) => !other.start.isAfter(at) && at.isBefore(other.end),
                )
                .length >=
            3,
      )) {
        setState(() => _error = '同一时间最多安排 3 条日程，请调整时间。');
        return;
      }
      Navigator.pop(context, (entry: entry, delete: false));
    } catch (_) {
      if (mounted) setState(() => _error = '无法检查日程，请重试。');
    } finally {
      if (mounted) setState(() => _validating = false);
    }
  }

  Future<void> _delete() async {
    final confirmed = await showTideDialog<bool>(
      context: context,
      builder: (dialog) => TideAlertDialog(
        title: const Text('删除这条日程？'),
        content: Text('${widget.entry!['activity']}'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(
              '确认删除',
              style: TextStyle(color: ColorScheme.of(dialog).error),
            ),
          ),
        ],
      ),
    );
    if (mounted && confirmed == true) {
      Navigator.pop(context, (
        entry: null as Map<String, dynamic>?,
        delete: true,
      ));
    }
  }

  @override
  Widget build(BuildContext context) => TideAlertDialog(
    kind: TideDialogKind.form,
    title: Text(widget.entry == null ? '添加日程' : '编辑日程'),
    scrollable: true,
    content: SizedBox(
      width: 320,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.day, style: Theme.of(context).textTheme.labelMedium),
          const SizedBox(height: 12),
          TextField(
            controller: _activity,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: '事项',
              hintText: '写下要做的事',
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: _timeField(_start, '开始时间', '09:00')),
              const SizedBox(width: 12),
              Expanded(child: _timeField(_end, '结束时间', '10:00')),
            ],
          ),
          SwitchListTile(
            title: const Text('次日结束'),
            value: _nextDay,
            contentPadding: EdgeInsets.zero,
            onChanged: (value) => setState(() => _nextDay = value),
          ),
          if (_error case final error?)
            Text(error, style: TextStyle(color: ColorScheme.of(context).error)),
        ],
      ),
    ),
    actions: [
      if (widget.entry != null)
        TextButton(
          onPressed: _validating ? null : _delete,
          child: Text(
            '删除日程',
            style: TextStyle(color: ColorScheme.of(context).error),
          ),
        ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(
        onPressed: _validating ? null : _save,
        child: const Text('保存'),
      ),
    ],
  );

  Widget _timeField(
    TextEditingController controller,
    String label,
    String hint,
  ) => TextField(
    controller: controller,
    keyboardType: TextInputType.datetime,
    decoration: InputDecoration(labelText: label, hintText: hint),
  );
}

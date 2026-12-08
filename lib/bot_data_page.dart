import 'tide_appearance_surface.dart';
import 'android_selection_menu.dart';
import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';

import 'tide_button_feedback.dart';
import 'package:flutter/cupertino.dart';
import 'bot_vital_model.dart';
import 'bot_vital_signs_service.dart';
import 'bot_today_schedule_page.dart';
import 'theme.dart';
import 'wallpaper_readability.dart';
import 'tide_glass_island.dart';
import 'tide_popover.dart';
import 'sleep_timeline.dart';
import 'ui_components.dart';

const vitalTitles = ['睡眠状况', '心情趋势', '压力水平', '身体指标', '今日步数', '健康状况'];
const vitalIcons = [
  Icons.bedtime_rounded,
  Icons.sentiment_satisfied_alt_rounded,
  Icons.spa_rounded,
  Icons.favorite_rounded,
  Icons.directions_walk_rounded,
  Icons.health_and_safety_rounded
];
const vitalColors = [
  Color(0xff8974dc),
  Color(0xffef9b58),
  Color(0xff64b8ad),
  Color(0xffe77691),
  Color(0xff698cdb),
  Color(0xff80b579)
];
String vitalClock(dynamic value) {
  final t = DateTime.fromMillisecondsSinceEpoch(vitalInt(value));
  return '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
}

String vitalDate(dynamic value) {
  final d = DateTime.fromMillisecondsSinceEpoch(vitalInt(value));
  return '${d.month}月${d.day}日';
}

Color stressTrendColor(num value) => value < 3
    ? const Color(0xff39A873)
    : value < 5
        ? const Color(0xffE6B34B)
        : value < 7
            ? const Color(0xffE68B4B)
            : const Color(0xffD95F70);

Color moodTrendColor(num value) => value < 35
    ? const Color(0xff6488D8)
    : value < 50
        ? const Color(0xff8A83B8)
        : value < 65
            ? const Color(0xff4C93C8)
            : value < 82
                ? const Color(0xff39A873)
                : const Color(0xffE6A84B);

IconData moodTrendIcon(num value) => value < 35
    ? Icons.sentiment_very_dissatisfied_rounded
    : value < 50
        ? Icons.sentiment_dissatisfied_rounded
        : value < 65
            ? Icons.sentiment_neutral_rounded
            : value < 82
                ? Icons.sentiment_satisfied_alt_rounded
                : Icons.sentiment_very_satisfied_rounded;

String vitalDuration(int minutes) => '${minutes ~/ 60}小时${minutes % 60}分';
Map<String, dynamic>? latestSleep(Map<String, dynamic> s) {
  final list = vitalList(s['sleep_history']);
  return list.isEmpty ? null : list.last;
}

String metricValue(Map<String, dynamic> s, int index) {
  switch (index) {
    case 0:
      final sleep = latestSleep(s);
      return s['sleep'] is Map
          ? '睡眠中'
          : sleep == null
              ? '等待第一晚'
              : '${(vitalInt(sleep['minutes']) / 60).toStringAsFixed(1)} 小时';
    case 1:
      return BotVitalSignsService.instance.moodName(vitalDouble(s['mood'], 65));
    case 2:
      return '${vitalDouble(s['stress'], 3).toStringAsFixed(1)} / 10';
    case 3:
      return '${vitalDouble(s['weight'], 55).toStringAsFixed(1)} kg';
    case 4:
      return '${vitalInt(s['steps'])} 步';
    default:
      return '${s['health'] ?? '健康'}';
  }
}

String metricNote(Map<String, dynamic> s, int index) {
  switch (index) {
    case 0:
      final sleep = latestSleep(s);
      return sleep == null
          ? '睡眠结束后结算'
          : '睡眠质量 ${sleep['quality']} · 清醒${sleep['awake_minutes']}分';
    case 1:
      return '心情 ${vitalDouble(s['mood'], 65).round()}';
    case 2:
      return '${stressLevel(vitalDouble(s['stress'], 3))} · ${s['activity'] ?? '日常活动'}';
    case 3:
      return '${vitalDouble(s['temperature'], 36.5).toStringAsFixed(1)} °C · ${vitalInt(s['heart'], 60)} 次/分';
    case 4:
      return '${s['activity'] ?? '根据日程逐时累计'}';
    default:
      return s['health'] == '健康'
          ? '生活与睡眠共同影响状态'
          : '${s['illness'] ?? ''} · 恢复${vitalDouble(s['recovery']).round()}%';
  }
}

List<Map<String, dynamic>> metricPoints(Map<String, dynamic> s, int index,
    {String body = 'weight', int days = 7}) {
  final now = DateTime.now();
  final since = (days == 1
          ? DateTime(now.year, now.month, now.day)
          : now.subtract(Duration(days: days)))
      .millisecondsSinceEpoch;
  if (index == 0)
    return vitalList(s['sleep_history'])
        .where((e) => vitalInt(e['end']) >= since)
        .map((e) => {
              'time': e['end'],
              'value': vitalInt(e['minutes']) / 60,
              'note':
                  '${vitalDuration(vitalInt(e['minutes']))} · 质量${e['quality']}'
            })
        .toList();
  final samples = vitalList(s['samples'])
      .where((e) => vitalInt(e['time']) >= since)
      .toList();
  final key = index == 1
      ? 'mood'
      : index == 2
          ? 'stress'
          : index == 3
              ? body
              : index == 4
                  ? 'steps'
                  : 'recovery';
  if ((index == 3 && body != 'heart') || (index == 4 && days > 1)) {
    final daily = <String, Map<String, dynamic>>{};
    for (final e in samples) {
      daily['${e['day']}'] = e;
    }
    return daily.values
        .map((e) => {
              'time': e['time'],
              'value': vitalDouble(
                  e[key], key == 'height' ? vitalDouble(s['height']) : 0),
              'note': index == 4 ? '${e['activity']}' : '${e['day']}'
            })
        .toList();
  }
  return samples
      .map((e) => {
            'time': e['time'],
            'value': vitalDouble(
                e[key], key == 'height' ? vitalDouble(s['height']) : 0),
            'note': index == 5
                ? '${e['health']}'
                : index == 2
                    ? '${stressLevel(vitalDouble(e['stress']))} · ${e['activity']}'
                    : '${e['activity']}'
          })
      .toList();
}

class _VitalDataCard extends StatelessWidget {
  const _VitalDataCard({
    required this.child,
    this.appearanceTarget = 'card.metrics',
    this.padding = const EdgeInsets.all(16),
    this.liquid = true,
  });

  final Widget child;
  final String appearanceTarget;
  final EdgeInsetsGeometry padding;
  final bool liquid;

  @override
  Widget build(BuildContext context) => FrostCard(
    appearanceTarget: appearanceTarget,
    padding: padding,
    liquid: liquid,
    child: child,
  );
}

/// One square, generous typography and a quiet chart; no nested fixed heights.
class VitalMetricCard extends StatelessWidget {
  const VitalMetricCard({
    super.key,
    required this.data,
    required this.index,
    this.onTap,
    this.liquid = true,
    this.transitionId,
  });
  final Map<String, dynamic> data;
  final int index;
  final VoidCallback? onTap;
  final bool liquid;

  /// When set, changing this identity animates only the metric content.
  final Object? transitionId;

  @override
  Widget build(BuildContext context) {
    final theme = TideTheme.of(context);
    final moodValue = vitalDouble(data['mood'], 65);
    final color = index == 1
        ? moodTrendColor(moodValue)
        : index == 0
        ? theme.primary
        : index == 2
        ? stressTrendColor(vitalDouble(data['stress'], 3))
        : vitalColors[index];
    final points = metricPoints(data, index);
    final content = Column(
      key: transitionId == null ? null : ValueKey(transitionId),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              index == 1 ? moodTrendIcon(moodValue) : vitalIcons[index],
              color: color,
              size: 19,
            ),
            const SizedBox(width: 7),
            Expanded(
              child: WallpaperText(
                vitalTitles[index],
                enabled: liquid && theme.useLiquidGlass,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: theme.textStrong,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: theme.textFaint, size: 17),
          ],
        ),
        const SizedBox(height: 9),
        WallpaperText(
          metricValue(data, index),
          enabled: liquid && theme.useLiquidGlass,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 23,
            fontWeight: FontWeight.w700,
            color: theme.textStrong,
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: VitalChart(
              points: points,
              color: color,
              compact: true,
              moodTrend: index == 1,
              stressTrend: index == 2,
            ),
          ),
        ),
        WallpaperText(
          metricNote(data, index),
          secondary: true,
          enabled: liquid && theme.useLiquidGlass,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 10, height: 1.4, color: theme.textWeak),
        ),
      ],
    );
    return BouncyTap(
      scaleAmount: TidePressScale.card,
      onTap: onTap ?? () {},
      child: _VitalDataCard(
        liquid: liquid,
        padding: const EdgeInsets.all(14),
        // Fade the contents, not the glass: an opacity layer around the
        // backdrop would prevent it from seeing the wallpaper mid-transition.
        child: transitionId == null
            ? content
            : ClipRect(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 450),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (child, animation) => FadeTransition(
                    opacity: animation,
                    child: SlideTransition(
                      position: Tween<Offset>(
                        begin: const Offset(.2, 0),
                        end: Offset.zero,
                      ).animate(animation),
                      child: child,
                    ),
                  ),
                  child: content,
                ),
              ),
      ),
    );
  }
}

class VitalChart extends StatefulWidget {
  const VitalChart(
      {super.key,
      required this.points,
      required this.color,
      this.compact = false,
      this.moodTrend = false,
      this.stressTrend = false,
      this.onSelected});
  final List<Map<String, dynamic>> points;
  final Color color;
  final bool compact;
  final bool moodTrend;
  final bool stressTrend;
  final ValueChanged<Map<String, dynamic>>? onSelected;
  @override
  State<VitalChart> createState() => _VitalChartState();
}

class _VitalChartState extends State<VitalChart> {
  int? selected;
  void pick(Offset local, double width) {
    if (widget.points.isEmpty) return;
    if (width <= 0) return;
    final i = (local.dx / width * (widget.points.length - 1))
        .round()
        .clamp(0, widget.points.length - 1);
    setState(() => selected = i);
    widget.onSelected?.call(widget.points[i]);
  }

  @override
  Widget build(BuildContext context) {
    final theme = TideTheme.of(context);
    if (widget.points.isEmpty)
      return Center(
          child: Text(widget.compact ? '记录积累中' : '第一条记录生成后，趋势会显示在这里',
              textAlign: TextAlign.center,
              style: TextStyle(
                  color: theme.textFaint, fontSize: widget.compact ? 10 : 13)));
    return LayoutBuilder(
        builder: (context, c) => GestureDetector(
            onTapDown: (d) => pick(d.localPosition, c.maxWidth),
            onHorizontalDragUpdate: (d) => pick(d.localPosition, c.maxWidth),
            child: CustomPaint(
                size: Size(c.maxWidth, c.maxHeight),
                painter: _VitalPainter(
                    widget.points,
                    widget.color,
                    theme.textFaint,
                    widget.compact,
                    selected,
                    widget.moodTrend,
                    widget.stressTrend))));
  }
}

class _VitalPainter extends CustomPainter {
  _VitalPainter(this.points, this.color, this.ink, this.compact, this.selected,
      this.moodTrend, this.stressTrend);
  final List<Map<String, dynamic>> points;
  final Color color, ink;
  final bool compact, moodTrend, stressTrend;
  final int? selected;

  Color _colorAt(int index) => moodTrend
      ? moodTrendColor(vitalDouble(points[index]['value']))
      : stressTrend
          ? stressTrendColor(vitalDouble(points[index]['value']))
          : color;

  @override
  void paint(Canvas canvas, Size size) {
    final top = compact ? 4.0 : 20.0;
    final bottom = compact ? 4.0 : 30.0;
    final values = points.map((e) => vitalDouble(e['value'])).toList();
    var low = values.reduce(min), high = values.reduce(max);
    if (high - low < 1) {
      low -= .5;
      high += .5;
    }
    final pad = (high - low) * .15;
    low -= pad;
    high += pad;
    Offset p(int i) => Offset(
          points.length == 1
              ? size.width / 2
              : i / (points.length - 1) * size.width,
          top +
              (1 - (values[i] - low) / (high - low)) *
                  (size.height - top - bottom),
        );
    final grid = Paint()
      ..color = ink.withValues(alpha: .15)
      ..strokeWidth = .7;
    for (var i = 0; i < 3; i++) {
      final y = top + i / 2 * (size.height - top - bottom);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    final line = Path()..moveTo(p(0).dx, p(0).dy);
    for (var i = 1; i < points.length; i++) {
      line.lineTo(p(i).dx, p(i).dy);
    }
    final fill = Path.from(line)
      ..lineTo(p(points.length - 1).dx, size.height - bottom)
      ..lineTo(p(0).dx, size.height - bottom)
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: .20), color.withValues(alpha: .01)],
        ).createShader(Offset.zero & size),
    );
    if ((moodTrend || stressTrend) && points.length > 1) {
      for (var i = 0; i < points.length - 1; i++) {
        final segment = Path()
          ..moveTo(p(i).dx, p(i).dy)
          ..lineTo(p(i + 1).dx, p(i + 1).dy);
        canvas.drawPath(
          segment,
          Paint()
            ..shader = LinearGradient(
              colors: [_colorAt(i), _colorAt(i + 1)],
            ).createShader(Rect.fromLTRB(p(i).dx, 0, p(i + 1).dx, size.height))
            ..strokeWidth = compact ? 2.4 : 3
            ..strokeCap = StrokeCap.round
            ..style = PaintingStyle.stroke,
        );
      }
    } else {
      canvas.drawPath(
        line,
        Paint()
          ..color = color
          ..strokeWidth = compact ? 2 : 2.8
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round,
      );
    }
    if (points.length == 1)
      canvas.drawCircle(p(0), 3, Paint()..color = _colorAt(0));
    if (selected != null && selected! < points.length) {
      final point = p(selected!);
      final selectedColor = _colorAt(selected!);
      canvas.drawLine(
        Offset(point.dx, top),
        Offset(point.dx, size.height - bottom),
        Paint()..color = selectedColor.withValues(alpha: .45),
      );
      canvas.drawCircle(point, 5, Paint()..color = selectedColor);
      canvas.drawCircle(point, 2, Paint()..color = Colors.white);
    }
    if (!compact) {
      for (final i in [0, points.length - 1]) {
        final text = TextPainter(
          text: TextSpan(
            text:
                '${vitalDate(points[i]['time'])} ${vitalClock(points[i]['time'])}',
            style: TextStyle(color: ink, fontSize: 10),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        text.paint(canvas,
            Offset(i == 0 ? 0 : size.width - text.width, size.height - 16));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _VitalPainter old) => true;
}

class BotDataPage extends StatefulWidget {
  const BotDataPage({super.key, required this.botId, required this.botName});
  final String botId, botName;
  @override
  State<BotDataPage> createState() => _BotDataPageState();
}

class _BotDataPageState extends State<BotDataPage> {
  final _scroll = ScrollController();
  Map<String, dynamic>? data;
  Object? error;
  Timer? timer;
  @override
  void initState() {
    super.initState();
    load();
    timer = Timer.periodic(const Duration(minutes: 1), (_) => load());
  }

  @override
  void dispose() {
    timer?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> load() async {
    try {
      final value = await BotVitalSignsService.instance.snapshot(widget.botId);
      if (mounted)
        setState(() {
          data = recordedVitalSnapshot(value, now: DateTime.now());
          error = null;
        });
    } catch (e) {
      if (mounted) setState(() => error = e);
    }
  }

  void _showDataExplanation(BuildContext anchorContext) {
    unawaited(
      showTidePopover<void>(
        context: anchorContext,
        width: 280,
        builder: (context) {
          final theme = TideTheme.of(context);
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '数据说明',
                  style: TextStyle(
                    color: theme.onGlassStrong,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '点击或滑动曲线可以查看具体记录。\n\n'
                  '身高保持稳定，体重与体温每日更新，平均心率、心情、压力和步数每小时更新。',
                  style: TextStyle(
                    color: theme.onGlassWeak,
                    height: 1.5,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = TideTheme.of(context);
    return _VitalPage(
      title: 'TA的数据',
      scroll: _scroll,
      builder: (inset) => data == null
          ? Center(
              child: error == null
                  ? const CircularProgressIndicator()
                  : TextButton(onPressed: load, child: const Text('读取失败，点击重试')),
            )
          : _VitalRefresh(
              onRefresh: load,
              controller: _scroll,
              topInset: inset,
              child: ListView(
                addRepaintBoundaries: true,
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          '${widget.botName} 的生活轨迹',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: theme.onGlassStrong,
                            fontSize: 24,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      TidePopoverAnchor(
                        builder: (anchorContext) => IconButton(
                          tooltip: '数据说明',
                          onPressed: () {
                            TideHaptics.tap();
                            _showDataExplanation(anchorContext);
                          },
                          icon: const Icon(Icons.error_outline_rounded),
                          iconSize: 20,
                          color: theme.onGlassWeak,
                          constraints: const BoxConstraints(
                            minWidth: 44,
                            minHeight: 40,
                          ),
                          padding: EdgeInsets.zero,
                        ),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${data!['sleep'] is Map ? '正在休息' : '${data!['activity'] ?? '日常生活'}'} · 最近更新 ${vitalClock(vitalInt(data!['last_hour']) * 3600000)}',
                          style: TextStyle(color: theme.onGlassWeak, fontSize: 12),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 6),
                      TideInkButton(
                        haptic: true,
                        borderRadius: BorderRadius.circular(20),
                        onTap: () async {
                          await Navigator.push<void>(
                            context,
                            MaterialPageRoute<void>(
                              allowSnapshotting: false,
                              builder: (_) => BotTodaySchedulePage(
                                botId: widget.botId,
                                botName: widget.botName,
                              ),
                            ),
                          );
                          if (mounted) await load();
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 12,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.today_rounded,
                                size: 18,
                                color: theme.onGlassStrong,
                              ),
                              const SizedBox(width: 7),
                              Text(
                                '今日日程',
                                style: TextStyle(color: theme.onGlassStrong),
                              ),
                              Icon(
                                Icons.chevron_right_rounded,
                                size: 18,
                                color: theme.onGlassStrong,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  GridView.builder(
                    addRepaintBoundaries: false,
                    padding: EdgeInsets.zero,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: 6,
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          mainAxisSpacing: 14,
                          crossAxisSpacing: 14,
                          childAspectRatio: 1,
                        ),
                    itemBuilder: (context, i) => VitalMetricCard(
                      data: data!,
                      index: i,
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          allowSnapshotting: false,
                          builder: (_) => VitalDetailPage(
                            botId: widget.botId,
                            botName: widget.botName,
                            index: i,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}

class VitalDetailPage extends StatefulWidget {
  const VitalDetailPage({
    super.key,
    required this.botId,
    required this.botName,
    required this.index,
  });
  final String botId, botName;
  final int index;
  @override
  State<VitalDetailPage> createState() => _VitalDetailPageState();
}

class _VitalDetailPageState extends State<VitalDetailPage> {
  final _scroll = ScrollController();
  Map<String, dynamic>? data, selected;
  int days = 7;
  String body = 'weight';
  Map<String, dynamic>? sleep;
  Timer? timer;
  Object? error;
  late final TextEditingController _heightCtrl,
      _weightCtrl,
      _temperatureCtrl,
      _heartCtrl;
  final _bodyCardKey = GlobalKey();
  bool _bodyLifted = false, _bodyEditing = false, _savingBody = false;
  @override
  void initState() {
    super.initState();
    _heightCtrl = TextEditingController();
    _weightCtrl = TextEditingController();
    _temperatureCtrl = TextEditingController();
    _heartCtrl = TextEditingController();
    load();
    timer = Timer.periodic(const Duration(minutes: 1), (_) => load());
  }

  @override
  void dispose() {
    timer?.cancel();
    _scroll.dispose();
    _heightCtrl.dispose();
    _weightCtrl.dispose();
    _temperatureCtrl.dispose();
    _heartCtrl.dispose();
    super.dispose();
  }

  Future<void> load() async {
    try {
      final v = await BotVitalSignsService.instance.snapshot(widget.botId);
      if (mounted)
        setState(() {
          data = recordedVitalSnapshot(v, now: DateTime.now());
          error = null;
          sleep ??= v['sleep'] is Map
              ? Map<String, dynamic>.from(v['sleep'] as Map)
              : latestSleep(v);
        });
    } catch (e) {
      if (mounted) setState(() => error = e);
    }
  }

  Widget text(String value,
      {double size = 14, Color? color, bool secondary = false}) {
    final theme = TideTheme.of(context);
    return WallpaperText(
      value,
      enabled: color == null,
      secondary: secondary,
      style: TextStyle(
        fontSize: size,
        color: color ?? (secondary ? theme.textWeak : theme.textStrong),
        height: 1.5,
      ),
    );
  }
  @override
  Widget build(BuildContext context) {
    final theme = TideTheme.of(context),
        i = widget.index,
        color = i == 1
            ? moodTrendColor(vitalDouble(data?['mood'], 65))
            : i == 0
                ? theme.primary
                : i == 2
                    ? stressTrendColor(vitalDouble(data?['stress'], 3))
                    : vitalColors[i];
    if (data == null)
      return _VitalPage(
              title: vitalTitles[i],
              scroll: _scroll,
              builder: (_) => Center(
                  child: error == null
                      ? const CircularProgressIndicator()
                      : TextButton(
                          onPressed: load, child: const Text('读取失败，点击重试'))));
    final points = metricPoints(data!, i, body: body, days: days);
    final samples = vitalList(data!['samples']);
    final clock = DateTime.now();
    final since = (days == 1
            ? DateTime(clock.year, clock.month, clock.day)
            : clock.subtract(Duration(days: days)))
        .millisecondsSinceEpoch;
    final recent = samples
        .where((e) => vitalInt(e['time']) >= since)
        .toList()
        .reversed
        .take(48)
        .toList();
    final values = points.map((p) => vitalDouble(p['value'])).toList();
    return _VitalPage(
            title: vitalTitles[i],
            scroll: _scroll,
            builder: (inset) => _VitalRefresh(
                onRefresh: load,
                controller: _scroll,
                topInset: inset,
                child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
                    children: [
                      Row(children: [
                        Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                                color: color.withValues(alpha: .12),
                                borderRadius: BorderRadius.circular(18)),
                            child: Icon(
                                i == 1
                                    ? moodTrendIcon(
                                        vitalDouble(data?['mood'], 65))
                                    : vitalIcons[i],
                                color: color,
                                size: 26)),
                        const SizedBox(width: 12),
                        Expanded(
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                              text('${widget.botName} · ${vitalTitles[i]}',
                                  size: 12, secondary: true),
                              text(metricValue(data!, i), size: 30)
                            ]))
                      ]),
                      const SizedBox(height: 12),
                      text(metricNote(data!, i),
                          size: 13, secondary: true),
                      const SizedBox(height: 18),
                      Wrap(spacing: 8, runSpacing: 10, children: [
                        for (final d in [1, 7, 30])
                          _buildPeriodChip(
                              theme, d == 1 ? '今天' : '近$d天', days == d, () {
                            setState(() {
                              days = d;
                              selected = null;
                            });
                          })
                      ]),
                      if (i == 3)
                        Padding(
                            padding: const EdgeInsets.only(top: 14),
                            child: Wrap(spacing: 8, runSpacing: 10, children: [
                              for (final e in {
                                'height': '身高',
                                'weight': '体重',
                                'temperature': '体温',
                                'heart': '平均心率'
                              }.entries)
                                _buildPeriodChip(theme, e.value, body == e.key,
                                    () {
                                  setState(() {
                                    body = e.key;
                                    selected = null;
                                  });
                                })
                            ])),
                      const SizedBox(height: 14),
                      _VitalDataCard(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                            text('变化趋势', size: 16),
                            if (i == 2) ...[
                              const SizedBox(height: 10),
                              Wrap(spacing: 12, runSpacing: 8, children: [
                                for (final entry in stressRanges.entries)
                                  Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(Icons.circle,
                                            size: 8,
                                            color: stressTrendColor(entry.key)),
                                        const SizedBox(width: 4),
                                        text(entry.value,
                                            size: 11,
                                            color: stressTrendColor(entry.key)),
                                      ]),
                              ]),
                            ],
                            if (i == 1) ...[
                              const SizedBox(height: 10),
                              Wrap(spacing: 12, runSpacing: 8, children: [
                                for (final value in [20, 40, 55, 70, 90])
                                  Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(moodTrendIcon(value),
                                            size: 14,
                                            color: moodTrendColor(value)),
                                        const SizedBox(width: 4),
                                        text(
                                            BotVitalSignsService.instance
                                                .moodName(value),
                                            size: 11,
                                            color: moodTrendColor(value)),
                                      ]),
                              ]),
                            ],
                            const SizedBox(height: 12),
                            SizedBox(
                                height: 190,
                                child: VitalChart(
                                    points: points,
                                    color: color,
                                    moodTrend: i == 1,
                                    stressTrend: i == 2,
                                    onSelected: (p) => setState(() {
                                          selected = p;
                                          if (i == 0) {
                                            final matches = vitalList(
                                                    data!['sleep_history'])
                                                .where((e) =>
                                                    e['end'] == p['time']);
                                            if (matches.isNotEmpty)
                                              sleep = matches.first;
                                          }
                                        }))),
                            if (selected case final point?) ...[
                              const SizedBox(height: 12),
                              text(
                                  '${vitalDate(point['time'])} ${vitalClock(point['time'])} · ${vitalDouble(point['value']).toStringAsFixed(1)}\n${point['note'] ?? ''}',
                                  size: 12,
                                  secondary: true),
                            ],
                          ])),
                      const SizedBox(height: 14),
                      if (values.isNotEmpty)
                        _VitalDataCard(
                            child: Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceAround,
                                children: [
                              stat(
                                  '平均',
                                  (values.reduce((a, b) => a + b) /
                                          values.length)
                                      .toStringAsFixed(1)),
                              stat('最高', values.reduce(max).toStringAsFixed(1)),
                              stat('最低', values.reduce(min).toStringAsFixed(1))
                            ])),
                      if (i == 0) ...sleepContent(theme),
                      if (i == 3) ...[
                        const SizedBox(height: 16),
                        _buildDisplayBodyCard(),
                      ],
                      if (i == 5) ...[
                        const SizedBox(height: 16),
                        _VitalDataCard(
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                              text('当前状况', size: 16),
                              const SizedBox(height: 8),
                              text(data!['health'] == '健康'
                                  ? '状态平稳，继续保持自己的生活节奏。'
                                  : '${data!['illness']}，${data!['health']}。恢复进度 ${vitalDouble(data!['recovery']).round()}%。'),
                              if (data!['health'] != '健康') ...[
                                const SizedBox(height: 12),
                                LinearProgressIndicator(
                                    value: vitalDouble(data!['recovery']) / 100,
                                    color: color)
                              ]
                            ]))
                      ],
                      if (i != 0) ...[
                        const SizedBox(height: 22),
                        text('记录明细', size: 18),
                        const SizedBox(height: 10),
                        if (recent.isEmpty)
                          text('还没有历史记录。', secondary: true),
                        for (final e in recent)
                          Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: _VitalDataCard(
                                  padding: const EdgeInsets.all(12),
                                  child: Row(children: [
                                    Expanded(
                                        child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                          text(
                                              '${vitalDate(e['time'])} ${vitalClock(e['time'])}',
                                              size: 12),
                                          text(
                                              i == 2
                                                  ? '${stressLevel(vitalDouble(e['stress']))} · ${e['activity'] ?? '日常生活'}'
                                                  : '${e['activity'] ?? '日常生活'}',
                                              size: 11,
                                              color: i == 2
                                                  ? stressTrendColor(
                                                      vitalDouble(e['stress']))
                                                  : null)
                                        ])),
                                    text(i == 1
                                        ? '${BotVitalSignsService.instance.moodName(vitalDouble(e['mood']))} ${vitalDouble(e['mood']).round()}'
                                        : i == 2
                                            ? '${vitalDouble(e['stress']).toStringAsFixed(1)} / 10'
                                            : i == 3
                                                ? vitalDouble(e[body])
                                                    .toStringAsFixed(1)
                                                : i == 4
                                                    ? '${e['steps']} 步'
                                                    : '${e['health']}')
                                  ])))
                      ]
                    ])));
  }

  Widget stat(String title, String value) => Column(children: [
        text(value, size: 20),
        text(title, size: 11, secondary: true)
      ]);
  Widget info(String name, String value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(children: [
        Expanded(child: text(name, secondary: true)),
        text(value)
      ]));
  List<Widget> sleepContent(TideTheme theme) {
    final sleeps = vitalList(data!['sleep_history']).reversed.toList();
    if (data!['sleep'] is Map)
      sleeps.insert(0, Map<String, dynamic>.from(data!['sleep'] as Map));
    if (sleeps.isEmpty)
      return [
        const SizedBox(height: 18),
        _VitalDataCard(child: text('今晚的睡眠结束后，会在这里展示睡眠时长、清醒时段与质量。'))
      ];
    final current = sleeps.firstWhere((e) => e['start'] == sleep?['start'],
        orElse: () => sleeps.first);
    final end = vitalInt(
        current['end'],
        min(DateTime.now().millisecondsSinceEpoch,
            vitalInt(current['planned_end'])));
    final settled = settleSleep({...current, 'end': end});
    final segments = sleepSegments(current, until: end);
    return [
      const SizedBox(height: 18),
      text('睡眠时间线', size: 18),
      const SizedBox(height: 10),
      Wrap(spacing: 8, runSpacing: 10, children: [
        for (final e in sleeps.where((e) =>
            vitalInt(e['end'], vitalInt(e['planned_end'])) >=
            (days == 1
                    ? DateTime(DateTime.now().year, DateTime.now().month,
                        DateTime.now().day)
                    : DateTime.now().subtract(Duration(days: days)))
                .millisecondsSinceEpoch))
          _buildPeriodChip(
              theme, vitalDate(e['start']), current['start'] == e['start'], () {
            setState(() => sleep = e);
          })
      ]),
      const SizedBox(height: 12),
      _VitalDataCard(
          child: Column(children: [
        info('入睡',
            '${vitalDate(current['start'])} ${vitalClock(current['start'])}'),
        info(current['end'] == null ? '预计起床' : '起床',
            '${vitalDate(current['planned_end'])} ${vitalClock(current['planned_end'])}'),
        info('实际睡眠', vitalDuration(vitalInt(settled['minutes']))),
        info('清醒合计', vitalDuration(vitalInt(settled['awake_minutes']))),
        info(current['end'] == null ? '质量' : '睡眠质量',
            current['end'] == null ? '醒来后结算' : '${settled['quality']} / 100'),
        const SizedBox(height: 10),
        _buildSleepTimeline(theme, segments),
        const SizedBox(height: 12),
      ])),
      const SizedBox(height: 16),
      for (final e in segments)
        Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: TideInkButton(
                onTap: () => showSegment(e),
                borderRadius: BorderRadius.circular(16),
                child: _VitalDataCard(
                    padding: const EdgeInsets.all(13),
                    child: Row(children: [
                      SleepStateMark(
                          asleep: e['state'] == '睡眠',
                          color: e['state'] == '睡眠'
                              ? theme.primary
                              : const Color(0xffc89e65)),
                      const SizedBox(width: 10),
                      Expanded(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                            text(
                                '${vitalClock(e['start'])} — ${vitalClock(e['end'])} · ${e['state']}',
                                size: 13),
                            text(
                                '${e['reason']} · ${vitalDuration((vitalInt(e['end']) - vitalInt(e['start'])) ~/ 60000)}',
                                size: 11,
                                secondary: true)
                          ])),
                      Icon(Icons.chevron_right_rounded, color: theme.onGlassFaint)
                    ]))))
    ];
  }

  Widget _buildPeriodChip(
          TideTheme theme, String label, bool selected, VoidCallback onTap) =>
      BouncyTap(
          onTap: onTap,
          child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOut,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                color: selected
                    ? theme.primary
                    : theme.surface.withValues(alpha: 0.9),
                boxShadow: selected
                    ? [
                        BoxShadow(
                            color: theme.primary.withValues(alpha: 0.3),
                            blurRadius: 12,
                            offset: const Offset(0, 4))
                      ]
                    : [
                        BoxShadow(
                            color: Colors.black.withValues(alpha: 0.08),
                            blurRadius: 8,
                            offset: const Offset(0, 2))
                      ],
              ),
              child: Text(label,
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      color: selected ? Colors.white : theme.textStrong))));

  Widget _bodyReadOnly({bool bare = false}) {
    final content = Column(mainAxisSize: MainAxisSize.min, children: [
      info('身高', '${vitalDouble(data!['height']).toStringAsFixed(1)} cm'),
      info('体重', '${vitalDouble(data!['weight']).toStringAsFixed(1)} kg'),
      info('体温', '${vitalDouble(data!['temperature']).toStringAsFixed(1)} °C'),
      info('平均心率', '${vitalInt(data!['heart'], 60)} 次/分'),
    ]);
    return bare
        ? Padding(padding: const EdgeInsets.all(16), child: content)
        : _VitalDataCard(child: content);
  }

  Widget _buildDisplayBodyCard() => GestureDetector(
      onLongPressDown: (_) => setState(() => _bodyLifted = true),
      onLongPressCancel: () => setState(() => _bodyLifted = false),
      onLongPress: _showBodyEditor,
      child: AnimatedScale(
        duration: const Duration(milliseconds: 480),
        curve: Curves.easeOutCubic,
        scale: _bodyLifted ? 1.025 : 1,
        child: AnimatedSlide(
          duration: const Duration(milliseconds: 480),
          curve: Curves.easeOutCubic,
          offset: _bodyLifted ? const Offset(0, -.025) : Offset.zero,
          child: Opacity(
            opacity: _bodyEditing ? 0 : 1,
            child: AnimatedContainer(
              key: _bodyCardKey,
              duration: const Duration(milliseconds: 480),
              curve: Curves.easeOutCubic,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                boxShadow: [
                  BoxShadow(
                    color:
                        Colors.black.withValues(alpha: _bodyLifted ? .10 : 0),
                    blurRadius: _bodyLifted ? 28 : 0,
                    offset: Offset(0, _bodyLifted ? 14 : 0),
                  )
                ],
              ),
              child: _bodyReadOnly(),
            ),
          ),
        ),
      ));

  Future<void> _showBodyEditor() async {
    if (_bodyEditing) return;
    final box = _bodyCardKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return;
    final origin = box.localToGlobal(Offset.zero) & box.size;
    _heightCtrl.text = vitalDouble(data!['height']).toStringAsFixed(1);
    _weightCtrl.text = vitalDouble(data!['weight']).toStringAsFixed(1);
    _temperatureCtrl.text =
        vitalDouble(data!['temperature']).toStringAsFixed(1);
    _heartCtrl.text = '${vitalInt(data!['heart'], 60)}';
    final glass = TideCardLens.enabledOf(context);
    final preview = _bodyReadOnly(bare: glass);
    setState(() {
      _bodyEditing = true;
      _bodyLifted = false;
    });
    try {
      await showGeneralDialog<void>(
        context: context,
        barrierDismissible: true,
        barrierLabel: '关闭身体指标编辑',
        barrierColor: Colors.black.withValues(alpha: .30),
        transitionDuration: const Duration(milliseconds: 560),
        pageBuilder: (dialogContext, _, __) => StatefulBuilder(
          builder: (dialogContext, refresh) => Material(
            color: Colors.transparent,
            child: _buildEditableBodyCard(
                TideTheme.of(dialogContext), dialogContext, refresh),
          ),
        ),
        transitionBuilder: (dialogContext, animation, _, child) {
          final media = MediaQuery.of(dialogContext);
          final top = media.padding.top + 20;
          final available = max(
              0.0,
              media.size.height -
                  top -
                  max(media.viewInsets.bottom, media.padding.bottom) -
                  20);
          final height = min(390.0 * media.textScaler.scale(1), available);
          final width = min(media.size.width - 32, 440.0);
          final target = Rect.fromLTWH((media.size.width - width) / 2,
              top + (available - height) / 2, width, height);
          final progress =
              Curves.easeInOutCubicEmphasized.transform(animation.value);
          final rect = Rect.lerp(origin, target, progress)!;
          return Stack(children: [
            Positioned.fromRect(
              rect: rect,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(24),
                child: _bodyEditorTransition(
                  glass,
                  SingleChildScrollView(
                    child: Stack(children: [
                      Opacity(opacity: 1 - progress, child: preview),
                      Opacity(
                        opacity: progress,
                        child: IgnorePointer(
                          ignoring: progress < .95,
                          child: child,
                        ),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
          ]);
        },
      );
    } finally {
      if (mounted)
        setState(() {
          _bodyEditing = false;
          _savingBody = false;
        });
    }
  }

  Widget _bodyEditorTransition(bool glass, Widget child) =>
      glass ? TideCardLens(radius: 24, child: child) : child;

  Widget _buildEditableBodyCard(
    TideTheme theme,
    BuildContext dialogContext,
    StateSetter refresh,
  ) => _VitalDataCard(
    appearanceTarget: 'dialog.form',
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(child: text('身体指标', size: 18)),
            IconButton(
                tooltip: '取消',
                onPressed:
                    _savingBody ? null : () => Navigator.pop(dialogContext),
                icon:
                    Icon(Icons.close_rounded, size: 20, color: theme.textWeak)),
          ]),
          _editField('身高', _heightCtrl, 'cm'),
          _editField('体重', _weightCtrl, 'kg'),
          _editField('体温', _temperatureCtrl, '°C'),
          _editField('平均心率', _heartCtrl, '次/分'),
          const SizedBox(height: 12),
          SizedBox(
              width: double.infinity,
              child: TideDialogs.glassButton(_savingBody ? '保存中…' : '保存',
                  color: theme.primary, onTap: () async {
                if (_savingBody) return;
                final h = double.tryParse(_heightCtrl.text);
                final w = double.tryParse(_weightCtrl.text);
                final t = double.tryParse(_temperatureCtrl.text);
                final hr = int.tryParse(_heartCtrl.text);
                if (h == null ||
                    !h.isFinite ||
                    h <= 0 ||
                    w == null ||
                    !w.isFinite ||
                    w <= 0 ||
                    t == null ||
                    !t.isFinite ||
                    t < 30 ||
                    t > 45 ||
                    hr == null ||
                    hr < 40 ||
                    hr > 135) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                      content:
                          Text('请输入有效的身体指标，平均心率范围为 40–135，低于50时会在三小时内回升')));
                  return;
                }
                refresh(() => _savingBody = true);
                try {
                  await BotVitalSignsService.instance.updateBodyMetrics(
                      widget.botId,
                      height: h,
                      weight: w,
                      temperature: t,
                      heart: hr);
                  await load();
                  if (dialogContext.mounted) Navigator.pop(dialogContext);
                } catch (_) {
                  if (dialogContext.mounted) refresh(() => _savingBody = false);
                  if (mounted)
                    ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('保存失败，请稍后重试')));
                }
              })),
        ]),
      );
  Widget _editField(String label, TextEditingController ctrl, String unit) {
    final theme = TideTheme.of(context);
    return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(children: [
          Expanded(child: text(label, color: theme.textWeak)),
          SizedBox(
              width: 80,
              child: TextField(
                  contextMenuBuilder: androidTextContextMenu,
                  controller: ctrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  textAlign: TextAlign.right,
                  style: TextStyle(fontSize: 14, color: theme.textStrong),
                  decoration: const InputDecoration(
                      isDense: true, border: InputBorder.none))),
          text(' $unit', size: 14)
        ]));
  }

  void showSegment(Map<String, dynamic> e) => showTideDialog<void>(
      context: context,
      builder: (dialogContext) {
        final theme = TideTheme.of(dialogContext);
        final asleep = e['state'] == '睡眠';
        final color = asleep ? theme.primary : const Color(0xffedb66f);
        return TideDialogSurface(
          child: TideDialogs.glassContent(
            context: dialogContext,
            children: [
              Row(children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: .12),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: SleepStateMark(asleep: asleep, color: color),
                ),
                const SizedBox(width: 12),
                Expanded(
                    child: Text('${e['state']}',
                        style: TextStyle(
                            color: theme.textStrong,
                            fontSize: 22,
                            fontWeight: FontWeight.w700))),
              ]),
              const SizedBox(height: 14),
              Text('${e['reason'] ?? ''}',
                  style: TextStyle(color: theme.textWeak, height: 1.5)),
              const SizedBox(height: 12),
              info('开始', '${vitalDate(e['start'])} ${vitalClock(e['start'])}'),
              info('结束', '${vitalDate(e['end'])} ${vitalClock(e['end'])}'),
              info(
                  '持续时间',
                  vitalDuration(
                      (vitalInt(e['end']) - vitalInt(e['start'])) ~/ 60000)),
              const SizedBox(height: 18),
              SizedBox(
                  width: double.infinity,
                  child: TideDialogs.glassButton('完成',
                      color: theme.primary,
                      onTap: () => Navigator.pop(dialogContext))),
            ],
          ),
        );
      });

  Widget _buildSleepTimeline(
          TideTheme theme, List<Map<String, dynamic>> segments) =>
      SleepTimeline(segments: segments, onSelect: showSegment);
}

class _VitalPage extends StatelessWidget {
  const _VitalPage({
    required this.title,
    required this.scroll,
    required this.builder,
  });

  final String title;
  final ScrollController scroll;
  final Widget Function(double topInset) builder;

  @override
  Widget build(BuildContext context) {
    final floating = !TideTheme.of(context).usesMessagingLayout;
    return TideBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: floating
            ? null
            : AppBar(title: Text(title), backgroundColor: Colors.transparent),
        body: floating
            ? TideGlassIslandViewport(
                header: TideGlassIslandHeader(
                  title: title,
                  scrollController: scroll,
                  onBack: () => Navigator.maybePop(context),
                ),
                builder: builder,
              )
            : builder(0),
      ),
    );
  }
}

/// An inset refresh header that moves with the content, without a floating disc.
class _VitalRefresh extends StatelessWidget {
  const _VitalRefresh({
    required this.onRefresh,
    required this.child,
    required this.controller,
    required this.topInset,
  });
  final Future<void> Function() onRefresh;
  final ListView child;
  final ScrollController controller;
  final double topInset;

  @override
  Widget build(BuildContext context) {
    final theme = TideTheme.of(context);
    return CustomScrollView(
      controller: topInset > 0 ? controller : null,
      physics:
          const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
      slivers: [
        if (topInset > 0) SliverToBoxAdapter(child: SizedBox(height: topInset)),
        CupertinoSliverRefreshControl(
          onRefresh: onRefresh,
          refreshTriggerPullDistance: 90,
          refreshIndicatorExtent: 58,
          builder: (context, mode, pulled, trigger, extent) {
            final active = mode == RefreshIndicatorMode.armed ||
                mode == RefreshIndicatorMode.refresh;
            final done = mode == RefreshIndicatorMode.done;
            final progress = (pulled / trigger).clamp(0.0, 1.0);
            return ClipRect(
              child: OverflowBox(
                minHeight: extent,
                maxHeight: extent,
                alignment: Alignment.bottomCenter,
                child: Center(
                  child: Opacity(
                    opacity: (pulled / extent).clamp(0.0, 1.0),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 9),
                      decoration: BoxDecoration(
                        color: theme.surfaceVariant,
                        borderRadius: BorderRadius.circular(24),
                      ),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        if (active)
                          CupertinoActivityIndicator(
                              radius: 8, color: theme.primary)
                        else
                          Transform.rotate(
                              angle: done ? 0 : progress * pi,
                              child: Icon(
                                  done
                                      ? Icons.check_rounded
                                      : Icons.arrow_downward_rounded,
                                  size: 17,
                                  color: theme.primary)),
                        const SizedBox(width: 9),
                        Text(
                            done
                                ? '已更新'
                                : active
                                    ? '正在更新'
                                    : progress >= 1
                                        ? '松开刷新'
                                        : '下拉更新',
                            style: TextStyle(
                                color: theme.textWeak,
                                fontSize: 12,
                                fontWeight: FontWeight.w500)),
                      ]),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
        SliverPadding(
          padding: child.padding ?? EdgeInsets.zero,
          sliver: SliverList(delegate: child.childrenDelegate),
        ),
      ],
    );
  }
}

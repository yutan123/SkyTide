import 'tide_appearance_surface.dart';
import 'tide_glass_island.dart';
import 'package:flutter/material.dart';

import 'tide_button_feedback.dart';

import 'db.dart';
import 'theme.dart';
import 'wallpaper_readability.dart';
import 'ui_components.dart';

class DiaryCalendarWidget extends StatefulWidget {
  final String botId;
  final String botName;
  final bool previewOnly;
  const DiaryCalendarWidget({
    super.key,
    required this.botId,
    required this.botName,
    this.previewOnly = false,
  });

  @override
  State<DiaryCalendarWidget> createState() => _DiaryCalendarWidgetState();
}

class DiaryCalendarPage extends StatelessWidget {
  final String botId;
  final String botName;
  const DiaryCalendarPage({
    super.key,
    required this.botId,
    required this.botName,
  });

  @override
  Widget build(BuildContext context) {
    return TideBackground(
      child: TideIslandScaffold(
        header: tidePageHeader(context, title: '$botName的日记'),
        body: (topInset) => Padding(
          padding: EdgeInsets.only(top: topInset),
          child: DiaryCalendarWidget(botId: botId, botName: botName),
        ),
      ),
    );
  }
}

class _DiaryCalendarWidgetState extends State<DiaryCalendarWidget> {
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  Set<String> _dates = <String>{};
  bool _loading = true;

  String _key(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

  @override
  void initState() {
    super.initState();
    _loadDates();
  }

  @override
  void didUpdateWidget(covariant DiaryCalendarWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.botId == widget.botId &&
        oldWidget.previewOnly == widget.previewOnly)
      return;
    setState(() {
      _dates = <String>{};
      _loading = true;
      _month = DateTime(DateTime.now().year, DateTime.now().month);
    });
    _loadDates();
  }

  Future<void> _loadDates() async {
    if (widget.previewOnly) {
      setState(() => _loading = false);
      return;
    }
    final rows = await DBManager().queryDiaryDates(widget.botId);
    if (!mounted) return;
    setState(() {
      _dates = rows.map((row) => row['date_key'].toString()).toSet();
      _loading = false;
    });
  }

  Future<void> _open(DateTime date) async {
    final diary = await DBManager().getDiary(widget.botId, _key(date));
    if (!mounted || diary == null) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => DiaryDetailPage(
          botId: widget.botId,
          botName: widget.botName,
          dateKey: _key(date),
          content: diary['content']?.toString() ?? '',
        ),
      ),
    );
    await _loadDates();
  }

  @override
  Widget build(BuildContext context) {
    final theme = TideTheme.of(context);
    final first = DateTime(_month.year, _month.month, 1);
    final days = DateTime(_month.year, _month.month + 1, 0).day;
    final leading = (first.weekday - 1) % 7;
    return _loading
        ? Center(child: CircularProgressIndicator(color: theme.primary))
        : TideDecoratedCard(
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(20)),
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    IconButton(
                      onPressed: () => setState(
                        () => _month = DateTime(_month.year, _month.month - 1),
                      ),
                      icon: const Icon(Icons.chevron_left_rounded),
                    ),
                    WallpaperText(
                      '${_month.year}年${_month.month}月',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: theme.onBackgroundStrong,
                      ),
                    ),
                    IconButton(
                      onPressed: () => setState(
                        () => _month = DateTime(_month.year, _month.month + 1),
                      ),
                      icon: const Icon(Icons.chevron_right_rounded),
                    ),
                  ],
                ),
                Row(
                  children: ['一', '二', '三', '四', '五', '六', '日']
                      .map(
                        (label) => Expanded(
                          child: Center(
                            child: WallpaperText(
                              label,
                              style: TextStyle(
                                color: theme.onBackgroundWeak,
                                fontFamily: 'TideFont',
                              ),
                              secondary: true,
                            ),
                          ),
                        ),
                      )
                      .toList(),
                ),
                const SizedBox(height: 8),
                Flexible(
                  child: GridView.builder(
                    shrinkWrap: true,
                    itemCount: leading + days,
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 7,
                          mainAxisSpacing: 8,
                          crossAxisSpacing: 4,
                        ),
                    itemBuilder: (_, index) {
                      if (index < leading) return const SizedBox.shrink();
                      final day = index - leading + 1;
                      final date = DateTime(_month.year, _month.month, day);
                      final hasDiary = _dates.contains(_key(date));
                      return TideInkButton(
                        borderRadius: BorderRadius.circular(8),
                        onTap: hasDiary ? () => _open(date) : null,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              '$day',
                              style: TextStyle(
                                color: hasDiary
                                    ? theme.onBackgroundStrong
                                    : theme.onBackgroundFaint,
                                fontWeight: hasDiary
                                    ? FontWeight.w700
                                    : FontWeight.w400,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Container(
                              width: 5,
                              height: 5,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: hasDiary
                                    ? theme.primary
                                    : Colors.transparent,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          );
  }
}

class DiaryDetailPage extends StatelessWidget {
  final String botId;
  final String botName;
  final String dateKey;
  final String content;
  const DiaryDetailPage({
    super.key,
    required this.botId,
    required this.botName,
    required this.dateKey,
    required this.content,
  });

  @override
  Widget build(BuildContext context) {
    final theme = TideTheme.of(context);
    return TideBackground(
      child: TideIslandScaffold(
        header: tidePageHeader(
          context,
          title: '$botName的日记',
          actions: [
            IconButton(
              tooltip: '删除日记',
              icon: const Icon(Icons.delete_outline_rounded),
              onPressed: () async {
                final confirmed = await showTideDialog<bool>(
                  context: context,
                  builder: (dialogContext) {
                    final theme = TideTheme.of(dialogContext);
                    return TideDialogSurface(
                      child: TideDialogs.glassContent(
                        context: dialogContext,
                        children: [
                          WallpaperText(
                            '删除这篇日记？',
                            style: TextStyle(
                              color: theme.textStrong,
                              fontSize: 18,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 20),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              TextButton(
                                onPressed: () =>
                                    Navigator.pop(dialogContext, false),
                                child: WallpaperText(
                                  '取消',
                                  style: TextStyle(color: theme.textWeak),
                                  secondary: true,
                                ),
                              ),
                              const SizedBox(width: 12),
                              TextButton(
                                onPressed: () =>
                                    Navigator.pop(dialogContext, true),
                                child: const Text(
                                  '删除',
                                  style: TextStyle(color: Colors.red),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                );
                if (confirmed == true && context.mounted) {
                  await DBManager().deleteDiary(botId, dateKey);
                  if (context.mounted) Navigator.pop(context, true);
                }
              },
            ),
          ],
        ),
        body: (topInset) => SafeArea(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(20, topInset + 12, 20, 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  dateKey,
                  style: TextStyle(
                    color: theme.primary,
                    fontWeight: FontWeight.w700,
                    fontFamily: 'TideFont',
                  ),
                ),
                const SizedBox(height: 20),
                WallpaperText(
                  content,
                  style: TextStyle(
                    color: theme.onBackgroundStrong,
                    fontSize: 17,
                    height: 1.7,
                    fontFamily: 'TideFont',
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

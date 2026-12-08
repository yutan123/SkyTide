import 'tide_appearance_surface.dart';
import 'tide_glass_island.dart';
import 'android_selection_menu.dart';
import 'package:flutter/material.dart';

import 'tide_button_feedback.dart';

import 'life_schedule_service.dart';
import 'theme.dart';
import 'wallpaper_readability.dart';
import 'ui_components.dart';

class LifeSchedulePoolPage extends StatefulWidget {
  final Map<String, List<String>> initialPools;
  const LifeSchedulePoolPage({super.key, required this.initialPools});

  @override
  State<LifeSchedulePoolPage> createState() => _LifeSchedulePoolPageState();
}

class _LifeSchedulePoolPageState extends State<LifeSchedulePoolPage> {
  late final Map<String, List<String>> _pools;
  static const _labels = <String, String>{
    'themes': '主题池',
    'moods': '心情池',
    'outfits': '穿搭池',
    'types': '日程池',
    'weather': '天气池',
  };

  @override
  void initState() {
    super.initState();
    _pools = widget.initialPools.map(
      (k, v) => MapEntry(k, List<String>.from(v)),
    );
  }

  Future<void> _add(String key) async {
    final controller = TextEditingController();
    final value = await TideDialogs.show<String>(
      context: context,
      builder: (dialogContext) {
        final theme = TideTheme.of(dialogContext);
        return AnimatedPadding(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          padding: EdgeInsets.only(
            left: 24,
            right: 24,
            bottom: MediaQuery.viewInsetsOf(dialogContext).bottom,
          ),
          child: Center(
            child: Material(
              type: MaterialType.transparency,
              child: SingleChildScrollView(
                child: TideDialogs.glassContent(
                  context: dialogContext,
                  children: [
                    WallpaperText(
                      '添加${_labels[key]}',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: theme.textStrong,
                        fontFamily: 'TideFont',
                      ),
                    ),
                    const SizedBox(height: 18),
                    TextField(
                      contextMenuBuilder: androidTextContextMenu,
                      controller: controller,
                      autofocus: true,
                      onSubmitted: (_) =>
                          Navigator.pop(dialogContext, controller.text.trim()),
                      decoration: InputDecoration(
                        hintText: '输入内容',
                        hintStyle: TextStyle(
                          color: theme.inputHintOnBackground,
                          fontFamily: 'TideFont',
                        ),
                        filled: true,
                        fillColor: theme.surfaceVariant,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(color: theme.border),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(color: theme.border),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(
                            color: theme.primary,
                            width: 1.4,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        Expanded(
                          child: TideDialogs.glassButton(
                            '取消',
                            onTap: () => Navigator.pop(dialogContext),
                            color: theme.surfaceVariant,
                            textColor: theme.textStrong,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TideDialogs.glassButton(
                            '添加',
                            onTap: () => Navigator.pop(
                              dialogContext,
                              controller.text.trim(),
                            ),
                            color: theme.primary,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
    controller.dispose();
    if (value == null || value.isEmpty || _pools[key]!.contains(value)) return;
    setState(() => _pools[key]!.add(value));
    await LifeScheduleService.instance.savePools(_pools);
  }

  Future<void> _remove(String key, String value) async {
    setState(() => _pools[key]!.remove(value));
    await LifeScheduleService.instance.savePools(_pools);
  }

  @override
  Widget build(BuildContext context) {
    final theme = TideTheme.of(context);
    return TideBackground(
      child: TideIslandScaffold(
        header: tidePageHeader(context, title: '生活日程池'),
        body: (topInset) => ListView(
          padding: EdgeInsets.fromLTRB(16, topInset + 8, 16, 28),
          children: _labels.entries.map((entry) {
            final values = _pools[entry.key] ?? const <String>[];
            return TideDecoratedCard(
              margin: const EdgeInsets.only(bottom: 18),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
              ),
              padding: theme.useLiquidGlass
                  ? const EdgeInsets.fromLTRB(14, 8, 14, 14)
                  : null,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: WallpaperText(
                          entry.value,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: theme.onGlassStrong,
                            fontFamily: 'TideFont',
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: '添加',
                        onPressed: () => _add(entry.key),
                        icon: Icon(Icons.add_rounded, color: theme.primary),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: values
                        .map(
                          (value) => Container(
                            padding: const EdgeInsets.only(
                              left: 12,
                              right: 5,
                              top: 7,
                              bottom: 7,
                            ),
                            decoration: BoxDecoration(
                              color: theme.primary.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(99),
                              border: Border.all(
                                color: theme.primary.withValues(alpha: 0.28),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                WallpaperText(
                                  value,
                                  style: TextStyle(
                                    color: theme.onGlassStrong,
                                    fontFamily: 'TideFont',
                                  ),
                                ),
                                const SizedBox(width: 5),
                                TideTapGesture(
                                  onTap: () => _remove(entry.key, value),
                                  child: Icon(
                                    Icons.close_rounded,
                                    size: 16,
                                    color: theme.primary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                        .toList(),
                  ),
                ],
              ),
            );
          }).toList(),
        ),
      ),
    );
  }
}

import 'tide_appearance_surface.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'chat_event_bus.dart';
import 'db.dart';
import 'theme.dart';
import 'wallpaper_readability.dart';

/// 语音通话详情页面
class VoiceCallDetailPage extends StatefulWidget {
  final String callId;
  final String botName;

  const VoiceCallDetailPage({
    super.key,
    required this.callId,
    required this.botName,
  });

  @override
  State<VoiceCallDetailPage> createState() => _VoiceCallDetailPageState();
}

class _VoiceCallDetailPageState extends State<VoiceCallDetailPage> {
  Map<String, dynamic>? _record;
  bool _loading = true;
  bool _loadFailed = false;
  int _loadGeneration = 0;
  StreamSubscription<ChatEvent>? _updates;

  @override
  void initState() {
    super.initState();
    _updates = ChatEventBus.instance.events.listen((event) {
      if (event.messageId == 'card_${widget.callId}' ||
          event.message?['call_id'] == widget.callId) {
        unawaited(_loadRecord());
      }
    });
    _loadRecord();
  }

  @override
  void dispose() {
    _updates?.cancel();
    super.dispose();
  }

  Future<void> _loadRecord() async {
    final generation = ++_loadGeneration;
    try {
      final record = await DBManager().getVoiceCallRecord(widget.callId);
      if (mounted && generation == _loadGeneration) {
        setState(() {
          _record = record;
          _loading = false;
          _loadFailed = false;
        });
      }
    } catch (e) {
      if (mounted && generation == _loadGeneration) {
        setState(() {
          _loading = false;
          _loadFailed = true;
        });
      }
    }
  }

  String _formatDuration(int seconds) {
    if (seconds < 60) return '$seconds秒';
    final minutes = seconds ~/ 60;
    final secs = seconds % 60;
    return secs > 0 ? '$minutes分$secs秒' : '$minutes分';
  }

  String _getStatusText(String status) {
    switch (status) {
      case 'ended':
        return '已结束';
      case 'rejected':
        return '已拒接';
      case 'timeout':
        return '超时未接';
      default:
        return status;
    }
  }

  @override
  Widget build(BuildContext context) =>
      TideBackground(child: _buildPage(context));

  Widget _buildPage(BuildContext context) {
    final theme = TideTheme.of(context);

    if (_loading) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: theme.surface,
          elevation: 0,
          leading: IconButton(
            icon: Icon(Icons.arrow_back, color: theme.textStrong),
            onPressed: () => Navigator.pop(context),
          ),
          title: WallpaperText(
            '通话详情',
            style: TextStyle(
              color: theme.textStrong,
              fontSize: 18,
              fontFamily: 'TideFont',
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        body: Center(child: CircularProgressIndicator(color: theme.primary)),
      );
    }

    if (_record == null) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: theme.surface,
          elevation: 0,
          leading: IconButton(
            icon: Icon(Icons.arrow_back, color: theme.textStrong),
            onPressed: () => Navigator.pop(context),
          ),
          title: WallpaperText(
            '通话详情',
            style: TextStyle(
              color: theme.textStrong,
              fontSize: 18,
              fontFamily: 'TideFont',
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        body: Center(
          child: _loadFailed
              ? TextButton(
                  onPressed: _loadRecord,
                  child: const Text('通话记录读取失败，点击重试'),
                )
              : WallpaperText(
                  '通话记录不存在',
                  style: TextStyle(
                    color: theme.textWeak,
                    fontFamily: 'TideFont',
                  ),
                  secondary: true,
                ),
        ),
      );
    }

    final status = _record!['status']?.toString() ?? 'ended';
    final duration = (_record!['duration'] as num?)?.toInt() ?? 0;
    final summary = _record!['summary']?.toString() ?? '';
    final transcript = _record!['transcript']?.toString() ?? '';
    final timestamp = (_record!['timestamp'] as num?)?.toInt() ?? 0;
    final dateTime = DateTime.fromMillisecondsSinceEpoch(timestamp);

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: theme.surface,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: theme.textStrong),
          onPressed: () => Navigator.pop(context),
        ),
        title: WallpaperText(
          '通话详情',
          style: TextStyle(
            color: theme.textStrong,
            fontSize: 18,
            fontFamily: 'TideFont',
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TideDecoratedCard(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: theme.surface,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              children: [
                Icon(
                  status == 'ended'
                      ? Icons.call_end_rounded
                      : Icons.call_missed_rounded,
                  size: 48,
                  color: status == 'ended' ? theme.primary : theme.textWeak,
                ),
                const SizedBox(height: 12),
                WallpaperText(
                  _getStatusText(status),
                  style: TextStyle(
                    color: theme.textStrong,
                    fontSize: 20,
                    fontFamily: 'TideFont',
                    fontWeight: FontWeight.w500,
                  ),
                ),
                if (status == 'ended') ...[
                  const SizedBox(height: 8),
                  WallpaperText(
                    '通话时长：${_formatDuration(duration)}',
                    style: TextStyle(
                      color: theme.textWeak,
                      fontSize: 14,
                      fontFamily: 'TideFont',
                    ),
                    secondary: true,
                  ),
                ],
                const SizedBox(height: 4),
                WallpaperText(
                  '${dateTime.year}-${dateTime.month.toString().padLeft(2, '0')}-${dateTime.day.toString().padLeft(2, '0')} ${dateTime.hour.toString().padLeft(2, '0')}:${dateTime.minute.toString().padLeft(2, '0')}',
                  style: TextStyle(
                    color: theme.textWeak,
                    fontSize: 12,
                    fontFamily: 'TideFont',
                  ),
                  secondary: true,
                ),
              ],
            ),
          ),
          if (status == 'ended' && summary.isNotEmpty) ...[
            const SizedBox(height: 16),
            TideDecoratedCard(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: theme.surface,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.summarize_rounded,
                        size: 20,
                        color: theme.primary,
                      ),
                      const SizedBox(width: 8),
                      WallpaperText(
                        '通话摘要',
                        style: TextStyle(
                          color: theme.textStrong,
                          fontSize: 16,
                          fontFamily: 'TideFont',
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  WallpaperText(
                    summary,
                    style: TextStyle(
                      color: theme.textStrong,
                      fontSize: 14,
                      fontFamily: 'TideFont',
                      height: 1.5,
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (status == 'ended' && transcript.isNotEmpty) ...[
            const SizedBox(height: 16),
            TideDecoratedCard(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: theme.surface,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.chat_bubble_outline_rounded,
                        size: 20,
                        color: theme.primary,
                      ),
                      const SizedBox(width: 8),
                      WallpaperText(
                        '通话原文',
                        style: TextStyle(
                          color: theme.textStrong,
                          fontSize: 16,
                          fontFamily: 'TideFont',
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  ...transcript.split('\n').map((line) {
                    if (line.trim().isEmpty) return const SizedBox(height: 8);
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: WallpaperText(
                        line,
                        style: TextStyle(
                          color: theme.textStrong,
                          fontSize: 14,
                          fontFamily: 'TideFont',
                          height: 1.5,
                        ),
                      ),
                    );
                  }),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

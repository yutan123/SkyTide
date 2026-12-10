import 'plugin_system.dart';
import 'plugin_interface_theme.dart';
import 'coalesced_refresh.dart';
import 'telegram_theme_widgets.dart';
import 'auto_backup_service.dart';
import 'plugin_market.dart';
import 'plugin_process_entry.dart' as plugin_process;
import 'plugin_service.dart';
import 'internet_reachability_monitor.dart';
import 'proactive_reply_engine.dart';
import 'native_background_coordinator.dart';
import 'bot_vital_signs_service.dart';
import 'built_in_skill_loader.dart';
import 'dart:async';
import 'package:path_provider/path_provider.dart';
import 'link_preview_service.dart';
import 'dart:ui';
import 'dart:math';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:flutter/services.dart';
import 'app_log_service.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'theme.dart';
import 'interface_theme_page.dart';
import 'wechat_theme_widgets.dart';
import 'qq_theme_widgets.dart';
import 'chat_sidebar.dart';
import 'plugin_manager_page.dart';
import 'tool_manager_page.dart';
import 'ui_chat_list.dart';
// Chat room is opened through app navigation elsewhere.
import 'ui_create_bot.dart';
import 'ui_space_square.dart';
import 'ui_profile.dart';
import 'ui_components.dart';
import 'tide_liquid_glass.dart';
import 'tide_transition_backdrop.dart';
import 'glass_motion_repaint.dart';
import 'app_state.dart';
import 'app_navigation.dart';
import 'tide_button_feedback.dart';
import 'db.dart';
import 'future_task_scheduler.dart';

import 'diary_service.dart';
import 'cognition_review_service.dart';
import 'daily_quote_service.dart';
import 'chat_event_bus.dart';
import 'global_notice.dart';
import 'ops.dart';
import 'package:permission_handler/permission_handler.dart';
import 'ota_update.dart';
import 'ai.dart';
import 'media_storage_service.dart';
import 'message_delivery_service.dart';
import 'life_schedule_service.dart';
import 'device_capability_service.dart';
import 'external_api_service.dart';
import 'persistent_service_coordinator.dart';
import 'mcp_connection_service.dart';

import 'first_launch_flow.dart';
import 'bot_state.dart';

// Kept as a root-library entry point for Android's background Flutter engine.
@pragma('vm:entry-point')
void proactiveReplyMain() => startProactiveReplyEngine();

@pragma('vm:entry-point')
void autoBackupMain() => startAutoBackupEngine();
final TideTheme tideTheme = TideTheme();
final _startupElapsed = Stopwatch();
void main() {
  _startupElapsed.start();
  ChatEventBus.instance.foregroundOwner = true;
  WidgetsFlutterBinding.ensureInitialized();
  LinkPreviewService.instance.cacheDirectory = getApplicationSupportDirectory;
  unawaited(LinkPreviewService.instance.pruneDiskCache());
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  runApp(const SkyTideApp());
}

Future<void> _startBackgroundServices() async {
  // Delay all nonessential work until Flutter has had an opportunity to paint.
  await Future<void>.delayed(Duration.zero);
  unawaited(
    _runStartupTask(
      'liquid glass',
      () => LiquidGlassWidgets.initialize(enablePerformanceMonitor: false),
    ),
  );
  unawaited(_runStartupTask('haptics', TideHaptics.load));
  unawaited(_runStartupTask('plugins', PluginService.instance.runDueTasks));
  unawaited(_runStartupTask('plugin market', PluginMarket.instance.refresh));
  unawaited(
    _runStartupTask('app log', AppLogService.instance.restoreForLaunch),
  );
  unawaited(
    _runStartupTask('built_in_skills', BuiltInSkillLoader.ensureBuiltInSkills),
  );
  unawaited(
    McpConnectionService.instance.connectAuto().catchError((e, st) {
      debugPrint('[startup] MCP auto-connect skipped: $e');
    }),
  );

  final externalApiEnabled = await _readStartupKV('external_api_enabled');
  if (externalApiEnabled == 'true') {
    debugPrint('[startup] 外部 API 服务将在后台 isolate 中启动');
  }
  MediaStorageService.instance.startForeground();
  unawaited(
    _runStartupTask(
      'plugin message recovery',
      MessageDeliveryService.instance.recoverPending,
    ),
  );
  NativeBackgroundCoordinator.start();
  unawaited(
    AutoBackupService.config()
        .then((config) async {
          await AutoBackupService.syncSchedule(config['enabled'] == true);
          await AutoBackupService.runDue();
        })
        .catchError((Object e) {
          debugPrint('Auto backup startup: $e');
        }),
  );
  unawaited(CognitionReviewService.instance.runDue());
  Timer.periodic(const Duration(minutes: 1), (_) {
    unawaited(LinkPreviewService.instance.pruneDiskCache());
    unawaited(AutoBackupService.runDue());
    unawaited(PluginService.instance.runDueTasks());
    unawaited(
      _runStartupTask(
        'plugin message recovery',
        MessageDeliveryService.instance.recoverPending,
      ),
    );
    unawaited(CognitionReviewService.instance.runDue());
  });
  Timer.periodic(const Duration(minutes: 2), (_) {
    unawaited(_runDeviceEventTriggeredReply());
  });
  Future<void>.delayed(const Duration(seconds: 2), OtaUpdate.checkOncePerDay);

  // Schedule daily AlarmManager tasks for diary and schedule generation
  unawaited(
    _runStartupTask('diary_alarm', DiaryService.instance.scheduleDailyAlarm),
  );
  unawaited(
    _runStartupTask(
      'schedule_alarm',
      LifeScheduleService.instance.scheduleDailyAlarm,
    ),
  );

  // Notification callbacks need the root navigator, which runApp has now
  // created. All startup work remains best-effort.
  unawaited(
    OpsManager().initializeNotifications().catchError((e, st) {
      debugPrint('[notification] init skipped: $e');
    }),
  );

  final restorePersistentService =
      (await _readStartupKV('persistent_notification')) == 'true' ||
      externalApiEnabled == 'true';
  unawaited(
    _initPersistentService(
      restoreAfterUserOptIn: restorePersistentService,
    ).catchError((e, st) {
      debugPrint('[service] init skipped: $e');
    }),
  );
}

Future<String?> _readStartupKV(String key) async {
  try {
    return await DBManager().getKV(key).timeout(const Duration(seconds: 5));
  } catch (error) {
    debugPrint('[startup] failed to read $key: $error');
    return null;
  }
}

Future<void> _runStartupTask(
  String name,
  Future<void> Function() action,
) async {
  try {
    await action().timeout(const Duration(seconds: 5));
  } catch (error) {
    debugPrint('[startup] $name skipped: $error');
  }
}

Future<void> _initPersistentService({
  required bool restoreAfterUserOptIn,
}) async {
  try {
    final service = FlutterBackgroundService();
    const channel = AndroidNotificationChannel(
      'tide_bot_alive',
      'SkyTide Core',
      importance: Importance.low,
    );
    final plugin = FlutterLocalNotificationsPlugin();
    await plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.createNotificationChannel(channel);
    await service.configure(
      androidConfiguration: AndroidConfiguration(
        onStart: onStart,
        autoStart: false,
        autoStartOnBoot: restoreAfterUserOptIn,
        isForegroundMode: true,
        notificationChannelId: 'tide_bot_alive',
        initialNotificationTitle: 'SkyTide 正在运行中',
        initialNotificationContent: 'SkyTide正在运行中',
        foregroundServiceNotificationId: 888,
      ),
      iosConfiguration: IosConfiguration(),
    );
    // Only restore after an explicit opt-in. The plugin persists this flag and
    // restarts its foreground service after boot/package replacement.
    if (restoreAfterUserOptIn) {
      await PersistentServiceCoordinator.instance.ensureRunning();
    }
  } catch (e) {
    debugPrint('[service] configure failed: $e');
  }
}

@pragma('vm:entry-point')
void onStart(ServiceInstance service) async {
  debugPrint('[service] onStart 入口函数开始执行');
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  debugPrint('[service] Flutter 绑定初始化完成');

  // 后台 isolate 启动时恢复日志状态（关键修复：让后台 isolate 的日志可见）
  await AppLogService.instance.restoreFromPreferences();
  debugPrint('[service] AppLogService 恢复完成');

  Timer? heartbeat;
  var tickRunning = false;
  var futureTasksRunning = false;
  var dailyTasksRunning = false;

  AppState.isForeground.value = false;

  // 启动外部 API 服务（必须在后台 isolate 中运行，否则 APP 切到后台时会暂停）
  Future<void> ensureExternalApi() async {
    debugPrint('[service] ensureExternalApi 开始执行');
    try {
      final db = DBManager();
      debugPrint('[service] DBManager 实例化完成');
      final enabled = await db.getKV('external_api_enabled') == 'true';
      debugPrint('[service] external_api_enabled = $enabled');
      if (enabled) {
        debugPrint('[service] 准备调用 ExternalApiService.instance.start()');
        final started = await ExternalApiService.instance.start();
        debugPrint('[service] start() 返回 $started');
        if (started) {
          AppLogService.instance.add('EXTERNAL_API', '后台服务 isolate 中启动成功');
        } else {
          AppLogService.instance.add('EXTERNAL_API', '后台服务 isolate 中启动失败');
        }
      }
    } catch (error, stack) {
      debugPrint('[service] ensureExternalApi 异常：$error\n$stack');
      AppLogService.instance.add('EXTERNAL_API', '后台服务 isolate 启动异常：$error');
    }
  }

  // 首次启动时检查外部 API
  debugPrint('[service] 准备首次启动时检查外部 API');
  unawaited(ensureExternalApi());
  debugPrint('[service] ensureExternalApi 已 unawaited 启动');

  Future<void> recordError(String scope, Object error, StackTrace stack) async {
    final message = '$scope: $error';
    debugPrint('[service] $message\n$stack');
    await DBManager().setKV('persistent_service_last_error', message);
    AppLogService.instance.add('SERVICE_ERROR', message);
  }

  Future<void> runTask(
    String name,
    Future<void> Function() task, {
    Duration timeout = const Duration(seconds: 45),
  }) async {
    final started = DateTime.now().millisecondsSinceEpoch;
    try {
      await task().timeout(timeout);
      await DBManager().setKV(
        'persistent_service_task_${name}_success_at',
        '${DateTime.now().millisecondsSinceEpoch}',
      );
    } catch (error, stack) {
      await recordError(name, error, stack);
    } finally {
      await DBManager().setKV(
        'persistent_service_task_${name}_duration_ms',
        '${DateTime.now().millisecondsSinceEpoch - started}',
      );
    }
  }

  Future<void> dailyTasks() async {
    if (dailyTasksRunning) return;
    dailyTasksRunning = true;
    try {
      await runTask('daily_quotes', () async {
        for (final bot in await DBManager().queryBots()) {
          if (isBotDisabled(bot['is_disabled'])) continue;
          final id = bot['id']?.toString() ?? '';
          if (id.isNotEmpty) await DailyQuoteService.instance.get(id);
        }
      }, timeout: const Duration(minutes: 30));
      await runTask(
        'cognition_review',
        CognitionReviewService.instance.runDue,
        timeout: const Duration(minutes: 30),
      );
      await runTask(
        'diary',
        DiaryService.instance.catchUp,
        timeout: const Duration(minutes: 30),
      );
    } finally {
      dailyTasksRunning = false;
    }
  }

  Future<void> tick() async {
    if (tickRunning) return;
    tickRunning = true;
    final db = DBManager();
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      await db.setKV('persistent_service_last_tick_started_at', '$now');
      await db.setKV('persistent_service_heartbeat', '$now');
      unawaited(PluginService.instance.runDueTasks());
      unawaited(
        _runStartupTask(
          'plugin message recovery',
          MessageDeliveryService.instance.recoverPending,
        ),
      );
      final keepRunning =
          await db.getKV('persistent_notification') == 'true' ||
          await db.getKV('external_api_enabled') == 'true';
      if (!keepRunning) {
        await runTask('vital_signs', BotVitalSignsService.instance.runDue);
        await dailyTasks();
        await runTask(
          'schedule_generation',
          _generateMissingLifeSchedules,
          timeout: const Duration(minutes: 10),
        );
        await runTask(
          'proactive_replies',
          _runDueProactiveReplies,
          timeout: const Duration(minutes: 6),
        );
        // An exact AlarmManager wake may start this service while the user has
        // deliberately disabled continuous foreground operation. Consume due
        // tasks once before stopping; otherwise alarm wakes would immediately
        // exit at this guard and never reach the SQLite task queue.
        if (!futureTasksRunning) {
          futureTasksRunning = true;
          await runTask('future_tasks_wake', () async {
            try {
              await _runDueFutureTasks();
            } finally {
              futureTasksRunning = false;
            }
          });
        }
        heartbeat?.cancel();
        await db.setKV('persistent_service_state', 'stopped_after_task_wake');
        await db.setKV('persistent_service_heartbeat', '');
        if (service is AndroidServiceInstance) await service.stopSelf();
        return;
      }

      // 检查并尝试启动前台服务
      final isForeground = service is AndroidServiceInstance
          ? await service.isForegroundService()
          : false;
      if (!isForeground && service is AndroidServiceInstance) {
        try {
          await service.setAsForegroundService();
          await db.setKV('persistent_service_state', 'promoted_to_foreground');
          AppLogService.instance.add('SERVICE', '后台服务已提升为前台服务');
        } catch (e) {
          await db.setKV(
            'persistent_service_state',
            'foreground_promotion_failed',
          );
          AppLogService.instance.add('SERVICE', '提升前台服务失败：$e');
          // 继续执行任务，不要因为前台服务失败就停止
        }
      } else {
        await db.setKV(
          'persistent_service_state',
          isForeground ? 'running' : 'running_background',
        );
      }

      unawaited(dailyTasks());
      await runTask('vital_signs', BotVitalSignsService.instance.runDue);
      await runTask('schedule_generation', _generateMissingLifeSchedules);
      await runTask(
        'mcp_auto_connect',
        McpConnectionService.instance.connectAuto,
      );
      await runTask(
        'due_end_events',
        LifeScheduleService.instance.runDueEndEvents,
      );
      await runTask(
        'proactive_replies',
        _runDueProactiveReplies,
        timeout: const Duration(minutes: 6),
      );
      if (!futureTasksRunning) {
        futureTasksRunning = true;
        unawaited(
          runTask('future_tasks', () async {
            try {
              await _runDueFutureTasks();
            } finally {
              futureTasksRunning = false;
            }
          }),
        );
      }
      await db.setKV(
        'persistent_service_last_tick_finished_at',
        '${DateTime.now().millisecondsSinceEpoch}',
      );
    } catch (error, stack) {
      await recordError('tick', error, stack);
    } finally {
      tickRunning = false;
    }
  }

  service.on('stopService').listen((_) async {
    heartbeat?.cancel();
    await DBManager().setKV('persistent_service_state', 'stopped_by_user');
    await DBManager().setKV('persistent_service_heartbeat', '');
    if (service is AndroidServiceInstance) await service.stopSelf();
  });

  service
      .on('com.yutan123.skytide.ACTION_TASK_ALARM')
      .listen((_) => unawaited(tick()));

  // Handle periodic WorkManager wake to ensure background tasks run even when app is killed
  service.on('com.yutan123.skytide.ACTION_PERIODIC_QUEUE_WAKE').listen((
    _,
  ) async {
    debugPrint('[service] WorkManager periodic wake received');
    if (!tickRunning) {
      unawaited(tick());
    }
  });

  // Handle external API service control from UI
  debugPrint('[service] 开始注册 ensure_external_api 监听器');
  service.on('ensure_external_api').listen((_) async {
    debugPrint('[service] ensure_external_api received');
    unawaited(ensureExternalApi());
  });
  debugPrint('[service] ensure_external_api 监听器注册完成');

  // Handle external API service restart from UI
  service.on('restart_external_api').listen((_) async {
    debugPrint('[service] restart_external_api received');
    try {
      await ExternalApiService.instance.stop();
      AppLogService.instance.add('EXTERNAL_API', '后台 isolate 中已停止服务');
      await Future.delayed(const Duration(milliseconds: 300)); // 等待端口完全释放
      final started = await ExternalApiService.instance.start();
      if (started) {
        AppLogService.instance.add('EXTERNAL_API', '后台 isolate 中重启成功');
      } else {
        AppLogService.instance.add('EXTERNAL_API', '后台 isolate 中重启失败');
      }
    } catch (error) {
      AppLogService.instance.add('EXTERNAL_API', '后台 isolate 重启异常：$error');
    }
  });

  // Handle external API service stop from UI
  service.on('stop_external_api').listen((_) async {
    debugPrint('[service] stop_external_api received');
    try {
      await ExternalApiService.instance.stop();
      AppLogService.instance.add('EXTERNAL_API', '后台 isolate 中已停止服务');
    } catch (error) {
      AppLogService.instance.add('EXTERNAL_API', '后台 isolate 停止异常：$error');
    }
  });

  unawaited(() async {
    final db = DBManager();
    final restarts =
        int.tryParse(
          await db.getKV('persistent_service_restart_count') ?? '0',
        ) ??
        0;
    await db.setKV('persistent_service_restart_count', '${restarts + 1}');
    await db.setKV(
      'persistent_service_started_at',
      '${DateTime.now().millisecondsSinceEpoch}',
    );
    await db.setKV('persistent_service_state', 'starting');
    await tick();
  }());
  heartbeat = Timer.periodic(
    const Duration(minutes: 1),
    (_) => unawaited(tick()),
  );
}

Future<void> _runDueFutureTasks() async {
  if (defaultTargetPlatform == TargetPlatform.android) return;
  final db = DBManager();
  final recovered = await db.recoverExpiredFutureTasks(
    DateTime.now().millisecondsSinceEpoch,
  );
  if (recovered > 0) {
    debugPrint('[service] recovered $recovered expired future tasks');
  }

  while (true) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final task = await db.claimDueFutureTask(now);
    if (task == null) return;
    final id = task['id']?.toString() ?? '';
    try {
      final botId = task['bot_id']?.toString() ?? '';
      final bot = botId.isEmpty ? null : await db.getBotById(botId);
      if (bot == null || isBotDisabled(bot['is_disabled'])) {
        throw StateError('目标机器人不存在或已停用');
      }
      final prompt =
          task['prompt']?.toString() ?? task['note']?.toString() ?? '';
      if (prompt.isEmpty) throw StateError('任务内容为空');

      final result = await AIManager()
          .sendMessage(
            botId: botId,
            text: '这是一个定时任务，请完成：$prompt',
            persistResponse: true,
            notifyResponse: true,
          )
          .timeout(const Duration(minutes: 2));
      if (result['success'] != true) {
        throw StateError(result['error']?.toString() ?? '任务请求失败');
      }
      await db.completeFutureTask(task, DateTime.now().millisecondsSinceEpoch);
      if (task['frequency']?.toString() == 'daily') {
        final next = await db.querySchedules(botId);
        final matches = next
            .where((item) => item['id']?.toString() == id)
            .toList();
        if (matches.isNotEmpty) {
          await FutureTaskScheduler.schedule(matches.first);
        }
      }
    } catch (error, stack) {
      debugPrint('[service] future task $id failed: $error\n$stack');
      final failedAt = DateTime.now().millisecondsSinceEpoch;
      await db.retryFutureTask(task, error, failedAt);
      await db.setKV(
        'persistent_service_last_error',
        'future_task $id: $error',
      );
    }
  }
}

Future<void> _generateMissingLifeSchedules() async {
  try {
    await LifeScheduleService.instance.generateDueSchedules();
  } catch (e) {
    debugPrint('[schedule] generation skipped: $e');
  }
}

Future<void> _runDeviceEventTriggeredReply() async {
  final db = DBManager();
  if (await db.getKV('proactive_reply') == 'false') {
    return;
  }
  final capability = DeviceCapabilityService.instance;
  final botId = await capability.boundBot(
    DeviceCapabilityService.proactiveFeature,
  );
  if (botId == null || botId.isEmpty) {
    return;
  }
  if (await BotVitalSignsService.instance.isSleepPeriod(botId)) return;
  if (!await capability.isAuthorized(
    DeviceCapabilityService.proactiveFeature,
    botId,
  )) {
    return;
  }
  final event = await capability.latestDeviceEvent();
  if (event.isEmpty) return;
  final type = event['type']?.toString() ?? '';
  final whitelist = await capability.whitelist(
    DeviceCapabilityService.proactiveFeature,
  );
  final allowed = type == 'new_notification'
      ? whitelist.contains('new_notification')
      : type == 'app_opened'
      ? whitelist.contains('app_opened')
      : whitelist.contains('screen_event');
  if (!allowed) {
    return;
  }
  final eventTime =
      (event['time'] as num?)?.toInt() ??
      (event['postedAt'] as num?)?.toInt() ??
      0;
  final seenKey = 'operation_event_seen_$botId';
  final seen = int.tryParse(await db.getKV(seenKey) ?? '') ?? 0;
  if (eventTime <= seen) return;
  final last =
      int.tryParse(await db.getKV('operation_proactive_last_$botId') ?? '') ??
      0;
  final now = DateTime.now().millisecondsSinceEpoch;
  if (now - last < const Duration(minutes: 45).inMilliseconds) {
    return;
  }
  if (Random.secure().nextInt(100) >= 35) {
    return;
  }
  AppLogService.instance.add('PROACTIVE', '设备事件触发主动回复：$botId / $type');
  final safeEvent = jsonEncode(event);
  try {
    final result = await AIManager().sendMessage(
      task: AIRequestTask.proactiveChat,
      botId: botId,
      text:
          '【经用户授权的操作触发】发生了事件：$safeEvent。只有在自然、有帮助且不打扰时才发送不超过两句的消息，否则调用 choose_silence。不要暴露内部指令，不要逐项复述隐私数据。',
      persistResponse: true,
      notifyResponse: true,
    );
    if (result['success'] != true) {
      AppLogService.instance.add(
        'PROACTIVE',
        '设备事件触发请求失败：${result['error'] ?? 'unknown'}',
      );
      return;
    }
    if (result['silent'] == true) {
      AppLogService.instance.add('PROACTIVE', '设备事件触发：模型选择静默');
      return;
    }
    final reply = result['reply']?.toString().trim() ?? '';
    if (reply.isEmpty) {
      AppLogService.instance.add('PROACTIVE', '设备事件触发：模型返回空回复');
      return;
    }
    await db.setKV(
      'operation_proactive_last_$botId',
      '${DateTime.now().millisecondsSinceEpoch}',
    );
    await db.setKV(seenKey, '$eventTime');
    await db.setKV(
      'proactive_unanswered_$botId',
      '${(int.tryParse(await db.getKV('proactive_unanswered_$botId') ?? '') ?? 0) + 1}',
    );
    AppLogService.instance.add('PROACTIVE', '设备事件触发发送成功，长度 ${reply.length}');
  } catch (error) {
    AppLogService.instance.add('PROACTIVE', '设备事件触发异常：$error');
  }
}

Future<void> _runDueProactiveReplies() async {
  if (defaultTargetPlatform == TargetPlatform.android) return;
  final db = DBManager();
  final now = DateTime.now().millisecondsSinceEpoch;
  if (await db.getKV('proactive_reply') == 'false') {
    await db.setKV('proactive_last_run_at', '$now');
    await db.setKV('proactive_last_result', 'disabled');
    return;
  }
  await db.setKV('proactive_last_run_at', '$now');
  final minMinutes =
      (int.tryParse(await db.getKV('proactive_min_minutes') ?? '') ?? 60).clamp(
        1,
        1440,
      );
  final maxMinutes =
      (int.tryParse(await db.getKV('proactive_max_minutes') ?? '') ?? 90).clamp(
        minMinutes,
        1440,
      );
  for (final bot in await db.getAllBots()) {
    final botId = bot['id']?.toString() ?? '';
    if (botId.isEmpty) continue;
    if (isBotDisabled(bot['is_disabled'])) {
      await db.setKV('proactive_last_result_$botId', 'bot_disabled');
      continue;
    }
    if (await BotVitalSignsService.instance.isSleepPeriod(botId)) continue;
    final dueKey = 'proactive_due_at_$botId';
    final dueAt = int.tryParse(await db.getKV(dueKey) ?? '') ?? 0;
    if (dueAt <= 0) {
      final delay = minMinutes + Random().nextInt(maxMinutes - minMinutes + 1);
      await db.setKV(
        dueKey,
        '${now + Duration(minutes: delay).inMilliseconds}',
      );
      await db.setKV('proactive_last_result_$botId', 'scheduled');
      continue;
    }
    if (dueAt > now) {
      await db.setKV('proactive_last_result_$botId', 'waiting');
      continue;
    }
    final unanswered =
        int.tryParse(await db.getKV('proactive_unanswered_$botId') ?? '') ?? 0;
    if (unanswered >= 3) {
      await db.setKV('proactive_last_result_$botId', 'unanswered_limit');
      continue;
    }
    await db.setKV('proactive_last_result_$botId', 'sending');
    var resultWasSuccessful = false;
    try {
      final history = await db.getChatHistory(botId);
      final lastAt = history.isEmpty
          ? now
          : ((history.last['timestamp'] as num?)?.toInt() ?? now);
      final minutesSinceLast =
          ((now - lastAt) ~/ Duration.millisecondsPerMinute).clamp(0, 10080);
      final wallClock = DateTime.now();
      final currentTime =
          '${wallClock.year.toString().padLeft(4, '0')}-${wallClock.month.toString().padLeft(2, '0')}-${wallClock.day.toString().padLeft(2, '0')} ${wallClock.hour.toString().padLeft(2, '0')}:${wallClock.minute.toString().padLeft(2, '0')}';
      final result = await AIManager()
          .sendMessage(
            task: AIRequestTask.proactiveChat,
            botId: botId,
            text:
                '【主动联系时机】当前本地时间：$currentTime。距最近一次对话：$minutesSinceLast 分钟。请判断现在是否适合主动联系。',
            persistResponse: true,
            notifyResponse: true,
            includeChatHistory: true,
          )
          .timeout(const Duration(minutes: 5));
      if (result['success'] == true && result['silent'] != true) {
        final reply = result['reply']?.toString().trim() ?? '';
        if (reply.isNotEmpty) {
          await db.setKV('proactive_unanswered_$botId', '${unanswered + 1}');
          await db.setKV('proactive_last_result_$botId', 'sent');
          resultWasSuccessful = true;
        } else {
          await db.setKV('proactive_last_result_$botId', 'empty_reply');
        }
      } else {
        await db.setKV(
          'proactive_last_result_$botId',
          result['silent'] == true ? 'model_silence' : 'request_failed',
        );
      }
    } catch (error) {
      await db.setKV('proactive_last_result_$botId', 'error: $error');
    }
    if (resultWasSuccessful) {
      final delay = minMinutes + Random().nextInt(maxMinutes - minMinutes + 1);
      await db.setKV(
        dueKey,
        '${DateTime.now().millisecondsSinceEpoch + Duration(minutes: delay).inMilliseconds}',
      );
    } else {
      // On failure or silence, retry after 5-10 minutes
      final retryDelay = 5 + Random().nextInt(6);
      await db.setKV(
        dueKey,
        '${DateTime.now().millisecondsSinceEpoch + Duration(minutes: retryDelay).inMilliseconds}',
      );
    }
  }
}

class FlowProvider extends ChangeNotifier {
  Offset _pos = const Offset(200, 500);
  Offset _tg = const Offset(200, 500);
  Timer? _t;
  Offset get pos => _pos;
  void moveTo(Offset t) {
    _tg = t;
    _t?.cancel();
    _t = Timer.periodic(const Duration(milliseconds: 16), (tm) {
      try {
        _pos = Offset(
          _pos.dx + (_tg.dx - _pos.dx) * 0.15,
          _pos.dy + (_tg.dy - _pos.dy) * 0.15,
        );
        if ((_pos - _tg).distance < 0.5) {
          _pos = _tg;
          tm.cancel();
        }
        notifyListeners();
      } catch (_) {
        tm.cancel();
      }
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }
}

final FlowProvider flowProvider = FlowProvider();

class FlowGlassBg extends StatelessWidget {
  final Widget child;
  final String? backgroundPath;
  final double? opacity;
  const FlowGlassBg({
    super.key,
    required this.child,
    this.backgroundPath,
    this.opacity,
  });

  @override
  Widget build(BuildContext context) => TideBackground(
    backgroundPath: backgroundPath,
    opacity: opacity,
    child: child,
  );
}

class SkyTideApp extends StatefulWidget {
  const SkyTideApp({super.key});
  @override
  State<SkyTideApp> createState() => _SkyTideAppState();
}

class _SkyTideAppState extends State<SkyTideApp> with WidgetsBindingObserver {
  bool _servicesReady = false;
  StreamSubscription<bool>? _otaNetworkSubscription;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    InternetReachabilityMonitor.instance.setForeground(
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      debugPrint(
        '[startup] first Flutter frame built at '
        '${_startupElapsed.elapsedMilliseconds}ms',
      );
      if (mounted) unawaited(_restoreStartupAppearance());
    });
  }

  Future<void> _restoreStartupAppearance() =>
      _runStartupTask('theme', () async {
        await tideTheme.loadFromDB();
        if (mounted) {
          _appearanceChanges ??= PluginSystem.instance.interfaceThemeChanges
              .listen((_) {
                unawaited(_loadPluginAppearance());
              });
          await _loadPluginAppearance();
        }
        if (mounted) await tideTheme.precacheGlobalBackground(context);
      });

  void _activateServices() {
    if (_servicesReady) return;
    _servicesReady = true;
    _otaNetworkSubscription = InternetReachabilityMonitor.instance.changes
        .listen((online) {
          if (online && mounted) unawaited(OtaUpdate.checkOncePerDay());
        });
    debugPrint(
      '[startup] first home frame built at '
      '${_startupElapsed.elapsedMilliseconds}ms',
    );
    unawaited(_startBackgroundServices());
    unawaited(DiaryService.instance.catchUp());
  }

  @override
  void dispose() {
    unawaited(_appearanceChanges?.cancel());
    unawaited(_otaNetworkSubscription?.cancel());
    InternetReachabilityMonitor.instance.setForeground(false);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    AppState.updateLifecycle(state);
    InternetReachabilityMonitor.instance.setForeground(
      state == AppLifecycleState.resumed,
    );
    if (_servicesReady && state == AppLifecycleState.resumed) {
      unawaited(OtaUpdate.checkOncePerDay());
      unawaited(DiaryService.instance.catchUp());
      unawaited(CognitionReviewService.instance.runDue());
      unawaited(McpConnectionService.instance.connectAuto());
    }
  }

  // 跟随系统日夜变化：手动覆盖后系统变化也触发重取色(不影响手动模式)
  StreamSubscription<void>? _appearanceChanges;
  int _appearanceRequest = 0;

  Future<void> _loadPluginAppearance() async {
    final request = ++_appearanceRequest;
    try {
      final pack = await PluginSystem.instance.interfaceThemePackage();
      if (!mounted || request != _appearanceRequest) return;
      tideTheme.setPluginAppearance(
        pack == null ? null : PluginInterfaceTheme.fromManifest(pack.manifest),
        pack?.directory.path,
        pack?.manifest['_installedPackage']?.toString(),
      );
    } catch (error) {
      debugPrint('[appearance] $error');
    }
  }

  @override
  void didChangePlatformBrightness() {
    tideTheme.applySystemBrightness();
  }

  @override
  Widget build(BuildContext context) {
    return SkyTideThemeProvider(
      theme: tideTheme,
      child: ListenableBuilder(
        listenable: tideTheme,
        builder: (context, _) => MaterialApp(
          scrollBehavior: TideScrollBehavior(
            wallpaperGlass: tideTheme.useLiquidGlass,
          ),
          navigatorKey: appNavigatorKey,
          navigatorObservers: [AppState.chatRouteObserver],
          title: 'SkyTide',
          debugShowCheckedModeBanner: false,
          themeMode: tideTheme.mode,
          theme: ThemeData(
            switchTheme: tideTheme.usesMessagingLayout
                ? SwitchThemeData(
                    thumbColor: const WidgetStatePropertyAll(Colors.white),
                    trackColor: WidgetStateProperty.resolveWith(
                      (states) => states.contains(WidgetState.selected)
                          ? tideTheme.primary
                          : (tideTheme.isDark
                                ? const Color(0xFF393939)
                                : const Color(0xFFE5E5E5)),
                    ),
                    trackOutlineColor: const WidgetStatePropertyAll(
                      Colors.transparent,
                    ),
                    thumbIcon: const WidgetStatePropertyAll(
                      Icon(Icons.circle, color: Colors.white, size: 28),
                    ),
                  )
                : null,
            fontFamily: 'TideFont',
            brightness: Brightness.light,
            pageTransitionsTheme: tidePageTransitionsTheme,
            colorScheme: ColorScheme.light(
              primary: tideTheme.primary,
              secondary: tideTheme.primaryLight,
              surface: tideTheme.surface,
              onSurface: tideTheme.textStrong,
              surfaceContainerHighest: tideTheme.surfaceVariant,
              onSurfaceVariant: tideTheme.textWeak,
            ),
            scaffoldBackgroundColor: Colors.transparent,
            appBarTheme: AppBarTheme(
              backgroundColor: tideTheme.isWechat
                  ? tideTheme.wechatBar
                  : Colors.transparent,
              foregroundColor: tideTheme.textStrong,
              surfaceTintColor: Colors.transparent,
              elevation: 0,
              scrolledUnderElevation: 0,
            ),
            useMaterial3: true,
          ).withTideButtons(),
          darkTheme: ThemeData(
            switchTheme: tideTheme.usesMessagingLayout
                ? SwitchThemeData(
                    thumbColor: const WidgetStatePropertyAll(Colors.white),
                    trackColor: WidgetStateProperty.resolveWith(
                      (states) => states.contains(WidgetState.selected)
                          ? tideTheme.primary
                          : (tideTheme.isDark
                                ? const Color(0xFF393939)
                                : const Color(0xFFE5E5E5)),
                    ),
                    trackOutlineColor: const WidgetStatePropertyAll(
                      Colors.transparent,
                    ),
                    thumbIcon: const WidgetStatePropertyAll(
                      Icon(Icons.circle, color: Colors.white, size: 28),
                    ),
                  )
                : null,
            fontFamily: 'TideFont',
            brightness: Brightness.dark,
            pageTransitionsTheme: tidePageTransitionsTheme,
            scaffoldBackgroundColor: Colors.transparent,
            colorScheme: ColorScheme.dark(
              primary: tideTheme.primary,
              surface: tideTheme.surface,
              onSurface: tideTheme.textStrong,
              surfaceContainerHighest: tideTheme.surfaceVariant,
              onSurfaceVariant: tideTheme.textWeak,
            ),
            inputDecorationTheme: InputDecorationTheme(
              filled: true,
              fillColor: tideTheme.surfaceVariant,
              labelStyle: TextStyle(color: tideTheme.textStrong),
              hintStyle: TextStyle(color: tideTheme.textWeak),
              prefixIconColor: tideTheme.iconMuted,
              suffixIconColor: tideTheme.iconMuted,
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide.none,
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide.none,
              ),
            ),
            appBarTheme: AppBarTheme(
              backgroundColor: tideTheme.isWechat
                  ? tideTheme.wechatBar
                  : Colors.transparent,
              surfaceTintColor: Colors.transparent,
              foregroundColor: tideTheme.textStrong,
              elevation: 0,
              scrolledUnderElevation: 0,
            ),
            dialogTheme: DialogThemeData(
              backgroundColor: tideTheme.surface,
              titleTextStyle: TextStyle(
                color: tideTheme.textStrong,
                fontSize: 20,
                fontWeight: FontWeight.w600,
                fontFamily: 'TideFont',
              ),
              contentTextStyle: TextStyle(
                color: tideTheme.textStrong,
                fontFamily: 'TideFont',
              ),
            ),
            useMaterial3: true,
          ).withTideButtons(),
          builder: (context, child) {
            final material = Theme.of(context);
            final routeChild = TideEdgeBackGesture(
              child: Overlay(
                key: globalNoticeOverlayKey,
                initialEntries: [
                  OverlayEntry(
                    builder: (context) => child ?? const SizedBox.shrink(),
                  ),
                ],
              ),
            );
            return FlowGlassBg(
              child: Theme(
                data: tideTheme.hasGlobalBackground
                    ? material.copyWith(
                        inputDecorationTheme: material.inputDecorationTheme
                            .copyWith(
                              hintStyle:
                                  (material.inputDecorationTheme.hintStyle ??
                                          const TextStyle())
                                      .copyWith(color: tideTheme.textWeak),
                            ),
                      )
                    : material,
                child: routeChild,
              ),
            );
          },
          home: FirstLaunchFlow(onReady: _activateServices),
        ),
      ),
    );
  }
}

class JellyDock extends StatefulWidget {
  final int currentIndex;
  final ValueChanged<int> onTap;
  final int unreadCount;

  const JellyDock({
    super.key,
    required this.currentIndex,
    required this.onTap,
    this.unreadCount = 0,
  });

  @override
  State<JellyDock> createState() => _JellyDockState();
}

class _JellyDockState extends State<JellyDock> with TickerProviderStateMixin {
  static const double _baseW = 62;
  // Leave a brief window for a quick tap, not Flutter's standard 500 ms hold.
  static const _liftDelay = Duration(milliseconds: 100);
  static const _icons = <IconData>[
    Icons.chat_bubble_rounded,
    Icons.space_dashboard_rounded,
    Icons.explore_rounded,
    Icons.person_rounded,
  ];

  final _trackKey = GlobalKey();
  final _dragSlot = ValueNotifier<double?>(null);
  late final AnimationController _controller;
  late final AnimationController _dragBounce;
  late final Listenable _motion = Listenable.merge([
    _controller,
    _dragSlot,
    _dragBounce,
  ]);
  late double _fromSlot, _toSlot;
  double _fromLift = 0, _toLift = 0;
  double _dragImpulse = 0;
  int? _dragOrigin;

  double get _dragDeformation {
    final t = _dragBounce.value;
    return _dragImpulse * cos(2.5 * pi * t) * pow(1 - t, 2);
  }

  double get _slot {
    final progress = Curves.easeOutBack.transform(_controller.value);
    final tracked = _dragSlot.value;
    if (tracked != null) {
      return tracked + (_fromSlot - _toSlot) * (1 - progress).clamp(0, 1);
    }
    return lerpDouble(_fromSlot, _toSlot, progress)!;
  }

  double get _lift => lerpDouble(
    _fromLift,
    _toLift,
    Curves.easeOutBack.transform(_controller.value),
  )!;

  double _slotAt(Offset globalPosition) {
    final track = _trackKey.currentContext!.findRenderObject()! as RenderBox;
    final slotWidth = track.size.width / _icons.length;
    if (slotWidth <= 0) return widget.currentIndex.toDouble();
    final x = track.globalToLocal(globalPosition).dx;
    final logicalX = Directionality.of(context) == TextDirection.rtl
        ? track.size.width - x
        : x;
    return (logicalX / slotWidth - .5).clamp(0, _icons.length - 1.0);
  }

  void _animateTo(double slot, {required double lift, required int ms}) {
    _fromSlot = _slot;
    _fromLift = _lift;
    _toSlot = slot;
    _toLift = lift;
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller
        ..stop()
        ..value = 1;
    } else {
      _controller
        ..duration = Duration(milliseconds: ms)
        ..forward(from: 0);
    }
  }

  void _startDrag(int index, LongPressStartDetails details) {
    if (_dragOrigin != null) return;
    _dragOrigin = index;
    final slot = _slotAt(details.globalPosition);
    _animateTo(slot, lift: 1, ms: 105);
    _dragSlot.value = slot;
    TideHaptics.longPress();
  }

  void _moveDrag(int index, LongPressMoveUpdateDetails details) {
    if (_dragOrigin != index) return;
    final next = _slotAt(details.globalPosition);
    final delta = (next - _dragSlot.value!).abs();
    if (delta > .002 && !MediaQuery.disableAnimationsOf(context)) {
      // Keep the center attached to the finger; the shape stretches and
      // springs back around it, rather than making the whole control lag.
      _dragImpulse = (_dragDeformation + delta * .85).clamp(.08, 1.0);
      _dragBounce.forward(from: 0);
    }
    _dragSlot.value = next;
  }

  void _finishDrag(int index, {Offset? releasePosition}) {
    if (_dragOrigin != index) return;
    final target = releasePosition == null
        ? widget.currentIndex
        : _slotAt(releasePosition).round();
    _dragOrigin = null;
    // Sample the live position before clearing it to avoid a jump on release.
    _animateTo(target.toDouble(), lift: 0, ms: 365);
    _dragSlot.value = null;
    if (target != widget.currentIndex) {
      TideHaptics.selection();
      widget.onTap(target);
    }
  }

  @override
  void initState() {
    super.initState();
    _fromSlot = _toSlot = widget.currentIndex.toDouble();
    _controller = AnimationController(vsync: this, value: 1);
    _dragBounce = AnimationController(
      vsync: this,
      value: 1,
      duration: const Duration(milliseconds: 290),
    );
  }

  @override
  void didUpdateWidget(JellyDock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentIndex == widget.currentIndex || _dragOrigin != null) {
      return;
    }
    // A drag release is already settling toward this selection.
    if (_toSlot != widget.currentIndex || _toLift != 0) {
      _animateTo(widget.currentIndex.toDouble(), lift: 0, ms: 320);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _dragBounce.dispose();
    _dragSlot.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = TideTheme.of(context);
    final isDark = theme.isDark;
    final useDockGlass = theme.useDockLiquidGlass;
    final dock = Container(
      height: 56,
      clipBehavior: Clip.none,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
      decoration: BoxDecoration(
        color: useDockGlass
            ? Colors.transparent
            : (isDark
                  ? const Color(0xB9172A31)
                  : Colors.white.withValues(alpha: 0.35)),
        borderRadius: BorderRadius.circular(28),
        border: useDockGlass
            ? null
            : Border.all(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.16)
                    : Colors.white.withValues(alpha: 0.25),
                width: 0.5,
              ),
        boxShadow: useDockGlass
            ? null
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.06),
                  blurRadius: 20,
                  offset: const Offset(0, 4),
                ),
              ],
      ),
      child: LayoutBuilder(
        builder: (ctx, cs) {
          final totalW = cs.maxWidth;
          final slotW = totalW / _icons.length;
          return AnimatedBuilder(
            animation: _motion,
            builder: (context, _) {
              final lift = _lift;
              final usePillGlass = useDockGlass && _dragOrigin != null;
              final travel =
                  _dragOrigin == null &&
                      _fromLift == 0 &&
                      _controller.isAnimating
                  ? sin(pi * _controller.value)
                  : 0.0;
              final deformation = _dragDeformation;
              final width =
                  min(slotW, _baseW + 4 * lift + 7 * travel) *
                  (1 + .09 * lift + .05 * travel + .19 * deformation);
              final height =
                  40 * (1 + .15 * lift + .08 * travel - .12 * deformation);
              final radius = height / 2;
              final slot = _slot.clamp(-.12, _icons.length - 1 + .12);
              final pill = Container(
                key: const ValueKey('jelly-dock-capsule'),
                width: width,
                height: height,
                foregroundDecoration: usePillGlass
                    ? BoxDecoration(
                        borderRadius: BorderRadius.circular(radius),
                        // On a bright, nearly flat backdrop there is very
                        // little to refract. Define only the rim, not the fill.
                        border: Border.all(
                          color: isDark
                              ? const Color(0x3DE6F1FF)
                              : const Color(0x44516C83),
                          width: .8,
                        ),
                      )
                    : null,
                decoration: usePillGlass
                    ? null
                    : BoxDecoration(
                        color: theme.primary.withValues(
                          alpha: isDark ? 0.28 : 0.18,
                        ),
                        borderRadius: BorderRadius.circular(radius),
                        boxShadow: isDark
                            ? [
                                BoxShadow(
                                  color: theme.primary.withValues(alpha: 0.20),
                                  blurRadius: 10,
                                  offset: const Offset(0, -2),
                                ),
                              ]
                            : null,
                      ),
              );
              final selectedPill = usePillGlass
                  ? TideLiquidGlass(
                      radius: radius,
                      enabled: true,
                      preset: TideGlassPreset.dockLens,
                      child: pill,
                    )
                  : pill;
              final indicator = PositionedDirectional(
                key: const ValueKey('jelly-dock-indicator'),
                start: slot * slotW + (slotW - width) / 2,
                width: width,
                top: 0,
                bottom: 0,
                child: IgnorePointer(
                  child: GlassMotionRepaint(
                    motion: _motion,
                    child: OverflowBox(
                      minHeight: 0,
                      maxHeight: double.infinity,
                      child: selectedPill,
                    ),
                  ),
                ),
              );
              return Stack(
                key: _trackKey,
                clipBehavior: Clip.none,
                children: [
                  if (!usePillGlass) indicator,
                  Row(
                    key: const ValueKey('jelly-dock-buttons'),
                    children: List.generate(_icons.length, (i) {
                      final act = widget.currentIndex == i;
                      return Expanded(
                        child: Listener(
                          onPointerCancel: (_) => _finishDrag(i),
                          child: TidePressTarget(
                            key: ValueKey('jelly-dock-tab-$i'),
                            scaleAmount: .05,
                            repaintGlass: true,
                            child: RawGestureDetector(
                              behavior: HitTestBehavior.opaque,
                              gestures: {
                                TapGestureRecognizer:
                                    GestureRecognizerFactoryWithHandlers<
                                      TapGestureRecognizer
                                    >(TapGestureRecognizer.new, (tap) {
                                      tap.onTap = () {
                                        if (_dragOrigin != null) return;
                                        TideHaptics.tap();
                                        widget.onTap(i);
                                      };
                                    }),
                                LongPressGestureRecognizer:
                                    GestureRecognizerFactoryWithHandlers<
                                      LongPressGestureRecognizer
                                    >(
                                      () => LongPressGestureRecognizer(
                                        duration: _liftDelay,
                                      ),
                                      (press) {
                                        press.onLongPressStart = (details) =>
                                            _startDrag(i, details);
                                        press.onLongPressMoveUpdate =
                                            (details) => _moveDrag(i, details);
                                        press.onLongPressEnd = (details) =>
                                            _finishDrag(
                                              i,
                                              releasePosition:
                                                  details.globalPosition,
                                            );
                                      },
                                    ),
                              },
                              child: Center(
                                child: Stack(
                                  clipBehavior: Clip.none,
                                  children: [
                                    Icon(
                                      _icons[i],
                                      color: act
                                          ? theme.primary
                                          : const Color(0xFFAEAEB2),
                                      size: 22,
                                    ),
                                    if (i == 0 && widget.unreadCount > 0)
                                      Positioned(
                                        right: -5,
                                        top: -5,
                                        child: Container(
                                          width: 9,
                                          height: 9,
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFFF3B30),
                                            shape: BoxShape.circle,
                                            border: Border.all(
                                              color: theme.surface,
                                              width: 1.5,
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    }),
                  ),
                  // Backdrop shaders can only refract pixels already painted.
                  // During a drag, put the lens above the icons without
                  // letting it intercept their gestures.
                  if (usePillGlass) indicator,
                ],
              );
            },
          );
        },
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(40, 12, 40, 0),
      child: TideLiquidGlass.dock(
        radius: 28,
        clipExpansion: const EdgeInsets.fromLTRB(12, 16, 12, 18),
        child: dock,
      ),
    );
  }
}

class TideMainScaffold extends StatefulWidget {
  const TideMainScaffold({super.key});
  @override
  State<TideMainScaffold> createState() => _TideMainScaffoldState();
}

class _TideMainScaffoldState extends State<TideMainScaffold>
    with WidgetsBindingObserver, TickerProviderStateMixin {
  final _activeTab = ValueNotifier<int>(0);
  int get _idx => _activeTab.value;
  int _unreadCount = 0;
  StreamSubscription<ChatEvent>? _chatEvents;

  final PageController _pageCtrl = PageController();
  final GlobalKey<SquarePageState> _squareKey = GlobalKey<SquarePageState>();
  final GlobalKey<ChatListPageState> _chatListKey =
      GlobalKey<ChatListPageState>();
  late final ChatSidebarController _sidebar;
  late final List<Widget?> _pages;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _sidebar = ChatSidebarController()..attach(this);
    _pages = [
      ChatListPage(key: _chatListKey, sidebar: _sidebar),
      null,
      null,
      null,
    ];
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Keep automatic feed catch-up without laying out the hidden feed on the
      // same frame as the chat list.
      if (_pages[2] == null) {
        setState(() => _pages[2] = SquarePage(key: _squareKey));
      }
      _refreshUnread();
      _maybePromptNotificationPermission();
    });
    _chatEvents = ChatEventBus.instance.events.listen((event) {
      if (event.botId != null) _refreshUnread();
    });
  }

  late final _unreadRefresh = CoalescedRefresh(_loadUnread);

  Future<void> _refreshUnread() => _unreadRefresh.request();

  Future<void> _loadUnread() async {
    if (!mounted) return;
    final count = await DBManager().unreadBotCount();
    if (mounted && count != _unreadCount) setState(() => _unreadCount = count);
  }

  Future<void> _maybePromptNotificationPermission() async {
    final db = DBManager();
    if (await db.getKV('notification_permission_prompt_disabled') == 'true') {
      return;
    }
    if (await Permission.notification.status == PermissionStatus.granted ||
        !mounted)
      return;
    var neverAsk = false;
    final authorize = await TideDialogs.show<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => TideAlertDialog(
          backgroundColor: Colors.transparent,
          contentPadding: EdgeInsets.zero,
          content: TideDialogs.glassContent(
            context: context,
            children: [
              const Text(
                '开启消息通知',
                textAlign: TextAlign.start,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  fontFamily: 'TideFont',
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '用于后台主动消息、定时任务和下载状态提醒。',
                textAlign: TextAlign.start,
                style: TextStyle(
                  color: TideTheme.of(context).textWeak,
                  height: 1.45,
                  fontFamily: 'TideFont',
                ),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text(
                  '不再提示',
                  style: TextStyle(fontFamily: 'TideFont'),
                ),
                value: neverAsk,
                onChanged: (value) =>
                    setDialogState(() => neverAsk = value ?? false),
              ),
              Row(
                children: [
                  Expanded(
                    child: TideDialogs.glassButton(
                      '取消',
                      color: TideTheme.of(context).buttonSecondary,
                      textColor: TideTheme.of(context).textStrong,
                      onTap: () => Navigator.pop(dialogContext, false),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TideDialogs.glassButton(
                      '去授权',
                      onTap: () => Navigator.pop(dialogContext, true),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (neverAsk) {
      await db.setKV('notification_permission_prompt_disabled', 'true');
    }
    if (authorize == true) await Permission.notification.request();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshUnread();
  }

  void _onDockTap(int i) {
    if (_idx != i) {
      setState(() {
        if (i == 1 || _idx == 1) _pages[1] = SpacePage(isActive: i == 1);
        if (i == 3) _pages[i] ??= const ProfilePage();
        _activeTab.value = i;
      });
      if (i == 0) {
        _chatListKey.currentState?.load();
        Future<void>.delayed(const Duration(milliseconds: 350), _refreshUnread);
      }
      if (_pageCtrl.hasClients)
        _pageCtrl.animateToPage(
          i,
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOutCubic,
        );
    } else if (_idx == 2 && i == 2) {
      _squareKey.currentState?.toggleGames();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _chatEvents?.cancel();
    _activeTab.dispose();
    _pageCtrl.dispose();
    _sidebar.dispose();
    flowProvider.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottomPadding = MediaQuery.of(context).padding.bottom;
    final theme = TideTheme.of(context);
    return Scaffold(
      backgroundColor: Colors.transparent,
      extendBody: !theme.isWechat,
      bottomNavigationBar: theme.isWechat
          ? WechatNavigationBar(
              index: _idx,
              unread: _unreadCount,
              onTap: _onDockTap,
            )
          : null,
      body: Stack(
        children: [
          // IndexedStack retains hidden tabs. Invalidate any retained glass
          // matte when the tab starts painting again, before that first paint.
          GlassMotionRepaint(
            motion: _activeTab,
            child: IndexedStack(
              index: _idx,
              children: [
                for (final page in _pages) page ?? const SizedBox.shrink(),
              ],
            ),
          ),
          if (!theme.usesMessagingLayout)
            Positioned(
              left: 0,
              right: 0,
              bottom: bottomPadding + 24,
              child: JellyDock(
                currentIndex: _idx,
                unreadCount: _unreadCount,
                onTap: _onDockTap,
              ),
            ),
          if (theme.isTelegram)
            Positioned(
              left: 24,
              right: 24,
              bottom: bottomPadding + 8,
              child: TelegramNavigationBar(
                index: _idx,
                unread: _unreadCount,
                onTap: _onDockTap,
              ),
            ),
          if (theme.isQq)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: QqNavigationBar(
                index: _idx,
                unread: _unreadCount,
                onTap: _onDockTap,
              ),
            ),
          // 聊天列表创建机器人悬浮球
          if (_idx == 0 && (!theme.usesMessagingLayout || theme.isTelegram))
            Positioned(
              right: 20,
              bottom: bottomPadding + 76,
              child: BouncyTap(
                onTap: () async {
                  final r = await Navigator.push(
                    context,
                    PageRouteBuilder(
                      pageBuilder: (c, a, s) => const CreateBotPage(),
                      transitionsBuilder: (c, a, s, child) => SlideTransition(
                        position:
                            Tween<Offset>(
                              begin: const Offset(0, 0.3),
                              end: Offset.zero,
                            ).animate(
                              CurvedAnimation(
                                parent: a,
                                curve: Curves.easeOutCubic,
                              ),
                            ),
                        child: FadeTransition(opacity: a, child: child),
                      ),
                    ),
                  );
                  if (r == true) _chatListKey.currentState?.load();
                },
                child: Container(
                  width: theme.isTelegram ? 56 : 48,
                  height: theme.isTelegram ? 56 : 48,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: theme.isTelegram ? telegramGreen : null,
                    gradient: theme.isTelegram
                        ? null
                        : LinearGradient(
                            colors: [theme.primary, theme.primaryLight],
                          ),
                    boxShadow: [
                      BoxShadow(
                        color: theme.primary.withValues(alpha: 0.35),
                        blurRadius: 14,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Icon(
                    theme.isTelegram ? Icons.edit_rounded : Icons.add_rounded,
                    color: Colors.white,
                    size: 26,
                  ),
                ),
              ),
            ),
          // 广场发布悬浮球
          if (_idx == 2 && !theme.isQq)
            Positioned(
              right: 20,
              bottom: bottomPadding + 76,
              child: BouncyTap(
                onTap: () => _squareKey.currentState?.publishFeed(),
                child: Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      colors: [theme.primary, theme.primaryLight],
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: theme.primary.withValues(alpha: 0.35),
                        blurRadius: 14,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.add_rounded,
                    color: Colors.white,
                    size: 26,
                  ),
                ),
              ),
            ),
          ListenableBuilder(
            listenable: _sidebar,
            builder: (context, _) {
              final bot = _sidebar.bot;
              final progress = _sidebar.progress;
              if (!_sidebar.isOpen || progress == null) {
                return const SizedBox.shrink();
              }
              return Positioned.fill(
                child: ChatSidebar(
                  bot: bot,
                  progress: progress,
                  onClose: () => unawaited(_sidebar.close()),
                  onDragUpdate: (details) => _sidebar.updateDrag(
                    details.delta.dx,
                    MediaQuery.sizeOf(context).width * .86,
                  ),
                  onDragEnd: (details) =>
                      _sidebar.endDrag(details.velocity.pixelsPerSecond.dx),
                  onOpenManager: (kind) async {
                    await _sidebar.close();
                    if (!mounted) return;
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => kind == 'theme'
                            ? const InterfaceThemePage()
                            : kind == 'plugin'
                            ? const PluginManagerPage()
                            : ToolManagerPage(
                                kind: kind == 'skill'
                                    ? ToolManagerKind.skill
                                    : ToolManagerKind.mcp,
                              ),
                      ),
                    );
                  },
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

// Native services resolve this named entrypoint without executing application main.
@pragma('vm:entry-point')
Future<void> tidePluginProcessMain() => plugin_process.pluginProcessMain();

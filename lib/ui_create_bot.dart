import 'bot_avatar_crop_page.dart';
import 'android_selection_menu.dart';
import 'dart:io';
import 'dart:ui';
import 'package:flutter/material.dart';

import 'tide_button_feedback.dart';
import 'package:image_picker/image_picker.dart';
import 'package:heif_converter/heif_converter.dart';
import 'package:permission_handler/permission_handler.dart';
import 'db.dart';
import 'ui_components.dart';
import 'global_notice.dart';
import 'theme.dart';
import 'tide_glass_island.dart';

class CreateBotPage extends StatefulWidget {
  final Map<String, dynamic>? editBot;
  const CreateBotPage({super.key, this.editBot});
  @override
  State<CreateBotPage> createState() => _CreateBotPageState();
}

class _CreateBotPageState extends State<CreateBotPage> {
  final _nameC = TextEditingController();
  final _promptC = TextEditingController();
  final _styleC = TextEditingController();
  String _avatar = '';
  bool get _isEdit => widget.editBot != null;

  @override
  void initState() {
    super.initState();
    if (_isEdit) {
      _nameC.text = widget.editBot!['name'] ?? '';
      _promptC.text = widget.editBot!['desc'] ?? '';
      _styleC.text = widget.editBot!['prompt'] ?? '';
      _avatar = widget.editBot!['avatar'] ?? '';
    }
  }

  @override
  void dispose() {
    _nameC.dispose();
    _promptC.dispose();
    _styleC.dispose();
    super.dispose();
  }

  void _save() async {
    final name = _nameC.text.trim();
    if (name.isEmpty) {
      GlobalNotice.show('名字不能为空', color: const Color(0xFFE74C3C));
      return;
    }
    final basePrompt = _styleC.text.trim();
    final Map<String, dynamic> data = {
      'name': name,
      'desc': _promptC.text.trim(),
      'prompt': basePrompt,
      'avatar': _avatar,
    };
    try {
      if (_isEdit) {
        data['id'] = widget.editBot!['id'];
        await DBManager().updateBot(data['id'] as String, data);
      } else {
        data['id'] = 'bot_${DateTime.now().millisecondsSinceEpoch}';
        data['created_at'] = DateTime.now().millisecondsSinceEpoch;
        final providers = await DBManager().queryChatProviders();
        if (providers.isNotEmpty) {
          data['chat_model'] = providers.first['id']?.toString() ?? '';
        }
        await DBManager().insertBot(data);
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        GlobalNotice.show('保存失败: $e', color: const Color(0xFFE74C3C));
      }
    }
  }

  void _pickAvatar() async {
    try {
      // 主动请求相册权限（弹系统授权框）
      bool granted = true;
      try {
        granted = await Permission.photos.isGranted ||
            (await Permission.photos.request()).isGranted;
      } catch (_) {
        try {
          granted = (await Permission.storage.request()).isGranted;
        } catch (_) {}
      }
      if (!granted) {
        if (mounted) {
          GlobalNotice.show('需要相册权限才能选择头像', color: const Color(0xFFE74C3C));
        }
        return;
      }
      final picker = ImagePicker();
      final img =
          await picker.pickImage(source: ImageSource.gallery, maxWidth: 512);
      if (img != null) {
        String path = img.path;
        if (path.toLowerCase().endsWith('.heic') ||
            path.toLowerCase().endsWith('.heif')) {
          try {
            final converted = await HeifConverter.convert(path);
            if (converted != null) path = converted;
          } catch (_) {}
        }
        if (!mounted) return;
        final dest = await selectBotAvatarCrop(context, path);
        if (mounted && dest != null) setState(() => _avatar = dest);
      }
    } catch (_) {}
  }

  Widget _field(TextEditingController ctrl, String hint, {int maxLines = 1}) {
    final theme = TideTheme.of(context);
    return ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 6, sigmaY: 6),
            child: Container(
                decoration: BoxDecoration(
                    color: theme.surface
                        .withValues(
                          alpha: theme.hasGlobalBackground
                              ? 0.92
                              : (theme.isDark ? 0.88 : 0.72),
                        ),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: theme.border, width: 0.5)),
                child: TextField(
                    contextMenuBuilder: androidTextContextMenu,
                    controller: ctrl,
                    maxLines: maxLines,
                    style: TextStyle(
                        fontSize: 15,
                        fontFamily: 'TideFont',
                        color: theme.textStrong),
                    decoration: InputDecoration(
                        hintText: hint,
                        hintStyle: TextStyle(
                            color: theme.hasGlobalBackground
                                ? (ThemeData.estimateBrightnessForColor(
                                            theme.surface) ==
                                        Brightness.dark
                                    ? const Color(0xFFE0E5EF)
                                    : const Color(0xFF39445A))
                                : theme.textFaint,
                            fontSize: 14,
                            fontFamily: 'TideFont'),
                        contentPadding: const EdgeInsets.all(16),
                        border: InputBorder.none)))));
  }

  @override
  Widget build(BuildContext context) {
    final theme = TideTheme.of(context);
    final floatingAppBar = theme.usesMessagingLayout
        ? null
        : TideGlassIslandHeader(
            title: _isEdit ? '编辑机器人' : '创建机器人',
            onBack: () => Navigator.pop(context),
          );
    return TideBackground(
      child: TideIslandScaffold(
        header: floatingAppBar ?? AppBar(
            title: Text(_isEdit ? '编辑机器人' : '创建机器人',
                style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontFamily: 'TideFont',
                    fontSize: 18,
                    color: theme.textStrong)),
            centerTitle: true,
            leading: TideTapGesture(
                onTap: () => Navigator.pop(context),
                child: Icon(Icons.arrow_back_ios_rounded,
                    size: 20, color: theme.textStrong))),
        body: (topInset) => SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(24, topInset + 24, 24, 24),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _label('名字'),
              const SizedBox(height: 6),
              _field(_nameC, '给机器人取个名字'),
              const SizedBox(height: 20),
              _label('人格设定'),
              const SizedBox(height: 6),
              _field(_promptC, '简要描述机器人的性格和背景', maxLines: 3),
              const SizedBox(height: 20),
              _label('说话方式'),
              const SizedBox(height: 6),
              _field(_styleC, '详细描述说话风格、用词习惯等', maxLines: 4),
              const SizedBox(height: 20),
              _label('头像（可选）'),
              const SizedBox(height: 6),
              TideTapGesture(
                  onTap: _pickAvatar,
                  child: Container(
                      width: 72,
                      height: 72,
                      decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(36),
                          color: theme.surfaceVariant,
                          border: Border.all(color: theme.border)),
                      child: _avatar.isNotEmpty
                          ? ClipRRect(
                              borderRadius: BorderRadius.circular(36),
                              child:
                                  Image.file(File(_avatar), fit: BoxFit.cover))
                          : Center(
                              child: Icon(Icons.add_a_photo_rounded,
                                  color: theme.iconMuted, size: 26)))),
              const SizedBox(height: 28),
              BouncyTap(
                  onTap: _save,
                  child: SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: Container(
                          decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(24),
                              gradient: LinearGradient(colors: [
                                TideTheme.of(context).primary,
                                TideTheme.of(context).primaryLight
                              ]),
                              boxShadow: [
                                BoxShadow(
                                    color: TideTheme.of(context)
                                        .primary
                                        .withValues(alpha: 0.3),
                                    blurRadius: 14,
                                    offset: const Offset(0, 5))
                              ]),
                          child: Center(
                              child: Text(_isEdit ? '保存修改' : '创建',
                                  style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 16,
                                      fontWeight: FontWeight.w700,
                                      fontFamily: 'TideFont')))))),
            ])),
      ),
    );
  }

  Widget _label(String t) => Text(t,
      style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: TideTheme.of(context).onBackgroundWeak,
          fontFamily: 'TideFont'));
}

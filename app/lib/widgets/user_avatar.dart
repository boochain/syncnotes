import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../l10n/strings.dart';
import '../platform/file_pick.dart';
import '../sync/controller.dart';
import '../theme/app_icons.dart';
import '../theme/colors.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import 'overlay_card.dart';
import 'ui.dart';

/// Refined avatar background color presets (hex without `#`).
const avatarColorPresets = <({String hex, String zh, String en})>[
  (hex: '0A84FF', zh: '晴海蓝（默认）', en: 'Ocean Blue (Default)'),
  (hex: '5E5CE6', zh: '靛紫', en: 'Indigo'),
  (hex: '2E9E66', zh: '松石绿', en: 'Emerald'),
  (hex: 'D9822B', zh: '琥珀橙', en: 'Amber'),
  (hex: 'D94862', zh: '珊瑚红', en: 'Coral'),
  (hex: '4E5666', zh: '石墨灰', en: 'Graphite'),
];

Color? parseAvatarHex(String? hex) {
  if (hex == null || hex.trim().isEmpty) return null;
  final clean = hex.trim().replaceFirst('#', '');
  if (clean.length != 6) return null;
  final v = int.tryParse(clean, radix: 16);
  return v == null ? null : Color(0xFF000000 | v);
}

/// Center-crops and downsamples arbitrary image bytes into a crisp 160×160 PNG
/// (`<= ~45 KB`) suitable for instant cross-device sync and Retina display.
Future<Uint8List> processAvatarImageBytes(Uint8List rawBytes) async {
  const target = 160;
  final codec = await ui.instantiateImageCodec(rawBytes);
  final frame = await codec.getNextFrame();
  final src = frame.image;
  try {
    final sw = src.width.toDouble();
    final sh = src.height.toDouble();
    if (sw <= 0 || sh <= 0) {
      throw StateError(tr('无效的图片尺寸', 'Invalid image dimensions'));
    }
    final side = sw < sh ? sw : sh;
    final srcRect = Rect.fromLTWH(
      (sw - side) / 2,
      (sh - side) / 2,
      side,
      side,
    );
    final dstRect = Rect.fromLTWH(0, 0, target.toDouble(), target.toDouble());
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, dstRect);
    final paint = Paint()..filterQuality = FilterQuality.high;
    canvas.drawImageRect(src, srcRect, dstRect, paint);
    final picture = recorder.endRecording();
    final outImg = await picture.toImage(target, target);
    try {
      final png = await outImg.toByteData(format: ui.ImageByteFormat.png);
      if (png == null) {
        throw StateError(tr('无法编码头像图片', 'Failed to encode avatar image'));
      }
      return png.buffer.asUint8List();
    } finally {
      outImg.dispose();
      picture.dispose();
    }
  } finally {
    src.dispose();
    codec.dispose();
  }
}

/// Renders the user's custom avatar photo, custom color + initial, or default
/// accent initial, with optional live sync status dot and edit badge.
class UserAvatar extends StatelessWidget {
  const UserAvatar({
    super.key,
    required this.username,
    this.avatarBytes,
    this.avatarColorHex,
    this.size = 32,
    this.statusColor,
    this.statusRingColor,
    this.showEditBadge = false,
    this.showTooltip = true,
    this.onTap,
  });

  final String? username;
  final Uint8List? avatarBytes;
  final String? avatarColorHex;
  final double size;
  final Color? statusColor;
  final Color? statusRingColor;
  final bool showEditBadge;
  final bool showTooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final name = (username == null || username!.trim().isEmpty || username == '—')
        ? 'S'
        : username!.trim();
    final initial = name.characters.first.toUpperCase();
    final bg = parseAvatarHex(avatarColorHex) ?? colors.accentFill;
    final hasImage = avatarBytes != null && avatarBytes!.isNotEmpty;

    Widget circle = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: bg,
        shape: BoxShape.circle,
        boxShadow: colors.isDark
            ? null
            : [
                BoxShadow(
                  color: bg.withValues(alpha: 0.22),
                  blurRadius: size * 0.2,
                  offset: const Offset(0, 2),
                ),
              ],
      ),
      clipBehavior: Clip.antiAlias,
      child: hasImage
          ? Image.memory(
              avatarBytes!,
              width: size,
              height: size,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              errorBuilder: (context, error, stack) => _initialText(bg, initial),
            )
          : _initialText(bg, initial),
    );

    if (statusColor != null || showEditBadge) {
      circle = Stack(
        clipBehavior: Clip.none,
        children: [
          circle,
          if (statusColor != null)
            Positioned(
              right: -2,
              bottom: -2,
              child: StatusDot(
                color: statusColor!,
                size: size >= 44 ? 13 : 11,
                ring: statusRingColor ?? colors.sidebar,
              ),
            ),
          if (showEditBadge)
            Positioned(
              right: -2,
              bottom: -2,
              child: Container(
                width: 20,
                height: 20,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: colors.elevated,
                  shape: BoxShape.circle,
                  border: Border.all(color: colors.separator),
                ),
                child: Icon(AppIcons.camera, size: 12, color: colors.text2),
              ),
            ),
        ],
      );
    }

    if (onTap == null) return circle;
    final tappable = InkWell(
      onTap: onTap,
      customBorder: const CircleBorder(),
      child: circle,
    );
    if (!showTooltip) {
      return Semantics(
        button: true,
        label: context.t('设置头像', 'Customize avatar'),
        child: tappable,
      );
    }
    return Tooltip(
      message: context.t('设置头像', 'Customize avatar'),
      child: tappable,
    );
  }

  Widget _initialText(Color bg, String initial) {
    final fg = bg.computeLuminance() > 0.45 ? const Color(0xFF1A1C22) : Colors.white;
    return Text(
      initial,
      style: AppText.title.style.copyWith(
        color: fg,
        height: 1,
        fontSize: size * 0.44,
        fontWeight: FontWeight.w600,
      ),
    );
  }
}

/// Test hook for picking an avatar image file without native dialogs.
class AvatarPickHook {
  static Future<XFile?> Function()? debugPick;
}

Future<void> showAvatarPickerDialog(BuildContext context, SyncController sync) async {
  await showOverlayCard<void>(
    context: context,
    builder: (context) => OverlayCard(
      width: 380,
      child: _AvatarPickerSheet(sync: sync),
    ),
  );
}

class _AvatarPickerSheet extends StatefulWidget {
  const _AvatarPickerSheet({required this.sync});
  final SyncController sync;

  @override
  State<_AvatarPickerSheet> createState() => _AvatarPickerSheetState();
}

class _AvatarPickerSheetState extends State<_AvatarPickerSheet> {
  late Uint8List? _bytes = widget.sync.userAvatarBytes;
  late String? _colorHex = widget.sync.userAvatarColor;
  bool _busy = false;
  String? _error;

  Future<void> _pickPhoto() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final Uint8List raw;
      if (AvatarPickHook.debugPick != null) {
        final file = await AvatarPickHook.debugPick!();
        if (file == null) {
          if (mounted) setState(() => _busy = false);
          return;
        }
        raw = await file.readAsBytes();
      } else {
        final file = await pickSinglePlatformFile(
          acceptedTypeGroups: [
            XTypeGroup(
              label: tr('图片', 'Images'),
              extensions: const ['png', 'jpg', 'jpeg', 'webp', 'gif', 'bmp'],
              mimeTypes: const ['image/*'],
            ),
          ],
        );
        if (file == null) {
          if (mounted) setState(() => _busy = false);
          return;
        }
        try {
          final len = await file.length();
          if (len > 20 * 1024 * 1024) {
            if (mounted) {
              setState(() {
                _busy = false;
                _error = tr('图片不能超过 20 MB', 'Image must be under 20 MB');
              });
            }
            return;
          }
          raw = await file.readAsBytes();
        } finally {
          await file.cleanupTemporary();
        }
      }
      if (raw.length > 20 * 1024 * 1024) {
        if (mounted) {
          setState(() {
            _busy = false;
            _error = tr('图片不能超过 20 MB', 'Image must be under 20 MB');
          });
        }
        return;
      }
      final png = await processAvatarImageBytes(raw);
      if (mounted) {
        setState(() {
          _bytes = png;
          _busy = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = '${tr('处理头像失败', 'Failed to process image')}: $e';
        });
      }
    }
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.sync.setUserAvatar(
        pngBase64: _bytes == null || _bytes!.isEmpty ? null : base64Encode(_bytes!),
        colorHex: _colorHex,
      );
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() => _error = '${tr('保存头像失败', 'Failed to save avatar')}: $e');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final username = widget.sync.session?.username ?? 'SyncNotes';
    return Column(
      key: const Key('avatarPickerDialog'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          context.t('设置头像', 'Customize avatar'),
          style: AppText.title.style.copyWith(color: colors.text),
        ),
        const SizedBox(height: Space.xs),
        Text(
          context.t(
            '上传自定义头像图片，或挑选配色样式。头像会自动同步到所有已登录设备。',
            'Upload a custom profile photo or choose a tone. Syncs across all your devices.',
          ),
          style: AppText.caption.style.copyWith(color: colors.text2),
        ),
        const SizedBox(height: Space.l),
        Center(
          child: UserAvatar(
            username: username,
            avatarBytes: _bytes,
            avatarColorHex: _colorHex,
            size: 72,
          ),
        ),
        const SizedBox(height: Space.m),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            OutlinedButton.icon(
              key: const Key('avatarPickImage'),
              onPressed: _busy ? null : _pickPhoto,
              icon: Icon(AppIcons.image, size: 17),
              label: Text(context.t('上传图片', 'Upload photo')),
            ),
            if (_bytes != null && _bytes!.isNotEmpty) ...[
              const SizedBox(width: Space.s),
              TextButton(
                key: const Key('avatarClearImage'),
                onPressed: _busy ? null : () => setState(() => _bytes = null),
                child: Text(context.t('恢复字母头像', 'Use initial')),
              ),
            ],
          ],
        ),
        const SizedBox(height: Space.l),
        Text(
          context.t('字母底色', 'Initial background'),
          style: AppText.label.style.copyWith(color: colors.text3),
        ),
        const SizedBox(height: Space.s),
        Wrap(
          spacing: Space.s + 2,
          runSpacing: Space.s,
          children: [
            for (final p in avatarColorPresets)
              Builder(
                builder: (context) {
                  final c = parseAvatarHex(p.hex)!;
                  final active = (_colorHex ?? '0A84FF').toUpperCase() == p.hex;
                  return Tooltip(
                    message: context.isEn ? p.en : p.zh,
                    child: InkWell(
                      key: Key('avatarTone-${p.hex}'),
                      customBorder: const CircleBorder(),
                      onTap: () => setState(() {
                        _colorHex = p.hex;
                        // Switching tone makes it visible if the user wants an initial badge;
                        // keep uploaded photo only if they don't clear it, or switch cleanly:
                      }),
                      child: Container(
                        width: 32,
                        height: 32,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: c,
                          shape: BoxShape.circle,
                          border: active
                              ? Border.all(color: colors.text, width: 2.2)
                              : Border.all(color: Colors.black12),
                        ),
                        child: active
                            ? Icon(AppIcons.check, size: 16, color: Colors.white)
                            : null,
                      ),
                    ),
                  );
                },
              ),
          ],
        ),
        if (_error != null) ...[
          const SizedBox(height: Space.s),
          Text(_error!, style: AppText.caption.style.copyWith(color: colors.danger)),
        ],
        const SizedBox(height: Space.l),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            TextButton(
              onPressed: _busy ? null : () => Navigator.of(context).pop(),
              child: Text(context.t('取消', 'Cancel')),
            ),
            const SizedBox(width: Space.s),
            FilledButton(
              key: const Key('avatarSave'),
              onPressed: _busy ? null : _save,
              child: Text(context.t('保存头像', 'Save')),
            ),
          ],
        ),
      ],
    );
  }
}

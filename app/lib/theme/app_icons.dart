// ignore_for_file: constant_identifier_names

/// Platform-adaptive icon layer: Fluent 2 System Icons on desktop and web,
/// Material Icons on Android / iOS.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// True on desktop and web, where SyncNotes uses Microsoft Fluent System Icons.
/// Android and iOS keep native Material Icons.
bool get useFluentIcons =>
    kIsWeb ||
    defaultTargetPlatform == TargetPlatform.windows ||
    defaultTargetPlatform == TargetPlatform.linux ||
    defaultTargetPlatform == TargetPlatform.macOS;

IconData _pick(IconData fluent, IconData material) => useFluentIcons ? fluent : material;

abstract final class AppIcons {
  // Primary destinations
  static IconData inbox({bool filled = false}) => _pick(
    filled ? _FluentIcons.mail_inbox_20_filled : _FluentIcons.mail_inbox_20_regular,
    filled ? Icons.inbox_rounded : Icons.inbox_outlined,
  );
  static IconData tasks({bool filled = false}) => _pick(
    filled ? _FluentIcons.checkmark_circle_20_filled : _FluentIcons.checkmark_circle_20_regular,
    filled ? Icons.check_circle_rounded : Icons.check_circle_outline_rounded,
  );
  static IconData calendar({bool filled = false}) => _pick(
    filled ? _FluentIcons.calendar_ltr_20_filled : _FluentIcons.calendar_ltr_20_regular,
    filled ? Icons.calendar_month_rounded : Icons.calendar_month_outlined,
  );
  static IconData transfers({bool filled = false}) => _pick(
    filled ? _FluentIcons.arrow_swap_20_filled : _FluentIcons.arrow_swap_20_regular,
    filled ? Icons.swap_vert_circle_rounded : Icons.swap_vert_rounded,
  );
  static IconData trash({bool filled = false}) => _pick(
    filled ? _FluentIcons.delete_20_filled : _FluentIcons.delete_20_regular,
    filled ? Icons.delete_rounded : Icons.delete_outline_rounded,
  );
  static IconData settings({bool filled = false}) => _pick(
    filled ? _FluentIcons.settings_20_filled : _FluentIcons.settings_20_regular,
    filled ? Icons.settings_rounded : Icons.settings_outlined,
  );

  // Shell & chrome
  static IconData get back => _pick(_FluentIcons.arrow_left_20_regular, Icons.arrow_back_rounded);
  static IconData get menu => _pick(_FluentIcons.navigation_20_regular, Icons.menu_rounded);
  static IconData get search => _pick(_FluentIcons.search_20_regular, Icons.search_rounded);
  static IconData get add => _pick(_FluentIcons.add_20_regular, Icons.add_rounded);
  static IconData get close => _pick(_FluentIcons.dismiss_20_regular, Icons.close_rounded);
  static IconData get more => _pick(_FluentIcons.more_horizontal_20_regular, Icons.more_horiz_rounded);
  static IconData get chevronRight => _pick(_FluentIcons.chevron_right_20_regular, Icons.chevron_right_rounded);
  static IconData get chevronLeft => _pick(_FluentIcons.chevron_left_20_regular, Icons.chevron_left_rounded);
  static IconData get chevronDown => _pick(_FluentIcons.chevron_down_20_regular, Icons.expand_more_rounded);
  static IconData get chevronUp => _pick(_FluentIcons.chevron_up_20_regular, Icons.keyboard_arrow_up_rounded);
  static IconData get lightMode => _pick(_FluentIcons.weather_sunny_20_regular, Icons.light_mode_outlined);
  static IconData get darkMode => _pick(_FluentIcons.weather_moon_20_regular, Icons.dark_mode_outlined);
  static IconData get themeContrast => _pick(_FluentIcons.dark_theme_20_regular, Icons.contrast_rounded);
  static IconData get translate => _pick(_FluentIcons.translate_20_regular, Icons.translate_rounded);
  static IconData get textFont => _pick(_FluentIcons.text_font_20_regular, Icons.font_download_outlined);
  static IconData get server => _pick(_FluentIcons.server_20_regular, Icons.dns_outlined);
  static IconData get wifiSearch => _pick(_FluentIcons.wifi_1_20_regular, Icons.wifi_find_outlined);
  static IconData get person => _pick(_FluentIcons.person_20_regular, Icons.person_outline_rounded);
  static IconData get lockReset => _pick(_FluentIcons.key_reset_20_regular, Icons.lock_reset_rounded);
  static IconData get systemUpdate => _pick(_FluentIcons.arrow_sync_circle_20_regular, Icons.system_update_alt_rounded);
  static IconData get shieldCheck => _pick(_FluentIcons.shield_checkmark_20_regular, Icons.health_and_safety_outlined);
  static IconData get camera => _pick(_FluentIcons.camera_20_regular, Icons.camera_alt_outlined);
  static IconData get edit => _pick(_FluentIcons.edit_20_regular, Icons.edit_outlined);
  static IconData get formatBold => _pick(_FluentIcons.text_bold_20_regular, Icons.format_bold_rounded);
  static IconData get formatItalic => _pick(_FluentIcons.text_italic_20_regular, Icons.format_italic_rounded);
  static IconData get formatStrike => _pick(_FluentIcons.text_strikethrough_20_regular, Icons.strikethrough_s_rounded);
  static IconData get code => _pick(_FluentIcons.code_20_regular, Icons.code_rounded);
  static IconData get sidebarCollapse => _pick(_FluentIcons.panel_left_20_regular, Icons.keyboard_double_arrow_left_rounded);
  static IconData get sidebarExpand => _pick(_FluentIcons.panel_left_20_filled, Icons.keyboard_double_arrow_right_rounded);
  static IconData get windowCompact => _pick(_FluentIcons.full_screen_minimize_20_regular, Icons.close_fullscreen_rounded);
  static IconData get windowExpand => _pick(_FluentIcons.full_screen_maximize_20_regular, Icons.open_in_full_rounded);
  static IconData get home => _pick(_FluentIcons.home_20_regular, Icons.home_outlined);
  static IconData get send => _pick(_FluentIcons.arrow_up_20_regular, Icons.arrow_upward_rounded);
  static IconData get options => _pick(_FluentIcons.options_20_regular, Icons.tune_rounded);
  static IconData get sort => _pick(_FluentIcons.arrow_sort_20_regular, Icons.swap_vert_rounded);

  // Content types
  static IconData get message => _pick(_FluentIcons.chat_20_regular, Icons.chat_bubble_outline_rounded);
  static IconData get note => _pick(_FluentIcons.note_20_regular, Icons.sticky_note_2_outlined);
  static IconData get page => _pick(_FluentIcons.document_20_regular, Icons.description_outlined);
  static IconData get pageAdd => _pick(_FluentIcons.document_add_20_regular, Icons.note_add_outlined);
  static IconData get folder => _pick(_FluentIcons.folder_20_regular, Icons.folder_outlined);
  static IconData get folderAdd => _pick(_FluentIcons.folder_add_20_regular, Icons.create_new_folder_outlined);
  static IconData get file => _pick(_FluentIcons.document_20_regular, Icons.insert_drive_file_outlined);
  static IconData get attach => _pick(_FluentIcons.attach_20_regular, Icons.attach_file_rounded);
  static IconData get image => _pick(_FluentIcons.image_20_regular, Icons.image_outlined);
  static IconData get link => _pick(_FluentIcons.link_20_regular, Icons.link_rounded);
  static IconData get task => _pick(_FluentIcons.task_list_ltr_20_regular, Icons.assignment_outlined);
  static IconData get box => _pick(_FluentIcons.box_20_regular, Icons.inventory_2_outlined);

  // Views & task smart lists
  static IconData get viewList => _pick(_FluentIcons.text_bullet_list_20_regular, Icons.view_agenda_outlined);
  static IconData get viewCanvas => _pick(_FluentIcons.board_20_regular, Icons.dashboard_outlined);
  static IconData get viewGrid => _pick(_FluentIcons.grid_20_regular, Icons.view_module_outlined);
  static IconData get viewTimeline => _pick(_FluentIcons.timeline_20_regular, Icons.view_timeline_outlined);
  static IconData get viewBurndown => _pick(_FluentIcons.data_trending_20_regular, Icons.show_chart_rounded);
  static IconData get overview => _pick(_FluentIcons.grid_20_regular, Icons.space_dashboard_outlined);
  static IconData get today => _pick(_FluentIcons.weather_sunny_20_regular, Icons.wb_sunny_outlined);
  static IconData get upcoming => _pick(_FluentIcons.calendar_today_20_regular, Icons.event_outlined);
  static IconData get overdue => _pick(_FluentIcons.error_circle_20_regular, Icons.error_outline_rounded);
  static IconData get inProgress => _pick(_FluentIcons.clock_20_regular, Icons.timelapse_rounded);
  static IconData get atRisk => _pick(_FluentIcons.warning_20_regular, Icons.report_gmailerrorred_outlined);
  static IconData get circle => _pick(_FluentIcons.circle_20_regular, Icons.radio_button_unchecked_rounded);
  static IconData get checkCircle => _pick(_FluentIcons.checkmark_circle_20_filled, Icons.check_circle_rounded);
  static IconData get checkCircleOutline => _pick(_FluentIcons.checkmark_circle_20_regular, Icons.task_alt_rounded);
  static IconData get flag => _pick(_FluentIcons.flag_20_regular, Icons.flag_outlined);

  // Item actions & menus
  static IconData get open => _pick(_FluentIcons.open_20_regular, Icons.open_in_new_rounded);
  static IconData get check => _pick(_FluentIcons.checkmark_20_regular, Icons.check_rounded);
  static IconData get undo => _pick(_FluentIcons.arrow_undo_20_regular, Icons.undo_rounded);
  static IconData get redo => _pick(_FluentIcons.arrow_redo_20_regular, Icons.redo_rounded);
  static IconData get pin => _pick(_FluentIcons.pin_20_regular, Icons.push_pin_outlined);
  static IconData get markRead => _pick(_FluentIcons.mail_read_20_regular, Icons.drafts_outlined);
  static IconData get markUnread => _pick(_FluentIcons.mail_unread_20_regular, Icons.mark_email_unread_outlined);
  static IconData get tag => _pick(_FluentIcons.tag_20_regular, Icons.sell_outlined);
  static IconData get hash => _pick(_FluentIcons.tag_20_regular, Icons.tag_rounded);
  static IconData get moveFolder => _pick(_FluentIcons.folder_arrow_right_20_regular, Icons.drive_file_move_outline);
  static IconData get copy => _pick(_FluentIcons.copy_20_regular, Icons.content_copy_rounded);
  static IconData get share => _pick(_FluentIcons.share_20_regular, Icons.ios_share_rounded);
  static IconData get duplicate => _pick(_FluentIcons.copy_add_20_regular, Icons.copy_all_outlined);
  static IconData get bookmarkAdd => _pick(_FluentIcons.bookmark_add_20_regular, Icons.bookmark_add_outlined);
  static IconData get restore => _pick(_FluentIcons.arrow_reset_20_regular, Icons.restore_rounded);
  static IconData get deleteForever => _pick(_FluentIcons.delete_20_filled, Icons.delete_forever_outlined);
  static IconData get selectMode => _pick(_FluentIcons.multiselect_ltr_20_regular, Icons.checklist_rounded);
  static IconData get emptyTrash => _pick(_FluentIcons.delete_20_regular, Icons.delete_sweep_outlined);

  // Transfers & settings
  static IconData get upload => _pick(_FluentIcons.arrow_upload_20_regular, Icons.upload_rounded);
  static IconData get download => _pick(_FluentIcons.arrow_download_20_regular, Icons.download_rounded);
  static IconData get lock => _pick(_FluentIcons.lock_closed_20_regular, Icons.lock_outline_rounded);
  static IconData get wallpaper => _pick(_FluentIcons.wallpaper_20_regular, Icons.wallpaper_rounded);
  static IconData get notification => _pick(_FluentIcons.alert_20_regular, Icons.notifications_none_rounded);
  static IconData get sync => _pick(_FluentIcons.arrow_sync_20_regular, Icons.sync_rounded);
  static IconData get clean => _pick(_FluentIcons.broom_20_regular, Icons.cleaning_services_outlined);
  static IconData get password => _pick(_FluentIcons.password_20_regular, Icons.password_rounded);
  static IconData get key => _pick(_FluentIcons.key_20_regular, Icons.key_rounded);
  static IconData get fingerprint => _pick(_FluentIcons.fingerprint_20_regular, Icons.fingerprint_rounded);
  static IconData get shieldAlert => _pick(_FluentIcons.shield_error_20_regular, Icons.gpp_maybe_outlined);
  static IconData get rocket => _pick(_FluentIcons.rocket_20_regular, Icons.rocket_launch_outlined);
  static IconData get power => _pick(_FluentIcons.power_20_regular, Icons.power_settings_new_rounded);
  static IconData get logout => _pick(_FluentIcons.sign_out_20_regular, Icons.logout_rounded);

  // Curated monochrome vector icon choices for pages & folders (compatible with
  // v0.8.5 SyncIcon keys and legacy emoji values; never renders raw text).
  static const pageIconChoices = <String>[
    'doc',
    'note',
    'pin',
    'book',
    'folder',
    'bulb',
    'star',
    'flame',
    'check',
    'target',
    'rocket',
    'briefcase',
    'home',
    'calendar',
    'clock',
    'heart',
    'leaf',
    'music',
    'wrench',
    'laptop',
    'lock',
    'globe',
    'chat',
    'image',
  ];

  static const _legacyEmojiToKey = <String, String>{
    '📄': 'doc',
    '📝': 'note',
    '📌': 'pin',
    '📎': 'clip',
    '📚': 'book',
    '📖': 'open_book',
    '🗂': 'archive',
    '🗂️': 'archive',
    '📁': 'folder',
    '📂': 'folder',
    '🔖': 'book',
    '💡': 'bulb',
    '⭐': 'star',
    '🔥': 'flame',
    '✅': 'check',
    '❗': 'alert',
    '❓': 'question',
    '⚠': 'warn',
    '⚠️': 'warn',
    '🎯': 'target',
    '🚀': 'rocket',
    '🧠': 'brain',
    '💼': 'briefcase',
    '🏠': 'home',
    '🛒': 'cart',
    '💰': 'coin',
    '📅': 'calendar',
    '🗓️': 'calendar',
    '⏰': 'clock',
    '🎉': 'sparkle',
    '⚡': 'sparkle',
    '⚡️': 'sparkle',
    '❤': 'heart',
    '❤️': 'heart',
    '🌱': 'leaf',
    '🍀': 'leaf',
    '🌸': 'leaf',
    '🌈': 'sparkle',
    '☕': 'coffee',
    '🎵': 'music',
    '🎨': 'palette',
    '🔧': 'wrench',
    '💻': 'laptop',
    '📱': 'phone',
    '📷': 'image',
    '🧪': 'bulb',
    '🧩': 'target',
    '🐞': 'bug',
    '🔒': 'lock',
    '🌏': 'globe',
    '🌐': 'globe',
    '✈': 'plane',
    '✈️': 'plane',
    '💬': 'chat',
    '🖼️': 'image',
    '🖼': 'image',
    '🌙': 'moon',
    '☀️': 'sun',
    '☀': 'sun',
    '💧': 'drop',
  };

  /// True when [raw] represents the implicit default page icon (e.g. v0.8.5
  /// `'doc'`), which should not show as a large decorative header logo.
  static bool isDefaultPageIcon(String? raw) {
    if (raw == null) return true;
    final t = raw.trim();
    return t.isEmpty || t == 'doc' || t == '📄';
  }

  /// Resolves a stored page/folder icon key (v0.8.5 ASCII name like `'doc'`,
  /// `'bulb'`, `'folder'`, or legacy emoji) to a crisp monochrome vector
  /// [IconData]. Never returns raw text so words like `"doc"` are never drawn
  /// as logos.
  static IconData? resolvePageIcon(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final key = _legacyEmojiToKey[trimmed] ?? trimmed.toLowerCase();
    return switch (key) {
      'doc' => page,
      'note' => note,
      'pin' => pin,
      'clip' => attach,
      'book' || 'open_book' => _pick(_FluentIcons.book_20_regular, Icons.menu_book_outlined),
      'archive' => box,
      'folder' => folder,
      'bulb' => _pick(_FluentIcons.lightbulb_20_regular, Icons.lightbulb_outline_rounded),
      'star' => _pick(_FluentIcons.star_20_regular, Icons.star_outline_rounded),
      'flame' => _pick(_FluentIcons.fire_20_regular, Icons.local_fire_department_outlined),
      'check' => checkCircleOutline,
      'alert' => overdue,
      'question' => _pick(_FluentIcons.question_circle_20_regular, Icons.help_outline_rounded),
      'warn' => atRisk,
      'target' => _pick(_FluentIcons.target_20_regular, Icons.track_changes_rounded),
      'rocket' => rocket,
      'brain' => _pick(_FluentIcons.brain_circuit_20_regular, Icons.psychology_outlined),
      'briefcase' => _pick(_FluentIcons.briefcase_20_regular, Icons.work_outline_rounded),
      'home' => home,
      'cart' => _pick(_FluentIcons.cart_20_regular, Icons.shopping_cart_outlined),
      'coin' => _pick(_FluentIcons.money_20_regular, Icons.payments_outlined),
      'calendar' => calendar(),
      'clock' => inProgress,
      'sparkle' => _pick(_FluentIcons.sparkle_20_regular, Icons.auto_awesome_outlined),
      'heart' => _pick(_FluentIcons.heart_20_regular, Icons.favorite_border_rounded),
      'leaf' => _pick(_FluentIcons.leaf_two_20_regular, Icons.eco_outlined),
      'coffee' => _pick(_FluentIcons.drink_coffee_20_regular, Icons.coffee_outlined),
      'music' => _pick(_FluentIcons.music_note_2_20_regular, Icons.music_note_outlined),
      'palette' => _pick(_FluentIcons.color_20_regular, Icons.palette_outlined),
      'wrench' => _pick(_FluentIcons.wrench_20_regular, Icons.build_outlined),
      'laptop' => _pick(_FluentIcons.laptop_20_regular, Icons.laptop_mac_outlined),
      'phone' => _pick(_FluentIcons.phone_20_regular, Icons.smartphone_outlined),
      'bug' => _pick(_FluentIcons.bug_20_regular, Icons.bug_report_outlined),
      'lock' => lock,
      'globe' => _pick(_FluentIcons.globe_20_regular, Icons.language_rounded),
      'plane' => _pick(_FluentIcons.airplane_20_regular, Icons.flight_outlined),
      'chat' => message,
      'image' => image,
      'moon' => darkMode,
      'sun' => lightMode,
      'drop' => _pick(_FluentIcons.drop_20_regular, Icons.water_drop_outlined),
      _ => page,
    };
  }
}

/// Exact subset of Microsoft Fluent 2 System Icons used by SyncNotes.
///
/// Annotated with [@staticIconProvider] so Flutter's official `font-subset`
/// tree-shakes `FluentSystemIcons-Regular.ttf` (2.4 MB -> ~25 KB) and
/// `FluentSystemIcons-Filled.ttf` (2.1 MB -> ~4 KB) on every platform instead
/// of retaining all 4,500+ unused upstream glyphs.
@staticIconProvider
abstract final class _FluentIcons {
  static const _pkg = 'fluentui_system_icons';
  static const _reg = 'FluentSystemIcons-Regular';
  static const _fill = 'FluentSystemIcons-Filled';

  static const IconData add_20_regular = IconData(0xF109, fontFamily: _reg, fontPackage: _pkg);
  static const IconData airplane_20_regular = IconData(0xF10F, fontFamily: _reg, fontPackage: _pkg);
  static const IconData alert_20_regular = IconData(0xF114, fontFamily: _reg, fontPackage: _pkg);
  static const IconData arrow_download_20_regular = IconData(0xF150, fontFamily: _reg, fontPackage: _pkg);
  static const IconData arrow_left_20_regular = IconData(0xF15B, fontFamily: _reg, fontPackage: _pkg, matchTextDirection: true);
  static const IconData arrow_redo_20_regular = IconData(0xF16E, fontFamily: _reg, fontPackage: _pkg);
  static const IconData arrow_reset_20_regular = IconData(0xF19F, fontFamily: _reg, fontPackage: _pkg);
  static const IconData arrow_sort_20_regular = IconData(0xF18A, fontFamily: _reg, fontPackage: _pkg);
  static const IconData arrow_swap_20_regular = IconData(0xF18D, fontFamily: _reg, fontPackage: _pkg);
  static const IconData arrow_sync_20_regular = IconData(0xF190, fontFamily: _reg, fontPackage: _pkg);
  static const IconData arrow_sync_circle_20_regular = IconData(0xF193, fontFamily: _reg, fontPackage: _pkg);
  static const IconData arrow_undo_20_regular = IconData(0xF199, fontFamily: _reg, fontPackage: _pkg);
  static const IconData arrow_up_20_regular = IconData(0xF19B, fontFamily: _reg, fontPackage: _pkg);
  static const IconData arrow_upload_20_regular = IconData(0xF1A4, fontFamily: _reg, fontPackage: _pkg);
  static const IconData attach_20_regular = IconData(0xF1A9, fontFamily: _reg, fontPackage: _pkg);
  static const IconData board_20_regular = IconData(0xE156, fontFamily: _reg, fontPackage: _pkg);
  static const IconData book_20_regular = IconData(0xF8FD, fontFamily: _reg, fontPackage: _pkg);
  static const IconData bookmark_add_20_regular = IconData(0xF1E8, fontFamily: _reg, fontPackage: _pkg);
  static const IconData box_20_regular = IconData(0xE1BB, fontFamily: _reg, fontPackage: _pkg);
  static const IconData brain_circuit_20_regular = IconData(0xF1EE, fontFamily: _reg, fontPackage: _pkg);
  static const IconData briefcase_20_regular = IconData(0xF1FC, fontFamily: _reg, fontPackage: _pkg);
  static const IconData broom_20_regular = IconData(0xF201, fontFamily: _reg, fontPackage: _pkg);
  static const IconData bug_20_regular = IconData(0xE206, fontFamily: _reg, fontPackage: _pkg);
  static const IconData calendar_ltr_20_regular = IconData(0xE24E, fontFamily: _reg, fontPackage: _pkg);
  static const IconData calendar_today_20_regular = IconData(0xF23C, fontFamily: _reg, fontPackage: _pkg);
  static const IconData camera_20_regular = IconData(0xF254, fontFamily: _reg, fontPackage: _pkg);
  static const IconData cart_20_regular = IconData(0xE2AC, fontFamily: _reg, fontPackage: _pkg);
  static const IconData chat_20_regular = IconData(0xF286, fontFamily: _reg, fontPackage: _pkg);
  static const IconData checkmark_20_regular = IconData(0xF294, fontFamily: _reg, fontPackage: _pkg);
  static const IconData checkmark_circle_20_regular = IconData(0xF298, fontFamily: _reg, fontPackage: _pkg);
  static const IconData chevron_down_20_regular = IconData(0xF2A3, fontFamily: _reg, fontPackage: _pkg);
  static const IconData chevron_left_20_regular = IconData(0xF2AA, fontFamily: _reg, fontPackage: _pkg, matchTextDirection: true);
  static const IconData chevron_right_20_regular = IconData(0xF2B0, fontFamily: _reg, fontPackage: _pkg, matchTextDirection: true);
  static const IconData chevron_up_20_regular = IconData(0xF2B6, fontFamily: _reg, fontPackage: _pkg);
  static const IconData circle_20_regular = IconData(0xF2BB, fontFamily: _reg, fontPackage: _pkg);
  static const IconData clock_20_regular = IconData(0xF2DD, fontFamily: _reg, fontPackage: _pkg);
  static const IconData code_20_regular = IconData(0xF2EF, fontFamily: _reg, fontPackage: _pkg);
  static const IconData color_20_regular = IconData(0xF2F5, fontFamily: _reg, fontPackage: _pkg);
  static const IconData copy_20_regular = IconData(0xF32B, fontFamily: _reg, fontPackage: _pkg);
  static const IconData copy_add_20_regular = IconData(0xE41F, fontFamily: _reg, fontPackage: _pkg);
  static const IconData dark_theme_20_regular = IconData(0xE452, fontFamily: _reg, fontPackage: _pkg);
  static const IconData data_trending_20_regular = IconData(0xE45D, fontFamily: _reg, fontPackage: _pkg);
  static const IconData delete_20_regular = IconData(0xF34C, fontFamily: _reg, fontPackage: _pkg);
  static const IconData dismiss_20_regular = IconData(0xF369, fontFamily: _reg, fontPackage: _pkg);
  static const IconData document_20_regular = IconData(0xF378, fontFamily: _reg, fontPackage: _pkg);
  static const IconData document_add_20_regular = IconData(0xE4DB, fontFamily: _reg, fontPackage: _pkg);
  static const IconData drink_coffee_20_regular = IconData(0xF3C4, fontFamily: _reg, fontPackage: _pkg);
  static const IconData drop_20_regular = IconData(0xE590, fontFamily: _reg, fontPackage: _pkg);
  static const IconData edit_20_regular = IconData(0xF3DD, fontFamily: _reg, fontPackage: _pkg);
  static const IconData error_circle_20_regular = IconData(0xF3F1, fontFamily: _reg, fontPackage: _pkg);
  static const IconData fingerprint_20_regular = IconData(0xE611, fontFamily: _reg, fontPackage: _pkg);
  static const IconData fire_20_regular = IconData(0xEF69, fontFamily: _reg, fontPackage: _pkg);
  static const IconData flag_20_regular = IconData(0xF40B, fontFamily: _reg, fontPackage: _pkg);
  static const IconData folder_20_regular = IconData(0xF418, fontFamily: _reg, fontPackage: _pkg);
  static const IconData folder_add_20_regular = IconData(0xF41C, fontFamily: _reg, fontPackage: _pkg);
  static const IconData folder_arrow_right_20_regular = IconData(0xE64C, fontFamily: _reg, fontPackage: _pkg);
  static const IconData full_screen_maximize_20_regular = IconData(0xE684, fontFamily: _reg, fontPackage: _pkg);
  static const IconData full_screen_minimize_20_regular = IconData(0xE687, fontFamily: _reg, fontPackage: _pkg);
  static const IconData globe_20_regular = IconData(0xF45A, fontFamily: _reg, fontPackage: _pkg);
  static const IconData grid_20_regular = IconData(0xF462, fontFamily: _reg, fontPackage: _pkg);
  static const IconData heart_20_regular = IconData(0xF479, fontFamily: _reg, fontPackage: _pkg);
  static const IconData home_20_regular = IconData(0xF480, fontFamily: _reg, fontPackage: _pkg);
  static const IconData image_20_regular = IconData(0xF488, fontFamily: _reg, fontPackage: _pkg);
  static const IconData key_20_regular = IconData(0xF4B6, fontFamily: _reg, fontPackage: _pkg);
  static const IconData key_reset_20_regular = IconData(0xE746, fontFamily: _reg, fontPackage: _pkg);
  static const IconData laptop_20_regular = IconData(0xF4C3, fontFamily: _reg, fontPackage: _pkg);
  static const IconData leaf_two_20_regular = IconData(0xF4D1, fontFamily: _reg, fontPackage: _pkg);
  static const IconData lightbulb_20_regular = IconData(0xF4D6, fontFamily: _reg, fontPackage: _pkg);
  static const IconData link_20_regular = IconData(0xF4E4, fontFamily: _reg, fontPackage: _pkg);
  static const IconData lock_closed_20_regular = IconData(0xE78F, fontFamily: _reg, fontPackage: _pkg);
  static const IconData mail_inbox_20_regular = IconData(0xF514, fontFamily: _reg, fontPackage: _pkg);
  static const IconData mail_read_20_regular = IconData(0xF521, fontFamily: _reg, fontPackage: _pkg);
  static const IconData mail_unread_20_regular = IconData(0xF526, fontFamily: _reg, fontPackage: _pkg);
  static const IconData money_20_regular = IconData(0xF54F, fontFamily: _reg, fontPackage: _pkg);
  static const IconData more_horizontal_20_regular = IconData(0xE824, fontFamily: _reg, fontPackage: _pkg);
  static const IconData multiselect_ltr_20_regular = IconData(0xE84C, fontFamily: _reg, fontPackage: _pkg);
  static const IconData music_note_2_20_regular = IconData(0xE854, fontFamily: _reg, fontPackage: _pkg);
  static const IconData navigation_20_regular = IconData(0xF560, fontFamily: _reg, fontPackage: _pkg);
  static const IconData note_20_regular = IconData(0xF56B, fontFamily: _reg, fontPackage: _pkg);
  static const IconData open_20_regular = IconData(0xF582, fontFamily: _reg, fontPackage: _pkg);
  static const IconData options_20_regular = IconData(0xF587, fontFamily: _reg, fontPackage: _pkg);
  static const IconData panel_left_20_regular = IconData(0xE8B0, fontFamily: _reg, fontPackage: _pkg);
  static const IconData password_20_regular = IconData(0xE8C9, fontFamily: _reg, fontPackage: _pkg);
  static const IconData person_20_regular = IconData(0xF5BD, fontFamily: _reg, fontPackage: _pkg);
  static const IconData phone_20_regular = IconData(0xF5E0, fontFamily: _reg, fontPackage: _pkg);
  static const IconData pin_20_regular = IconData(0xF601, fontFamily: _reg, fontPackage: _pkg);
  static const IconData power_20_regular = IconData(0xF60E, fontFamily: _reg, fontPackage: _pkg);
  static const IconData question_circle_20_regular = IconData(0xF63D, fontFamily: _reg, fontPackage: _pkg);
  static const IconData rocket_20_regular = IconData(0xF677, fontFamily: _reg, fontPackage: _pkg);
  static const IconData search_20_regular = IconData(0xF68F, fontFamily: _reg, fontPackage: _pkg);
  static const IconData server_20_regular = IconData(0xF769, fontFamily: _reg, fontPackage: _pkg);
  static const IconData settings_20_regular = IconData(0xF6A9, fontFamily: _reg, fontPackage: _pkg);
  static const IconData share_20_regular = IconData(0xF6AF, fontFamily: _reg, fontPackage: _pkg);
  static const IconData shield_checkmark_20_regular = IconData(0xEAC8, fontFamily: _reg, fontPackage: _pkg);
  static const IconData shield_error_20_regular = IconData(0xF6C2, fontFamily: _reg, fontPackage: _pkg);
  static const IconData sign_out_20_regular = IconData(0xEAFA, fontFamily: _reg, fontPackage: _pkg);
  static const IconData sparkle_20_regular = IconData(0xEB33, fontFamily: _reg, fontPackage: _pkg);
  static const IconData star_20_regular = IconData(0xF70F, fontFamily: _reg, fontPackage: _pkg);
  static const IconData tag_20_regular = IconData(0xF77C, fontFamily: _reg, fontPackage: _pkg);
  static const IconData target_20_regular = IconData(0xF781, fontFamily: _reg, fontPackage: _pkg);
  static const IconData task_list_ltr_20_regular = IconData(0xEC92, fontFamily: _reg, fontPackage: _pkg);
  static const IconData text_bold_20_regular = IconData(0xF7A4, fontFamily: _reg, fontPackage: _pkg);
  static const IconData text_bullet_list_20_regular = IconData(0xF0290, fontFamily: _reg, fontPackage: _pkg);
  static const IconData text_font_20_regular = IconData(0xF7E4, fontFamily: _reg, fontPackage: _pkg);
  static const IconData text_italic_20_regular = IconData(0xF7F4, fontFamily: _reg, fontPackage: _pkg);
  static const IconData text_strikethrough_20_regular = IconData(0xED5F, fontFamily: _reg, fontPackage: _pkg);
  static const IconData timeline_20_regular = IconData(0xED83, fontFamily: _reg, fontPackage: _pkg);
  static const IconData translate_20_regular = IconData(0xF833, fontFamily: _reg, fontPackage: _pkg);
  static const IconData wallpaper_20_regular = IconData(0xEE35, fontFamily: _reg, fontPackage: _pkg);
  static const IconData warning_20_regular = IconData(0xF869, fontFamily: _reg, fontPackage: _pkg);
  static const IconData weather_moon_20_regular = IconData(0xF87D, fontFamily: _reg, fontPackage: _pkg);
  static const IconData weather_sunny_20_regular = IconData(0xF8A1, fontFamily: _reg, fontPackage: _pkg);
  static const IconData wifi_1_20_regular = IconData(0xF8AC, fontFamily: _reg, fontPackage: _pkg);
  static const IconData wrench_20_regular = IconData(0xEE86, fontFamily: _reg, fontPackage: _pkg);

  static const IconData arrow_swap_20_filled = IconData(0xF18D, fontFamily: _fill, fontPackage: _pkg);
  static const IconData calendar_ltr_20_filled = IconData(0xE262, fontFamily: _fill, fontPackage: _pkg);
  static const IconData checkmark_circle_20_filled = IconData(0xF298, fontFamily: _fill, fontPackage: _pkg);
  static const IconData delete_20_filled = IconData(0xF34C, fontFamily: _fill, fontPackage: _pkg);
  static const IconData mail_inbox_20_filled = IconData(0xF51E, fontFamily: _fill, fontPackage: _pkg);
  static const IconData panel_left_20_filled = IconData(0xE8BE, fontFamily: _fill, fontPackage: _pkg);
  static const IconData settings_20_filled = IconData(0xF6B2, fontFamily: _fill, fontPackage: _pkg);
}

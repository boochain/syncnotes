/// Platform-adaptive icon layer: Fluent 2 System Icons on desktop and web,
/// Material Icons on Android / iOS.
library;

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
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
    filled ? FluentIcons.mail_inbox_20_filled : FluentIcons.mail_inbox_20_regular,
    filled ? Icons.inbox_rounded : Icons.inbox_outlined,
  );
  static IconData tasks({bool filled = false}) => _pick(
    filled ? FluentIcons.checkmark_circle_20_filled : FluentIcons.checkmark_circle_20_regular,
    filled ? Icons.check_circle_rounded : Icons.check_circle_outline_rounded,
  );
  static IconData calendar({bool filled = false}) => _pick(
    filled ? FluentIcons.calendar_ltr_20_filled : FluentIcons.calendar_ltr_20_regular,
    filled ? Icons.calendar_month_rounded : Icons.calendar_month_outlined,
  );
  static IconData transfers({bool filled = false}) => _pick(
    filled ? FluentIcons.arrow_swap_20_filled : FluentIcons.arrow_swap_20_regular,
    filled ? Icons.swap_vert_circle_rounded : Icons.swap_vert_rounded,
  );
  static IconData trash({bool filled = false}) => _pick(
    filled ? FluentIcons.delete_20_filled : FluentIcons.delete_20_regular,
    filled ? Icons.delete_rounded : Icons.delete_outline_rounded,
  );
  static IconData settings({bool filled = false}) => _pick(
    filled ? FluentIcons.settings_20_filled : FluentIcons.settings_20_regular,
    filled ? Icons.settings_rounded : Icons.settings_outlined,
  );

  // Shell & chrome
  static IconData get back => _pick(FluentIcons.arrow_left_20_regular, Icons.arrow_back_rounded);
  static IconData get menu => _pick(FluentIcons.navigation_20_regular, Icons.menu_rounded);
  static IconData get search => _pick(FluentIcons.search_20_regular, Icons.search_rounded);
  static IconData get add => _pick(FluentIcons.add_20_regular, Icons.add_rounded);
  static IconData get close => _pick(FluentIcons.dismiss_20_regular, Icons.close_rounded);
  static IconData get more => _pick(FluentIcons.more_horizontal_20_regular, Icons.more_horiz_rounded);
  static IconData get chevronRight => _pick(FluentIcons.chevron_right_20_regular, Icons.chevron_right_rounded);
  static IconData get chevronLeft => _pick(FluentIcons.chevron_left_20_regular, Icons.chevron_left_rounded);
  static IconData get chevronDown => _pick(FluentIcons.chevron_down_20_regular, Icons.expand_more_rounded);
  static IconData get chevronUp => _pick(FluentIcons.chevron_up_20_regular, Icons.keyboard_arrow_up_rounded);
  static IconData get lightMode => _pick(FluentIcons.weather_sunny_20_regular, Icons.light_mode_outlined);
  static IconData get darkMode => _pick(FluentIcons.weather_moon_20_regular, Icons.dark_mode_outlined);
  static IconData get themeContrast => _pick(FluentIcons.dark_theme_20_regular, Icons.contrast_rounded);
  static IconData get translate => _pick(FluentIcons.translate_20_regular, Icons.translate_rounded);
  static IconData get textFont => _pick(FluentIcons.text_font_20_regular, Icons.font_download_outlined);
  static IconData get server => _pick(FluentIcons.server_20_regular, Icons.dns_outlined);
  static IconData get wifiSearch => _pick(FluentIcons.wifi_1_20_regular, Icons.wifi_find_outlined);
  static IconData get person => _pick(FluentIcons.person_20_regular, Icons.person_outline_rounded);
  static IconData get lockReset => _pick(FluentIcons.key_reset_20_regular, Icons.lock_reset_rounded);
  static IconData get systemUpdate => _pick(FluentIcons.arrow_sync_circle_20_regular, Icons.system_update_alt_rounded);
  static IconData get shieldCheck => _pick(FluentIcons.shield_checkmark_20_regular, Icons.health_and_safety_outlined);
  static IconData get camera => _pick(FluentIcons.camera_20_regular, Icons.camera_alt_outlined);
  static IconData get edit => _pick(FluentIcons.edit_20_regular, Icons.edit_outlined);
  static IconData get formatBold => _pick(FluentIcons.text_bold_20_regular, Icons.format_bold_rounded);
  static IconData get formatItalic => _pick(FluentIcons.text_italic_20_regular, Icons.format_italic_rounded);
  static IconData get formatStrike => _pick(FluentIcons.text_strikethrough_20_regular, Icons.strikethrough_s_rounded);
  static IconData get code => _pick(FluentIcons.code_20_regular, Icons.code_rounded);
  static IconData get sidebarCollapse => _pick(FluentIcons.panel_left_20_regular, Icons.keyboard_double_arrow_left_rounded);
  static IconData get sidebarExpand => _pick(FluentIcons.panel_left_20_filled, Icons.keyboard_double_arrow_right_rounded);
  static IconData get windowCompact => _pick(FluentIcons.full_screen_minimize_20_regular, Icons.close_fullscreen_rounded);
  static IconData get windowExpand => _pick(FluentIcons.full_screen_maximize_20_regular, Icons.open_in_full_rounded);
  static IconData get home => _pick(FluentIcons.home_20_regular, Icons.home_outlined);
  static IconData get send => _pick(FluentIcons.arrow_up_20_regular, Icons.arrow_upward_rounded);
  static IconData get options => _pick(FluentIcons.options_20_regular, Icons.tune_rounded);
  static IconData get sort => _pick(FluentIcons.arrow_sort_20_regular, Icons.swap_vert_rounded);

  // Content types
  static IconData get message => _pick(FluentIcons.chat_20_regular, Icons.chat_bubble_outline_rounded);
  static IconData get note => _pick(FluentIcons.note_20_regular, Icons.sticky_note_2_outlined);
  static IconData get page => _pick(FluentIcons.document_20_regular, Icons.description_outlined);
  static IconData get pageAdd => _pick(FluentIcons.document_add_20_regular, Icons.note_add_outlined);
  static IconData get folder => _pick(FluentIcons.folder_20_regular, Icons.folder_outlined);
  static IconData get folderAdd => _pick(FluentIcons.folder_add_20_regular, Icons.create_new_folder_outlined);
  static IconData get file => _pick(FluentIcons.document_20_regular, Icons.insert_drive_file_outlined);
  static IconData get attach => _pick(FluentIcons.attach_20_regular, Icons.attach_file_rounded);
  static IconData get image => _pick(FluentIcons.image_20_regular, Icons.image_outlined);
  static IconData get link => _pick(FluentIcons.link_20_regular, Icons.link_rounded);
  static IconData get task => _pick(FluentIcons.task_list_ltr_20_regular, Icons.assignment_outlined);
  static IconData get box => _pick(FluentIcons.box_20_regular, Icons.inventory_2_outlined);

  // Views & task smart lists
  static IconData get viewList => _pick(FluentIcons.text_bullet_list_20_regular, Icons.view_agenda_outlined);
  static IconData get viewCanvas => _pick(FluentIcons.board_20_regular, Icons.dashboard_outlined);
  static IconData get viewGrid => _pick(FluentIcons.grid_20_regular, Icons.view_module_outlined);
  static IconData get viewTimeline => _pick(FluentIcons.timeline_20_regular, Icons.view_timeline_outlined);
  static IconData get viewBurndown => _pick(FluentIcons.data_trending_20_regular, Icons.show_chart_rounded);
  static IconData get overview => _pick(FluentIcons.grid_20_regular, Icons.space_dashboard_outlined);
  static IconData get today => _pick(FluentIcons.weather_sunny_20_regular, Icons.wb_sunny_outlined);
  static IconData get upcoming => _pick(FluentIcons.calendar_today_20_regular, Icons.event_outlined);
  static IconData get overdue => _pick(FluentIcons.error_circle_20_regular, Icons.error_outline_rounded);
  static IconData get inProgress => _pick(FluentIcons.clock_20_regular, Icons.timelapse_rounded);
  static IconData get atRisk => _pick(FluentIcons.warning_20_regular, Icons.report_gmailerrorred_outlined);
  static IconData get circle => _pick(FluentIcons.circle_20_regular, Icons.radio_button_unchecked_rounded);
  static IconData get checkCircle => _pick(FluentIcons.checkmark_circle_20_filled, Icons.check_circle_rounded);
  static IconData get checkCircleOutline => _pick(FluentIcons.checkmark_circle_20_regular, Icons.task_alt_rounded);
  static IconData get flag => _pick(FluentIcons.flag_20_regular, Icons.flag_outlined);

  // Item actions & menus
  static IconData get open => _pick(FluentIcons.open_20_regular, Icons.open_in_new_rounded);
  static IconData get check => _pick(FluentIcons.checkmark_20_regular, Icons.check_rounded);
  static IconData get undo => _pick(FluentIcons.arrow_undo_20_regular, Icons.undo_rounded);
  static IconData get redo => _pick(FluentIcons.arrow_redo_20_regular, Icons.redo_rounded);
  static IconData get pin => _pick(FluentIcons.pin_20_regular, Icons.push_pin_outlined);
  static IconData get markRead => _pick(FluentIcons.mail_read_20_regular, Icons.drafts_outlined);
  static IconData get markUnread => _pick(FluentIcons.mail_unread_20_regular, Icons.mark_email_unread_outlined);
  static IconData get tag => _pick(FluentIcons.tag_20_regular, Icons.sell_outlined);
  static IconData get hash => _pick(FluentIcons.tag_20_regular, Icons.tag_rounded);
  static IconData get moveFolder => _pick(FluentIcons.folder_arrow_right_20_regular, Icons.drive_file_move_outline);
  static IconData get copy => _pick(FluentIcons.copy_20_regular, Icons.content_copy_rounded);
  static IconData get share => _pick(FluentIcons.share_20_regular, Icons.ios_share_rounded);
  static IconData get duplicate => _pick(FluentIcons.copy_add_20_regular, Icons.copy_all_outlined);
  static IconData get bookmarkAdd => _pick(FluentIcons.bookmark_add_20_regular, Icons.bookmark_add_outlined);
  static IconData get restore => _pick(FluentIcons.arrow_reset_20_regular, Icons.restore_rounded);
  static IconData get deleteForever => _pick(FluentIcons.delete_20_filled, Icons.delete_forever_outlined);
  static IconData get selectMode => _pick(FluentIcons.multiselect_ltr_20_regular, Icons.checklist_rounded);
  static IconData get emptyTrash => _pick(FluentIcons.delete_20_regular, Icons.delete_sweep_outlined);

  // Transfers & settings
  static IconData get upload => _pick(FluentIcons.arrow_upload_20_regular, Icons.upload_rounded);
  static IconData get download => _pick(FluentIcons.arrow_download_20_regular, Icons.download_rounded);
  static IconData get lock => _pick(FluentIcons.lock_closed_20_regular, Icons.lock_outline_rounded);
  static IconData get wallpaper => _pick(FluentIcons.wallpaper_20_regular, Icons.wallpaper_rounded);
  static IconData get notification => _pick(FluentIcons.alert_20_regular, Icons.notifications_none_rounded);
  static IconData get sync => _pick(FluentIcons.arrow_sync_20_regular, Icons.sync_rounded);
  static IconData get clean => _pick(FluentIcons.broom_20_regular, Icons.cleaning_services_outlined);
  static IconData get password => _pick(FluentIcons.password_20_regular, Icons.password_rounded);
  static IconData get key => _pick(FluentIcons.key_20_regular, Icons.key_rounded);
  static IconData get fingerprint => _pick(FluentIcons.fingerprint_20_regular, Icons.fingerprint_rounded);
  static IconData get shieldAlert => _pick(FluentIcons.shield_error_20_regular, Icons.gpp_maybe_outlined);
  static IconData get rocket => _pick(FluentIcons.rocket_20_regular, Icons.rocket_launch_outlined);
  static IconData get power => _pick(FluentIcons.power_20_regular, Icons.power_settings_new_rounded);
  static IconData get logout => _pick(FluentIcons.sign_out_20_regular, Icons.logout_rounded);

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
      'book' || 'open_book' => _pick(FluentIcons.book_20_regular, Icons.menu_book_outlined),
      'archive' => box,
      'folder' => folder,
      'bulb' => _pick(FluentIcons.lightbulb_20_regular, Icons.lightbulb_outline_rounded),
      'star' => _pick(FluentIcons.star_20_regular, Icons.star_outline_rounded),
      'flame' => _pick(FluentIcons.fire_20_regular, Icons.local_fire_department_outlined),
      'check' => checkCircleOutline,
      'alert' => overdue,
      'question' => _pick(FluentIcons.question_circle_20_regular, Icons.help_outline_rounded),
      'warn' => atRisk,
      'target' => _pick(FluentIcons.target_20_regular, Icons.track_changes_rounded),
      'rocket' => rocket,
      'brain' => _pick(FluentIcons.brain_circuit_20_regular, Icons.psychology_outlined),
      'briefcase' => _pick(FluentIcons.briefcase_20_regular, Icons.work_outline_rounded),
      'home' => home,
      'cart' => _pick(FluentIcons.cart_20_regular, Icons.shopping_cart_outlined),
      'coin' => _pick(FluentIcons.money_20_regular, Icons.payments_outlined),
      'calendar' => calendar(),
      'clock' => inProgress,
      'sparkle' => _pick(FluentIcons.sparkle_20_regular, Icons.auto_awesome_outlined),
      'heart' => _pick(FluentIcons.heart_20_regular, Icons.favorite_border_rounded),
      'leaf' => _pick(FluentIcons.leaf_two_20_regular, Icons.eco_outlined),
      'coffee' => _pick(FluentIcons.drink_coffee_20_regular, Icons.coffee_outlined),
      'music' => _pick(FluentIcons.music_note_2_20_regular, Icons.music_note_outlined),
      'palette' => _pick(FluentIcons.color_20_regular, Icons.palette_outlined),
      'wrench' => _pick(FluentIcons.wrench_20_regular, Icons.build_outlined),
      'laptop' => _pick(FluentIcons.laptop_20_regular, Icons.laptop_mac_outlined),
      'phone' => _pick(FluentIcons.phone_20_regular, Icons.smartphone_outlined),
      'bug' => _pick(FluentIcons.bug_20_regular, Icons.bug_report_outlined),
      'lock' => lock,
      'globe' => _pick(FluentIcons.globe_20_regular, Icons.language_rounded),
      'plane' => _pick(FluentIcons.airplane_20_regular, Icons.flight_outlined),
      'chat' => message,
      'image' => image,
      'moon' => darkMode,
      'sun' => lightMode,
      'drop' => _pick(FluentIcons.drop_20_regular, Icons.water_drop_outlined),
      _ => page,
    };
  }
}

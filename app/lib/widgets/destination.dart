import '../l10n/strings.dart';

/// Shell destinations shared by the sidebar and the content host.
/// Inbox holds messages, notes and files as filters, not as separate roots.
enum ShellDestination {
  overview,
  inbox,
  tasks,
  calendar,
  settings,
  trash,
  transfers,
}

extension ShellDestinationLabel on ShellDestination {
  String get label => switch (this) {
    ShellDestination.overview => tr('总览', 'Overview'),
    ShellDestination.inbox => tr('收件箱', 'Inbox'),
    ShellDestination.tasks => tr('任务', 'Tasks'),
    ShellDestination.calendar => tr('日历', 'Calendar'),
    ShellDestination.settings => tr('设置', 'Settings'),
    ShellDestination.trash => tr('回收站', 'Trash'),
    ShellDestination.transfers => tr('传输', 'Transfers'),
  };

  /// Widget keys used by tests and later motion origins.
  String get keyName => switch (this) {
    ShellDestination.overview => 'sidebarOverview',
    ShellDestination.inbox => 'sidebarInbox',
    ShellDestination.tasks => 'sidebarTasks',
    ShellDestination.calendar => 'sidebarCalendar',
    ShellDestination.settings => 'sidebarSettings',
    ShellDestination.trash => 'sidebarTrash',
    ShellDestination.transfers => 'sidebarTransfers',
  };
}

/// Shell destinations shared by the sidebar and the content host.
/// Inbox holds messages, notes and files as filters, not as separate roots.
enum ShellDestination {
  inbox,
  tasks,
  calendar,
  settings,
  trash,
  transfers,
}

extension ShellDestinationLabel on ShellDestination {
  String get label => switch (this) {
        ShellDestination.inbox => '收件箱',
        ShellDestination.tasks => '任务',
        ShellDestination.calendar => '日历',
        ShellDestination.settings => '设置',
        ShellDestination.trash => '回收站',
        ShellDestination.transfers => '传输',
      };

  /// Widget keys used by tests and later motion origins.
  String get keyName => switch (this) {
        ShellDestination.inbox => 'sidebarInbox',
        ShellDestination.tasks => 'sidebarTasks',
        ShellDestination.calendar => 'sidebarCalendar',
        ShellDestination.settings => 'sidebarSettings',
        ShellDestination.trash => 'sidebarTrash',
        ShellDestination.transfers => 'sidebarTransfers',
      };
}

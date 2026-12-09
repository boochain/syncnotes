import 'package:flutter/material.dart';

import '../sync/controller.dart';
import '../theme/colors.dart';

String syncStatusLabel(SyncStatus status) => switch (status) {
      SyncStatus.signedOut => '未登录',
      SyncStatus.connecting => '正在连接…',
      SyncStatus.online => '在线 · 已同步',
      SyncStatus.offline => '离线',
      SyncStatus.syncing => '正在同步…',
    };

Color syncStatusColor(SyncStatus status, AppColors colors) => switch (status) {
      SyncStatus.online => colors.success,
      SyncStatus.syncing || SyncStatus.connecting => colors.warning,
      SyncStatus.offline => colors.danger,
      SyncStatus.signedOut => colors.text3,
    };

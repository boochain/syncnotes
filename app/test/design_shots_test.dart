// Renders the main screens at fixed sizes, light and dark, with and without a
// wallpaper. Always checks the frames build without layout errors. When
// SYNCNOTES_DESIGN_SHOTS=<dir> is set, it also writes each frame as a PNG
// (used for design review; see docs/v0.9-design-system.md).
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncnotes/app.dart';
import 'package:syncnotes/sync/settings_prefs.dart';
import 'package:syncnotes/calendar/model.dart';
import 'package:syncnotes/sync/controller.dart';
import 'package:syncnotes/sync/models.dart';
import 'package:syncnotes/pages/inbox_page.dart';
import 'package:syncnotes/sync/session.dart';
import 'package:syncnotes/tasks/model.dart';
import 'package:syncnotes/widgets/app_shell.dart';
import 'package:syncnotes/widgets/destination.dart';
import 'package:syncnotes/theme/tokens.dart';
import 'package:syncnotes/widgets/ui.dart';

final _outDir = Platform.environment['SYNCNOTES_DESIGN_SHOTS'] ?? '';

Future<void> _loadIconFonts() async {
  final manifest = jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
  for (final entry in manifest.cast<Map<String, dynamic>>()) {
    final family = entry['family'] as String;
    if (family == 'Noto Sans SC') continue;
    final loader = FontLoader(family);
    for (final font in (entry['fonts'] as List).cast<Map<String, dynamic>>()) {
      loader.addFont(rootBundle.load(font['asset'] as String));
    }
    await loader.load();
  }
  final emoji = File('/usr/share/fonts/truetype/noto/NotoColorEmoji.ttf');
  if (emoji.existsSync()) {
    final loader = FontLoader('Noto Color Emoji')..addFont(Future.value(ByteData.sublistView(emoji.readAsBytesSync())));
    await loader.load();
  }
}

/// A small, deterministic wallpaper so the test does not need a binary asset.
Future<String> _wallpaper() async {
  final file = File('${Directory.systemTemp.path}/syncnotes-shot-wallpaper.png');
  if (file.existsSync()) return file.path;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  const size = Size(1600, 1000);
  canvas.drawRect(
    Offset.zero & size,
    Paint()
      ..shader = ui.Gradient.linear(
        Offset.zero,
        const Offset(0, 1000),
        const [Color(0xFF2E5FA8), Color(0xFFE9B98A), Color(0xFF1F6F8B), Color(0xFF0E3B4F)],
        const [0, 0.52, 0.56, 1],
      ),
  );
  final hill = Path()
    ..moveTo(0, 560)
    ..quadraticBezierTo(300, 300, 700, 560)
    ..close();
  canvas.drawPath(hill, Paint()..color = const Color(0xFF24553A));
  final hill2 = Path()
    ..moveTo(900, 560)
    ..quadraticBezierTo(1200, 380, 1500, 560)
    ..close();
  canvas.drawPath(hill2, Paint()..color = const Color(0xFF2F6648));
  canvas.drawCircle(const Offset(1320, 330), 40, Paint()..color = const Color(0xFFFFE6AA));
  final image = await recorder.endRecording().toImage(1600, 1000);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  await file.writeAsBytes(bytes!.buffer.asUint8List());
  return file.path;
}

SyncController _controller(SharedPreferences prefs) {
  final now = DateTime.now().millisecondsSinceEpoch;
  const h = 3600 * 1000;
  final sync = SyncController(prefs: prefs, pollInterval: Duration.zero)
    ..ready = true
    ..session = Session(
      serverUrl: 'http://127.0.0.1:7700',
      userId: 'u1',
      username: 'onel86',
      accessToken: 'a',
      accessExpiresAt: 0,
      refreshToken: 'r',
      deviceId: 'd1',
      deviceName: 'Test',
    )
    ..status = SyncStatus.online;
  void put(String id, String type, int ago, Map<String, dynamic> payload, {String? parent}) {
    sync.items[id] = Item(
      id: id,
      type: type,
      parentId: parent,
      revision: 1,
      createdAt: now - ago,
      updatedAt: now - ago,
      payload: payload,
    );
  }

  put('m1', 'message', 1 * h, {'text': '下午三点和设计组对一下 0.9 的新界面，记得带上 Windows 截图', 'priority': 'urgent', 'unread': true});
  put('n1', 'page', 3 * h, {'title': '0.9 设计规范', 'body': '字阶、间距、圆角、阴影和状态层都改成令牌，四端一致。', 'priority': 'important'});
  put('m2', 'message', 5 * h, {
    'text': 'https://developer.microsoft.com/fluentui 参考一下 Fluent 2 的导航',
    'priority': 'idea',
  });
  put('f1', 'folder', 26 * h, {'title': '旅行资料'});
  put('file1', 'file', 28 * h, {'filename': '东京行程.pdf', 'size': 2457600, 'mime': 'application/pdf', 'blob_id': 'b1'});
  put('n2', 'note', 50 * h, {'title': '读书笔记', 'body': '《设计中的设计》：设计不是一种技能，而是捕捉事物本质的感觉能力。', 'priority': 'memo'});
  put('m3', 'message', 4 * 24 * h, {'text': '周末买菜：牛奶、鸡蛋、西兰花', 'done': true});
  put('file2', 'file', 9 * 24 * h, {'filename': '截图 2026-11-30.png', 'size': 845000, 'mime': 'image/png'});
  put('p2', 'page', 12 * 24 * h, {'title': '你好'});
  put('p3', 'page', 13 * 24 * h, {'title': '无标题页面'}, parent: 'p2');
  // Calendar: a subscription bar, a multi-day trip, timed events, a birthday.
  final today = DateTime.now();
  final d0 = DateTime(today.year, today.month, today.day);
  DateTime day(int offset) => DateTime(d0.year, d0.month, d0.day + offset);
  void cal(String id, CalendarEntry entry) {
    sync.items[id] = Item(
      id: id,
      type: calendarItemType,
      revision: 1,
      payload: {'title': entry.title, ...entry.toPayload()},
    );
  }

  cal(
    'sub',
    CalendarEntry(
      id: 'sub',
      title: '影视会员',
      role: CalendarRole.subscription,
      startDate: day(-12),
      endDate: day(16),
      billing: const BillingInfo(amount: 15, currency: 'CNY', cycle: BillingCycle.monthly),
    ),
  );
  cal(
    'cloud',
    CalendarEntry(
      id: 'cloud',
      title: '云盘',
      role: CalendarRole.subscription,
      startDate: day(-3),
      endDate: day(9),
      billing: const BillingInfo(amount: 6, currency: 'CNY', cycle: BillingCycle.monthly),
    ),
  );
  cal('trip', CalendarEntry(id: 'trip', title: '东京出差', role: CalendarRole.event, startDate: day(5), endDate: day(8)));
  cal(
    'review',
    CalendarEntry(
      id: 'review',
      title: '设计评审',
      role: CalendarRole.event,
      allDay: false,
      startDate: d0,
      endDate: d0,
      startTime: '15:00',
      endTime: '16:00',
    ),
  );
  cal(
    'gym',
    CalendarEntry(
      id: 'gym',
      title: '健身',
      role: CalendarRole.event,
      allDay: false,
      startDate: day(2),
      endDate: day(2),
      startTime: '19:30',
      color: 'green',
    ),
  );
  cal(
    'mom',
    CalendarEntry(
      id: 'mom',
      title: '妈妈生日',
      role: CalendarRole.important,
      startDate: day(3),
      endDate: day(3),
      recur: const RecurRule(freq: RecurFreq.yearly),
    ),
  );
  cal(
    'exam',
    CalendarEntry(
      id: 'exam',
      title: '考试',
      role: CalendarRole.countdown,
      startDate: day(20),
      endDate: day(20),
      count: const CountInfo(),
    ),
  );
  // Tasks: overdue, today with progress, upcoming milestone, done.
  int at(int offset, [int hour = 0]) => day(offset).add(Duration(hours: hour)).millisecondsSinceEpoch;
  void task(TaskRecord t) {
    sync.items[t.id] = Item(id: t.id, type: 'task', revision: 1, createdAt: now - 3 * 24 * h, payload: t.toPayload());
  }

  task(TaskRecord(id: 't1', title: '写周报', importance: TaskImportance.urgent, dueAt: at(-1)));
  task(
    TaskRecord(
      id: 't2',
      title: '0.9 界面重设计',
      importance: TaskImportance.high,
      status: TaskStatus.inProgress,
      startAt: at(-3),
      dueAt: at(0, 18),
      allDay: false,
      items: [
        ProgressItem(id: 'a', title: '令牌', done: true),
        ProgressItem(id: 'b', title: '侧栏', done: true),
        ProgressItem(id: 'c', title: '收件箱', done: true),
        ProgressItem(id: 'd', title: '日历'),
      ],
    ),
  );
  task(TaskRecord(id: 't3', title: '订东京酒店', importance: TaskImportance.medium, dueAt: at(2)));
  task(TaskRecord(id: 't4', title: '发布 0.9 Beta', milestone: true, importance: TaskImportance.high, dueAt: at(14)));
  task(TaskRecord(id: 't5', title: '整理 0.8 反馈', status: TaskStatus.done, completedAt: now - 5 * h));
  // Trash.
  sync.items['x1'] = Item(
    id: 'x1',
    type: 'note',
    revision: 1,
    lifecycle: Lifecycle.trashed,
    createdAt: now - 30 * h,
    updatedAt: now - 2 * h,
    payload: {'title': '旧的会议记录'},
  );
  sync.items['x2'] = Item(
    id: 'x2',
    type: 'message',
    revision: 1,
    lifecycle: Lifecycle.trashed,
    createdAt: now - 50 * h,
    updatedAt: now - 26 * h,
    payload: {'text': '测试消息，可以删掉'},
  );
  return sync;
}

/// Guide lines for the review copy of a screenshot: the shared margins and
/// columns every checked element must sit on.
class _Guides {
  final xs = <double>{};
  final ys = <double>{};
}

typedef _Verify = Future<void> Function(WidgetTester tester, _Guides guides);

void _near(String what, double actual, double expected) =>
    expect(actual, closeTo(expected, 0.5), reason: '$what: $actual != $expected');

Future<void> _shot(
  WidgetTester tester, {
  required String name,
  required Size size,
  required ThemeMode mode,
  bool wallpaper = false,
  bool signedIn = true,
  ShellDestination dest = ShellDestination.inbox,
  _Verify? verify,
}) async {
  // Desktop frames render as Windows (matte panes, compact density); phone
  // frames keep the default Android target.
  final desktopFrame = size.width >= 720;
  debugDefaultTargetPlatformOverride = desktopFrame ? TargetPlatform.windows : null;
  try {
    await _render(
      tester,
      name: name,
      size: size,
      mode: mode,
      wallpaper: wallpaper,
      signedIn: signedIn,
      dest: dest,
      verify: verify,
    );
  } finally {
    // Unmount under the override so teardown does not see a changed platform.
    await tester.pumpWidget(const SizedBox.shrink());
    debugDefaultTargetPlatformOverride = null;
  }
}

Future<void> _render(
  WidgetTester tester, {
  required String name,
  required Size size,
  required ThemeMode mode,
  required bool wallpaper,
  required bool signedIn,
  required ShellDestination dest,
  _Verify? verify,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  if (wallpaper) {
    final path = await tester.runAsync(_wallpaper);
    // Decode before the first frame: an image first requested inside the
    // fake-async test zone never finishes loading.
    await tester.runAsync(() async {
      final done = Completer<void>();
      final stream = FileImage(File(path!)).resolve(ImageConfiguration.empty);
      late final ImageStreamListener listener;
      listener = ImageStreamListener((_, _) {
        stream.removeListener(listener);
        done.complete();
      }, onError: (e, _) => done.completeError(e));
      stream.addListener(listener);
      await done.future;
    });
    await prefs.setString('settings.wallpaper', path!);
  }
  // Signed out renders the real login screen (no session, controller ready).
  final sync = signedIn
      ? _controller(prefs)
      : (SyncController(prefs: prefs, pollInterval: Duration.zero)..ready = true);
  addTearDown(sync.dispose);
  final boundary = GlobalKey();
  await tester.pumpWidget(
    RepaintBoundary(
      key: boundary,
      child: SyncNotesApp(
      initialUiMode: AppUiMode.legacy,
        themeMode: mode,
        prefs: prefs,
        controller: sync,
        requireAuth: true,
        pollInterval: Duration.zero,
      ),
    ),
  );
  await tester.pumpAndSettle();
  if (dest != ShellDestination.inbox) {
    tester.state<AppShellState>(find.byType(AppShell)).select(dest);
    await tester.pumpAndSettle();
  }
  expect(tester.takeException(), isNull);
  final guides = _Guides();
  if (verify != null) await verify(tester, guides);
  if (_outDir.isEmpty) return;
  await tester.runAsync(() async {
    final render = boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await render.toImage(pixelRatio: 1);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    Directory(_outDir).createSync(recursive: true);
    File('$_outDir/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    if (guides.xs.isNotEmpty) {
      // Review copy: red lines on every shared margin / column that was asserted.
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawImage(image, Offset.zero, Paint());
      final line = Paint()
        ..color = const Color(0xCCFF0000)
        ..strokeWidth = 1;
      for (final x in guides.xs) {
        canvas.drawLine(Offset(x, 0), Offset(x, size.height), line);
      }
      for (final y in guides.ys) {
        canvas.drawLine(Offset(0, y), Offset(size.width, y), line);
      }
      final marked = await recorder.endRecording().toImage(size.width.round(), size.height.round());
      final out = await marked.toByteData(format: ui.ImageByteFormat.png);
      Directory('$_outDir/guides').createSync(recursive: true);
      File('$_outDir/guides/$name.png').writeAsBytesSync(out!.buffer.asUint8List());
    }
  });
}

/// Every element that claims a shared edge must sit on it, to 0.5px.
Future<void> _verifyInbox(WidgetTester tester, _Guides g) async {
  final size = tester.view.physicalSize / tester.view.devicePixelRatio;
  final phone = size.width < 720;
  final m = phone ? 16.0 : 24.0;
  final x0 = phone ? 0.0 : 260.0; // main pane left edge
  final paneLeft = x0 + m;
  final paneRight = size.width - m;
  final paneW = paneRight - paneLeft;
  final colW = phone ? paneW : (paneW > LayoutMax.inboxList ? LayoutMax.inboxList : paneW);
  final left = paneLeft + (paneW - colW) / 2;
  final right = left + colW;
  g.xs.addAll([left, right]);
  Rect r(Finder f) => tester.getRect(f.first);
  final page = find.byKey(const Key('pageInbox'));
  Finder inPage(Finder f) => find.descendant(of: page, matching: f);

  final center = (left + right) / 2;
  final status = find.byWidgetPredicate((w) => w.runtimeType.toString() == '_StatusLine');
  final filters = find.byType(PillSegmented<InboxFilter>);
  final toggle = find.byType(PillSegmented<InboxView>);
  final searchBtn = find.byKey(const Key('inboxSearchToggle'));
  if (phone) {
    // M3 center-aligned top app bar: glyphs on the 16dp margin, title centered.
    _near(
      'menu glyph left',
      r(find.descendant(of: find.byKey(const Key('openDrawer')), matching: find.byType(Icon))).left,
      left,
    );
    _near(
      'search glyph right',
      r(find.descendant(of: find.byKey(const Key('narrowSearch')), matching: find.byType(Icon))).right,
      right,
    );
    final t = r(find.descendant(of: find.byKey(const Key('narrowTitle')), matching: find.byType(Text)));
    final block = r(find.byKey(const Key('narrowTitle')));
    _near('app bar title block center', block.center.dx, center);
    expect(t.width, greaterThan(0));
    _near('status center', r(status).center.dx, center);
    expect(find.byKey(const Key('inboxCreate')), findsNothing);
    expect(find.byKey(const Key('inboxComposerAttach')), findsOneWidget);
    final title = r(find.descendant(of: find.byKey(const Key('narrowTitle')), matching: find.text('收件箱')));
    final gap = r(status).top - title.bottom;
    expect(gap, inInclusiveRange(0, 4), reason: 'title to status gap $gap');
    _near('control group center', (r(filters).left + r(toggle).right) / 2, center);
  } else {
    // Stitch 2-line architectural header: title + subtitle status stacked cleanly
    // at paneLeft (sidebar + 24px), controls + 新建 flush at paneRight.
    final titleRect = r(inPage(find.text('收件箱')));
    _near('title left', titleRect.left, paneLeft);
    _near('status left', r(status).left, paneLeft);
    expect(r(status).top, greaterThanOrEqualTo(titleRect.bottom - 1));
    _near('new button right', r(find.byKey(const Key('inboxCreate'))).right, paneRight);
  }
  if (searchBtn.evaluate().isEmpty) {
    expect(find.byKey(const Key('narrowSearch')), findsOneWidget);
  } else {
    expect(r(filters).right, lessThan(r(searchBtn).left));
    expect(r(searchBtn).right, lessThan(r(toggle).left));
    _near('control row baseline', r(filters).center.dy, r(searchBtn).center.dy);
  }
  _near('control row baseline (toggle)', r(filters).center.dy, r(toggle).center.dy);
  g.xs.add(center);
  for (final label in ['文件夹', '今天', '昨天', '已完成']) {
    final f = find.descendant(of: find.byType(SliverPersistentHeader), matching: find.text(label));
    if (f.evaluate().isNotEmpty && label != '已完成') _near('section "$label" left', r(f).left, left);
  }
  // Cards: same edges, same icon column, same title column, same time column.
  final cards = find.descendant(of: page, matching: find.byType(SurfaceCard)).evaluate().toList();
  expect(cards.length, greaterThan(2));
  for (final c in cards) {
    final rect = tester.getRect(find.byWidget(c.widget));
    if (rect.top > size.height) continue;
    _near('card left', rect.left, left);
    _near('card right', rect.right, right);
  }
  double? iconX, titleX, timeRight, leadX;
  for (final id in ['f1', 'm1', 'n1', 'm2', 'file1']) {
    final row = find.byKey(Key('inboxItem-$id'));
    if (row.evaluate().isEmpty) continue;
    final tile = find.descendant(of: row, matching: find.byType(Icon)).first;
    final title = find.byKey(Key('inboxTitle-$id'));
    final time = find.byKey(Key(id == 'f1' ? 'inboxChevron-$id' : 'inboxTime-$id'));
    final lead = find.byKey(Key('inboxLead-$id'));
    final mt = phone ? Metrics.mobile : Metrics.desktop;
    double inkRight(Finder f) => r(f).right - (id == 'f1' ? (mt.icon + 4) * 0.36 : 0);
    leadX ??= r(lead).left;
    iconX ??= r(tile).left;
    titleX ??= r(title).left;
    timeRight ??= inkRight(time);
    _near('lead column ($id)', r(lead).left, leadX);
    _near('icon column ($id)', r(tile).left, iconX);
    _near('title column ($id)', r(title).left, titleX);
    _near('time right ($id)', inkRight(time), timeRight);
    _near('title from card edge ($id)', r(title).left - left, mt.rowPadH + mt.leadTile + mt.leadGap);
    expect(find.descendant(of: row, matching: find.byType(Checkbox)), findsNothing);
  }
  g.xs.addAll([iconX!, titleX!, timeRight!, leadX!]);
  final composer = find.byWidgetPredicate((w) => w.runtimeType.toString() == '_Composer');
  if (composer.evaluate().isNotEmpty) {
    if (phone) {
      _near('composer left', r(composer).left, left);
      _near('composer right', r(composer).right, right);
    } else {
      final compW = colW > LayoutMax.composer ? LayoutMax.composer : colW;
      _near('composer center', r(composer).center.dx, center);
      _near('composer width', r(composer).width, compW);
    }
  }
  if (!phone) {
    // Sidebar: surfaces x=10, glyphs x=20, labels x=50.
    g.xs.addAll([10, 20, 50]);
    for (final d in [ShellDestination.inbox, ShellDestination.tasks, ShellDestination.calendar]) {
      final nav = find.byKey(Key(d.keyName));
      _near('${d.name} surface left', r(nav).left, 10);
      _near('${d.name} glyph left', r(find.descendant(of: nav, matching: find.byType(Icon))).left, 20);
    }
    final search = find.byKey(const Key('sidebarQuickSwitch'));
    _near('sidebar search surface left', r(search).left, 10);
    _near('sidebar search glyph left', r(find.descendant(of: search, matching: find.byType(Icon))).left, 20);
    _near('sidebar avatar left', r(find.byKey(const Key('sidebarAvatar'))).left, 10);
    _near('sidebar account name left', r(find.byKey(const Key('sidebarAccount'))).left, 50);
    _near('工作区页面 label left', r(find.text('工作区页面')).left, 20);
    _near(
      'nav label left',
      r(find.descendant(of: find.byKey(Key(ShellDestination.inbox.keyName)), matching: find.byType(Text))).left,
      50,
    );
    _near(
      'page glyph left',
      r(find.descendant(of: find.byKey(const Key('pageTree-n2')), matching: find.byType(Icon))).left,
      20,
    );
    for (final id in ['n1', 'p2', 'n2']) {
      _near('page $id surface left', r(find.byKey(Key('pageTree-$id'))).left, 10);
    }
  }
}

void main() {
  setUpAll(_loadIconFonts);

  const desktop = Size(1280, 720);
  const phone = Size(412, 915);

  testWidgets(
    'desktop inbox, light',
    (t) => _shot(t, name: 'desktop-inbox-light', verify: _verifyInbox, size: desktop, mode: ThemeMode.light),
  );
  testWidgets(
    'desktop inbox, dark',
    (t) => _shot(t, name: 'desktop-inbox-dark', verify: _verifyInbox, size: desktop, mode: ThemeMode.dark),
  );
  testWidgets(
    'desktop inbox, light + wallpaper',
    (t) => _shot(
      t,
      name: 'desktop-inbox-light-wallpaper',
      verify: _verifyInbox,
      size: desktop,
      mode: ThemeMode.light,
      wallpaper: true,
    ),
  );
  testWidgets(
    'desktop inbox, dark + wallpaper',
    (t) => _shot(
      t,
      name: 'desktop-inbox-dark-wallpaper',
      verify: _verifyInbox,
      size: desktop,
      mode: ThemeMode.dark,
      wallpaper: true,
    ),
  );
  testWidgets(
    'phone inbox, light',
    (t) => _shot(t, name: 'phone-inbox-light', verify: _verifyInbox, size: phone, mode: ThemeMode.light),
  );
  testWidgets(
    'phone inbox, dark + wallpaper',
    (t) => _shot(
      t,
      name: 'phone-inbox-dark-wallpaper',
      verify: _verifyInbox,
      size: phone,
      mode: ThemeMode.dark,
      wallpaper: true,
    ),
  );
  for (final dest in [
    ShellDestination.tasks,
    ShellDestination.calendar,
    ShellDestination.settings,
    ShellDestination.transfers,
    ShellDestination.trash,
  ]) {
    testWidgets(
      'desktop ${dest.name}, light',
      (t) => _shot(t, name: 'desktop-${dest.name}-light', size: desktop, mode: ThemeMode.light, dest: dest),
    );
    testWidgets(
      'desktop ${dest.name}, dark',
      (t) => _shot(t, name: 'desktop-${dest.name}-dark', size: desktop, mode: ThemeMode.dark, dest: dest),
    );
  }
  testWidgets(
    'phone calendar, light',
    (t) => _shot(t, name: 'phone-calendar-light', size: phone, mode: ThemeMode.light, dest: ShellDestination.calendar),
  );
  testWidgets(
    'phone calendar, dark',
    (t) => _shot(t, name: 'phone-calendar-dark', size: phone, mode: ThemeMode.dark, dest: ShellDestination.calendar),
  );
  for (final dest in [ShellDestination.tasks, ShellDestination.settings]) {
    testWidgets(
      'phone ${dest.name}, light',
      (t) => _shot(t, name: 'phone-${dest.name}-light', size: phone, mode: ThemeMode.light, dest: dest),
    );
  }
  testWidgets(
    'desktop calendar, dark + wallpaper',
    (t) => _shot(
      t,
      name: 'desktop-calendar-dark-wallpaper',
      size: desktop,
      mode: ThemeMode.dark,
      wallpaper: true,
      dest: ShellDestination.calendar,
    ),
  );
  testWidgets(
    'login, light',
    (t) => _shot(t, name: 'desktop-login-light', size: desktop, mode: ThemeMode.light, signedIn: false),
  );
  testWidgets(
    'login phone, dark',
    (t) => _shot(t, name: 'phone-login-dark', size: phone, mode: ThemeMode.dark, signedIn: false),
  );
}

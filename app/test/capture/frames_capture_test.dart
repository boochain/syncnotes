// 设计验收用逐帧截图（不属于常规测试）：CAPTURE_DIR=/abs/out flutter test test/capture/frames_capture_test.dart
// 加载真实字体，按固定时间点 pump 动画并把整窗渲染成 PNG，供 docs/design-audit/ 拼成帧条。
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncnotes/blocks/builtin_types.dart';
import 'package:syncnotes/main.dart';
import 'package:syncnotes/services/settings.dart';
import 'package:syncnotes/sync/local_store.dart';
import 'package:syncnotes/ui/ds.dart';
import 'package:syncnotes/ui/motion.dart';

import '../fake_channel.dart';

final outDir = Platform.environment['CAPTURE_DIR'];
const times = [0, 16, 33, 50, 83, 116, 150, 200, 250, 300, 400, 550];

Future<void> loadFont(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) {
    l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
  }
  await l.load();
}

Map<String, dynamic> blk(String id, String kind, String title, Map<String, dynamic> p, int seq, {String? parent}) => {
  'id': id,
  'kind': kind,
  'title': title,
  'payload': p,
  'parent_id': parent,
  'viewed_mode': 'per_device',
  'viewed_global': false,
  'created_at': 1764000000000 + seq * 60000,
  'updated_at': 1764000000000 + seq * 60000,
  'created_by': 'other',
  'deleted': false,
  'seq': seq,
};

void main() {
  setUpAll(() async {
    registerBuiltinTypes();
    if (outDir == null) return;
    final flutterRoot =
        Platform.environment['FLUTTER_ROOT'] ?? File(Platform.resolvedExecutable).parent.parent.parent.parent.parent.parent.path;
    final bundled = [
      'assets/fonts/NotoSansSC-Regular.ttf',
      'assets/fonts/NotoSansSC-Medium.ttf',
      'assets/fonts/NotoSansSC-SemiBold.ttf',
    ];
    await loadFont('Noto Sans SC', bundled);
    await loadFont('Noto Sans', bundled);
    await loadFont('Roboto', ['$flutterRoot/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf']);
    // 回退链里的系统字体名在测试环境里统一落到随包 Noto Sans SC，避免豆腐块
    for (final fam in ['Segoe UI', 'Microsoft YaHei UI', 'Microsoft JhengHei UI', 'PingFang SC', 'HarmonyOS Sans SC', 'MiSans', 'Noto Sans CJK SC', 'Source Han Sans SC']) {
      await loadFont(fam, bundled);
    }
    await loadFont('MaterialIcons', ['$flutterRoot/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']);
    final home = Platform.environment['HOME'];
    await loadFont('packages/cupertino_icons/CupertinoIcons', [
      '$home/.pub-cache/hosted/pub.dev/cupertino_icons-1.0.9/assets/CupertinoIcons.ttf',
    ]);
  });

  final rootKey = GlobalKey();

  Future<void> shot(WidgetTester tester, String name) async {
    final b = rootKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final img = await b.toImage(pixelRatio: 1);
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      final f = File('$outDir/$name.png')..createSync(recursive: true);
      f.writeAsBytesSync(png!.buffer.asUint8List());
    });
  }

  Future<void> frames(WidgetTester tester, String dir, Future<void> Function() trigger) async {
    await trigger();
    var t = 0;
    for (final at in times) {
      await tester.pump(Duration(milliseconds: at - t));
      t = at;
      await shot(tester, '$dir/${at.toString().padLeft(3, '0')}');
    }
    await tester.pumpAndSettle();
  }

  Future<FakeChannel> pumpApp(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({'server': 'h:1', 'token': 'tok', 'username': 'bill', 'device_id': 'dev-c'});
    final settings = await Settings.load();
    final chans = <FakeChannel>[];
    await tester.pumpWidget(
      RepaintBoundary(
        key: rootKey,
        child: SyncNotesApp(
          settings: settings,
          store: MemoryStore(),
          channelFactory: (_) {
            final f = FakeChannel();
            chans.add(f);
            return f;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    final ch = chans.first;
    ch.serverSend({'type': 'auth_ok', 'user_id': 'u', 'username': 'bill'});
    await tester.pump(const Duration(milliseconds: 50));
    var s = 0;
    void send(String id, String kind, String title, Map<String, dynamic> p, {String? parent}) =>
        ch.serverSend({'type': 'block_update', 'block': blk(id, kind, title, p, ++s, parent: parent)});
    send('p1', 'page', '产品周会', {'icon': '📒', 'order': 1000, 'cover': 'blue'});
    send('t1', 'text', '', {'type': 'h1', 'text': '本周目标', 'order': 1}, parent: 'p1');
    send('t2', 'text', '', {'type': 'todo', 'text': '完成 v0.8.4 动效验收', 'checked': true, 'order': 2}, parent: 'p1');
    send('t3', 'text', '', {'type': 'todo', 'text': '网页版与 App 功能对齐', 'order': 3}, parent: 'p1');
    send('t4', 'text', '', {'type': 'callout', 'text': '所有退出动画都是进入的倒放', 'icon': '💡', 'order': 4}, parent: 'p1');
    send('m1', 'message', '晚上 8 点同步一下发布进度', {'text': '晚上 8 点同步一下发布进度'});
    send('m2', 'message', '服务器已升级到最新版本', {'text': '服务器已升级到最新版本'});
    send('n1', 'note', '读书笔记：设计系统', {'markdown': '# 读书笔记：设计系统\n\n- 动效要连贯\n- 卡片不贴边\n- 局部弹层透出下层'});
    send('n2', 'note', '采购清单', {'markdown': '# 采购清单\n\n- 显示器支架\n- 键盘'});
    send('f1', 'file', '设计稿-v084.fig', {'name': '设计稿-v084.fig', 'size': 4823112});
    send('d1', 'folder', '项目资料', {});
    send('m3', 'message', '文件夹里的消息', {'text': '文件夹里的消息'}, parent: 'd1');
    ch.serverSend({'type': 'sync_complete', 'latest_seq': s});
    await tester.pumpAndSettle();
    return ch;
  }

  for (final (tag, size) in [('phone', const Size(390, 844)), ('desktop', const Size(1280, 800))]) {
    testWidgets('capture $tag', (tester) async {
      await pumpApp(tester, size);
      await shot(tester, '$tag/home');
      // 0. 从左侧栏打开：宽屏共享轴切换 / 窄屏先瞬间收起抽屉再滑入，不能闪屏或错位
      if (tag == 'phone') {
        await tester.tap(find.byKey(const Key('menuButton')));
        await tester.pumpAndSettle();
      }
      await frames(tester, '$tag/sidebar-in', () async {
        await tester.tap(find.byKey(const Key('sidebarSettings')));
      });
      await frames(tester, '$tag/sidebar-out', () async {
        await tester.binding.handlePopRoute();
      });
      if (tag == 'desktop') {
        await frames(tester, '$tag/sidebar-page-in', () async {
          await tester.tap(find.text('产品周会').first);
        });
        await frames(tester, '$tag/sidebar-page-out', () async {
          await tester.tap(find.byKey(const Key('sidebarInbox')));
        });
      }
      // 1. 笔记全屏页：从被点的卡片容器变换展开，返回时倒放
      final card = find.text('读书笔记：设计系统').first;
      await frames(tester, '$tag/note-in', () async {
        await tester.tap(card);
      });
      await frames(tester, '$tag/note-out', () async {
        await tester.binding.handlePopRoute();
      });
      // 2. 卡片菜单：从锚点缩放出现，下层内容保持可见
      await frames(tester, '$tag/menu-in', () async {
        await tester.tap(find.byKey(const Key('quickNewButton')));
      });
      await frames(tester, '$tag/menu-out', () async {
        await tester.binding.handlePopRoute();
      });
      // 3. 手机抽屉 / 桌面任务编辑底部面板
      if (tag == 'phone') {
        await frames(tester, '$tag/drawer-in', () async {
          await tester.tap(find.byKey(const Key('menuButton')));
        });
        await frames(tester, '$tag/drawer-out', () async {
          await tester.binding.handlePopRoute();
        });
      }
      // 手机长按出底部面板；桌面右键在指针处弹出锚定菜单
      await frames(tester, '$tag/ctx-in', () async {
        final msg = find.text('晚上 8 点同步一下发布进度').first;
        if (tag == 'phone') {
          await tester.longPress(msg);
        } else {
          await tester.tap(msg, buttons: kSecondaryButton);
        }
      });
      await frames(tester, '$tag/ctx-out', () async {
        await tester.binding.handlePopRoute();
      });
      // 4. 确认对话框（真实 confirmDanger）：从触发点放大，后面内容可见
      final ctx = tester.element(find.text('产品周会').first);
      await frames(tester, '$tag/dialog-in', () async {
        confirmDanger(ctx, title: '删除这条记录？', message: '会移到回收站，可以随时恢复。');
      });
      await frames(tester, '$tag/dialog-out', () async {
        await tester.binding.handlePopRoute();
      });
      // 5. 底部面板（showCardSheet）：从底边滑入，离边 12/24
      await frames(tester, '$tag/sheet-in', () async {
        showCardSheet<void>(
          context: ctx,
          builder: (c) => const Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(leading: Icon(Icons.copy), title: Text('复制')),
              ListTile(leading: Icon(Icons.edit), title: Text('编辑')),
              ListTile(leading: Icon(Icons.drive_file_move), title: Text('移动到…')),
            ],
          ),
        );
      });
      await frames(tester, '$tag/sheet-out', () async {
        await tester.binding.handlePopRoute();
      });
    }, skip: outDir == null);
  }
}

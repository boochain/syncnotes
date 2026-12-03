# SyncNotes 客户端（v0.9 重写）

这一目录是 Android、Windows、Linux 和 Flutter Web 共用的客户端。

当前分支只包含外壳与设计基础，完整功能按 `docs/v0.9-rebuild.md` 分期迁入。上一份可发布的客户端在 Git 标签 `v0.8.5`。

```bash
flutter pub get
flutter analyze
flutter test
flutter build web --wasm --release   # 网页正式产物，目标 60fps，不宣称 120fps
```

设计规则见 `docs/v0.9-design-system.md`，网页构建见 `docs/v0.9-flutter-web.md`。

Android 包名保持 `com.frec86.syncnotes`，正式签名证书沿用 `android/app/syncnotes-release.p12`。前台服务、托盘等插件将在后续平台里程碑再接入。

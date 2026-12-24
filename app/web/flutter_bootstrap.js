{{flutter_js}}
{{flutter_build_config}}

(function () {
  var sub = document.getElementById('sn-splash-sub');
  if (sub) sub.textContent = '正在载入渲染引擎…';
})();

_flutter.loader.load({
  config: {
    // Serve CanvasKit / Skwasm strictly from our own origin so restricted
    // networks never hang waiting on www.gstatic.com.
    canvasKitBaseUrl: 'canvaskit/',
  },
  onEntrypointLoaded: async function (engineInitializer) {
    var sub = document.getElementById('sn-splash-sub');
    if (sub) sub.textContent = '正在初始化工作区…';
    var appRunner = await engineInitializer.initializeEngine({
      canvasKitBaseUrl: 'canvaskit/',
    });
    await appRunner.runApp();
  },
});

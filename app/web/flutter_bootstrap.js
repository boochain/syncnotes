{{flutter_js}}
{{flutter_build_config}}

_flutter.loader.load({
  config: {
    // Serve CanvasKit / Skwasm strictly from our own origin so restricted
    // networks never hang waiting on www.gstatic.com.
    canvasKitBaseUrl: 'canvaskit/',
  },
});

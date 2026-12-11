import 'package:flutter/widgets.dart';

import '../theme/motion.dart';

/// Insert / remove / move motion for keyed lists built with plain builders.
///
/// Call [merge] with the next rows on every build. It returns the rows to
/// draw: the next rows plus "leaving" ghosts at their old index. A row that
/// changed position (for example a task that was completed and sorted to the
/// bottom) leaves from its old index and enters at the new one (M3: fade, no
/// cross-list slide). Ghosts are dropped after [Motion.listRemove].
class KeyedListMotion<T> {
  KeyedListMotion(this.keyOf);

  final String Function(T) keyOf;
  List<String> _lastKeys = const [];
  Map<String, T> _lastByKey = const {};
  final Set<String> _entering = {};
  final Map<String, ({T item, int index})> _leaving = {};
  bool _primed = false;
  VoidCallback? _rebuild;
  Object? _scope;

  /// Ghost key for a leaving row (it can coexist with the same row entering).
  static String ghostKey(String key) => 'leaving:$key';

  bool isEntering(String key) => _entering.contains(key);
  bool isLeaving(String rowKey) => rowKey.startsWith('leaving:');

  /// [rebuild] is called once the ghosts are gone. [enabled] false (reduced
  /// motion) skips all of it.
  /// [scope] names what the list shows (filter, folder, query). When it
  /// changes the content is swapped without row motion.
  List<({T item, String key})> merge(
    List<T> next, {
    required VoidCallback rebuild,
    bool enabled = true,
    Object? scope,
  }) {
    if (scope != _scope) {
      _scope = scope;
      _primed = false;
      _leaving.clear();
    }
    _rebuild = rebuild;
    final keys = [for (final r in next) keyOf(r)];
    _entering.clear();
    if (_primed && enabled) {
      final nextIndex = {for (var i = 0; i < keys.length; i++) keys[i]: i};
      final oldOrderOfNext = [
        for (final k in keys)
          if (_lastByKey.containsKey(k)) k,
      ];
      final oldOrder = [
        for (final k in _lastKeys)
          if (nextIndex.containsKey(k)) k,
      ];
      for (var i = 0; i < _lastKeys.length; i++) {
        final k = _lastKeys[i];
        if (!nextIndex.containsKey(k)) _leaving[k] = (item: _lastByKey[k] as T, index: i);
      }
      for (final k in keys) {
        if (!_lastByKey.containsKey(k)) _entering.add(k);
      }
      // Moved rows: relative order changed among rows present in both lists.
      for (var i = 0; i < oldOrderOfNext.length; i++) {
        if (oldOrderOfNext[i] != oldOrder[i]) {
          final k = oldOrderOfNext[i];
          final oldIdx = _lastKeys.indexOf(k);
          final newIdx = nextIndex[k]!;
          if ((oldIdx - newIdx).abs() > 1) {
            _leaving[k] = (item: _lastByKey[k] as T, index: oldIdx);
            _entering.add(k);
          }
        }
      }
    }
    _primed = true;
    _lastKeys = keys;
    _lastByKey = {for (final r in next) keyOf(r): r};
    final out = [for (final r in next) (item: r, key: keyOf(r))];
    final ghosts = _leaving.entries.toList()..sort((a, b) => a.value.index.compareTo(b.value.index));
    for (final g in ghosts) {
      out.insert(g.value.index.clamp(0, out.length), (item: g.value.item, key: ghostKey(g.key)));
    }
    return out;
  }

  /// A ghost finished collapsing: drop it and rebuild once.
  void gone(String rowKey) {
    final k = rowKey.replaceFirst('leaving:', '');
    if (_leaving.remove(k) != null) _rebuild?.call();
  }

  void dispose() => _rebuild = null;
}

/// Size + fade for one row. Entering: grows and fades in (M3 medium1,
/// emphasized decelerate). Leaving: collapses and fades out (short4,
/// emphasized accelerate) and ignores input.
class MotionRow extends StatefulWidget {
  const MotionRow({super.key, required this.child, this.entering = false, this.leaving = false, this.onGone});

  final VoidCallback? onGone;

  final Widget child;
  final bool entering;
  final bool leaving;

  @override
  State<MotionRow> createState() => _MotionRowState();
}

class _MotionRowState extends State<MotionRow> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this);
  // Fixed at mount: later rebuilds of the list must not cut an animation.
  late final bool _entering = widget.entering && !widget.leaving;
  late final bool _leaving = widget.leaving;
  bool _settled = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_leaving) {
        _c
          ..value = 1
          ..duration = Motion.of(context, Motion.listRemove);
        _c.reverse().whenComplete(() {
          if (mounted) widget.onGone?.call();
        });
      } else if (_entering) {
        _c
          ..value = 0
          ..duration = Motion.of(context, Motion.listInsert);
        _c.forward().whenComplete(() {
          if (mounted) setState(() => _settled = true);
        });
      }
    });
    _c.value = _leaving || !_entering ? 1 : 0;
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if ((!_entering && !_leaving) || _settled) return widget.child;
    final curve = _leaving ? MotionCurves.emphasizedAccelerate.flipped : MotionCurves.emphasizedDecelerate;
    final a = CurvedAnimation(parent: _c, curve: curve);
    return IgnorePointer(
      ignoring: _leaving,
      child: SizeTransition(
        sizeFactor: a,
        alignment: Alignment.topCenter,
        child: FadeTransition(opacity: a, child: widget.child),
      ),
    );
  }
}

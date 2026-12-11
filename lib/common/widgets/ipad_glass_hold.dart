import 'dart:async';
import 'dart:math' as math;

import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

@immutable
class IpadGlassItem {
  const IpadGlassItem({required this.id, required this.label});
  final String id;
  final String label;
}

class IpadGlassFeature extends StatefulWidget {
  const IpadGlassFeature({
    super.key,
    required this.fallback,
    required this.builder,
    this.sidebar = false,
    this.enabled,
  });
  static const channelName = 'com.ngbyspy.piliplus/ipad_glass_hold';
  static const viewType = '$channelName/view';
  static Future<bool> isSupported() async {
    if (defaultTargetPlatform != TargetPlatform.iOS) return false;
    try {
      return await const MethodChannel(channelName)
              .invokeMethod<bool>('isSupported') ??
          false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  final Widget fallback;
  final WidgetBuilder builder;
  final bool sidebar;
  final bool? enabled;
  @override
  State<IpadGlassFeature> createState() => _IpadGlassFeatureState();
}

class _IpadGlassFeatureState extends State<IpadGlassFeature> {
  late final _supported = IpadGlassFeature.isSupported();
  Widget _build(bool enabled) => !enabled
      ? widget.fallback
      : FutureBuilder<bool>(
          future: _supported,
          builder: (context, snapshot) =>
              snapshot.data == true ? widget.builder(context) : widget.fallback,
        );
  @override
  Widget build(BuildContext context) {
    if (defaultTargetPlatform != TargetPlatform.iOS) return widget.fallback;
    if (widget.enabled case final enabled?) return _build(enabled);
    return StreamBuilder(
      stream: GStorage.setting.watch(
        key: widget.sidebar
            ? SettingBoxKey.ipadGlassSidebar
            : SettingBoxKey.ipadGlassTabs,
      ),
      builder: (context, _) =>
          _build(widget.sidebar ? Pref.ipadGlassSidebar : Pref.ipadGlassTabs),
    );
  }
}

class IpadGlassGeometry {
  const IpadGlassGeometry(this.rects, this.scrollPosition);
  final List<Rect?> rects;
  final ScrollPosition? scrollPosition;

  /// Measures the existing controls. No second label layout or recreated bar.
  static IpadGlassGeometry measure(
    BuildContext root,
    List<BuildContext?> anchors,
    Axis axis,
  ) {
    final rootBox = root.findRenderObject();
    if (rootBox is! RenderBox || !rootBox.hasSize) {
      return const IpadGlassGeometry([], null);
    }
    ScrollPosition? position;
    final rects = <Rect?>[];
    for (final anchor in anchors) {
      if (anchor == null) {
        rects.add(null);
        continue;
      }
      BuildContext hitContext = anchor;
      var foundHit = false;
      anchor.visitAncestorElements((ancestor) {
        if (identical(ancestor, root)) return false;
        if (ancestor.widget is InkResponse) {
          hitContext = ancestor;
          foundHit = true;
          return false;
        }
        return true;
      });
      if (!foundHit) {
        void findHit(Element element) {
          if (foundHit) return;
          if (element.widget is InkResponse) {
            hitContext = element;
            foundHit = true;
            return;
          }
          element.visitChildren(findHit);
        }

        (anchor as Element).visitChildren(findHit);
      }
      final box = hitContext.findRenderObject();
      rects.add(
        box is RenderBox && box.attached && box.hasSize
            ? MatrixUtils.transformRect(
                box.getTransformTo(rootBox),
                Offset.zero & box.size,
              )
            : null,
      );
      final scroll = Scrollable.maybeOf(hitContext);
      if (scroll != null &&
          axisDirectionToAxis(scroll.position.axisDirection) == axis) {
        position ??= scroll.position;
      }
    }
    return IpadGlassGeometry(rects, position);
  }

  static List<BuildContext?> widgetAnchors(
    BuildContext root,
    List<Widget> widgets,
  ) {
    final anchors = List<BuildContext?>.filled(widgets.length, null);
    void visit(Element element) {
      final index = widgets.indexWhere(
        (widget) => identical(widget, element.widget),
      );
      if (index >= 0) anchors[index] = element;
      element.visitChildren(visit);
    }

    (root as Element).visitChildren(visit);
    return anchors;
  }
}

/// Original Flutter controls stay mounted and paint exactly as before. A single
/// transparent UIKit view draws one temporary native lens during a hold only.
class IpadGlassHold extends StatefulWidget {
  const IpadGlassHold({
    super.key,
    required this.child,
    required this.items,
    required this.selectedId,
    required this.geometry,
    required this.onSelected,
    this.axis = Axis.horizontal,
  });
  final Widget child;
  final List<IpadGlassItem> items;
  final String selectedId;
  final IpadGlassGeometry Function(BuildContext root) geometry;
  final ValueChanged<String> onSelected;
  final Axis axis;
  static const holdDuration = Duration(milliseconds: 180);
  @override
  State<IpadGlassHold> createState() => _IpadGlassHoldState();
}

class _IpadGlassHoldState extends State<IpadGlassHold>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final _boxKey = GlobalKey();
  MethodChannel? _channel;
  ScrollPosition? _scroll;
  late final Ticker _ticker;
  List<Rect?> _rects = [];
  Rect? _lens;
  Offset? _point;
  String? _preview;
  bool _active = false;
  bool _releasing = false;
  int _releaseGeneration = 0;
  bool _failed = false;
  bool _queued = false;
  bool _measureQueued = false;
  Duration _elapsed = Duration.zero;
  double _velocity = 0;
  bool _dark = false;
  bool _reduceMotion = false;
  Size? _mediaSize;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ticker = createTicker(_scrollTick);
  }

  RenderBox? get _box =>
      _boxKey.currentContext?.findRenderObject() as RenderBox?;
  Rect get _bounds =>
      _box == null || !_box!.hasSize ? Rect.zero : Offset.zero & _box!.size;
  Offset _local(Offset global) => _box!.globalToLocal(global);
  double _coordinate(Offset point) =>
      widget.axis == Axis.horizontal ? point.dx : point.dy;
  double _center(Rect rect) => _coordinate(rect.center);

  void _measure() {
    final root = _boxKey.currentContext;
    if (root == null) return;
    final data = widget.geometry(root);
    _rects = data.rects.length == widget.items.length ? data.rects : [];
    if (!identical(_scroll, data.scrollPosition)) {
      _scroll?.removeListener(_scrollChanged);
      _scroll = data.scrollPosition;
      _scroll?.addListener(_scrollChanged);
    }
  }

  List<int> get _visible => [
    for (var i = 0; i < _rects.length; i++)
      if (_rects[i] case final rect? when !rect.intersect(_bounds).isEmpty) i,
  ];
  int? _hit(Offset point) {
    for (final i in _visible) {
      if (_rects[i]!.contains(point)) return i;
    }
    return null;
  }

  bool _canStart(Offset global) {
    if (_failed || _channel == null || _box == null) return false;
    _measure();
    return _hit(_local(global)) != null;
  }

  bool _inside(Offset point) => _bounds.inflate(24).contains(point);

  void _start(LongPressStartDetails details) {
    _measure();
    if (_hit(details.localPosition) == null) return;
    _active = true;
    _move(details.localPosition);
  }

  void _move(Offset point) {
    if (!_active) return;
    _point = point;
    final visible = _visible
      ..sort((a, b) => _center(_rects[a]!).compareTo(_center(_rects[b]!)));
    if (visible.isEmpty || !_inside(point)) {
      _lens = null;
      _preview = null;
      _velocity = 0;
      _ticker.stop();
      _queueSync();
      return;
    }
    final coordinate = _coordinate(point);
    final nearest = visible.reduce(
      (a, b) =>
          (coordinate - _center(_rects[a]!)).abs() <=
              (coordinate - _center(_rects[b]!)).abs()
          ? a
          : b,
    );
    _preview = widget.items[nearest].id;
    var first = visible.first;
    var second = first;
    for (final index in visible) {
      if (_center(_rects[index]!) <= coordinate) first = index;
      if (_center(_rects[index]!) >= coordinate) {
        second = index;
        break;
      }
      second = index;
    }
    final a = _rects[first]!;
    final b = _rects[second]!;
    final span = _center(b) - _center(a);
    final t = span == 0
        ? 0.0
        : ((coordinate - _center(a)) / span).clamp(0.0, 1.0);
    final rect = Rect.lerp(a, b, t)!;
    final center = coordinate.clamp(
      _center(_rects[visible.first]!),
      _center(_rects[visible.last]!),
    );
    _lens = _lensRect(
      rect,
      center: widget.axis == Axis.horizontal
          ? Offset(center, rect.center.dy)
          : Offset(rect.center.dx, center),
    );
    final extent = widget.axis == Axis.horizontal
        ? _bounds.width
        : _bounds.height;
    final physical = coordinate < 24
        ? -((24 - coordinate) / 24).clamp(0.0, 1.0)
        : coordinate > extent - 24
        ? ((coordinate - extent + 24) / 24).clamp(0.0, 1.0)
        : 0.0;
    final reversed =
        _scroll?.axisDirection == AxisDirection.left ||
        _scroll?.axisDirection == AxisDirection.up;
    _velocity = physical * (reversed ? -320 : 320);
    if (_velocity != 0 && _scroll != null) {
      if (!_ticker.isActive) {
        _elapsed = Duration.zero;
        _ticker.start();
      }
    } else {
      _ticker.stop();
    }
    _queueSync();
  }

  Rect _lensRect(Rect rect, {Offset? center}) => Rect.fromCenter(
    center: center ?? rect.center,
    width: math.max(8, rect.width - 4),
    height: math.max(8, rect.height - 8),
  );

  void _end(LongPressEndDetails details) {
    if (!_active) return;
    _move(details.localPosition);
    final id = _preview;
    final index = widget.items.indexWhere((item) => item.id == id);
    final rect = index >= 0 && index < _rects.length ? _rects[index] : null;
    if (id == null || rect == null) {
      _cancel();
    } else {
      _finish(id, _lensRect(rect));
    }
  }

  Future<void> _finish(String id, Rect rect) async {
    final channel = _channel;
    if (channel == null) {
      _cancel();
      return;
    }
    final generation = ++_releaseGeneration;
    _clearTracking();
    _releasing = true;
    try {
      // UIKit owns spring timing and glass dematerialization. Commit only after
      // it confirms that the lens has disappeared, never from a Dart timer.
      final completed = await channel
          .invokeMethod<bool>('finish', {
            ..._configuration(),
            'rect': [rect.left, rect.top, rect.width, rect.height],
          })
          .timeout(const Duration(seconds: 2));
      if (!mounted || generation != _releaseGeneration || !_releasing) return;
      _releasing = false;
      if (completed == true && widget.items.any((item) => item.id == id)) {
        widget.onSelected(id);
      }
    } on PlatformException {
      if (generation == _releaseGeneration && mounted) _fail();
    } on MissingPluginException {
      if (generation == _releaseGeneration && mounted) _fail();
    } on TimeoutException {
      if (generation == _releaseGeneration && mounted) _fail();
    }
  }

  void _clearTracking() {
    _active = false;
    _lens = null;
    _preview = null;
    _point = null;
    _velocity = 0;
    _ticker.stop();
  }

  void _cancel() {
    final wasInteracting = _active || _releasing;
    ++_releaseGeneration;
    _releasing = false;
    _clearTracking();
    if (wasInteracting) _sync();
  }

  void _scrollTick(Duration elapsed) {
    final dt = (elapsed - _elapsed).inMicroseconds.clamp(0, 32000) / 1000000;
    _elapsed = elapsed;
    final scroll = _scroll;
    if (!_active || scroll == null || !scroll.hasContentDimensions) {
      _ticker.stop();
      return;
    }
    final next = (scroll.pixels + _velocity * dt).clamp(
      scroll.minScrollExtent,
      scroll.maxScrollExtent,
    );
    if (next != scroll.pixels) scroll.jumpTo(next);
  }

  void _scrollChanged() {
    if (!_active || _measureQueued) return;
    _measureQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measureQueued = false;
      if (!mounted || !_active) return;
      _measure();
      if (_point case final point?) _move(point);
    });
  }

  Map<String, Object?> _configuration() => {
    'active': _active && _lens != null,
    'rect': _lens == null
        ? null
        : [_lens!.left, _lens!.top, _lens!.width, _lens!.height],
    'dark': _dark,
    'reduceMotion': _reduceMotion,
  };
  Future<void> _sync() async {
    final channel = _channel;
    if (channel == null || !mounted || _releasing) return;
    try {
      await channel.invokeMethod<void>('update', _configuration());
    } on PlatformException {
      _fail();
    } on MissingPluginException {
      _fail();
    }
  }

  void _fail() {
    if (!mounted || _failed) return;
    _cancel();
    setState(() => _failed = true);
  }

  void _queueSync() {
    if (_queued) return;
    _queued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _queued = false;
      if (mounted) _sync();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _dark = Theme.of(context).brightness == Brightness.dark;
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    final size = MediaQuery.sizeOf(context);
    if (_mediaSize != null && size != _mediaSize) _cancel();
    _mediaSize = size;
    if (ModalRoute.of(context)?.isCurrent == false) _cancel();
    _queueSync();
  }

  @override
  void didUpdateWidget(IpadGlassHold oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedId != widget.selectedId ||
        !listEquals(
          oldWidget.items.map((i) => i.id).toList(),
          widget.items.map((i) => i.id).toList(),
        )) {
      _cancel();
    } else if (_active) {
      _scrollChanged();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _cancel();
  }

  @override
  void deactivate() {
    _cancel();
    super.deactivate();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _scroll?.removeListener(_scrollChanged);
    _ticker.dispose();
    _channel = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) return widget.child;
    return Listener(
      onPointerDown: (_) {
        // A new tap/hold supersedes a release that has not committed yet.
        if (_releasing) _cancel();
      },
      onPointerCancel: (_) => _cancel(),
      child: RawGestureDetector(
        behavior: HitTestBehavior.translucent,
        gestures: {
          _IpadHoldRecognizer:
              GestureRecognizerFactoryWithHandlers<_IpadHoldRecognizer>(
                () => _IpadHoldRecognizer(_canStart),
                (recognizer) => recognizer
                  ..canStart = _canStart
                  ..onLongPressStart = _start
                  ..onLongPressMoveUpdate = (details) {
                    _move(details.localPosition);
                  }
                  ..onLongPressEnd = _end
                  ..onLongPressCancel = _cancel,
              ),
        },
        child: Stack(
          key: _boxKey,
          fit: StackFit.passthrough,
          children: [
            widget.child,
            Positioned.fill(
              child: IgnorePointer(
                child: ExcludeSemantics(
                  child: UiKitView(
                    viewType: IpadGlassFeature.viewType,
                    layoutDirection: Directionality.of(context),
                    creationParams: _configuration(),
                    creationParamsCodec: const StandardMessageCodec(),
                    onPlatformViewCreated: (id) {
                      if (!mounted) return;
                      _channel = MethodChannel(
                        '${IpadGlassFeature.channelName}/$id',
                      );
                      _sync();
                    },
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _IpadHoldRecognizer extends LongPressGestureRecognizer {
  _IpadHoldRecognizer(this.canStart)
    : super(
        duration: IpadGlassHold.holdDuration,
        allowedButtonsFilter: (buttons) => buttons == kPrimaryButton,
      );
  bool Function(Offset global) canStart;
  @override
  bool isPointerAllowed(PointerDownEvent event) =>
      canStart(event.position) && super.isPointerAllowed(event);
}

/// The pre-existing group menu icon gets a tap action when hold-to-select is on,
/// since a stationary hold now belongs to selection rather than group editing.
class IpadGlassMenuButton extends StatelessWidget {
  const IpadGlassMenuButton({
    super.key,
    required this.child,
    required this.onPressed,
  });
  final Widget child;
  final VoidCallback onPressed;
  @override
  Widget build(BuildContext context) => IpadGlassFeature(
    fallback: child,
    builder: (_) => GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onPressed,
      onSecondaryTap: onPressed,
      child: Semantics(button: true, label: '管理分组', child: child),
    ),
  );
}

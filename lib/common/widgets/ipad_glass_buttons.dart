import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

@immutable
class IpadGlassButton {
  const IpadGlassButton({
    required this.id,
    required this.label,
    this.symbol,
    this.badge,
    this.hasMenu = false,
  });

  final String id;
  final String label;
  final String? symbol;
  final String? badge;
  final bool hasMenu;

  Map<String, Object?> toMap() => {
    'id': id,
    'label': label,
    'symbol': symbol,
    'badge': badge,
    'hasMenu': hasMenu,
  };
}

/// The native check uses device identity, not window dimensions: an iPad in a
/// narrow Stage Manager window is still an iPad. No other platform opts in.
class IpadGlassFeature extends StatefulWidget {
  const IpadGlassFeature({
    super.key,
    required this.fallback,
    required this.builder,
    this.sidebar = false,
    this.enabled,
  });

  static const channelName = 'com.ngbyspy.piliplus/ipad_glass_buttons';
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
  // Allows composition and focused tests without reading app preferences.
  final bool? enabled;

  @override
  State<IpadGlassFeature> createState() => _IpadGlassFeatureState();
}

class _IpadGlassFeatureState extends State<IpadGlassFeature> {
  late final _supported = IpadGlassFeature.isSupported();

  Widget _build(bool enabled) {
    if (!enabled) return widget.fallback;
    return FutureBuilder<bool>(
      future: _supported,
      builder: (context, snapshot) =>
          snapshot.data == true ? widget.builder(context) : widget.fallback,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (defaultTargetPlatform != TargetPlatform.iOS) return widget.fallback;
    if (widget.enabled case final enabled?) return _build(enabled);
    final key = widget.sidebar
        ? SettingBoxKey.ipadGlassSidebar
        : SettingBoxKey.ipadGlassTabs;
    return StreamBuilder(
      stream: GStorage.setting.watch(key: key),
      builder: (context, _) => _build(
        widget.sidebar ? Pref.ipadGlassSidebar : Pref.ipadGlassTabs,
      ),
    );
  }
}

/// A transparent native container of individual UIKit glass buttons. There is
/// no tab-bar plate, shader, screenshot, or custom optical material here.
class IpadGlassButtonGroup extends StatefulWidget {
  const IpadGlassButtonGroup({
    super.key,
    required this.items,
    required this.selectedId,
    required this.onSelected,
    required this.fallback,
    this.onMenu,
    this.vertical = false,
    this.scrollable = false,
    this.centered = false,
    this.hideLabels = false,
    this.stackedSymbols = false,
    this.fontSize = 14,
    this.padding = EdgeInsets.zero,
  });

  final List<IpadGlassButton> items;
  final String selectedId;
  final ValueChanged<String> onSelected;
  final ValueChanged<String>? onMenu;
  final Widget fallback;
  final bool vertical;
  final bool scrollable;
  final bool centered;
  final bool hideLabels;
  final bool stackedSymbols;
  final double fontSize;
  final EdgeInsets padding;

  @override
  State<IpadGlassButtonGroup> createState() => _IpadGlassButtonGroupState();
}

class _IpadGlassButtonGroupState extends State<IpadGlassButtonGroup> {
  MethodChannel? _channel;
  bool _failed = false;

  Map<String, Object?> _configuration() {
    final colors = ColorScheme.of(context);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return {
      'items': widget.items.map((item) => item.toMap()).toList(),
      'selectedId': widget.selectedId,
      'dark': colors.brightness == Brightness.dark,
      'tint': colors.primary.toARGB32(),
      'foreground': colors.onSurface.toARGB32(),
      'selectedForeground': colors.onPrimary.toARGB32(),
      'rtl': rtl,
      'vertical': widget.vertical,
      'scrollable': widget.scrollable,
      'centered': widget.centered,
      'hideLabels': widget.hideLabels,
      'stackedSymbols': widget.stackedSymbols,
      'fontSize': MediaQuery.textScalerOf(context).scale(widget.fontSize),
      'padding': [
        widget.padding.left,
        widget.padding.top,
        widget.padding.right,
        widget.padding.bottom,
      ],
    };
  }

  Future<void> _sync() async {
    final channel = _channel;
    if (channel == null || !mounted || _failed) return;
    try {
      await channel.invokeMethod<void>('update', _configuration());
    } on PlatformException {
      if (mounted) setState(() => _failed = true);
    } on MissingPluginException {
      if (mounted) setState(() => _failed = true);
    }
  }

  void _created(int id) {
    if (!mounted) return;
    _channel?.setMethodCallHandler(null);
    _channel = MethodChannel('${IpadGlassFeature.channelName}/$id')
      ..setMethodCallHandler((call) async {
        if (!mounted || _failed || call.arguments is! Map) return;
        final id = (call.arguments as Map)['id'];
        final index = widget.items.indexWhere((item) => item.id == id);
        if (index < 0) return;
        if (call.method == 'selected') {
          widget.onSelected(widget.items[index].id);
        } else if (call.method == 'menu' && widget.items[index].hasMenu) {
          widget.onMenu?.call(widget.items[index].id);
        }
      });
    _sync();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(IpadGlassButtonGroup oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  @override
  void dispose() {
    _channel?.setMethodCallHandler(null);
    _channel = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_failed ||
        widget.items.isEmpty ||
        defaultTargetPlatform != TargetPlatform.iOS) {
      return widget.fallback;
    }
    return UiKitView(
      viewType: IpadGlassFeature.viewType,
      layoutDirection: Directionality.of(context),
      gestureBlockingPolicy: UiKitViewGestureBlockingPolicy.doNotBlockGesture,
      creationParams: _configuration(),
      creationParamsCodec: const StandardMessageCodec(),
      onPlatformViewCreated: _created,
    );
  }
}

import 'package:PiliPlus/common/widgets/ipad_glass_hold.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

/// Keeps the exact original TabBar on other devices and when switched off.
/// Page controllers and onTap side effects remain owned by their pages.
class IpadGlassTabBar extends StatelessWidget implements PreferredSizeWidget {
  const IpadGlassTabBar({
    super.key,
    required this.tabBar,
    this.itemsBuilder,
    this.reactiveItems = false,
    this.enabled,
  });

  final TabBar tabBar;
  final List<IpadGlassItem> Function()? itemsBuilder;
  final bool reactiveItems;
  final bool? enabled;

  @override
  Size get preferredSize => tabBar.preferredSize;

  @override
  Widget build(BuildContext context) => IpadGlassFeature(
    fallback: tabBar,
    enabled: enabled,
    builder: (_) => _GlassTabs(
      tabBar: tabBar,
      itemsBuilder: itemsBuilder,
      reactiveItems: reactiveItems,
    ),
  );
}

class _GlassTabs extends StatefulWidget {
  const _GlassTabs({
    required this.tabBar,
    this.itemsBuilder,
    required this.reactiveItems,
  });

  final TabBar tabBar;
  final List<IpadGlassItem> Function()? itemsBuilder;
  final bool reactiveItems;

  @override
  State<_GlassTabs> createState() => _GlassTabsState();
}

class _GlassTabsState extends State<_GlassTabs> {
  TabController? _controller;

  void _changed() {
    if (mounted) setState(() {});
  }

  void _bind() {
    final next =
        widget.tabBar.controller ?? DefaultTabController.maybeOf(context);
    if (identical(next, _controller)) return;
    _controller?.removeListener(_changed);
    _controller = next;
    _controller?.addListener(_changed);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _bind();
  }

  @override
  void didUpdateWidget(_GlassTabs oldWidget) {
    super.didUpdateWidget(oldWidget);
    _bind();
  }

  @override
  void dispose() {
    _controller?.removeListener(_changed);
    super.dispose();
  }

  List<IpadGlassItem>? _plainItems() {
    final result = <IpadGlassItem>[];
    for (final (index, tab) in widget.tabBar.tabs.indexed) {
      if (tab is! Tab) return null;
      final child = tab.child;
      final label = tab.text ?? (child is Text ? child.data : null);
      if (label == null) return null;
      result.add(IpadGlassItem(id: '$index', label: label));
    }
    return result;
  }

  Widget _buildItems(List<IpadGlassItem>? items) {
    final bar = widget.tabBar;
    final controller = _controller;
    if (items == null ||
        items.isEmpty ||
        controller == null ||
        items.length != controller.length ||
        controller.index >= items.length) {
      return bar;
    }
    return IpadGlassHold(
      items: items,
      selectedId: items[controller.index].id,
      geometry: (root) => IpadGlassGeometry.measure(
        root,
        IpadGlassGeometry.widgetAnchors(root, bar.tabs),
        Axis.horizontal,
      ),
      onSelected: (id) {
        final index = items.indexWhere((item) => item.id == id);
        if (index < 0 || index >= controller.length) return;
        // TabBar animates first, then calls onTap. Existing pages use
        // indexIsChanging to distinguish reselection from page changes.
        controller.animateTo(index);
        bar.onTap?.call(index);
      },
      child: bar,
    );
  }

  @override
  Widget build(BuildContext context) {
    final builder = widget.itemsBuilder;
    if (builder == null) return _buildItems(_plainItems());
    return widget.reactiveItems
        ? Obx(() => _buildItems(builder()))
        : _buildItems(builder());
  }
}

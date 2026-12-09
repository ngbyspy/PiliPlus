import 'package:PiliPlus/common/widgets/ipad_glass_buttons.dart';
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
    this.onMenu,
    this.enabled,
  });

  final TabBar tabBar;
  final List<IpadGlassButton> Function()? itemsBuilder;
  final bool reactiveItems;
  final ValueChanged<String>? onMenu;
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
      onMenu: onMenu,
    ),
  );
}

class _GlassTabs extends StatefulWidget {
  const _GlassTabs({
    required this.tabBar,
    this.itemsBuilder,
    required this.reactiveItems,
    this.onMenu,
  });

  final TabBar tabBar;
  final List<IpadGlassButton> Function()? itemsBuilder;
  final bool reactiveItems;
  final ValueChanged<String>? onMenu;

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

  List<IpadGlassButton>? _plainItems() {
    final result = <IpadGlassButton>[];
    for (final (index, tab) in widget.tabBar.tabs.indexed) {
      if (tab is! Tab) return null;
      final child = tab.child;
      final label = tab.text ?? (child is Text ? child.data : null);
      if (label == null) return null;
      result.add(IpadGlassButton(id: '$index', label: label));
    }
    return result;
  }

  Widget _buildItems(List<IpadGlassButton>? items) {
    final bar = widget.tabBar;
    final controller = _controller;
    if (items == null ||
        items.isEmpty ||
        controller == null ||
        items.length != controller.length ||
        controller.index >= items.length) {
      return bar;
    }
    return SizedBox(
      height: bar.preferredSize.height,
      child: IpadGlassButtonGroup(
        items: items,
        selectedId: items[controller.index].id,
        scrollable: bar.isScrollable,
        centered: bar.tabAlignment == TabAlignment.center,
        padding: (bar.padding ?? EdgeInsets.zero).resolve(
          Directionality.of(context),
        ),
        fontSize:
            bar.labelStyle?.fontSize ??
            TabBarTheme.of(context).labelStyle?.fontSize ??
            14,
        onMenu: widget.onMenu,
        onSelected: (id) {
          final index = items.indexWhere((item) => item.id == id);
          if (index < 0 || index >= controller.length) return;
          // TabBar animates first, then calls onTap. Existing pages use
          // indexIsChanging to distinguish reselection from page changes.
          controller.animateTo(index);
          bar.onTap?.call(index);
        },
        fallback: bar,
      ),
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

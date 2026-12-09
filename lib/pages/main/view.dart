import 'dart:io';

import 'package:PiliPlus/common/widgets/native_kyant_navigation.dart';

import 'package:PiliPlus/common/widgets/android_liquid_glass_navigation.dart';
import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/common/widgets/floating_navigation_bar.dart';
import 'package:PiliPlus/common/widgets/flutter/pop_scope.dart';
import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/common/widgets/ios_liquid_glass_navigation.dart';
import 'package:PiliPlus/common/widgets/ipad_glass_buttons.dart';
import 'package:PiliPlus/common/widgets/main_layout.dart';
import 'package:PiliPlus/common/widgets/route_aware_mixin.dart';
import 'package:PiliPlus/models/common/nav_bar_config.dart';
import 'package:PiliPlus/pages/home/view.dart';
import 'package:PiliPlus/pages/main/controller.dart';
import 'package:PiliPlus/utils/android/bindings.g.dart';
import 'package:PiliPlus/utils/app_scheme.dart';
import 'package:PiliPlus/utils/desktop/tray_controller.dart';
import 'package:PiliPlus/utils/desktop/window_controller.dart';
import 'package:PiliPlus/utils/extension/theme_ext.dart';
import 'package:PiliPlus/utils/mobile_observer.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nativeapi/nativeapi.dart' as nativeapi;

class MainApp extends StatefulWidget {
  const MainApp({super.key});

  @override
  State<MainApp> createState() => _MainAppState();
}

class _MainAppState extends PopScopeState<MainApp>
    with RouteAware, RouteAwareMixin, WidgetsBindingObserver {
  final _mainController = Get.put(MainController());
  late EdgeInsets _padding;
  late ColorScheme _colorScheme;
  Brightness? _brightness;

  @override
  bool get initCanPop => false;

  @override
  void initState() {
    super.initState();
    addObserverMobile(this);
    if (Platform.isMacOS) {
      HardwareKeyboard.instance.addHandler(_handleKeyEvent);
    }
    if (PlatformUtils.isDesktop) {
      WindowController.instance.init();
      TrayController.instance.init();
    }
    if (!Platform.isMacOS) {
      PiliScheme.init();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _padding = MediaQuery.viewPaddingOf(context);
    _colorScheme = ColorScheme.of(context);
    final brightness = _colorScheme.brightness;
    NetworkImgLayer.reduce =
        NetworkImgLayer.reduceLuxColor != null && brightness.isDark;
    if (PlatformUtils.isDesktop) {
      if (_brightness != brightness) {
        _brightness = brightness;
        nativeapi.Application.instance.setBrightness(
          brightness == .dark ? .dark : .light,
        );
      }
    }
    _mainController.useBottomNav = _mainController.navigationMode.useBottomBar(
      MediaQuery.sizeOf(context),
    );
  }

  @override
  void didPopNext() {
    addObserverMobile(this);
    _mainController
      ..checkUnreadDynamic()
      ..checkDefaultSearch(true)
      ..checkUnread(_mainController.useBottomNav);
    super.didPopNext();
  }

  @override
  void didPushNext() {
    removeObserverMobile(this);
    super.didPushNext();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _mainController
        ..checkUnreadDynamic()
        ..checkDefaultSearch(true)
        ..checkUnread(_mainController.useBottomNav);
    }
  }

  @override
  void dispose() {
    if (Platform.isMacOS) {
      HardwareKeyboard.instance.removeHandler(_handleKeyEvent);
    }
    if (PlatformUtils.isDesktop) {
      WindowController.instance.dispose();
      TrayController.instance.dispose();
    }
    removeObserverMobile(this);
    PiliScheme.listener?.cancel();
    GStorage.close();
    super.dispose();
  }

  bool _handleKeyEvent(KeyEvent event) {
    return event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.keyR &&
        HardwareKeyboard.instance.isMetaPressed &&
        _mainController.refreshRecommendations();
  }

  @pragma('vm:prefer-inline')
  static void _onBack() {
    if (Platform.isAndroid) {
      AndroidHelper.back();
    }
  }

  @override
  void onPopInvokedWithResult(bool didPop, Object? result) {
    if (_mainController.directExitOnBack) {
      _onBack();
    } else {
      if (_mainController.selectedIndex.value != 0) {
        _mainController
          ..setIndex(0)
          ..barOffset?.value = 0.0
          ..showBottomBar?.value = true
          ..setSearchBar();
      } else {
        _onBack();
      }
    }
  }

  Widget? get _bottomNav {
    Widget? bottomNav;
    if (_mainController.navigationBars.length > 1) {
      if (_mainController.floatingNavBar) {
        bottomNav = Obx(
          () => FloatingNavigationBar(
            onDestinationSelected: _mainController.setIndex,
            selectedIndex: _mainController.selectedIndex.value,
            destinations: _mainController.navigationBars
                .map(
                  (e) => FloatingNavigationDestination(
                    label: e.label,
                    icon: _buildIcon(type: e),
                    selectedIcon: _buildIcon(type: e, selected: true),
                  ),
                )
                .toList(),
          ),
        );
      } else if (_mainController.enableMYBar) {
        bottomNav = Obx(
          () => NavigationBar(
            maintainBottomViewPadding: true,
            onDestinationSelected: _mainController.setIndex,
            selectedIndex: _mainController.selectedIndex.value,
            destinations: _mainController.navigationBars
                .map(
                  (e) => NavigationDestination(
                    label: e.label,
                    icon: _buildIcon(type: e),
                    selectedIcon: _buildIcon(type: e, selected: true),
                  ),
                )
                .toList(),
          ),
        );
      } else {
        bottomNav = Obx(
          () => BottomNavigationBar(
            currentIndex: _mainController.selectedIndex.value,
            onTap: _mainController.setIndex,
            iconSize: 16,
            selectedFontSize: 12,
            unselectedFontSize: 12,
            type: .fixed,
            items: _mainController.navigationBars
                .map(
                  (e) => BottomNavigationBarItem(
                    label: e.label,
                    icon: _buildIcon(type: e),
                    activeIcon: _buildIcon(type: e, selected: true),
                  ),
                )
                .toList(),
          ),
        );
      }

      if (Platform.isAndroid) {
        final fallback = bottomNav;
        bottomNav = Obx(() {
          if (_mainController.androidNativeKyantNavigation.value) {
            final count = _mainController.dynCount.value;
            return NativeKyantNavigationBar(
              clarity: _mainController.androidGlassClarity.value,
              blur: _mainController.androidGlassBlur.value,
              buttonClarity: _mainController.androidGlassButtonClarity.value,
              buttonBlur: _mainController.androidGlassButtonBlur.value,
              barTint: _mainController.androidGlassBarTint.value,
              buttonTint: _mainController.androidGlassButtonTint.value,
              barWidth: _mainController.androidGlassBarWidth.value,
              selectedIndex: _mainController.selectedIndex.value,
              onSelected: _mainController.setIndex,
              fallback: _mainController.androidLiquidGlassNavigation.value
                  ? AndroidLiquidGlassNavigationBar(
                      clarity: _mainController.androidGlassClarity.value,
                      blur: _mainController.androidGlassBlur.value,
                      selectedIndex: _mainController.selectedIndex.value,
                      onSelected: _mainController.setIndex,
                      fallback: fallback,
                      destinations: _mainController.navigationBars
                          .map(
                            (type) => AndroidGlassDestination(
                              id: type.name,
                              label: type.label,
                              icon: _buildIcon(type: type),
                              selectedIcon: _buildIcon(
                                type: type,
                                selected: true,
                              ),
                            ),
                          )
                          .toList(),
                    )
                  : fallback,
              items: _mainController.navigationBars
                  .map(
                    (type) => KyantDestination(
                      id: type.name,
                      label: type.label,
                      badge:
                          type == NavigationBarType.dynamics &&
                              count > 0 &&
                              _mainController.dynamicBadgeMode != .hidden
                          ? (_mainController.dynamicBadgeMode == .number
                                ? '$count'
                                : '')
                          : null,
                    ),
                  )
                  .toList(),
            );
          }
          if (!_mainController.androidLiquidGlassNavigation.value) {
            return fallback;
          }
          return AndroidLiquidGlassNavigationBar(
            clarity: _mainController.androidGlassClarity.value,
            blur: _mainController.androidGlassBlur.value,
            selectedIndex: _mainController.selectedIndex.value,
            onSelected: _mainController.setIndex,
            fallback: fallback,
            destinations: _mainController.navigationBars
                .map(
                  (type) => AndroidGlassDestination(
                    id: type.name,
                    label: type.label,
                    icon: _buildIcon(type: type),
                    selectedIcon: _buildIcon(type: type, selected: true),
                  ),
                )
                .toList(),
          );
        });
      }

      if (Platform.isIOS) {
        final fallback = bottomNav;
        bottomNav = Obx(() {
          if (!_mainController.iosLiquidGlassNavigation.value) return fallback;
          final count = _mainController.dynCount.value;
          return IosLiquidGlassNavigationBar(
            selectedIndex: _mainController.selectedIndex.value,
            onSelected: _mainController.setIndex,
            fallback: fallback,
            destinations: _mainController.navigationBars.map((type) {
              final (symbol, selectedSymbol) = switch (type) {
                NavigationBarType.home => ('house', 'house.fill'),
                NavigationBarType.dynamics => (
                  'play.rectangle',
                  'play.rectangle.fill',
                ),
                NavigationBarType.mine => (
                  'person.crop.circle',
                  'person.crop.circle.fill',
                ),
              };
              return IosGlassDestination(
                id: type.name,
                label: type.label,
                symbol: symbol,
                selectedSymbol: selectedSymbol,
                badge:
                    type == NavigationBarType.dynamics &&
                        count > 0 &&
                        _mainController.dynamicBadgeMode != .hidden
                    ? (_mainController.dynamicBadgeMode == .number
                          ? '$count'
                          : '')
                    : null,
              );
            }).toList(),
          );
        });
      }

      if (_mainController.hideBottomBar) {
        if (_mainController.barOffset case final barOffset?) {
          return Obx(
            () => FractionalTranslation(
              translation: Offset(0.0, barOffset.value / Style.topBarHeight),
              child: bottomNav,
            ),
          );
        }
        if (_mainController.showBottomBar case final showBottomBar?) {
          return Obx(
            () => AnimatedSlide(
              curve: Curves.easeInOutCubicEmphasized,
              duration: const Duration(milliseconds: 500),
              offset: Offset(0, showBottomBar.value ? 0 : 1),
              child: bottomNav,
            ),
          );
        }
      }
    }

    return bottomNav;
  }

  Widget _sideBar() {
    final original = _originalSideBar();
    if (_mainController.navigationBars.length <= 1) return original;
    return IpadGlassFeature(
      sidebar: true,
      fallback: original,
      builder: (context) {
        final drawer =
            MediaQuery.isTabletOf(context) && _mainController.optTabletNav;
        final hidden = _mainController.hideSideBarLabel;
        final width = (drawer && !hidden ? 130.0 : 80.0) + _padding.left;
        final buttons = Obx(() {
          final selected = _mainController.selectedIndex.value;
          final count = _mainController.dynCount.value;
          final bars = _mainController.navigationBars;
          final fallback = Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (index, type) in bars.indexed)
                TextButton(
                  onPressed: () => _mainController.setIndex(index),
                  child: hidden
                      ? _buildIcon(type: type, selected: index == selected)
                      : Text(type.label),
                ),
            ],
          );
          return SizedBox(
            height: bars.length * (drawer || hidden ? 58.0 : 70.0),
            child: IpadGlassButtonGroup(
              vertical: true,
              centered: true,
              hideLabels: hidden,
              stackedSymbols: !drawer,
              fontSize: drawer ? 14 : 12,
              padding: EdgeInsets.only(left: _padding.left),
              items: [
                for (final (index, type) in bars.indexed)
                  IpadGlassButton(
                    id: type.name,
                    label: type.label,
                    symbol: switch (type) {
                      NavigationBarType.home =>
                        index == selected ? 'house.fill' : 'house',
                      NavigationBarType.dynamics =>
                        index == selected
                            ? 'play.rectangle.fill'
                            : 'play.rectangle',
                      NavigationBarType.mine =>
                        index == selected
                            ? 'person.crop.circle.fill'
                            : 'person.crop.circle',
                    },
                    badge:
                        type == NavigationBarType.dynamics &&
                            count > 0 &&
                            _mainController.dynamicBadgeMode != .hidden
                        ? (_mainController.dynamicBadgeMode == .number
                              ? '$count'
                              : '•')
                        : null,
                  ),
              ],
              selectedId: bars[selected].name,
              onSelected: (id) {
                final index = bars.indexWhere((type) => type.name == id);
                if (index >= 0) _mainController.setIndex(index);
              },
              fallback: fallback,
            ),
          );
        });
        final header = userAndSearchVertical();
        return SizedBox(
          width: width,
          child: SafeArea(
            right: false,
            bottom: false,
            child: drawer
                ? Padding(
                    padding: const EdgeInsets.only(top: 25),
                    child: Column(
                      children: [
                        Expanded(flex: 4, child: header),
                        Expanded(flex: 5, child: Center(child: buttons)),
                      ],
                    ),
                  )
                : Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: header,
                      ),
                      Expanded(child: Center(child: buttons)),
                    ],
                  ),
          ),
        );
      },
    );
  }

  Widget _originalSideBar() {
    if (_mainController.navigationBars.length > 1) {
      if (MediaQuery.isTabletOf(context) && _mainController.optTabletNav) {
        return Padding(
          padding: const .only(top: 25),
          child: MediaQuery.removePadding(
            context: context,
            removeRight: true,
            child: Obx(
              () => DrawerTheme(
                data: DrawerThemeData(
                  width:
                      (_mainController.hideSideBarLabel ? 80 : 130) +
                      _padding.left,
                ),
                child: NavigationDrawer(
                  /// apply `lib/scripts/navigation_drawer.patch`
                  flex: 5,
                  backgroundColor: Colors.transparent,
                  onDestinationSelected: _mainController.setIndex,
                  selectedIndex: _mainController.selectedIndex.value,
                  header: Expanded(flex: 4, child: userAndSearchVertical()),
                  tilePadding: const .symmetric(vertical: 5, horizontal: 12),
                  indicatorShape: _mainController.hideSideBarLabel
                      ? const RoundedRectangleBorder(
                          borderRadius: .all(.circular(12)),
                        )
                      : const RoundedRectangleBorder(
                          borderRadius: .all(.circular(16)),
                        ),
                  children: _mainController.navigationBars
                      .map(
                        (e) => NavigationDrawerDestination(
                          label: _mainController.hideSideBarLabel
                              ? Semantics(
                                  label: e.label,
                                  child: const SizedBox.shrink(),
                                )
                              : Text(e.label),
                          icon: _buildIcon(type: e),
                          selectedIcon: _buildIcon(
                            type: e,
                            selected: true,
                          ),
                        ),
                      )
                      .toList(),
                ),
              ),
            ),
          ),
        );
      }
      return Obx(
        () => NavigationRail(
          groupAlignment: 0.5,
          labelType: _mainController.hideSideBarLabel ? .none : .selected,
          leading: userAndSearchVertical(),
          backgroundColor: Colors.transparent,
          onDestinationSelected: _mainController.setIndex,
          selectedIndex: _mainController.selectedIndex.value,
          destinations: _mainController.navigationBars
              .map(
                (e) => NavigationRailDestination(
                  label: Text(e.label),
                  icon: _buildIcon(type: e),
                  selectedIcon: _buildIcon(type: e, selected: true),
                ),
              )
              .toList(),
        ),
      );
    }
    return Container(
      width: 80,
      margin: .only(top: 12 + _padding.top, left: _padding.left),
      child: userAndSearchVertical(),
    );
  }

  @override
  Widget build(BuildContext context) {
    Widget child;
    if (_mainController.mainTabBarView) {
      child = TabBarView(
        controller: _mainController.controller,
        physics: const NeverScrollableScrollPhysics(),
        scrollDirection: _mainController.useBottomNav ? .horizontal : .vertical,
        children: _mainController.navigationBars.map((i) => i.page).toList(),
      );
    } else {
      child = PageView(
        controller: _mainController.controller,
        physics: const NeverScrollableScrollPhysics(),
        children: _mainController.navigationBars.map((i) => i.page).toList(),
      );
    }

    Widget? sideBar;
    Widget? bottomNav;
    final EdgeInsets padding;
    if (_mainController.useBottomNav) {
      bottomNav = _bottomNav;
      if (bottomNav != null) {
        bottomNav = MediaQuery.removePadding(
          context: context,
          removeTop: true,
          child: bottomNav,
        );
      }
      padding = _padding.copyWith(bottom: 0);
    } else {
      sideBar = DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            right: BorderSide(
              color: _colorScheme.outline.withValues(alpha: 0.06),
            ),
          ),
        ),
        child: _sideBar(),
      );
      padding = .only(top: _padding.top, right: _padding.right);
    }

    child = Material(
      child: MainLayout(
        sideBar: sideBar,
        bottomNav: bottomNav,
        body: Padding(padding: padding, child: child),
      ),
    );

    if (PlatformUtils.isMobile) {
      return AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarBrightness: _colorScheme.brightness,
          statusBarIconBrightness: _colorScheme.brightness.reverse,
          systemStatusBarContrastEnforced: false,
          systemNavigationBarColor: Colors.transparent,
          systemNavigationBarIconBrightness: _colorScheme.brightness.reverse,
        ),
        child: child,
      );
    }

    return child;
  }

  Widget _buildIcon({required NavigationBarType type, bool selected = false}) {
    final icon = selected ? type.selectIcon : type.icon;
    return type == .dynamics
        ? Obx(
            () {
              final dynCount = _mainController.dynCount.value;
              return Badge(
                isLabelVisible: dynCount > 0,
                label: _mainController.dynamicBadgeMode == .number
                    ? Text(dynCount.toString())
                    : null,
                padding: const .symmetric(horizontal: 6),
                child: icon,
              );
            },
          )
        : icon;
  }

  Widget userAndSearchVertical() {
    return Column(
      children: [
        userAvatar(colorScheme: _colorScheme, mainController: _mainController),
        const SizedBox(height: 8),
        msgBadge(_mainController),
        IconButton(
          tooltip: '搜索',
          icon: const Icon(
            Icons.search_outlined,
            semanticLabel: '搜索',
          ),
          onPressed: () => Get.toNamed('/search'),
        ),
      ],
    );
  }
}

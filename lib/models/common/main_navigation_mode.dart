import 'dart:ui' show Size;

import 'package:PiliPlus/models/common/enum_with_label.dart';
import 'package:PiliPlus/utils/extension/size_ext.dart';

enum MainNavigationMode with EnumWithLabel {
  automatic('自动（随窗口比例切换）'),
  bottomBar('始终使用底栏'),
  sideBar('始终使用侧边栏');

  const MainNavigationMode(this.label);

  @override
  final String label;

  bool useBottomBar(Size size) => switch (this) {
    automatic => size.isPortrait,
    bottomBar => true,
    sideBar => false,
  };

  static MainNavigationMode fromPreferences(Object? value, bool useSideBar) {
    for (final mode in values) {
      if (mode.name == value) return mode;
    }
    return useSideBar ? sideBar : automatic;
  }
}

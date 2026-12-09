import 'package:PiliPlus/common/widgets/ipad_glass_buttons.dart';
import 'package:PiliPlus/pages/setting/widgets/switch_item.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:material_ui/material_ui.dart';

class IpadGlassSettings extends StatefulWidget {
  const IpadGlassSettings({super.key});

  @override
  State<IpadGlassSettings> createState() => _IpadGlassSettingsState();
}

class _IpadGlassSettingsState extends State<IpadGlassSettings> {
  late final _supported = IpadGlassFeature.isSupported();

  @override
  Widget build(BuildContext context) => FutureBuilder<bool>(
    future: _supported,
    builder: (context, snapshot) => snapshot.data != true
        ? const SizedBox.shrink()
        : const Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SetSwitchItem(
                title: 'iPad 顶部分页栏玻璃按钮',
                subtitle: '使用系统原生玻璃按钮，保留原有分页栏位置',
                setKey: SettingBoxKey.ipadGlassTabs,
              ),
              SetSwitchItem(
                title: 'iPad 侧栏玻璃按钮',
                subtitle: '仅侧栏布局生效，可与顶部分页栏独立比较',
                setKey: SettingBoxKey.ipadGlassSidebar,
              ),
            ],
          ),
  );
}

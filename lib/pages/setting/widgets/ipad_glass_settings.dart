import 'package:PiliPlus/common/widgets/ipad_glass_hold.dart';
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
                title: 'iPad 顶栏按住拖动切换',
                subtitle: '平时保留原样，按住显示原生玻璃选中块，松手切换栏目',
                setKey: SettingBoxKey.ipadGlassTabs,
              ),
              SetSwitchItem(
                title: 'iPad 侧栏按住拖动切换',
                subtitle: '沿原侧栏按住拖动，松手切换；玻璃仅在按住时出现',
                setKey: SettingBoxKey.ipadGlassSidebar,
              ),
            ],
          ),
  );
}

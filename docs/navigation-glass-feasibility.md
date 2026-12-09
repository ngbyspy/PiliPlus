# 导航布局与液态玻璃评估（2026-12-09）

## iPad 原生底栏尺寸

截图中的变化包含两个独立机制。Flutter 主界面按窗口宽高比选择底栏或侧边栏；即使“改用侧边栏”关闭，宽度达到 600 且超过高度时，也会显示侧边栏。UIKit 的 UITabBar 还会根据原生尺寸类别，在图标上、文字下的布局和图文横排的紧凑布局间切换。截图二属于后者，不能仅通过固定 Flutter 容器高度解决。

本次修改只在 iPad 的 UITabBar 上覆盖 horizontalSizeClass=compact、verticalSizeClass=regular，保留图标上、文字下的原生布局。尺寸类别没有施加到 Flutter 根视图，页面仍能按可用空间排版；安全区和底栏实际高度仍由 UIKit 测量。未修改原生材质、字体、折射、触摸识别或系统无障碍设置。

这项原生修复需要在 iPad 上拉伸窗口、旋转和分屏验证。Windows 上的 Flutter 桥接测试不能证明 UIKit 的实际渲染结果，也未进行 Xcode 编译。

## iPad 与 Android 导航模式

外观设置中的“改用侧边栏”替换为“导航栏模式”：自动（沿用原来的窗口比例判断）、始终使用底栏、始终使用侧边栏，重启生效。没有新设置时按旧开关恢复原选择；保存新选择时同时维护旧开关，便于回到旧版。始终底栏模式下，首页顶栏与主导航使用同一布局判断，避免横屏后搜索、消息和头像入口消失。

“始终使用底栏”只固定位置，不自动开启玻璃。iPad 沿用原生玻璃开关；Android 沿用已接受的 Kyant 原生底栏或 Flutter 玻璃开关及材质设置。

## 侧边栏能否有玻璃选中效果

可以定制，但不能把现有 NavigationRail / NavigationDrawer 换一个样式参数就完成。

iPadOS 26 提供 UIGlassEffect、isInteractive 和 UIGlassContainerEffect，支持单个交互式玻璃表面和多个玻璃表面的组合。因此可以保留传统竖向侧边栏，在选中行上使用原生玻璃高亮，不必把底部悬浮胶囊竖着摆放。还需要开发原生视图桥、选中高亮动画、主题与角标同步、键盘/VoiceOver 导航，以及真实 Flutter 内容作为背景的合成验证。isInteractive 本身不保证能直接获得 UITabBar 的跨选项拖动和镜片动画。

系统 UITabBarController 的 tabSidebar 模式确实存在，但它负责整套控制器导航。当前应用只嵌入独立 UITabBar；直接替换根控制器会扩大路由和生命周期改动范围。Android 已有的 Kyant 集成同样专用于横向 Bottom Tabs，不能当作现成的竖向玻璃侧栏。

本次交付始终底栏选项。原生玻璃侧栏属于可行的另一个定制方案，目前没有实现或声称实机通过。

## Windows 可行性

**结论：可以尝试带真实折射的效果，优先采用独立的 Flutter / Impeller 实验；现有正式 Windows 配置不能直接复用安卓滤镜。**

当前 Windows 固定 Flutter 3.47.9（framework c197ca5199e9ee5661e865596c9c07294dfab51c）。SDK 的 Windows 引擎源码已经包含 Impeller 支持，不能笼统说 Flutter Windows 不支持。项目 windows/runner/main.cpp 第 30 行主动禁用 Impeller，来自上游 c92476e671 的兼容性处理。现有 Flutter 玻璃库依赖 ImageFilter.shader；固定 SDK 明确说明该 API 只在 Impeller 后端可用。

| 路线 | 效果与成本 | 建议 |
| --- | --- | --- |
| Flutter BackdropFilter 模糊、透明底色、边缘高光 | 成本较低，可先保留当前后端；没有背景折射 | 适合磨砂玻璃外观，不能当作现有液态玻璃效果 |
| Windows Impeller + 已有 Flutter 玻璃库 | 可复用应用内背景折射及保留的合成修复，开发成本中等；不等同于 Android Kyant 原生效果 | 最适合做独立实验，先验证引擎兼容性，再接底栏/侧栏 |
| Windows Acrylic/Mica | 提供系统材质；窗口背景效果并不会自动变成 Flutter 内容上的局部折射选中镜片 | 可用于 Windows 风格外观，不能代替该需求 |
| 自定义 D3D/Composition 玻璃及 Flutter 纹理共享 | 可自行设计折射，但需解决背景纹理、同步、DPI、窗口缩放、视频外部纹理和输入 | 成本高，暂不作为首选 |
| Flutter 截图再采样 Shader | 可绕开部分后端限制；若每帧抓取与复制，容易增加延迟、内存和渲染开销 | 不建议直接用于持续滚动或视频背景 |

2026-12-09 查询了源码注释中的三个上游问题：#188635（特定 FFI/GPU 环境中的崩溃）和 #191050（窗口缩放内存/卡顿）仍 open；#191069 已以 fixed 关闭，而且原报告指出它属于 Debug/Profile 采样器问题、关闭 Impeller 也能发生，不能把三者都当作尚未修复的 Impeller 崩溃。这些 issue 状态不证明它们一定会在本机 3.47.9 Release 重现，也不证明这台机器已经安全。

后续实验应保留当前正式包与数据，用 Release 比较 Impeller 无玻璃/有玻璃，检查窗口连续缩放、多显示器与 DPI、视频/直播纹理、主题切换、弹窗遮挡、滚动隐藏与恢复；记录帧耗时和进程内存。先固定一块较小导航材质，不扩展成全窗折射。本次没有开启 Windows Impeller、启动应用、改写正式包或宣称性能通过。

## 资料

- [UIView.traitOverrides](https://developer.apple.com/documentation/uikit/uiview/traitoverrides-fd9z)
- [UIGlassEffect](https://developer.apple.com/documentation/uikit/uiglasseffect)、[isInteractive](https://developer.apple.com/documentation/uikit/uiglasseffect/isinteractive)
- [UITabBarController.Mode.tabSidebar](https://developer.apple.com/documentation/uikit/uitabbarcontroller/mode-swift.enum/tabsidebar)
- [Windows Acrylic](https://learn.microsoft.com/en-us/windows/apps/design/style/acrylic)
- [Flutter #188635](https://github.com/flutter/flutter/issues/188635)、[#191050](https://github.com/flutter/flutter/issues/191050)、[#191069](https://github.com/flutter/flutter/issues/191069)
- 本地固定 SDK：engine/src/flutter/lib/ui/painting.dart 的 ImageFilter.shader / isShaderFilterSupported；engine/src/flutter/shell/platform/windows/flutter_windows_engine.cc 的 enable_impeller_ 分支。

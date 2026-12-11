# iPad 原生玻璃按住拖动交互

## 原生弹性动画补全（2026-12-11）

用户已装机反馈：按住拖动方式基本符合预期，但缺少底栏那样的Q弹，要求优先调用原生接口。这是交互方向的认可，不能记录为动画、光学或所有页面已经验收。

已核对 Apple 的公开文档。`UIGlassEffect.isInteractive` 提供玻璃交互能力，但没有文档化的入口可以把 `UITabBar` 内部整套选中镜片行为单独取出，直接附在任意 Flutter 顶栏或竖排侧栏。`UISegmentedControl` 是原生横向分段控件，`isMomentary` 只规定选择状态保留方式；文档没有保证它可以保留本项目原布局并提供相同的按住拖动瞬时镜片。不能据此换掉现有布局后声称与底栏一致。

本次使用公开的 `UIView.animate(springDuration:bounce:initialSpringVelocity:delay:options:animations:completion:)`，由 UIKit 的原生弹簧驱动动画，不新增逐帧物理模拟或自绘材质：

- 出现：真实 `UIGlassEffect` 从 nil 过渡到玻璃，镜片以系统弹簧从88%恢复；不再改变 `UIVisualEffectView.alpha`，避免破坏背景合成。
- 拖动：原 Flutter 测量结果提供目标位置和大小，UIKit 弹簧连续调整中心与尺寸，跨不同宽度栏目时平滑形变；使用 `beginFromCurrentState` 接续运行中的动画。
- 松手：向释放栏目收拢、以原生弹簧缩小并移除玻璃 effect，原生完成回调确认隐藏后才切页，不用 Dart 定时器猜动画结束。
- 取消、栏外松手、后台、切页、离开页面、窗口变动仍立即清理而不提交。收起期间的新点击可覆盖尚未提交的选择；过期回调不切页。桥接超时或失败回退原控件。
- 减少动态效果时跳过弹簧，直接隐藏再提交。两个既有开关、仅iPad范围和原空闲外观不变。

**动画编排和手势仍由应用负责；这属于公开 UIKit 材质与弹簧接口的组合，不是原封不动调用底栏整套动画。** `isInteractive = true` 也不能让被动绘制的桥接视图自动获得系统UITabBar的触摸流程。未复制系统私有曲线、未提取私有子视图、未改用常驻玻璃按钮或悬浮栏。真实弹性感受仍须本次IPA装机比较。

本次284项发布回归通过，含28项按住交互/动画桥接测试；改动Dart文件定向分析无问题、格式与diff检查通过，iOS源码准备两次通过。没有本机Xcode/UIKit编译或原生动画装机结论。

本机研究快照与软件验证记录在 `../.state/ipad-glass-native-motion-20261211/`，新的IPA来源以该目录 `ipad-submission.json` 为准；之前 `de515817f` 的IPA只含无弹性拖动版。本轮未查询旧IPA运行、日志或产物。

## 当前约定

用户已否定 `b98281037` 的常驻独立玻璃按钮设计。原先把“先做按钮”解释为每项始终显示玻璃，是错误理解；该实现已撤回。以下行为是本次修正的依据：

- 平时保留原来的分页栏和侧栏，包括文字、图标、角标、选中指示、间距与位置。
- 在栏目上按住约180毫秒，才出现一块临时原生玻璃镜片。
- 保持按住并沿栏拖动，镜片随手指移动；此时只预览目标，不切换页面。
- 松手后镜片以原生弹簧收起消失，再通过原控制器切换到目标栏目。同一栏目再次选中仍调用原回顶/刷新回调。
- 取消触摸、在栏外松手、进入后台、弹窗/页面覆盖、窗口缩放、分类重排或外部切页时，结束预览而不提交。
- 快速点击继续原行为；快速滑动仍可滚动长分类行。按住拖到长行边缘时可以继续滚动。

仅支持 iPadOS26+ 的 iPad，由 UIKit 确认设备身份与系统能力，分屏小窗也属于 iPad。iPhone、Android、Windows、旧 iPadOS 保留原控件。原有悬浮底栏不改。

## 原生实现与边界

`IpadGlassHold` 保留实际 Flutter `TabBar`、`NavigationDrawer` 或 `NavigationRail`，测量原控件的真实触摸范围，在透明 `UiKitView` 内显示一个 UIKit `UIVisualEffectView`。材质采用 `UIGlassEffect(style: .clear)`，设 `isInteractive = true`，轮廓采用 `UIView.cornerConfiguration = .capsule()`。

空闲和结束时隐藏镜片并清除 effect，没有常驻玻璃底板、原生按钮或第二套标签。Flutter 负责手势、测量与释放时提交；UIKit 负责真实 Liquid Glass 材质。没有自制折射 Shader、截图背景或 `UIButton.Configuration.glass()/prominentGlass()` 按钮。

这使用公开 UIKit 材质接口，不代表复刻了系统 UITabBar 的私有拖动动画和物理参数。Windows 本地的 Flutter 测试使用模拟桥接，只验证交互协议与页面行为；真实光学合成、触感和性能仍需要 macOS/Xcode 编译及 iPad 装机确认。

独立默认关闭的设置保留原偏好键，名称改为“iPad 顶栏按住拖动切换”和“iPad 侧栏按住拖动切换”，即时生效。桥接能力缺失或更新失败时保留可操作的原控件。

## 已选范围

主导航侧栏与以下13处分类行已接入；原页面业务和控制器继续负责切页：

| 页面 | 分类与保留行为 |
| --- | --- |
| 首页 | 直播/推荐/热门/分区等，保留自定义顺序、数量和再次点击回顶/刷新 |
| 动态主页 | 全部/投稿/番剧/专栏/UP，保留发布入口与页内滑动 |
| 我的收藏 | 视频/追番/追剧/专栏/笔记/话题/课堂，保留横向滚动 |
| 观看记录 | 接口返回的实际分类、暂停提示、多选切换 |
| 稍后再看 | 全部/未看完，保留动态数量、多选与播放全部 |
| 搜索结果 | 原分类与结果数量，包括横向滚动 |
| UP主页 | 实际返回的分类 |
| UP投稿 | 投稿子分类 |
| 视频详情 | 简介/评论/播放列表及按场景出现的放映厅/好友房间 |
| 我的关注/粉丝 | 原分页与回调 |
| 关注分组 | 原分组与数量、稳定分组ID；开启增强后点击原菜单图标管理分组，按住栏目用于拖动选择 |
| 收藏追番/追剧 | 想看/在看/看过 |
| 收藏笔记 | 未发布笔记/公开笔记 |

主侧栏保留原布局、原搜索/头像入口、未读角标与隐藏文字选项，仅目的地触摸区接入长按。关注分组在其他平台或关闭增强时仍使用原长按菜单。

明确排除直播分区和动态详情“转发/评论/赞”。直播搜索、UP页内搜索、番剧点评、首页分区内部的竖向列表以及其他未选入口不自动加入。

## 验证和构建状态

无弹性版本曾通过277项发布回归、21项交互测试；2026-12-11弹性版本的最终结果以本机新证据目录为准。最终范围分析无错误/警告，仅历史页和视频页两条原有提示。原生 iOS 源码准备验证不能替代UIKit实际编译与装机。验收步骤见 `tool/spy/acceptance/ipad-glass-buttons-20261209.md`，本机证据在 `../.state/ipad-glass-hold-20261209/`。

`b98281037` 的旧设计IPA已于2026-12-09 23:01获 workflow_dispatch HTTP204接受；该提交不包含本次修正，也不能作为本次效果的验收包。没有查询其运行、日志、产物或下载文件。未来默认由用户运行构建，只有再次明确要求时才代为提交新IPA；提交后不跟踪。

## 官方依据

- [UIKit 原生弹簧动画](https://developer.apple.com/documentation/uikit/uiview/animate(springduration:bounce:initialspringvelocity:delay:options:animations:completion:))
- [UIGlassEffect.isInteractive](https://developer.apple.com/documentation/uikit/uiglasseffect/isinteractive)
- [采用 Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass)
- [UIGlassEffect](https://developer.apple.com/documentation/uikit/uiglasseffect)
- [UIGlassEffect.Style](https://developer.apple.com/documentation/uikit/uiglasseffect/style)
- [UIView.cornerConfiguration](https://developer.apple.com/documentation/uikit/uiview/cornerconfiguration-7l0ja)
- [UICornerConfiguration.capsule(maximumRadius:)](https://developer.apple.com/documentation/uikit/uicornerconfiguration-swift.struct/capsule(maximumradius:))
- [Adopting Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass)

Apple 文档快照保存在上述本机证据目录。旧常驻按钮研究及实现保留在 Git 历史，不再作为当前设计指导。

# iPad 原生玻璃按住拖动交互

## 当前约定

用户已否定 `b98281037` 的常驻独立玻璃按钮设计。原先把“先做按钮”解释为每项始终显示玻璃，是错误理解；该实现已撤回。以下行为是本次修正的依据：

- 平时保留原来的分页栏和侧栏，包括文字、图标、角标、选中指示、间距与位置。
- 在栏目上按住约180毫秒，才出现一块临时原生玻璃镜片。
- 保持按住并沿栏拖动，镜片随手指移动；此时只预览目标，不切换页面。
- 松手后镜片消失，再通过原控制器切换到目标栏目。同一栏目再次选中仍调用原回顶/刷新回调。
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

修正后277项发布回归通过，其中21项验证按住拖动交互。最终范围分析无错误/警告，仅历史页和视频页两条原有提示。原生 iOS 源码准备通过；未在本轮编译 UIKit 或提交新IPA。验收步骤见 `tool/spy/acceptance/ipad-glass-buttons-20261209.md`，本机证据在 `../.state/ipad-glass-hold-20261209/`。

`b98281037` 的旧设计IPA已于2026-12-09 23:01获 workflow_dispatch HTTP204接受；该提交不包含本次修正，也不能作为本次效果的验收包。没有查询其运行、日志、产物或下载文件。未来默认由用户运行构建，只有再次明确要求时才代为提交新IPA；提交后不跟踪。

## 官方依据

- [UIGlassEffect](https://developer.apple.com/documentation/uikit/uiglasseffect)
- [UIGlassEffect.Style](https://developer.apple.com/documentation/uikit/uiglasseffect/style)
- [UIView.cornerConfiguration](https://developer.apple.com/documentation/uikit/uiview/cornerconfiguration-7l0ja)
- [UICornerConfiguration.capsule(maximumRadius:)](https://developer.apple.com/documentation/uikit/uicornerconfiguration-swift.struct/capsule(maximumradius:))
- [Adopting Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass)

Apple 文档快照保存在上述本机证据目录。旧常驻按钮研究及实现保留在 Git 历史，不再作为当前设计指导。

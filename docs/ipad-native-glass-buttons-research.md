# iPad 原生液态玻璃按钮研究（2026-12-09）

## 实现状态（用户授权开始并恢复后的当前记录）

以下原生按钮方案已实现于 spy/dev：主侧栏及13处已选分页栏。使用独立 UIKit 插件 IpadGlassButtonsPlugin，普通项采用系统 glass()、选中项 prominentGlass()；保留原位布局，没有整条悬浮玻璃底板。Flutter 原控制器和回调继续负责页面行为。

设置 → 外观设置新增“iPad 顶部分页栏玻璃按钮”和“iPad 侧栏玻璃按钮”，默认关闭，可独立即时开启/关闭；只在原生确认 iPadOS26+ 的 iPad 上显示。iPad 小窗仍可用；其他设备继续原控件。

本次软件回归274项通过，改动文件定向分析无错误/警告，原生iOS源码准备检查通过。原生UIKit编译、光学效果、系统交互与装机验收尚待后续IPA，不能以软件测试代替。使用和逐页验证见 `tool/spy/acceptance/ipad-glass-buttons-20261209.md`。

用户最终明确排除直播分区与动态详情“转发／评论／赞”；其他未选入口不纳入。下面的研究历史若写“尚未实现”或“动态详情待选择”，以本节当前记录为准。

## 当前 IPA 与范围

2026-12-09 20:41（Asia/Shanghai），当前导航修复源码 `843fdf818425b31744c0798eeb7e2645a6f63833` / spy/dev 的 IPA workflow_dispatch 已获 HTTP 204 接受。预期为 Release 无签名设备 IPA，Bundle ID 为 `com.spy.piliPlus.dev`。只确认了提交请求，未查询运行、日志或产物，也未确认编译开始或完成。这版包含先前的底栏尺寸修复与导航模式，不包含本文研究中的新玻璃按钮。

用户本轮最新澄清优先：**仅为 iPad 特调；必须采用 iOS 原生 Liquid Glass；暂时只做按钮，保留侧栏和顶部分页栏现有位置与排布；不做当前底栏那种悬浮栏。Windows、Android 不在本次研究后的实现范围。** iPhone 也不因同属 iOS 而默认纳入。

最初本轮只做研究；随后用户明确“就这样，开始吧”，并在暂停保存后明确“继续”，现已完成本节所述源码实现。没有自动追加原生构建；20:41提交的旧版IPA仍不包含新按钮。

## 已核实的原生按钮方案

Apple 提供的 `UIButton.Configuration.glass()` 在 iOS / iPadOS 26 引入，官方定义就是“a button that has a Liquid Glass style”。`prominentGlass()` 提供更醒目的原生玻璃按钮。`clearGlass()` 和 `prominentClearGlass()` 也存在，但不是必须使用；不能把 clear 误当作用户要求的系统全局通透度滑块。

因此，最贴近本次要求的方案是把每个栏目作为一个原生 UIButton：普通项先试系统 glass，选中项先试系统 prominentGlass，并保留可识别的文字/图标选中态。玻璃材质、触摸反馈和系统外观由 UIKit 负责，不自写折射或模仿 iOS 的 Shader。

- 侧栏：原位竖排的“首页／动态／我的”按钮，保持侧栏本身的排版与宽度；不给整列增加悬浮胶囊底板。
- 顶栏：原位横排的文字按钮，按页面原有规则等分或横向滚动；不给整排增加底部导航式的悬浮外框。
- 暂不设计跨按钮拖动选项的镜片、形状合并或 Bottom Tabs 动画。保留页面自身原有的滑动切页，不把“划过按钮栏”擅自改成底栏的拖动选项行为。
- 原生按钮会有系统自己的圆角和光学外观；按钮有圆角与整条导航栏悬浮是两回事。具体大小、选中对比和圆角效果需 iPad 实测，不能从 API 文档声称一定美观。

普通项与选中项采用哪组原生配置，是待原型比较的建议，并非已确认最终视觉。若全栏每个按钮都显得抢眼，可比较“未选中项保留普通原生文字按钮、仅选中项使用原生玻璃”的克制方案。两者都保持当前栏的位置。

不必为了单个按钮先用 UITabBar 或 UISegmentedControl，也不必替换 Flutter 根控制器。UIGlassEffect / UIGlassContainerEffect / SwiftUI GlassEffectContainer 能支持更复杂的玻璃组合，但不是本轮按钮方案的前置条件。

## 用户点名的五处分页栏

| 页面 | 当前内容及源码 | 原位按钮方案需要保留的行为 |
| --- | --- | --- |
| 首页 | 直播、推荐、热门、分区、番剧、影视；`lib/pages/home/view.dart`、`lib/models/common/home_tab_type.dart` | 可配置数量与顺序、横向滚动、当前项再次点击回顶/刷新；保留现有顶栏收起与滚动背景逻辑 |
| 动态 | 全部、投稿、番剧、专栏、UP；`lib/pages/dynamics/view.dart` | 页内滑动切换、再次点击回顶；发布动态按钮和 UP 面板入口不挪进分类按钮组 |
| 我的收藏 | 视频、追番、追剧、专栏、笔记、话题、课堂；`lib/pages/fav/view.dart`、`lib/models/common/fav_type.dart` | 七项保留横向滚动，不强制挤成等宽；再次点击相应列表回顶；各类收藏与顶部操作的业务状态不变 |
| 观看记录 | 全部及接口返回的分类，用户当前看到视频、直播、专栏；`lib/pages/history/view.dart`、`controller.dart` | 不能硬编码四个分类；暂停记录提示、多选删除模式、切类时结束前一类多选、原滑动手势均需保留 |
| 稍后再看 | 全部、未看完，显示数量；`lib/pages/later/view.dart`、`lib/models/common/later_view_type.dart` | 原两项排版、数量更新后的宽度与文字可读性、回顶、多选状态、播放全部按钮保持原行为 |

这五处与下方已勾选的五组额外入口均已接入原生按钮，尚待原生包验证。

## 与现有 Flutter 界面的连接方式

建议复用“Flutter 页面逻辑 + UIKit 原生视图”的桥接方式，但为原位按钮建立独立组件，不改当前已接受的原生底栏材质。

1. 一个按钮行/列使用一个原生容器，内部保留稳定的 UIButton 实例；文字、数量、选中项更新时更新属性，避免重建导致触摸或 VoiceOver 焦点中断。滚动分类行可使用原生 UIScrollView 和内容宽度布局，侧栏保持竖排。
2. Flutter 的 TabController / MainController 继续负责真实选中状态和页面。原生点击通过稳定 ID 回传，调用原有的点击回调；页面手势切换后把真实选中项同步回原生，不建立第二套独立路由。
3. 相同按钮重复点击仍应回传，因为现有多处依赖它回顶或刷新；不能只监听“值改变”而丢掉重复点击。动态分类增删、调整顺序和数量文本更新，也不能用过期索引选错页面。
4. 原生能力检测必须同时要求 iPad 身份与 iPadOS 26+。不能只靠当前窗口最短边是否达到 600 来判断 iPad：小窗、分屏仍是 iPad。Android / Windows / iPhone 都继续走原来的控件，旧 iPadOS 也保留原样。
5. 单行和单列可共享原生按钮样式与事件协议，但分别保留布局规则、原有触摸区、键盘/VoiceOver 顺序。避免每个按钮都创建独立的 Flutter PlatformView。

重要验证点是 UIKit 视图与 Flutter 横向手势的协调、弹窗遮挡、多个原生视图同时出现、系统文字大小与现有界面缩放。现有 UITabBar 的 iPad 用户验收只能提供同类合成经验，不能替代新按钮验证。

## 侧栏外观为什么仍需比较

当前 MainLayout 为侧栏留出独立宽度，内容不在侧栏后面绘制；收藏、历史和稍后再看的分类行也位于列表上方，不是叠在列表上的悬浮层。玻璃按钮后面若主要是纯色，背景折射自然会比较克制，这并不说明没有用原生 Liquid Glass。

按用户“先做按钮”的约束，第一版不为了夸张光学效果擅自移动内容、镜像背景、增加玻璃底板或扩展整条工具栏。首页现有的滚动背景效果照常保留。先比较按钮本身，之后若用户认为背景表现不足，再单独讨论是否调整内容层关系。

侧栏若效果难看，优先比较以下保留原位的选项：

1. 所有项采用原生玻璃按钮，选中项使用更醒目的原生配置。
2. 普通文字/图标按钮 + 仅选中项的原生玻璃，减少视觉堆叠。
3. 侧栏保留普通选中高亮，只对顶部分页按钮使用原生玻璃；用户仍可选择已实现的始终底栏模式。

这些是可回退的视觉候选，没有默认选定替换方案，也没有认定原生侧栏已经丑或已经好看。

## 额外入口的选择状态（2026-12-09 更新）

用户已选择加入：搜索结果分类栏、UP 主页及投稿子分类、视频详情分页、我的关注/粉丝及关注分组、追番/追剧状态与笔记子分类。用户最终排除直播分区和动态详情分类栏。后者是点进单条动态后，互动列表的“转发／评论／赞”三个带数量的按钮，并非动态主页的“全部／投稿／番剧／专栏／UP”。

这些勾选在用户明确开始后已落实为源码，仍不代表实机通过。所有已选项沿用仅 iPad、iOS 原生 Liquid Glass、保留原位按钮排布的约束。直播搜索、UP 页内搜索、番剧点评和分区内容自身的竖向分类等尚未单独选择；不能从旧表格的合并行扩大勾选范围。

| 建议用户查看的入口 | 现有分类举例 | 源码 |
| --- | --- | --- |
| 搜索结果 | 综合、番剧、影视、直播间、用户、专栏，并带结果数 | `lib/pages/search_result/view.dart`、`lib/models/common/search/search_type.dart` |
| UP 个人空间 | 主页/动态/投稿/收藏/追番等，随接口与设置变化；投稿里还有子分类 | `lib/pages/member/view.dart`、`lib/pages/member_contribute/view.dart` |
| 视频详情 | 简介、评论、播放列表；放映厅/好友房间按场景出现 | `lib/pages/video/view.dart` |
| 关注与粉丝、关注分组 | 我的关注/我的粉丝；可自定义的分组名和数量 | `lib/pages/contact/view.dart`、`lib/pages/follow/view.dart`；分组还带长按菜单 |
| 收藏内的二级分类 | 追番/追剧中的想看、在看、看过；笔记里的未发布笔记、公开笔记 | `lib/pages/fav/pgc/view.dart`、`lib/pages/fav/note/view.dart` |
| 直播分区与页内搜索 | 直播分区/子分区、正在直播/主播；UP 页内搜索的视频/动态 | `lib/pages/live_area/view.dart`、`live_area_detail/view.dart`、`live_search/view.dart`、`member_search/view.dart` |
| 动态详情与番剧点评 | 转发/评论/点赞及相应数量；番剧点评分类 | `lib/pages/dynamics_detail/view.dart`、`lib/pages/pgc_review/view.dart` |
| 首页“分区”里的竖向分类 | 分区内容自身的左侧列表，与主导航“首页/动态/我的”侧栏不同 | `lib/pages/rank/view.dart`、`lib/common/widgets/flutter/vertical_tabs.dart` |

更低频的登录方式、黑名单、弹幕屏蔽、表情/选集面板等也存在分类控件。它们不是必须随主界面一起改的对象。上述清单中未选择的对象保持待选，不因控件同名就全局替换；尤其父分类与子分类同时玻璃化，容易让界面太密。

## 后续实现的建议顺序

原生包验收时，先用“稍后再看”验证两个带数量的按钮，再用“首页”验证多分类与横向滚动，侧栏单独验证竖排按钮外观；随后逐页确认其他已接入位置。保持侧栏与顶栏独立可比较，不增加整条玻璃底板。动态详情和直播分区保持排除。

验收至少包含：横竖屏、分屏连续缩放、浅色/深色、系统通透度与辅助功能、长文字/大字体、动态数量和分类增删、重复点击回顶、多选模式、页面滑动切换、返回/弹窗恢复。当前没有新IPA，不声称新按钮已通过原生编译、运行或实机验收。

## 官方依据

- [UIButton.Configuration.glass()](https://developer.apple.com/documentation/uikit/uibutton/configuration-swift.struct/glass())
- [UIButton.Configuration.prominentGlass()](https://developer.apple.com/documentation/uikit/uibutton/configuration-swift.struct/prominentglass())
- [UIButton.Configuration.clearGlass()](https://developer.apple.com/documentation/uikit/uibutton/configuration-swift.struct/clearglass())
- [Adopting Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass)
- [Applying Liquid Glass to custom views](https://developer.apple.com/documentation/swiftui/applying-liquid-glass-to-custom-views)
- [Sidebars](https://developer.apple.com/design/human-interface-guidelines/sidebars)

原生 API 的可用性与用途已核对 Apple 文档；实际按钮外观、Flutter 合成与性能仍需后续 iPad 原型确认。文档快照保存在本机 `.state/navigation-glass-20261209/research`，不含云端构建查询结果。

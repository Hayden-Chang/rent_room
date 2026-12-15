# iOS 使用数据分享

默认构建不含 PostHog 项目配置，启动时不询问，「我的」也不显示开关。缺少项目配置时不会消耗首次询问机会。

## 选择项目

本机可以在工作区的 `ios/.env.posthog.local` 中按 `变量名=值` 每行填写一项。该文件由 Git 忽略。运行 `scripts/check-xcodegen.sh` 或 `scripts/run-xcodebuild.sh` 会重新生成配置。CI 和 Xcode Cloud 忽略该文件，只使用构建环境变量。

| 环境变量 | 取值 |
| --- | --- |
| `IOS_POSTHOG_PROJECT_TOKEN` | 项目的公开 Project Token，前缀为 `phc_`。不要填个人 API Key |
| `IOS_POSTHOG_HOST` | 项目的 HTTPS 采集地址，按项目区域或代理填写 |

显式传入任一环境变量时，整组配置都从环境读取。两项都会写进应用包的 `NativeConfiguration.json`，包括本机生成的 Release 包。将两项环境变量都设为空字符串，或同时移除本地文件与环境变量，再重新生成工程可关闭集成。项目后台还需按 [PostHog iOS 回放文档](https://posthog.com/docs/session-replay/installation/ios) 开启 Record user sessions 并检查采样率。

## 行为与验证

- 用户点「允许」或手动打开「我的」中的开关后保存选择。进入后台暂停并关闭 SDK，返回前台或重启时自动恢复，直到手动关闭。每次启动 SDK 都发送 `session_replay_enabled`，实际回放还受远端配置和采样影响。
- 旧版只记录弹窗是否出现，无法判断是否同意。升级后首次进入重新询问一次，拒绝后不会重复询问。
- 默认遮挡文字、图片和沙盒视图。通过 `replayPublic()` 单独显示应用内置的标题、按钮、图标、清单选项和进度。按钮样式只用于固定操作，含用户数据时需明确标记私密内容。不要对整页、整张房源卡片或可编辑控件取消遮挡。
- 清单搜索框仅将独立绘制的提示语和背景设为公开。真实输入框始终使用 SDK 的默认输入保护。当前版本选用 PostHog 4.5.5 的实验性 GPU 采集，按绘制顺序遮挡滚动内容，避免底部导航被下层字段覆盖。正常回放中的搜索内容显示为星号，可能看出字符数。GPU 采集会额外占用内存，Metal 不可用或渲染失败时 SDK 会回退到矩形遮挡。
- 房源名称、租金、地址、备注、自定义费用、用户影像、地图和相机等保持遮挡。同一位置可能显示固定标签或用户内容时，使用 `replayPublic(when:)` 按数据来源区分。用户输入即使与固定文案一致也应遮挡。
- 保留普通控件的触摸位置，关闭网络遥测、日志、自动页面与交互事件、用户画像。用本地回放样例对照原图和 SDK 导出的实际帧，确认固定文案、图标可见，测试照片、备注、自定义费用名称和数值不可读。
- 本地测试使用临时数据、虚构项目和内存响应，所有事件在进入发送队列前丢弃。正式页面使用 `--business-test <UUID> --replay-fixture`，回放帧检查使用 `--component-review session-replay --replay-example`，清单搜索和总结图标的本机回放使用 `--component-review session-replay --replay-checklist`。这些测试入口仅 Debug 有效。

## 启用前检查

接入真实用户前核对 [Apple 审核指南 2.5.14](https://developer.apple.com/cn/app-store/review/guidelines/#software-requirements) 的明确同意与录制提示要求。当前中文弹窗未明确说明会话回放，界面没有持续的录制提示。遮挡不能保证数据完全匿名。先核对告知文案、隐私政策及 App Store 隐私信息，再用测试项目和虚构房源检查实际接收的事件与回放，特别是地图、相机、相册、输入框和备注。

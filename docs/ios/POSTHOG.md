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
- 屏蔽文字、图片、沙盒视图，并对地图、相机和媒体预览额外遮挡。保留触摸位置，关闭网络遥测、日志、自动页面与交互事件、用户画像。
- 本地测试使用临时数据、虚构项目和内存响应，所有事件在进入发送队列前丢弃。正式页面使用 `--business-test <UUID> --replay-fixture`，回放帧检查使用 `--component-review session-replay --replay-example`，仅 Debug 有效。

## 启用前检查

接入真实用户前核对 [Apple 审核指南 2.5.14](https://developer.apple.com/cn/app-store/review/guidelines/#software-requirements) 的明确同意与录制提示要求。当前中文弹窗未明确说明会话回放，界面没有持续的录制提示。遮挡不能保证数据完全匿名。先核对告知文案、隐私政策及 App Store 隐私信息，再用测试项目和虚构房源检查实际接收的事件与回放，特别是地图、相机、相册、输入框和备注。

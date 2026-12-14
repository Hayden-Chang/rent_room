# 小程序实时日志排查

在有权限的微信小程序实时日志中，按复现时间和版本缩小范围，筛选 `rrdiag`，再看 `op` 和 `phase`。代码使用 [微信实时日志接口](https://github.com/wechat-miniprogram/api-typings/blob/master/types/wx/lib.wx.api.d.ts#L20545-L20597)，同时把 `rrdiag` 写在消息首位。会话回放里只有 Toast 时，另查实时日志。新日志仅适用于包含本次修改的版本，旧会话无法补录。

## 左滑拍照

1. 在同一台设备、同一版本、同一套可编辑房源上，先左滑清单行并点第三个按钮。分别记下点击时间和是否出现相机或相册选择框。
2. 收起左滑菜单，再点右下角相机作为对照。检查 `entry` 是 `swipe` 还是 `floating`。问题编辑器添加照片使用 `issue`。
3. 在同一次小程序运行里，按 `attempt` 关联同一次选择。它从 1 递增，重启后重新计数。不同设备或不同启动可能出现相同编号。
4. 查 `node` 所指的分类、分组或字段，以及实际触发操作的 `gesture`。短按在触摸结束时触发会记作 `touchend`，走点击回调则记作 `tap`。两者均不足以单独证明故障原因。

| 事件 | 说明 |
| --- | --- |
| `media.precheck / fail` | 进入微信接口前房源不可用、不可编辑或会话失效 |
| `media.pick / start` | 发起选择请求。为保留原手势调用时序，先调用接口再写开始日志。这条记录不能证明选择框已显示 |
| `media.pick / fail` | `via=callback` 表示微信返回失败，`throw` 表示调用时同步抛错，`session` 表示会话校验未通过。结合 `errno`、`errCode`、`errorCode`、脱敏的 `errMsg` 和耗时排查 |
| `media.pick / cancel` | 取消，本次不记为故障 |
| `media.pick / success` | 微信返回了所选文件。此时仍需确认文件复制和保存结果。成功回调没有返回文件时记为 `empty` |
| `media.copy / fail` | 大小限制或文件复制失败 |
| `media.attach`、`store.save` | 直接添加照片的关联和保存结果。若写盘失败，检查后续是否出现 `store.save / recovered` |
| `media.stage / success`、`issue.save` | 问题编辑器先暂存照片，点保存后再看问题保存结果 |

失败时尽可能保留机型、系统、微信版本、基础库版本、小程序环境和版本。`pickerAvailable` 只表示接口是否为函数。相机、相册、麦克风授权来自微信的 `getAppAuthorizeSetting`，反映系统给微信的权限。缺失表示没有取得有效值，不等于拒绝。`reason` 根据错误文字归类，判断时优先结合原生错误码及两种入口的对照结果。定位失败时仅读取系统的定位授权状态，不记录经纬度。

如果只有开始记录，可能没有收到回调，也可能微信没有送达后续日志。没有日志时先核对代码版本、查询范围和实时日志是否可用。不要根据单条 Toast 判断机型兼容性，也不要为复现清除用户记录。

## 其他操作

| 事件 | 排查范围 |
| --- | --- |
| `app.error`、`app.rejection`、`app.caught`、`ui.native` | 未捕获异常、被拒绝的 Promise、已捕获的程序错误和通用提示前遗漏的原生错误 |
| `wx.*`、`http.*` | 预览、文件选择与发送、定位、系统设置、页面跳转和网络失败。页面只保留已知的当前页、目标页名称，网络只保留接口分类和状态码 |
| `auth.*`、`profile.*`、`store.*`、`house.delete` | 微信取码、会话验证、本地迁移、资料读写、保存、恢复与删除 |
| `zip.*` | 扫描、导入、导出与分享。分享成功表示微信接口成功回调 |
| `map.*`、`route.*`、`speed.test`、`feedback.*` | 地图服务码、路线为空、测速阶段、反馈回执不匹配 |
| `billing.*`、`credits.*`、`payment.*` | 额度和点数、支付准备、订单创建和核对。只有 `payment.reconcile / paid` 表示服务端确认到账。`wx.requestVirtualPayment / success` 只代表客户端回调成功 |

## 数据范围与验证

- 新增日志由微信实时日志接口发送。没有新建业务日志接口或本地日志文件，原支付诊断通道保持独立。
- 不传房源、检查项或账号标识，不传照片、文件路径、坐标、输入内容、原始请求或响应、凭证和签名。错误文案只保留常用原生错误词，其余替换或去除。异常堆栈只提取已知类型和来源位置。
- 正常输入不打点。相同非拍照错误在 3 秒内合并，最多缓存 64 个去重键。每次拍照保留独立结果。日志接口缺失或写入失败不阻塞业务。
- 在 `apps/wechat` 先执行 `npm run build`，再执行 `npm test -- tests/realtime-diagnostics.test.js`。打包页模拟使用虚构数据。
- 开发者工具交互测试使用 `WECHAT_API_URL='' WECHAT_TEST_DATA_ROOT=xunju-test-rrdiag npm run build`，按 [实例池说明](../../scripts/wechat-pool/README.md) 提交 `dist`，回调为 `node` 加 `tests/e2e/realtime-diagnostics.cjs` 的绝对路径。测试从首页点击进入清单，左滑并点击第三个按钮，再点右下角相机。选择器、Toast 和日志通道均为模拟，不能证明真机权限、弹框或微信后台收到了日志。完成后重新执行普通构建。

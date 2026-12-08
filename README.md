# PayNote

PayNote 是一个本地优先的 iPhone 快速记账 App。核心入口是：

`iPhone 轻点背面三下 -> 快捷指令 -> App Intent 或 URL Scheme -> 快速记账页面`

不监听微信、支付宝或其他 App 通知。所有账单只保存在本机。

## 技术栈

- Swift
- SwiftUI
- SwiftData
- App Intents
- URL Scheme
- Deployment Target: iOS 17.0
- 使用当前最新版 Xcode 和 iOS SDK 构建，需兼容 iOS 26 真机

## Xcode 运行

1. 用 Xcode 打开 `PayNote.xcodeproj`。
2. 选择 `PayNote` Scheme。
3. 选择 iPhone 模拟器或已连接的 iPhone。
4. 如果是真机，打开项目 Target 的 Signing & Capabilities，选择你的 Team。
5. 点击 Run。

## 安装到 iPhone

1. 用数据线连接 iPhone，并在手机上信任这台 Mac。
2. Xcode 顶部设备选择你的 iPhone。
3. Target -> Signing & Capabilities 中选择你的 Apple Developer Team。
4. 点击 Run，Xcode 会构建并安装到手机。
5. 如果系统提示开发者 App 未受信任，进入 iPhone 设置完成信任。

## URL Scheme 测试

安装 App 后，可以测试：

- `paynote://quick-add`
- `paynote://quick-add?amount=18.5&category=food`

包含金额和分类参数时，App 只会自动填充，不会未经确认直接保存。

## 快捷指令和轻点背面设置

1. 打开快捷指令 App。
2. 创建一个名为“快速记账”的快捷指令。
3. 添加本 App 提供的“快速记账”动作。
4. 如果 App Intent 没有显示，则添加“打开 URL”动作。
5. URL 填写：`paynote://quick-add`
6. 打开 iPhone 设置。
7. 进入“辅助功能”。
8. 进入“触控”。
9. 进入“轻点背面”。
10. 选择“轻点三下”。
11. 选择“快速记账”快捷指令。
12. 真机测试轻点背面三下是否可以打开快速记账页面。

## 当前功能

- 首页：恢复旧版资产卡、今日/本月收支小卡、本月结余和最近账单，底部保留“手动添加”。
- 记账：支出与收入独立分类，自动聚焦金额，商家或来源、备注、日期时间，点击分类保存开关。
- 金额：使用 `Decimal`；支持 `1,234.56`，新录入最多两位小数，拒绝不完整数字及科学计数法。历史金额不自动舍入。
- 账单：旧版平铺列表；保留关键词搜索、类型/分类/日期组合筛选，筛选中可开启按日分组；编辑、左滑备注和确认删除。
- 统计：恢复旧版模式/范围选择、收支总额和分类环图；保留分类账单明细，趋势、日均支出和上一等长周期比较放在“更多统计”。
- 预算：在“设置 → 月预算”查看进度和编辑常用额度、单月覆盖；历史月份保留当时生效额度；只累计支出。
- 资产：核对前后金额及差额记录、每月 1 日 9:00 本地提醒、通知点击打开核对页。
- 数据：JSON 完整备份与恢复、CSV 导出、导入前安全备份。
- 快捷入口：原有快速记账动作及新增快速收入动作，兼容轻点背面和 URL Scheme。

## 资产计算与旧数据

`BillService` 负责账单和资产的统一保存，保存失败回滚。页面成功保存后才关闭。

首次设置资产前的账单保持 `affectsBalance = false`；之后新增收入增加资产，支出减少资产。修改账单会撤销旧影响再应用新影响，删除则撤销该记录影响。历史记录不会因升级、启动或查询重复影响资产。

资产核对把输入值作为当前实际资产，不重放历史账单。核对记录不参与收支、趋势或预算，只可修改备注；删除记录不会撤销核对结果。

现有 `Bill` 和 `AccountBalanceSettings` 的持久化字段及存储位置保留，预算使用新增模型。打开存储失败时显示错误，不自动删除数据库或切换到空库。

## 收入快捷入口

- 支出：`paynote://quick-add` 或 `paynote://quick-add?type=expense`
- 收入：`paynote://quick-add?type=income` 或 `paynote://income`
- 预填收入：`paynote://quick-add?type=income&amount=8000&category=salary`
- 资产核对：`paynote://balance-review`

金额和分类参数只预填，必须明确保存。正在编辑时，新入口排队等待，不覆盖草稿。可将快速收入绑定轻点两下，保留快速支出绑定轻点三下。

## 预算

设置中的“月预算”提供常用额度和单月调整。常用额度从本月起生效，修改不会改变历史月份。单月额度优先，移除后回到当月生效的常用额度。停用常用额度不删除历史预算及单月设置。

旧版界面恢复后，预算进度显示在“月预算”中；单月调整时可切换月份查看该月已用、剩余或超支。

未设置预算时不显示虚构额度。收入和资产核对不抵扣支出。日均支出按完整区间的本地日历天数计算，上一周期比较使用相同日历天数。

## 备份与恢复

在设置的“数据管理”中导出 JSON、CSV 或选择 JSON 恢复。JSON 格式版本为 1，包含账单、资产、预算和点击分类保存偏好；金额以十进制字符串保存。CSV 仅用于查看，不作为恢复格式。

- 空库完整恢复：本机账单、资产设置和预算均为空时恢复原始状态，不重放余额影响。
- 已有数据合并：只补充缺失账单，按 UUID 去重；冲突保留本机版本，现有资产、预算和偏好不变。新增历史账单不影响资产。
- 重复导入不会重复增加记录或资产。未知版本、非法记录及文件内重复 ID 整体拒绝。
- 文件上限 25 MB，账单上限 100,000 笔；CSV 正确处理中文、引号、换行及公式文本。

每次导入前生成本机安全备份，可在“导入前安全备份”查看或导出；再次导入仍遵循合并规则。保存失败完整回滚。恢复提醒偏好不会自动请求权限，需要在当前设备允许通知后启用。

## 构建与测试

```sh
xcodebuild -project PayNote.xcodeproj -scheme PayNote -configuration Debug -sdk iphoneos -derivedDataPath build/DerivedData CODE_SIGNING_ALLOWED=NO build
xcodebuild -project PayNote.xcodeproj -scheme PayNote -destination 'platform=iOS Simulator,name=iPhone 17e' -derivedDataPath build/DerivedData CODE_SIGNING_ALLOWED=NO test
```

`PayNoteTests` 使用内存或临时磁盘库测试业务逻辑和旧数据迁移；`PayNoteUITests` 用 `--ui-testing` 启动独立内存数据。截图样本仅在 Debug 测试模式生成，不写入正式数据库。

在 Xcode 中选择原有 Team 和 iPhone，点击 Run 原位更新。保留 Bundle Identifier `com.local.PayNote`，不卸载 App。轻点背面、真实通知权限及送达需要在 iPhone 上验收。

我要开发一个 iPhone 快速记账 App。

核心使用场景：

用户付款完成后，轻点 iPhone 背面三下，系统运行一个快捷指令，然后立即打开本 App 的快速记账页面。

不要尝试监听微信、支付宝或其他 App 的通知。触发方式使用：

iPhone 轻点背面 → 快捷指令 → App Intent 或 URL Scheme → 快速记账页面。

技术栈：

1. Swift
2. SwiftUI
3. SwiftData
4. App Intents
5. URL Scheme
6. 最低支持 iOS 17
7. 所有数据只保存在本地
8. 不需要账户、服务器或云同步

请先实现一个最小可运行版本。

一、数据模型

创建 Bill 数据模型：

* id: UUID
* amount: Decimal
* category: BillCategory
* merchant: String?
* note: String?
* createdAt: Date
* source: BillSource

BillCategory：

* food：餐饮
* transport：交通
* shopping：购物
* entertainment：娱乐
* medical：医疗
* education：学习
* housing：住房
* other：其他

BillSource：

* manual
* backTap
* shortcut
* siri
* screenshot

二、快速记账页面

创建 QuickAddBillView。

页面要求：

1. 页面打开后金额输入框自动获得焦点。
2. 使用数字小数键盘。
3. 金额输入框字体较大。
4. 分类显示为大按钮网格。
5. 商家和备注为可选。
6. 默认时间为当前时间。
7. 支持保存和取消。
8. 来源默认为 backTap。
9. 保存完成后自动关闭页面。
10. 界面简洁，符合 Apple 原生设计。
11. 支持深色模式。

优化操作：

用户输入金额后，点击分类按钮，可以直接创建并保存账单。

设置页面中提供一个开关：

“点击分类后立即保存”

关闭后，用户需要点击保存按钮。

三、URL Scheme

为项目添加 URL Scheme：

paynote

支持以下地址：

paynote://quick-add

打开这个 URL 时：

1. 启动 App。
2. 直接进入 QuickAddBillView。
3. 自动聚焦金额输入框。
4. 将账单来源设置为 backTap。

还要支持参数：

paynote://quick-add?amount=18.5&category=food

如果 URL 中包含 amount 和 category：

1. 自动填充金额。
2. 自动选择分类。
3. 不要未经用户确认直接保存。

请使用 SwiftUI 的 onOpenURL 或合适的路由方案处理。

四、App Intent

实现 QuickAddBillIntent。

在快捷指令 App 中显示的名称：

“快速记账”

运行这个 Intent 时：

1. 打开 App 的 QuickAddBillView。
2. 自动聚焦金额输入框。
3. 来源设置为 shortcut。

创建 AppShortcutsProvider，让“快速记账”出现在快捷指令 App 的 App 快捷指令中。

五、App 页面

创建以下页面：

1. HomeView

   * 今日支出
   * 本月支出
   * 最近账单
   * 手动添加按钮

2. QuickAddBillView

   * 快速添加账单

3. BillListView

   * 所有账单
   * 编辑账单
   * 删除账单

4. StatisticsView

   * 各分类支出
   * 本月支出统计

5. SettingsView

   * 轻点背面设置教程
   * 快捷指令设置教程
   * 点击分类后立即保存开关
   * 隐私说明

六、快捷指令教程

在 README 和 App 设置页面中写明：

1. 打开快捷指令 App。
2. 创建一个名为“快速记账”的快捷指令。
3. 添加本 App 提供的“快速记账”动作。
4. 如果 App Intent 没有显示，则添加“打开 URL”动作。
5. URL 填写：paynote://quick-add
6. 打开 iPhone 设置。
7. 进入“辅助功能”。
8. 进入“触控”。
9. 进入“轻点背面”。
10. 选择“轻点三下”。
11. 选择“快速记账”快捷指令。
12. 真机测试轻点背面三下是否可以打开快速记账页面。

七、开发顺序

第一阶段：
完成 SwiftData、Bill 模型、首页和手动记账。

第二阶段：
完成 QuickAddBillView 和 URL Scheme。

第三阶段：
完成 QuickAddBillIntent 和 AppShortcutsProvider。

第四阶段：
完成账单列表、统计和设置页面。

每完成一个阶段，请告诉我：

* 新建了哪些文件
* 修改了哪些文件
* 如何在 Xcode 中运行
* 如何安装到我的 iPhone
* 如何测试轻点背面
* 当前还存在什么问题

请提供完整、可编译运行的代码，不要只写伪代码。


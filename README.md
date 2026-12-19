# Easy Currency

macOS 15+ 菜单栏多币种换算工具，使用 SwiftUI 和 AppKit 实现。

打开 EasyCurrency.xcodeproj，选择 EasyCurrency scheme，在 My Mac 上运行。仓库已包含 Xcode 工程，只有调整 project.yml 时需要用 XcodeGen 重新生成工程。

点击菜单栏美元图标，在任意金额栏输入数字。拖动币种名称调整顺序，右键移除。使用加号搜索并添加币种，齿轮菜单可打开设置或退出。

汇率来自 [Frankfurter](https://frankfurter.dev/)，以 USD 为基准，每 6 小时自动同步，也可手动刷新。悬停在同步时间上可查看数据源日期。断网时沿用本地缓存。金额仅在本地换算。

运行测试

```sh
xcodebuild -scheme EasyCurrency -destination 'platform=macOS' test
```

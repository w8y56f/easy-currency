# Easy Currency

macOS 15+ 菜单栏多币种换算工具，使用 SwiftUI 和 AppKit 实现。

打开 EasyCurrency.xcodeproj，选择 EasyCurrency scheme，在 My Mac 上运行。仓库已包含 Xcode 工程，只有调整 project.yml 时需要用 XcodeGen 重新生成工程。

点击菜单栏美元图标，在任意金额栏输入数字。拖动币种名称调整顺序，右键移除。使用加号搜索并添加币种，齿轮菜单可打开设置或退出。

汇率来自 [Frankfurter](https://frankfurter.dev/)，以 USD 为基准，每 6 小时自动同步，也可手动刷新。悬停在同步时间上可查看数据源日期。断网时沿用本地缓存。金额仅在本地换算。

运行测试

```sh
xcodebuild -scheme EasyCurrency -destination 'platform=macOS' test
```

底栏可添加币种、复制全部金额、置顶、切换悬浮窗口和打开更多菜单。悬浮时自动置顶，可拖动顶部移动窗口。币种上限默认为 15，复制格式为“人民币(CNY) 33.508”。设置中的“关于”提供手动检查和自动检查更新开关。

更新使用 Sparkle 2.10.1。详见[发布说明](docs/updates.md)。

扁平旗帜来自 [flag-icons 7.3.2](https://github.com/lipis/flag-icons/tree/v7.3.2)，遵循 [MIT 许可](EasyCurrency/Flags/flag-icons-LICENSE.txt)。

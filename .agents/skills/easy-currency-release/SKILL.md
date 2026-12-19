---
name: easy-currency-release
description: 在 Easy Currency 项目中，用户要求“走发布流程”“打包发布到github”或明确要求发布 GitHub Release 时使用。仅讨论、编写发布技能、改版本、调试或用户明确暂缓发布时不触发。
---

# Easy Currency 发布

目标仓库为 w8y56f/easy-currency，分支为 main。版本来自 project.yml 的 MARKETING_VERSION，标签用 v<版本>，产物用 easy-currency-<版本>-universal.dmg。构建号 CURRENT_PROJECT_VERSION 单独递增。

## 检查与决策

1. 核对当前仓库、分支及 gh 身份，获取远端 main 和远端标签，检查 git status、未推送提交、未提交和未跟踪文件。远端有新提交时先安全同步，分叉冲突需解决后继续。记录远端 main、目标标签的原始对象 ID、Release 及资产清单。
2. 读取 main 的 appcast.xml、GitHub 最新 Release、目标标签及同名 Release（含草稿）。列出当前和上次发布的版本及构建号。遇到网络或权限错误不能推断为首次发布。版本与上次相同、清单有同版本或远端已有该标签或 Release 时，**停下询问用户选择覆盖、改用新版本或取消**。覆盖授权只适用于明确指定的版本。改用新版本时使用用户给出的新版本或让用户确认建议的下一补丁版本，重新检查冲突。版本低于已发布最新版本时先确认目标版本。
3. 若有待推送的代码、未提交的修改或需要调整版本，说明文件、提交范围和拟用版本，**询问是否允许提交并推送至 main**。得到允许后只提交相关代码，保留无关改动，禁止强推 main。用户拒绝或未答复时暂停。每次发布包括同版本覆盖都要让构建号高于清单和已发布包的最大构建号。修改项目配置后执行 xcodegen generate，核对工程版本。验证构建源提交与 origin/main 一致，记录其 SHA。使用干净工作树构建，排除本机未提交内容。

## 双语发布说明

首次发布、常规发布和同版本覆盖均执行以下步骤。

- 在 build 下写一份 UTF-8 Markdown 发布说明。先写 `## 简体中文`，再写 `## English`。首次发布介绍主要功能，后续依据实际变更撰写。
- 使用对应的小标题「新增功能 / New Features」「功能优化 / Improvements」「问题修复 / Bug Fixes」，省略没有内容的分类。检查两种语言的功能、修复、安装提示和版本信息一致，英文按自然的软件发布说明表达。
- 发布前逐段核对，任一语言正文缺失、仅有标题、占位符或内容不一致时，先补齐并重新验证。将同一文件传给 scripts/make-appcast.py 和 gh release create 或 gh release edit 的 --notes-file 参数。
- 发布后读取 GitHub Release 的 body 和 XML 解析后的对应版本 description，去除首尾空白后与原稿逐一比较。若内容不一致，修正并复核，涉及清单变更时重新签名。

## 制作与发布

1. 按 [更新文档](../../../docs/updates.md) 运行测试及 Universal Release 构建，核对包内版本、构建号、签名与 arm64、x86_64 双架构。按上次发布以来的变更撰写中英文说明，临时文件放在 build 下。使用 scripts/make-appcast.py 生成 DMG 和待发布的签名清单。只有已确认覆盖时才传 --replace-version。若未公证，在发布说明中写清。核实清单的版本、构建号、URL、长度和签名与 DMG 匹配。
2. 再次核对远端 main 和目标标签未变。新版本从记录的源 SHA 建立标签并发布 GitHub Release，上传 DMG。覆盖时先备份原标签对象、Release 元数据、原同名资产和清单到 build 下，用显式 --force-with-lease=refs/tags/v<版本>:<原对象ID> 仅更新目标标签，更新同名 Release 的说明并替换对应 DMG。仅有标签时创建对应 Release。保留其他资产与其他版本。遇到不可变 Release 或并发变更时停止并报告。
3. 公开下载 DMG，核对 SHA-256、签名及引用的标签提交。通过后将 build/release/appcast.xml 原样复制到仓库根目录，仅提交该文件并推送到 main。按更新文档下载公开清单，验证签名、版本与下载地址。确认 GitHub 上标签、Release、文件、清单一致后，返回版本、构建号、提交、Release 链接、DMG 链接和 SHA-256。
4. 中途失败先查实际远端状态，复用已验证产物。重试时若发现已有同版本且本次没有覆盖授权，先询问。覆盖期间原资产被替换而清单尚未更新时，核对没有并发修改后恢复已备份的原资产和标签，避免旧清单指向签名不符的文件。发生冲突则保留备份并报告已完成和待恢复的步骤。

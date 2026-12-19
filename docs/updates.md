# 发布 Easy Currency

更新源为 main 分支根目录的 appcast.xml。Sparkle 每 24 小时检查一次，用户确认后安装。初始清单为空。签名工具使用登录钥匙串的 easy-currency-release 账户，私钥需单独安全备份。

1. 在 project.yml 递增 CURRENT_PROJECT_VERSION 并设置 MARKETING_VERSION，执行 xcodegen generate 后提交。发布说明依次包含 `## 简体中文` 和 `## English` 两节正文。新建和覆盖 GitHub Release 时，使用同一份文件作为 Release 正文和 Appcast 描述。
2. 在项目根目录执行以下命令，准备 Universal DMG及签名清单。正式分发如使用 Developer ID，应先完成应用签名、公证和装订，再生成 ZIP。

```sh
xcodebuild -scheme EasyCurrency -destination 'generic/platform=macOS' -derivedDataPath build -configuration Release ONLY_ACTIVE_ARCH=NO build
python3 scripts/make-appcast.py /path/to/notes.txt
```

3. 在 GitHub Releases 创建对应的 v版本号 标签，上传 build/release 下生成的 easy-currency-版本号-universal.dmg。保留文件名和二进制内容。下载公开 DMG 并通过 cmp 核对。
4. 将 build/release/appcast.xml 复制到仓库根目录，提交并推送至 main。下载公开清单并核验签名。

```sh
curl -fsSL https://raw.githubusercontent.com/w8y56f/easy-currency/main/appcast.xml -o build/live.xml
build/SourcePackages/artifacts/sparkle/Sparkle/bin/sign_update --account easy-currency-release --verify build/live.xml
```

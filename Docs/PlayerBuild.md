# 玩家版与验证版

在项目根目录运行。构建面向 Apple Silicon、macOS 27 和 Metal 4.1。版本 0.02，构建 7。

## GitHub 发布

[v0.02](https://github.com/ipseitylab/FeliCity/releases/tag/v0.02) 对应本次发行的源码。运行 `./Scripts/release.sh` 构建玩家版，在 GitHub Releases 上传以下两个文件。

| 文件 | 用途 |
| --- | --- |
| `Build/Public-0.02/FeliCity-0.02-arm64.dmg` | 玩家版应用和「应用程序」快捷方式。应用内含十座巡游城市和八个建设练习场景。 |
| `Build/Public-0.02/SHA256SUMS.txt` | 在下载目录运行 `shasum -a 256 -c SHA256SUMS.txt` 校验磁盘映像。 |

GitHub 根据标签提供源码压缩包。如需单独分发双语介绍和截图，可使用 `python3 Scripts/homepage.py` 生成 `Build/FeliCity-GitHub-Homepage.zip`。

## 构建与校验

| 命令 | 产物与用途 |
| --- | --- |
| `Scripts/app.sh` | 在独立的 .build/player 中优化编译，生成 Build/FeliCity.app。本地临时签名，可在本机构建后验证。 |
| `Scripts/app.sh --binary-only` | 构建玩家版，使用本机 Blender 附带的 Python 将工坊适配器编译为字节码。0.02 使用 Blender 5.3 和 Python 3.13，转换原始模型需要兼容的 Python 字节码版本。普通游玩和已打包资产不需要 Blender。 |
| `Scripts/player-image.sh` | 将上述玩家版和「应用程序」快捷方式封装成 DMG。只读挂载后复核签名、资源与安装，生成 `Build/Public-0.02` 下的镜像和 SHA256SUMS.txt。 |
| `Scripts/app.sh --qa` | 生成 Build/FeliCity-QA.app。保留检查、基准、导出及创作命令，使用不同的应用标识。 |
| `Scripts/check-player.sh` | 校验当前玩家版，改动临时副本的转换器资源，要求系统和游戏都拒绝该副本，再复验原件。 |
| `Scripts/playtest-guide.sh` | 用游戏界面与 Metal 离屏渲染，生成 7 章、42 张实机画面的离线指南。先生成指南再打包即可随包携带。 |
| `Scripts/commute-playtest.sh` | 独立生成[澄湾经营存档](Chengwan.md)，供公交运力和政策对照使用。默认输出到 `Build/Chengwan-0.02`，不改动已签名的应用和磁盘映像。 |
| `Scripts/pack-playtest.sh` | 在 Build/Release-0.02 内单独构建本地玩家版，从已签名的应用复制八个建设场景，逐个按玩家时钟运行一天，检查存档重读、磁盘映像、签名和安装。已有同版本的构建时，加 `--use-built` 可直接复用已验签的玩家版。 |
| `Scripts/release.sh --image-only` | 复用已构建的本机二进制玩家版，复查签名、安装与资源，导出公开主页并打包 DMG。 |
| `Scripts/release.sh` | 检查文档和资产，串行运行 Release 测试，构建纯二进制玩家版，核验签名、抗篡改和安装，生成公开主页与 DMG。可用 `--extended` 运行包含截图、性能和长期模拟的额外验证。 |
| `Scripts/release.sh --source-only` | 生成本地源码归档，核对文件内容和执行权限。需要当前镜像与校验清单。 |

验证版可通过 `Build/FeliCity-QA.app/Contents/MacOS/FeliCity --interface Build/MenuPreview menu` 拍摄主菜单、画面、声音和工坊预览。需图形会话，捕获范围仅为当前进程的游戏窗口，工坊示例安装到临时目录。追加 `en small` 可检查英文小窗口。验证截图和离线图册仅用于内部检查。

## 社区版与独立验签

使用 `Scripts/app.sh --community` 构建品牌和数据目录独立的社区版。每种渠道的身份显示及发布决策见[构建来源说明](BuildOrigin.md)。

## 签名与验证

本机玩家版使用 [`Scripts/version.conf`](../Scripts/version.conf) 中的 `adhoc_id` 作为临时签名标识。运行 `codesign -dv --verbose=4 Build/FeliCity.app` 可以核对以下两项。

```text
Identifier=https://github.com/ipseitylab/felicity
Signature=adhoc
```

应用包标识仍为 `city.felicity.mac`。启动时，游戏分别检查包标识和签名标识。签名中的网址用于标明项目来源，不能证明发布者身份。社区版、验证版和 Developer ID 构建使用各自的签名规则。

玩家版通过编译条件排除开发命令分派和着色器源码回退，只保留只读的 `--check-install`。快速进入场景的 `--playtest` 仅供开发构建使用。使用优化构建、限制最终程序对外可见的符号、关闭 Swift 反射字段名称、剥离本地符号与调试信息。保留 SwiftUI 与 Codable 依赖的运行时元数据。符号文件留在构建目录，用于内部崩溃分析。着色器在打包前编译为单份 World41.metallib。公开包中的工坊转换器使用签名的 `Convert.pyc`。

启动时以及调用外部模型转换器前，通过 Security.framework 的 SecStaticCodeCheckValidity 验证整个应用，检查程序标识和 Hardened Runtime 标记。玩家版没有调试、关闭库验证或 JIT 等额外权限。发布审计检查签名、代码导出、开发命令、资源哈希和存档边界，失败时停止替换已有应用。用户存档及外部内容位于签名包之外，独立验证。

## 对外分发

使用 `security find-identity -v -p codesigning` 查询本机 Developer ID Application 身份。FELICITY_SIGN_IDENTITY 可填完整证书名称或证书哈希，FELICITY_TEAM_ID 填十位团队 ID。正式构建会先检查本机是否有唯一匹配的有效身份。设置这两个环境变量后，运行 `Scripts/app.sh --distribution` 生成带安全时间戳的应用，或用 `Scripts/release.sh --distribution` 完成全流程，另对 DMG 签名。此模式编译时固定团队 ID，要求 Apple 签发的 Developer ID Application 证书，并在实际玩家进程中校验。缺少配置、证书无效或团队不符都会失败。

签名脚本不会上传任何文件。正式分发前还需要用有权提交的 Apple 开发者账户完成公证和装订，再重新生成最终文件的 SHA-256 清单。可参照 [Apple 的公证指南](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution) 和 [Hardened Runtime 说明](https://developer.apple.com/documentation/security/hardened-runtime)。

本地临时签名可以发现文件变化，不能证明发行人身份。上述措施减少可直接分析的符号与诊断功能、识别签名包变化，不能保证客户端绝对无法逆向或修改。请勿在客户端内嵌长期密钥或凭据。

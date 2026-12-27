# 构建来源与社区发行

## 玩家如何识别来源

主菜单和「设置 → 通用」显示相同的版本号和构建号。点击版本号下方项目简介中的 [GitHub 社区](https://github.com/ipseitylab/FeliCity) 即可访问仓库。本地试玩版省略构建渠道和应用标识。源码版、测试版和社区版保留各自的来源标识。Developer ID 构建在启动前核对应用标识、签名封装的资源、运行时标记、签名证书和构建时给定的 Team ID。通过后设置页显示团队编号。安装语言包无法改写项目简介、网址或构建来源。

程序自己显示的文字不能独立证明来源。核对一个下载包时，从可信的项目网站、已确认的代码仓库或可信的维护者渠道另行取得团队编号和核验脚本。不要让待检查的下载包同时提供这两项依据。下面的命令不会运行待核验应用。

```sh
Scripts/verify-origin.sh "$EXPECTED_TEAM_ID" "/Applications/FeliCity.app"
```

核验通过表示该应用标识、签名和验签时提供的团队要求一致。副本可以完整保留原版签名，因此该检查无法识别下载渠道，不能阻止原包被转发，也不代表经过额外的内容审核。了解 [Apple 对签名要求和开发团队标识的说明](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements)。签名与[公证](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)是单独的发行步骤。

## 构建方式

`Scripts/version.conf` 中的 `version` 指定发行版本，`build` 指定构建号下限。`Scripts/app.sh` 每次成功打包时递增同一输出应用的构建号，写入其 `Info.plist`，并在应用旁保存隐藏的 `.<应用名>.build` 记录。若应用和记录都被清除，下次打包从配置的下限开始。仅更新构建号不会改变试玩存档名称。

| 命令 | 产物 | 身份 |
| --- | --- | --- |
| `swift build` | SwiftPM 工具版 | 源码构建 |
| `Scripts/app.sh --qa` | `Build/FeliCity-QA.app` | 验证工具 |
| `Scripts/app.sh` | `Build/FeliCity.app` | 本机临时签名 |
| `Scripts/app.sh --community` | `Build/Community City.app` | 独立的社区标志、名称、标识、用户数据目录和本地签名 |
| `Scripts/app.sh --distribution` | `Build/FeliCity.app` | 用当前组织提供的 Developer ID 和 Team ID 签名并复验 |

发行维护者在自己的环境配置 `FELICITY_SIGN_IDENTITY` 和 `FELICITY_TEAM_ID`。凭据与私钥不入库。应用构建及发行镜像挂载后均核对指定团队。当前仓库没有声明任何团队编号就是官方团队。不要用随意填入的编号或自签名构建来声称已经完成正式发行。

## 发行与许可

FeliCity 面向玩家永久免费。[GitHub Releases](https://github.com/ipseitylab/FeliCity/releases) 提供安装包、校验清单及对应版本的源码。项目自有代码采用 [MITNC-1.0](../LICENSE)。

## 再分发检查

1. 随源码附上完整的许可证文本，保留第三方代码和素材的许可声明。
2. 分别清点代码、原始工程、模型、字体、音频、缩略图、场景和品牌素材的权属与授权。逐项记录允许的用途、修改条件和再分发条件。
3. 建议社区衍生版使用自己的名称、图标、包标识和更新渠道，说明技术渊源、改动和维护者。品牌授权由项目方另行说明。
4. 正式签名后，可通过多个可信渠道公布 Team ID、版本和校验清单。团队轮换时单独公布新旧编号、生效版本与过渡期。

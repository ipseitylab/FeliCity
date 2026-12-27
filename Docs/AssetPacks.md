# 创意工坊与 .felpack v1

## 安装和使用

从主菜单、游戏内城市菜单或 ⇧⌘I 进入「创意工坊」。可以使用文件选择器或拖入最多 32 个本地文件。导入按文件独立处理，失败项显示文件名和原因。单个包会在整包内容通过校验后一次性安装。安装后可按名称或 ID 检索、导出、移到废纸篓、打开本地目录或刷新。点条目旁的眼睛可在应用前预览模型、地形、蓝图布局或翻译覆盖率。预览不会写入城市。

| 类别 | 直接导入 | 包内载荷 | 使用效果 |
| --- | --- | --- | --- |
| preset | .felpreset、预设 JSON | API 1 配置，最多 64 KiB | 选择原生编辑器。可配合包内模型，参见[滨河城市开发说明](CommunityKit.md) |
| model | glTF、GLB、USD、USDA、USDC、USDZ、工坊导出的模型 JSON | 四级几何 JSON，最多 3 MiB | 复验几何、网格簇和摘要后加入城市模型槽，进入摆放工具，可撤销 |
| blueprint | v1–v3 JSON、v4 .felbp | 原始蓝图，最多 16 MiB，JSON 必须小于 64 KiB | 验证并预览，点击时才提交摆放和嵌入模型 |
| map | 地图 JSON、.felmap、灰度 PNG 或 TIFF | 游戏地图 .felmap，最多 48 MiB | 打开地图编辑器，可调整参数或取消 |
| language | world 命名空间 JSON | 语言包 JSON，最多 8 MiB | 对照内置英文核验 ICU 消息，应用本次会话覆盖 |

原始模型使用 /Applications/Blender.app 独立转换，默认禁用自动脚本和联网。USD 外部图层没有完整的文件系统隔离，仅使用可信来源的原始模型。游戏包内只支持自包含的静态模型。骨骼、动画、完整 PBR 贴图和原生插件不在接口内。蓝图 v3 只执行受限的摆件指令。安装 .felpack 不调用 Blender，也不加载包提供的动态库或着色器。

使用模型或蓝图时，若还没进入城市，按钮会明确显示在空白城市中使用。已有城市时作用于当前城市。独立导入和编辑器直接导入共享校验器，编辑器内仍能监视用户主动选择的源模型和语言文件。库内版本为不可变快照。

## 创作者命令

用源码构建工具版，或直接使用 SwiftPM 的 Felicity 可执行文件。玩家版不包含这些命令。在源码根目录运行以下命令。输出路径必须尚不存在。

```sh
swift build --product Felicity
tool="$(swift build --show-bin-path)/Felicity"
"$tool" --pack /tmp/Waterfront.felpack demo.waterfront 1 "海岸生活" \
  beacon=Fixtures/Beacon.gltf courtyard=Fixtures/Courtyard.json \
  town=Sources/Felicity/Resources/Maps/00-valley.json zh=Fixtures/Community.json
"$tool" --inspect-pack /tmp/Waterfront.felpack
```

命令格式为 `--pack 输出文件 包ID 修订号 标题 条目键=源文件 ...`。每个命令成功时向标准输出写 JSON 清单，失败时向标准错误写原因并返回非零退出码。可以用 `--inspect-pack` 对包进行离线语义复验。内置示例位于 `Sources/Felicity/Resources/Waterfront.felpack`。两条命令都校验全部条目，不写入玩家库。

## 二进制布局

跨工具接口是 Swift 库 FelicityContracts 的 AssetPack。可用 `AssetPack(id:revision:title:assets:)` 生成包，读取 `encoded` 获取完整字节，`AssetPack(validating:)` 校验信封，`manifest` 读取清单，`payload(for:)` 提取独立内容。游戏层由 PackAsset.decode 按类别复验。

| 顺序 | 字段 |
| --- | --- |
| 1 | 8 字节 ASCII 魔数 FELPK001 |
| 2 | 4 字节小端 UInt32，表示清单的 UTF-8 字节数，范围 1–65536 |
| 3 | JSON 清单，version 固定为 1，包含 id、revision、title、entries |
| 4 | 按 entries 数组顺序紧密拼接各条目原始载荷，无压缩、无路径、无外部引用 |
| 5 | 上述全部字节的 SHA-256 原始摘要，32 字节，不得追加尾随数据 |

包总量最多 64 MiB，1–32 个条目。清单 id 由至少两段小写 ASCII 字母、数字、短横线或下划线组成，以点分隔，不得使用 world 前缀，最多 96 字节。revision 为 1 到 2147483647 的整数。每个条目必须包含唯一单段 key、title、kind、bytes 和小写十六进制 sha256。全名 id.key 最多 160 字节。标题最多 128 字节。摘要用于检测内容变化，不能证明作者身份。

本地目录为 ~/Library/Application Support/Felicity/Packs，最多 128 个包。文件名使用 包ID@修订号.felpack。不同版本可以共存，重复安装相同内容会复用现有文件。同一 ID 的同一修订号若内容不同会拒绝安装。原始单文件自动分配 local. 加载荷摘要的 ID。残缺的信封、符号链接和文件名不匹配的记录会被跳过。使用、导出和移除时复核当前文件与浏览时的摘要。请从游戏中导入外部包，以便在安装前完成语义检查。

# 滨河城市 · 编辑预设 API 1

在「创意工坊」点「安装『滨河城市』」。点眼睛查看预设，点「使用」后继续在城市中编辑。单独的 `.felpreset` 也可拖入。每次使用只选择一个工具，切换工具时请留意尚未确认的草稿。政府政策需要单独采纳。示例包的办公楼在放置前会占用一个城市模型槽，可以撤销。

## 可复现的示例

- [源码与 14 个预设](../Fixtures/CityKit) 和 [可直接导入的包](../Sources/Felicity/Resources/CityKit.felpack)
- [公开 Swift 结构](../Sources/FelicityContracts/EditorPreset.swift) 和 [当前字段、整数边界及枚举](../Fixtures/CityKit-Catalog.json)
- [打包规范和资源预算](AssetPacks.md)

在仓库根目录使用工具版。下面示例将建筑、静态外壳和两种交通工具一起打包。输出文件名需尚未使用。转换 glTF 需要本机 Blender，读取现成的自包含包无需 Blender。

```sh
swift build --product Felicity
tool="$(swift build --show-bin-path)/Felicity"
root="$(mktemp -d)"
"$tool" --preset-catalog "$root/choices.json"
"$tool" --pack "$root/river.felpack" demo.river 1 "滨河示例" \
  facade=Fixtures/CityKit/Lantern.gltf lantern=Fixtures/CityKit/lantern.felpreset \
  rapid=Fixtures/CityKit/rapid.felpreset express=Fixtures/CityKit/express.felpreset
"$tool" --inspect-pack "$root/river.felpack"
```

## 书写格式

每份文件最多 64 KiB。`api` 为整数 1。`id` 使用小写命名空间，至少两段，例如 `demo.river.express`。`names` 必须包含 `en`，可加入 `zh-Hans` 等本地化标题。`editor` 指定宿主面板。`settings` 的键和值均为字符串，包括十进制整数、`"true"` 和 `"false"`。不要把城市内的道路、节点或车辆编号写进预设。

```json
{
  "api": 1, "id": "demo.river.express",
  "editor": "transit",
  "names": {"zh-Hans": "双侧开门快速公交", "en": "BRT"},
  "settings": {"mode": "brt", "vehicle": "brtExpress", "paint": "11417891"}
}
```

| 编辑器 | 指定内容 | 生效方式 |
| --- | --- | --- |
| road | 道路等级、绘制模式、高度、桥隧、右转方案、断面 | 可编辑预览。手工纵断面按地面相对高度给出初始桩 |
| interchange | 立交样式、半径 120–900 米、净高参数 7–24 米 | 下次选择中心后重新勘测进出口，玩家可换主路和调半径 |
| transit | 线路类型、车辆、轨道层位、区域端点、颜色 | 车辆须属于相应线路，实际载客上限、走行与停站由车辆及设施决定 |
| building | 用途、规格、等级、住户、工作岗位、保护和外壳 | 走原有用地、许可、造价、入口与模拟流程。公共设施不接受自定就业和外壳 |
| district | 用地、规格、街区工具、小区形式、产业链、采购与治理 | 居住组团使用住宅分区，工业设备限工厂，指定产物须属于同一条生产链 |
| campus | 园区类型、边界工具和直径 | 等待选址 |
| airport | 单场、双跑道或四跑道方案和朝向 | 等待勘察和确认造价 |
| harbor | 码头模块与朝向 | 需先有港区，可进入选址 |
| ordinance | 网约车异地准入、地铁安检、公交免费、绿色建设、出租车起步与公里价 | 金额单位为分。全市政策预览列出当前值和改动，确认后支持成组撤销 |
| information | 图层 | 进入地图，可继续采样 |
| terrain | 笔刷、半径和强度 | 选择工具后手工施工 |
| camera | 轨道、自由或步行，俯仰角、朝向、视野和轨道距离 | 以度和米为单位，步行模式使用当前位置地面 |

### 道路与建筑

`strips` 从横断面左侧向右排列，限 24 条，断面总宽不超过 96 米。方向 `direction` 为数字 1 或 -1。`widthCM` 用厘米，`paint` 用十进制 RGB 整数。活动车道可指定 `speed` 与 `allow`。省略准入表则沿用游戏默认值，空数组关闭该车道。轨道只接受列车，非机动车道只接受自行车和电动自行车。公路、公交与 BRT 车道可加入 `rescue`。步行权限在建成后的交通设置中按节点区间编辑。未连接站台的车道不会凭空提供乘降。详见 [高架快线断面](../Fixtures/CityKit/rapid.felpreset)。

`building` 可用 `modelKey` 引用同包模型键，例如 `facade`。外壳须为有高度和进深的静态三角网格。正 Y 朝上，正 Z 朝街。模型会等比缩放至可用地块，留出入口与前场。当前支持石材、砖、金属、玻璃、陶瓷与木饰面。近景外壳、统一建造期模型和远景代理共用同一地块。城市保存原始位置流、模型槽及内容摘要。删除安装包后，已建建筑可独立读档。

此接口只读声明式数据。宿主负责有效性、模拟、费用与持久化。新增运动算法、原生插件或脚本需要单独的宿主实现。打包器会拒绝未知设置键、无效枚举、跨包模型引用及不可能的车道组合。版本升级时重新导出字段目录，更新包的修订号并运行离线复验。


# Import fixtures · 导入样例

[Workshop · 创意工坊](../Docs/CommunityWorkshop.md) · [Asset packs · 资产包](../Docs/AssetPacks.md)

| Input · 输入 | What to check | 可以验证什么 |
| --- | --- | --- |
| [Beacon.gltf](Beacon.gltf) · [Beacon.usda](Beacon.usda) | Exercise the Blender adapter with glTF and USD. | 用两种模型格式测试 Blender 转换器。 |
| [Garden.json](Garden.json) · [Courtyard.json](Courtyard.json) | Compare a sequence of garden objects with a courtyard blueprint that uses modules. | 对照简单的树木摆放与有模块依赖的庭院蓝图。 |
| [Community.json](Community.json) | Override one place name and check how other strings fall back to the bundled translation. | 只替换一个地名，观察其他界面文字如何回退到内置翻译。 |
| [CityKit](CityKit/) · [Field catalogue · 字段表](CityKit-Catalog.json) | Inspect the Waterfront presets, the Lantern Centre model and the allowed field values. | 查看「滨河城市」的编辑预设、澄光中心模型和参数边界。 |

Follow the `modelKey` in [lantern.felpreset](CityKit/lantern.felpreset) to the `facade` entry in the [packing example](../Docs/CommunityKit.md). It connects the office preset to its model.

从 [lantern.felpreset](CityKit/lantern.felpreset) 的 `modelKey` 开始，对照[滨河城市打包示例](../Docs/CommunityKit.md)里的 `facade`。这个键把办公楼预设和 [Lantern.gltf](CityKit/Lantern.gltf) 关联起来。

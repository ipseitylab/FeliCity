# Art · 美术源文件

[Repository guide · 项目目录](../Docs/README.md) · [Asset audit · 资产检查](../Docs/AssetAudit.md)

| Original · 原稿 | In the game | 游戏中的用途 |
| --- | --- | --- |
| [Fleet.blend](Fleet.blend) | Inspect the proportions and levels of detail of the base fleet. | 用 Blender 检查各级模型的比例、外形与细节。 |
| [History](History/) | Four SVG murals, their display order and instructions for rebuilding the texture. | 纪念馆四幅展画的 SVG 原稿，目录内有展墙顺序和贴图生成方法。 |

The [fleet generator](../Scripts/bake.py) writes both the Blender scene and the game mesh. Save any manual edits before running it. The [vehicle library](../Sources/Felicity/Vehicles/) contains the procedural road vehicles.

[车队生成脚本](../Scripts/bake.py)同时写入 `Fleet.blend` 和 [Fleet.mesh](../Sources/Felicity/Resources/Fleet.mesh)。重新生成前请保存手工修改。道路车辆的模型库另见 [Vehicles](../Sources/Felicity/Vehicles/)。

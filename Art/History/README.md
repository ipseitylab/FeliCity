# Memorial hall murals

[简体中文](#反法西斯纪念馆展画) · [Art](../README.md)

The four murals in the anti-fascist memorial hall are artistic reconstructions. The original images were generated and then traced into SVG layers with 24 shades of grey. The game renders the museum’s name separately, so the artwork can be shared across languages.

| Left to right | Vector source | Details |
| --- | --- | --- |
| Battle of Shanghai | [Shanghai.svg](Shanghai.svg) | Defenders, a warehouse and the bridge over Suzhou Creek |
| Chinese Expeditionary Force | [Expedition.svg](Expedition.svg) | Troops on foot and a convoy on a mountain road |
| Normandy landings | [Normandy.svg](Normandy.svg) | Landing craft, beach obstacles and the shoreline |
| Postwar trials | [Trials.svg](Trials.svg) | Interpreter headsets, the dock and the courtroom |

Each 1280 × 528 canvas uses closed paths and the even-odd fill rule. After editing the SVG files, run `swift Scripts/bake-murals.swift` from the repository root. The four panels are stacked vertically in [HistoryMurals.png](../../Sources/Felicity/Resources/HistoryMurals.png) for the game and the 3D preview. To trace new artwork, run `swift Scripts/trace-mural.swift input.png output.svg`.

## 反法西斯纪念馆展画

这四幅画是根据历史主题创作的复原场景。底稿由图像生成工具绘制，经轮廓追踪转为 24 阶灰度的 SVG。画中人物为艺术形象。所有展画共用一套无字画面，主入口的馆名由游戏独立排印。

| 展墙从左到右 | 矢量原稿 | 画面线索 |
| --- | --- | --- |
| 淞沪会战 | [Shanghai.svg](Shanghai.svg) | 守军、仓库、苏州河和钢桥 |
| 中国远征军 | [Expedition.svg](Expedition.svg) | 徒步行军、山路与运输车队 |
| 诺曼底登陆 | [Normandy.svg](Normandy.svg) | 登陆艇、浅海和滩头障碍 |
| 战后审判 | [Trials.svg](Trials.svg) | 译音耳机、被告席和法庭 |

每个文件都使用 1280 × 528 的画布。各灰度层由闭合路径组成，采用奇偶填充规则表现孔洞。在矢量编辑器中调整路径后，从仓库根目录运行以下命令即可更新游戏贴图。

```sh
swift Scripts/bake-murals.swift
```

输出文件为 `Sources/Felicity/Resources/HistoryMurals.png`。四个画面从上到下存放，场景和三维预览共用一张灰度纹理。维护新的底稿时，可用 `swift Scripts/trace-mural.swift 输入.png 输出.svg` 提取轮廓。已有的 SVG 可以直接编辑。

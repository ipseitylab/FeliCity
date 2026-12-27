# FeliCity 开发指南

[项目主页](../README.md) · [快速上手](PlayerGuide.md) · [外部资产包与创作者命令](AssetPacks.md) · [玩家版打包与签名](PlayerBuild.md) · [菜单背景](Harbour.md)

从一条通往城外的公路开始，规划街区、设计立交、安排公交。也可以接手一座已有居民的城市，跟随一辆车上下班，观察路网、土地和产业如何相互影响。

![FeliCity 实机画面，河谷城区的高架道路、街区与滨水环岛](FeliCity.jpg)

## 开始游戏

主菜单提供十座内置城市和八个建设场景。选择「新建城市」可以从空地起步，地图全域开放。按 **M** 查看地图，按 **⇧⌘M** 或点左上角城市标志返回菜单，按 **⌘,** 调整设置。

打开 **探索城市 → 建设练习**，选择六向涡轮立交、坡地菱形、高架 BRT 或其他场景。每个场景有独立自动存档，打开时暂停。按空格放行车辆。分步操作见[建设练习与城市巡游](Scenarios.md)。

运行 `./Scripts/commute-playtest.sh` 生成[澄湾](Chengwan.md)，再按 **⌘O** 打开。九点存档从 BRT 进站开始，六点存档适合对照政策。两份存档使用普通城市的自动存档位，请先单独保存当前城市。

空城也有城际车流。7 张预设地图覆盖五大气候带，玩家可从 14 种气候中选择。默认对外公路和立交的上下两层主线均使用高速公路，过境车按市界出入口寻路。已有车流的城市会保留拆路后的路网，未接通时暂停发车。进入「贸易与税务 → 对外连接」可以[跟随过境车和本市车辆](Play.md#跨城行车)，查看出城、外地停留和返程情况。

按 **H** 设计自适应立交，按 **8** 在相邻节点之间设置通行权，按 **T** 安排 BRT、地铁和区域铁路。还可以规划中式小区、为工厂选择污染治理方案，或建设四跑道机场。[内容包接口](CommunityKit.md)支持建筑和编辑预设。

从「探索城市 → 城市巡游」可以直接进入十座内置城市。各项工具和快捷键见[操作手册](Play.md)。

## 从源码构建

在 Apple Silicon Mac 上使用 macOS 27、Xcode 27.3（Swift 6.4）和已安装的 Metal 4.1 工具链。游戏不依赖第三方 Swift 包。内置模型、照片纹理、语言和着色器全部随包提供。下列命令在项目根目录执行。

```sh
./Scripts/app.sh
open Build/FeliCity.app
```

- 运行 `./Scripts/pack-playtest.sh` 单独生成带八份试玩存档的 DMG。用 `open Build/Release-0.02/FeliCity.app` 启动，用 `Scripts/check-player.sh Build/Release-0.02/FeliCity.app` 检查。运行 `./Scripts/playtest-guide.sh` 生成离线图解后再打包即可随附。修改试玩场景后可用 `./Scripts/rebuild-practice.sh` 从源码重新生成这八个开局与预览图。
- 运行 `./Scripts/commute-playtest.sh` 可独立生成 `Build/Chengwan-0.02/Commute.fel` 和 `Council.fel`。脚本用普通预算改造公交干道，以玩家时钟运行两个游戏日，再验证、保存两个时间点。
- `open -n Build/FeliCity-QA.app --args --playtest Southbank` 进入南岸 · 上学路。开局暂停，空格继续。换用 `Skyport`、`Expressway`、`Turnout` 或其他内置示例的文件名（省略扩展名）选择开局。用 `bash Scripts/rebuild-examples.sh` 可从建造服务和模拟器重新导出，导出后再执行 `Scripts/app.sh`。
- `Scripts/app.sh --qa` 生成验证版。以下基准、诊断及创作者命令使用验证版或 SwiftPM 开发构建。玩家版可用 `Scripts/check-player.sh` 检查签名和篡改拦截。
- `Scripts/verify.sh` 运行契约、游戏、二进制存档和 Metal 测试。glTF 与 USD 导入测试需要 `/Applications/Blender.app`，本机用 Blender 5.3.1 验证。
- `python3 Scripts/assets.py` 检查材质指纹、交通模型三角形、分级预算和语言键。主车队的 54 种载具与 LOD 由 [Swift 模型库](../Sources/Felicity/Vehicles) 构建。运行 `.build/release/Felicity --bake-motors Sources/Felicity/Resources/Motors.mesh` 可重建。早期通用资产另用 `/Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup --python-exit-code 1 -P Scripts/bake.py`。
- `Build/FeliCity-QA.app/Contents/MacOS/FeliCity --endurance 42 7 .build/Week.fel 971` 使用与玩家相同的时间比例离线运行七天。末尾的种子可省略。默认游戏速度下一个城市日对应 48 分钟街道运动。
- `bash Scripts/check-week.sh` 按默认时间比例运行南岸和两座不同规模的城市。独立读档脚本对最近 24 小时的默认医保缴费和分区账目逐小时复算，并检查快照中的共享单车存量、预约和最近一次实收罚金。该脚本假设玩家未修改默认缴费方案和时钟，只用于这批测试样本。
- [`bash Scripts/check-save-replay.sh`](../Scripts/check-save-replay.sh) 从空城修路、接通水电、建住宅与商店，入住后手动保存，在独立游戏进程中重开。另测写入中断、跨进程竞争、连续运行与重启续跑、内置城市迁移。临时目录和复测说明见[存档文档](03-Archive.md#重启和中断复测)。
- `bash Scripts/check-ten-million.sh` 用北岸路网、高密度保租住宅和扩容水电生成 1,000 万人城市。它检查开档输入响应、首日结算、三种压缩和双备份恢复，再从首日存档启动新进程续跑六天，覆盖缓存压力变化。最后独立核对医疗账目与罚款。按玩家时钟运行，关闭自动移除车辆，产物保留在新的 `.build/ten-million.*` 目录。生成过程不会改动普通开局或个人存档。
- `Scripts/check-player.sh Build/FeliCity.app /绝对路径/城市.fel` 可在验签和安装检查时附加一个或多个存档。玩家版在独立会话中读取指定主档，构建街道与场景，保持暂停。若实际使用了回退备份，检查会失败。
- [车速、跟车和并线](TrafficFlow.md) 说明车流监测、轻微超速概率、单车跟拍和街景阴影的复验方法。
- `python3 Scripts/traffic-regression.py --jobs 3` 使用压缩审计时钟在 Release 应用上复测两张地图的默认开局和三种城市规模、三组随机种子。可用 `--case metro` 单跑一座默认城市。任何车辆在 300 个物理秒内前进不足一米，程序都会保留现场并以非零状态退出。用 `--replay 路径` 单独重放时不再生成新需求。重放结果独立记录，不覆盖原测试结论。
- `Scripts/release.sh` 构建、验证并制作玩家 DMG。源码归档仅由显式传入的 `--source-only` 生成。使用 `hdiutil` 只读挂载新镜像，从卷内运行应用后再卸载。本地默认使用临时签名。正式签名使用 `--distribution`，公证须另行完成。公开主页、镜像和校验文件的分发方式见[GitHub 发布](PlayerBuild.md#github-发布)。使用 `bash Scripts/release.sh --extended` 可追加百万城 4K 输出的连续整点测试、三座城市的正常时钟复验、九组不同规模及种子的压缩测试，以及全部十一座测试城市的期末队列复查。
- `Build/FeliCity-QA.app/Contents/MacOS/FeliCity` 支持 `--verify Reports/Acceptance`、`--smoke`、`--benchmark Reports/Acceptance`、`--soak`。加上环境变量 `MTL_CAPTURE_ENABLED=1` 后可用 `--trace Reports/Acceptance` 输出 Xcode 帧捕获。多次运行基准会重新生成示例城市。
- 用 `Build/FeliCity-QA.app/Contents/MacOS/FeliCity --motion-check temporal` 检查 300 帧镜头运动，再用 16 帧相同视野切换相机模式，检测时序历史重置时的材质闪动。可将 `temporal` 换成 `spatial` 或 `native`。检查平移、缩放和切换视角时的紫闪，请再运行[窗口合成测试](Metal4-Playback.md#实际窗口中的紫块)。用 `--input-check` 检查移动、跨整点结算、快慢切换以及空格暂停和恢复。
- 源码位于 [Sources/Felicity](../Sources/Felicity)，二进制读写和规则契约位于 [Sources/FelicityContracts](../Sources/FelicityContracts)。[材质清单](../Sources/Felicity/Resources/Materials/sources.json)记录 Poly Haven CC0 资产、来源和 SHA-256。模型源文件见 [Art/Fleet.blend](../Art/Fleet.blend)。

## 项目许可与品牌

FeliCity 面向玩家永久免费。项目自有代码采用 [MITNC-1.0](../LICENSE)。第三方材料的来源及许可见[材质清单](../Sources/Felicity/Resources/Materials/sources.json)与[依赖声明](../Sources/Felicity/Resources/Licenses)。[构建来源与社区发行](BuildOrigin.md)介绍社区版的独立图标、名称和数据目录。

## 架构与对照实现

下表将设计规格与实现、测试对应起来。部分规格描述长期目标，当前行为请结合[自动化测试](../Tests)和[验证脚本](../Scripts/verify.sh)核对。

| 规格 | 主要决策 | 可执行依据 |
|---|---|---|
| [01　世界与内存](01-World.md) | 模块边界、时间尺度、ECS、工作窃取、UMA 限额和压力处理 | [页布局与预算](../Sources/FelicityContracts/Capacity.swift) |
| [02　Metal 帧图](02-Metal.md) | 资源寿命、Metal 4.1 队列、剔除、几何、光照、重建、计算 | [帧图](../Sources/FelicityContracts/Specs/frame.json) · [MSL](../Shaders/Contract.metal) |
| [03　存档与事务](03-Archive.md) | 二进制字节表、分片、迁移、恢复、撤销与重做 | [读写实现](../Sources/FelicityContracts/Archive.swift) |
| [04　创作接口](04-Creators.md) | 资产标准、导入与预览、插件、地图、情景和语言 SDK | [几何](../Sources/FelicityContracts/Content.swift) · [语言](../Sources/FelicityContracts/Localization.swift) |
| [05　经济与人口](05-Numerics.md) | 数值依赖图、财政跨线、市场、就业、生命周期、地价 | [步进图](../Sources/FelicityContracts/Specs/tick.json) · [规则](../Sources/FelicityContracts/Rules.swift) |
| [05B　交通与自然场](05b-Transport-Fields.md) | 路径代价、车流、供水供电、水动力、污染、细节切换与守恒 | [整数分摊](../Sources/FelicityContracts/Conservation.swift) |
| [06　玩法与工程工具](06-Systems.md) | 园区、公共服务、交通、灾害、精密工具、原生交互、音频与导出 | [资产描述样例](../Sources/FelicityContracts/Specs/bollard.json) |
| [07　测试与验收](07-Verification.md) | 测试覆盖、阶段目标、长期稳定和帧率验收 | [验证脚本](../Scripts/verify.sh) · [测试](../Tests/FelicityContractsTests) |

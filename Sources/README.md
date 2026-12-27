# Source guide · 源码导览

[Home · 项目主页](../README.md) · [Swift package](../Package.swift) · [Tests · 测试](../Tests/)

**One hour in the city.** Follow `HourPass` in [Runtime.swift](Felicity/Simulation/Runtime.swift) alongside [tick.json](FelicityContracts/Specs/tick.json) to see when utilities, journeys and budgets update. To trace a detour, start with [lane routing](Felicity/LaneRouter.swift) and [signal timing](Felicity/LaneControl/SignalTimer.swift).

**一小时的城市生活**　从 [Runtime.swift](Felicity/Simulation/Runtime.swift) 的 `HourPass` 开始，对照 [tick.json](FelicityContracts/Specs/tick.json) 看天气、公共设施、出行与预算怎样排定顺序。想知道居民为什么绕路，可以接着看 [LaneRouter.swift](Felicity/LaneRouter.swift) 和 [路口信号](Felicity/LaneControl/SignalTimer.swift)。

## Targets and interfaces · 编译目标与接口

| Start here · 目录与入口 | Responsibility | 职责 |
| --- | --- | --- |
| [Felicity](Felicity/) · [`Launch.swift`](Felicity/Launch.swift) | App entry point, city simulation and interface | 游戏入口、城市模拟和交互界面 |
| [CivicCore](CivicCore/) · [`Residents.cpp`](CivicCore/Residents.cpp) | C++ routines for population, jobs and commuting | 用 C++ 处理人口、就业与通勤分配 |
| [CivicCore/include](CivicCore/include/) · [`CivicCore.h`](CivicCore/include/CivicCore.h) | Simulation and build identity headers for Swift | 向 Swift 暴露模拟接口和构建标识 |
| [FelCodec](FelCodec/) · [`Zstandard.c`](FelCodec/Zstandard.c) | Save compression, column transforms and ICU formatting | 存档压缩、列转换与 ICU 消息格式化 |
| [FelCodec/include](FelCodec/include/) · [`FelCodec.h`](FelCodec/include/FelCodec.h) | C API for codecs and message formatting | 供 Swift 调用的编解码与消息接口 |
| [FelicityContracts](FelicityContracts/) · [`Archive.swift`](FelicityContracts/Archive.swift) | City archives, asset packs and simulation rules | 定义城市存档、资产包和模拟规则 |
| [FelicityContracts/Specs](FelicityContracts/Specs/) · [`tick.json`](FelicityContracts/Specs/tick.json) | Tick order, frame graph, asset budgets and sample data | 模拟时序、帧图、资产预算及校验样例 |
| [FelicityCheck](FelicityCheck/) · [`main.swift`](FelicityCheck/main.swift) | Command-line archive and GPU checks | 在游戏窗口外检查存档和 GPU 计算结果 |

## City simulation · 城市与经营

| Start here · 目录与入口 | Responsibility | 职责 |
| --- | --- | --- |
| [Simulation](Felicity/Simulation/) · [`Runtime.swift`](Felicity/Simulation/Runtime.swift) | Hourly weather, travel, trade and municipal accounts | 依次推进天气、出行、贸易和市政结算 |
| [Region](Felicity/Region/) · [`CityGenerator.swift`](Felicity/Region/CityGenerator.swift) | Terrain, waterways and regional roads | 生成地形、河道和跨城公路 |
| [Climate](Felicity/Climate/) · [`SeasonalWeather.swift`](Felicity/Climate/SeasonalWeather.swift) | Seasonal weather and precipitation | 按季节和气候生成降水与天气 |
| [Planning](Felicity/Planning/) · [`Zoning.swift`](Felicity/Planning/Zoning.swift) | Land use, housing growth and industrial processes | 划分街区，安排住房、工厂与生产工艺 |
| [Governance](Felicity/Governance/) · [`HealthFinance.swift`](Felicity/Governance/HealthFinance.swift) | Municipal institutions, business conditions and health finance | 处理市政机构、营商环境和医保资金 |
| [Policies](Felicity/Policies/) · [`DistrictPolicies.swift`](Felicity/Policies/DistrictPolicies.swift) | District ordinances, environmental rules and transport policy | 制定分区条例、环保措施与交通政策 |
| [Campuses](Felicity/Campuses/) · [`Campus.swift`](Felicity/Campuses/Campus.swift) | University admissions, campus services and airport operations | 管理大学招生、校园服务和机场园区 |
| [Communication](Felicity/Communication/) · [`Connectivity.swift`](Felicity/Communication/Connectivity.swift) | Mobile connectivity and radio coverage | 计算移动网络覆盖和广播服务范围 |
| [Delivery](Felicity/Delivery/) · [`DispatchOrders.swift`](Felicity/Delivery/DispatchOrders.swift) | Order dispatch, delivery routes and payments | 将订单分给配送员并结算运费 |
| [Fire](Felicity/Fire/) · [`FireResponse.swift`](Felicity/Fire/FireResponse.swift) | Fire spread and emergency response | 模拟火势蔓延与消防调度 |

## Streets and transport · 道路与交通

| Start here · 目录与入口 | Responsibility | 职责 |
| --- | --- | --- |
| [Access](Felicity/Access/) · [`FrontageRouting.swift`](Felicity/Access/FrontageRouting.swift) | Driveways, kerb access and street parking | 连接沿街出入口、车道与停车位 |
| [RoadEditing](Felicity/RoadEditing/) · [`RouteEditor.swift`](Felicity/RoadEditing/RouteEditor.swift) | Road profiles, cross sections and construction limits | 编辑道路纵坡、横断面和施工区段 |
| [Expressway](Felicity/Expressway/) · [`InterchangeEditor.swift`](Felicity/Expressway/InterchangeEditor.swift) | Interchange ramps, viaducts and river crossings | 规划立交匝道、高架桥和跨河通道 |
| [LaneControl](Felicity/LaneControl/) · [`SignalTimer.swift`](Felicity/LaneControl/SignalTimer.swift) | Turn movements, lane permissions and signal timing | 设置转向、车道权限和信号配时 |
| [StreetOrder](Felicity/StreetOrder/) · [`IllegalParking.swift`](Felicity/StreetOrder/IllegalParking.swift) | Traffic monitoring and parking enforcement | 监测道路秩序和违停执法 |
| [Transit](Felicity/Transit/) · [`Timetable.swift`](Felicity/Transit/Timetable.swift) | Bus and rail timetables, boarding and transfers | 编排公交与轨道班次，处理上下车和换乘 |
| [Cycles](Felicity/Cycles/) · [`CycleService.swift`](Felicity/Cycles/CycleService.swift) | Bike sharing, returns and parking | 管理共享单车租还与停车点 |
| [Pedestrians](Felicity/Pedestrians/) · [`FootTraffic.swift`](Felicity/Pedestrians/FootTraffic.swift) | Walking trips, character meshes and gait | 模拟步行出行并生成行人姿态 |
| [Vehicles](Felicity/Vehicles/) · [`RoadFollowing.swift`](Felicity/Vehicles/RoadFollowing.swift) | Vehicle models, car following, merging and turning | 生成车辆模型，处理跟车、并线和转弯 |
| [Aviation](Felicity/Aviation/) · [`StandAllocation.swift`](Felicity/Aviation/StandAllocation.swift) | Airport layouts, stand assignments and runway slots | 规划机场、分配机位和起降时隙 |
| [Maritime](Felicity/Maritime/) · [`DockOperations.swift`](Felicity/Maritime/DockOperations.swift) | Shipping lanes, sailing schedules and cargo handling | 安排航道、船期和港口装卸 |

## Interface and rendering · 界面与画面

| Start here · 目录与入口 | Responsibility | 职责 |
| --- | --- | --- |
| [FrontEnd](Felicity/FrontEnd/) · [`GameSession.swift`](Felicity/FrontEnd/GameSession.swift) | Main menu, preferences and save sessions | 管理主菜单、设置和城市存取 |
| [Interface](Felicity/Interface/) · [`CityOverview.swift`](Felicity/Interface/CityOverview.swift) | City dashboards, municipal panels and construction tools | 展示城市概况、市政面板和建设工具 |
| [Interaction](Felicity/Interaction/) · [`GameInput.swift`](Felicity/Interaction/GameInput.swift) | Input bindings, camera movement and street-level controls | 响应键鼠、相机和步行视角操作 |
| [Information](Felicity/Information/) · [`LayerPicker.swift`](Felicity/Information/LayerPicker.swift) | Land value, resource and service overlays | 生成地价、资源和公共服务图层 |
| [Localization](Felicity/Localization/) · [`Words.swift`](Felicity/Localization/Words.swift) | Language packs and interface strings | 加载语言包并查找界面文案 |
| [Creators](Felicity/Creators/) · [`PackLibrary.swift`](Felicity/Creators/PackLibrary.swift) | Workshop libraries and editor presets | 安装工坊资产包并应用编辑预设 |
| [Catalogue](Felicity/Catalogue/) · [`BuildingLibrary.swift`](Felicity/Catalogue/BuildingLibrary.swift) | Procedural homes, shops and landmarks | 用代码构建住宅、商铺和地标模型 |
| [Rendering](Felicity/Rendering/) · [`UrbanPipelines.swift`](Felicity/Rendering/UrbanPipelines.swift) | Metal pipelines, terrain meshes and scene geometry | 管理 Metal 管线、地形网格和场景几何 |

## Bundled content · 随游戏分发的资源

| Start here · 目录与入口 | Responsibility | 职责 |
| --- | --- | --- |
| [Resources](Felicity/Resources/) · [`World.metal`](Felicity/Resources/World.metal) | Shaders, fleet meshes, translations and Workshop content | 收录着色器、车队模型、语言和工坊资源 |
| [Resources/Catalogue](Felicity/Resources/Catalogue/) | Building and vehicle thumbnails | 建筑与载具的选择界面预览图 |
| [Resources/Examples](Felicity/Resources/Examples/) · [`Southbank.fel`](Felicity/Resources/Examples/Southbank.fel) | Ten built-in cities for city tours | 城市巡游的十座内置城市 |
| [Resources/Practice](Felicity/Resources/Practice/) · [`01-Junction.png`](Felicity/Resources/Practice/01-Junction.png) | Eight hands-on scenarios and preview images | 八个建设练习的起始场景和预览图 |
| [Resources/Maps](Felicity/Resources/Maps/) · [`00-valley.json`](Felicity/Resources/Maps/00-valley.json) | Map presets for new cities | 新建城市时可选的地图预设 |
| [Resources/Materials](Felicity/Resources/Materials/) · [`sources.json`](Felicity/Resources/Materials/sources.json) | Surface textures, credits and checksums | 地表纹理、来源与校验值 |
| [Resources/Licenses](Felicity/Resources/Licenses/) · [`Zstandard.txt`](Felicity/Resources/Licenses/Zstandard.txt) | Third-party notices shipped with the app | 随应用提供的第三方许可声明 |

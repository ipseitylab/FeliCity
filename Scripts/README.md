# Build and distribution · 构建与分发

[Development · 开发指南](../Docs/Development.md) · [Packaging and signing · 玩家版与签名](../Docs/PlayerBuild.md)

Run these commands from the repository root. See [build requirements](../README.md#build) for the toolchain.

在仓库根目录运行下列命令。构建环境见[项目主页](../README.md#build)。

| Command · 命令 | Result | 用途 |
| --- | --- | --- |
| [`./Scripts/app.sh`](app.sh) | Build and check `Build/FeliCity.app`. | 构建本机玩家版并检查安装。 |
| [`./Scripts/app.sh --qa`](app.sh) | Build the QA app with diagnostics, benchmarks and capture tools. | 保留模拟诊断、基准和截图命令。 |
| [`python3 Scripts/check-specs.py`](check-specs.py) | Check local links and compare the published tables with the simulation and frame graphs. | 核对文档链接、模拟依赖和帧图。 |
| [`./Scripts/verify.sh`](verify.sh) | Compile shaders and run C++, Swift and GPU checks. | 编译着色器并验证 C++ 核心、Swift 测试和 GPU 计算。 |
| [`python3 Scripts/assets.py`](assets.py) | Audit textures, levels of detail, geometry budgets and translation keys. | 汇总材质指纹、模型层级、几何预算和语言键。 |
| [`./Scripts/check-player.sh`](check-player.sh) | Verify the player and exercise integrity checks on a temporary copy. | 验证玩家版并用临时副本检查资源完整性。 |
| [`./Scripts/release.sh`](release.sh) | Run release checks and produce the DMG and SHA-256 manifest. | 测试并生成磁盘映像和校验清单。 |

[version.conf](version.conf) sets the version, initial build number and ad hoc signing identifier. The [image builder](player-image.sh) mounts the finished DMG read-only so the [release audit](check-release.py) can verify the bundled app and its resources.

[version.conf](version.conf) 记录版本、起始构建号和本机玩家版的签名标识。[打包脚本](player-image.sh)只读挂载磁盘映像，再由[发行检查](check-release.py)核对应用和内置资源。

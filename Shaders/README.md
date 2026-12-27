# Metal compute checks · Metal 计算验证

The [Contract.metal](Contract.metal) kernel `exchange_depth` transfers water between neighbouring cells. Each transfer adds to one cell exactly what it removes from another. At the boundary a missing neighbour takes the current cell’s value, giving zero flow across the edge.

[Contract.metal](Contract.metal) 的 `exchange_depth` 内核在网格中交换水量。每对相邻单元的流出和流入大小相等、方向相反。边缘单元以自身代替缺失的邻居，边界上没有净流出。

- [DeviceCheck.swift](../Sources/FelicityCheck/DeviceCheck.swift) Compare CPU and GPU output cell by cell. · 逐格对照 CPU 和 GPU 结果。
- [World.metal](../Sources/Felicity/Resources/World.metal) Explore the game’s rendering shaders. · 查看游戏实际使用的着色器。
- [Frame graph · 帧图](../Docs/02-Metal.md) Follow the render passes and their resource dependencies. · 了解渲染阶段和资源依赖。

Run the compute check from the repository root.

从仓库根目录单独运行计算检查。

```sh
./Scripts/metal.sh Shaders/Contract.metal .build/Contract41.metallib
swift run -c release felicity-check .build/Contract41.metallib
```

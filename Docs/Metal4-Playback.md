# Metal 4 渲染与时间控制验证

## 测量方法

使用 Release 构建，记录硬件、系统、工具链和渲染设置。关闭调试层后，在同一座城市、同一机位交替测量两个版本。每个输出尺寸预热 12 帧、采样 120 帧，重复三轮，比较帧率、GPU 耗时的中位数和第 95 百分位数。记录内部渲染尺寸，避免将不同重建倍率的结果直接比较。

`--benchmark` 和 `--million-render` 用于独立测量渲染开销。要计入 SwiftUI、镜头运动与整点结算，使用 `--live`。用 `/usr/bin/time -l` 查看进程内存峰值和最大驻留集。Metal 分配量与进程内存统计有重叠，不能直接相加。

## 镜头与画质

- GPU 分别收集可见的静态网格、地面和水面，主场景的这三类批次各用一次间接绘制。地形复用 16 位索引，测试逐顶点核对七级网格的所有三角形和边缘接缝。网格密度、纹理、阴影、视距和重建分辨率不变。
- 镜头跳切或长时间中断会重置时域历史。天空按观察方向计算运动，车辆和行人按两次实际提交之间的模拟时间计算运动。主渲染、MetalFX 和最终显示通过同一围栏同步。
- 在 GPU 上给历史图像注入绿色通道 NaN 和红色通道无穷值，验证异常像素回退到本帧，同时保留有效的紫色像素。

`--motion-check` 在读取前检查实际输出尺寸。每种模式先回放 300 帧，再保持同一视野，连续 16 帧交替切换相机模式，强制清空时序历史。每隔 4 像素取样，检测相邻帧亮度差超过 16/255 的位置。

## 实际窗口中的紫块

游戏内截图无法覆盖窗口合成阶段。使用 ScreenCaptureKit 采集测试进程自己的游戏窗口，检查平移、缩放及切换镜头时是否出现紫块。测试以白天的默认城市为基准，记录红、蓝通道同时比绿色高出 100 级的像素。其他城市的真实灯光和材质可能影响判断。

在已登录图形桌面的 Mac 上可单独运行窗口回归测试。它使用游戏窗口和界面，依次检查三种模式，仅统计异常像素，测试结束后关闭窗口。

```sh
FEL_WINDOW_CHECK=1 swift test -c release --disable-xctest --filter composedWindowDuringCameraMotion
```

## 时钟

在不同刷新率下比较六档速度的累计步数。10× 时按 10 Hz 交通更新边界拆分 40 毫秒物理步，避免跳过中间的车辆姿态。用 `--input-check` 检查跨整点结算、快慢速切换、暂停和恢复。大城市的实际推进速度受求解和结算耗时影响。

## 复测命令

```sh
./Scripts/app.sh --qa
bin=Build/FeliCity-QA.app/Contents/MacOS/FeliCity
MTL_DEBUG_LAYER=1 MTL_SHADER_VALIDATION=1 "$bin" --verify .build/render-check
for mode in temporal spatial native
do
  MTL_DEBUG_LAYER=1 "$bin" --motion-check "$mode"
done
"$bin" --input-check
"$bin" --smoke
FEL_LIVE_WIDTH=2936 "$bin" --live .build/window-bench 12 4
swift test -c release --disable-xctest
/usr/bin/time -l .build/release/Felicity --benchmark .build/city-bench
/usr/bin/time -l .build/release/Felicity --million-render .build/large-bench
```

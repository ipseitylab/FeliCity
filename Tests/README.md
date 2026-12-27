# Tests · 自动化测试

[Verification · 验证流程](../Docs/07-Verification.md) · [Development · 开发指南](../Docs/Development.md)

| Suite · 测试目录 | Coverage | 范围 |
| --- | --- | --- |
| [FelicityTests](FelicityTests/) | Player actions, simulation outcomes and rendering, from moving into a district to rebuilding an interchange. | 从街区入住到立交改造，覆盖玩家操作、模拟结果和渲染。 |
| [FelicityContractsTests](FelicityContractsTests/) | Archive transactions and recovery, asset packs, localised messages and numerical invariants. | 检查存档事务与恢复、资产包、语言消息及数值约束。 |

Run from the repository root. The first command checks neighbourhoods, interchanges and build identity. The second runs the default suite.

从仓库根目录运行。第一条命令检查街区、立交和版本信息，第二条运行默认测试集。

```sh
swift test -c release --disable-xctest --no-parallel \
  --filter 'FirstDistrictTests|AdaptiveInterchangeTests|BuildOriginTests'
swift test -c release --disable-xctest --no-parallel
```

[Save replay](../Docs/03-Archive.md#重启和中断复测) and [window capture](../Docs/Metal4-Playback.md#实际窗口中的紫块) have separate instructions. Window capture requires an active graphical session.

[存档重启回放](../Docs/03-Archive.md#重启和中断复测)和[窗口画面检查](../Docs/Metal4-Playback.md#实际窗口中的紫块)有独立的运行条件。后者需要已登录的图形桌面。

# M13.2 构建目录与归档

在仓库根目录执行 Make 命令。找本次生成的文件看 `build/`，找已验收版本看 `artifacts/`，恢复硬件原始内容前先核对 `backups/`。三个目录均为本机数据，Git 克隆不包含这些文件。同盘副本无法防止整盘损坏，重要版本和硬件备份应另存到独立介质。

## 日常查找

目录按需创建。M 编号用于文档与历史记录，日常构建按功能分组。

| 内容 | 路径 |
| --- | --- |
| `make build APP=interactive` | `build/firmware/apps/interactive/APP.BIN`，同目录有 ELF、反汇编和原始二进制 |
| 指定非默认 ISA 的应用 | `build/firmware/apps/<ISA>/<名称>/` |
| `make build-shell` | `build/firmware/shell/BOOT.BIN` 和配套的 hello `APP.BIN` |
| 引导与测试固件 | `build/firmware/{boot,tests}/` |
| `make bit` | `build/fpga/standard/davinci_soc.bit`，同目录有检查点、ROM 和完整报告 |
| 无调试版、独立模块、早期顶层 | `build/fpga/{experimental,ooc,legacy}/` |
| 仿真、波形与日志 | `build/sim/{verilator,xsim}/` |
| 主机调试中间文件 | `build/debug/` |
| 完整回归 | `build/reports/regression/test.json`，按计划核对 results |
| 通过板级实现检查的报告副本 | `build/reports/{timing,utilization}/{standard,experimental}.rpt` |
| 其他日志、临时文件 | `build/logs/`、`build/tmp/` |

旧版的显式 `IMAGE=build/...` 路径需要更新。日常开发可以直接使用 `APP=interactive`。共用同一工作区的 Make 任务串行运行。离线回归与 Vivado 实现各自出具报告，均不操作开发板。

## 清理与保留

- `make size` 显示文件占用及其中可清理的缓存。可清理容量已包含在 Build total 中。
- `make clean` 清除 Verilator 编译目录、XSim 的 xsim.dir 和整个 build/tmp。下一次仿真会重新编译。固件、位流、检查点和报告保留。
- `make distclean` 删除整个 build，包括未归档的位流和报告。发现未知顶层条目时拒绝执行。清理前会检查符号链接、挂载点和特殊文件。
- 两条清理命令都保留 `.gen2.local`、`artifacts/` 和 `backups/`。不要把唯一一份源文件或硬件读回放在 build 下。

## 离线生成发布包

从已提交的源码开始，依次执行以下命令。最后一条只生成本地文件，不下载或烧写。

```sh
make doctor
make test
make bit
make build-shell
make build APP=interactive
make archive APP=interactive
```

默认使用 HEAD 的唯一标签，否则取提交号前 12 位。也可指定新名称 `VERSION=trial-01`。同名目录不会被替换。有未提交变更时不能以当前 Git 标签发布。归档使用默认 ISA 与标准调试版，应用由 APP 或本机选择决定。源码指纹覆盖 Makefile、config、rtl、software、verification 和 tools，包括 tools/README.md，不覆盖外部依赖。归档不重编固件，源码或外部依赖变动后请重新执行上述流程。

归档前先核对工具测试没有跳过预期用例。归档入口只核对顶层任务的通过状态和源码指纹，无法从 JSON 判断 unittest 是否跳过了子测试。

归档入口检查标准位流时效、实现报告、完整回归计划、回归源码的 SHA-256 指纹和两份 G2U1 镜像与各自原始二进制的一致性。Vivado 从标准位流生成配置区 MCS，未合并 Flash 应用槽。暂存副本通过 SHA-256 校验后发布到 `artifacts/releases/<版本>/`。清单记录版本、提交、工具、应用与来源。新生成的发布包不自动获得实板验收结论。

```sh
(cd artifacts/releases/V1.0 && sha256sum -c SHA256SUMS)  # 本机已有 V1.0 时使用，新包请替换版本目录
```

## 本机历史数据

- V1.0 发布包保留原始固化位流、配置文件、Shell、交互应用、hello 示例和验收报告。重新生成的位流可能包含不同的时间戳。
- 迁移前的原始证据以 `artifacts/acceptance/V1.0/build/` 为根，保留原有层次以便对照旧记录。历史脚本仅供追溯，不能直接作为当前操作入口。
- 新的实板复位和验收记录保存在 `artifacts/acceptance/{reset,test-board}/run-*/`。Flash、EEPROM 等读回按 `backups/davinci-lite/<介质>/<日期>/` 分类。查看日期、校验清单和对应验收记录后再选择恢复源。部分读回文件仅用于诊断。

## M13.2 迁移验收记录

2026-12-27 完成离线迁移。工具测试 52 项通过，完整回归 37/37 通过。标准位流在 100 MHz 下 WNS +0.033 ns、WHS +0.081 ns。与原 V1.0 位流逐字节比较，仅文件头的生成时间不同。Boot ROM、交互应用及 Shell 与原版一致。本轮未重新上板。

临时发布包通过 MCS 生成、校验和同名保护测试。实际执行 clean 后复查位流时效、镜像、时序与资源报告、回归源码指纹及历史归档。distclean 仅在隔离测试目录验证。原始记录仍可按上面的 V1.0 路径查看，当前构建以 build/reports/regression 下的新报告为准。下一次修改本地源码或工具后，请重新运行完整回归再归档。

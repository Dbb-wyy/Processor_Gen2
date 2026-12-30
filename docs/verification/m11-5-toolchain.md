# M11.5 工具链重构

2026-12-24。验证范围为构建、仿真、实现和位流生成。未改 CPU、外设 RTL、固件源码、引脚或时序约束。当时的实板基线是 [M09 50 MHz UART 引导](../bringup/m09-loader.md)。当前实板基线见 [M13.1.5](../bringup/m13-1-5-reset.md)。现行构建路径与完整离线回归 37/37 的验收结果见 [M13.2](m13-2-build.md)。

## 从哪里开始

```sh
make help
make doctor
make test-tools
make test-core ISA=machine
make test
make bit DEBUG=0
```

[命令对照表](../../tools/README.md) 覆盖原先的 48 个 Shell 入口。M11.5 当时保留 8 个包含专用判据、工具探测或软件构建的脚本，以及两个兼容入口。兼容入口 `tools/check_offline.sh` 和 `tools/check_dual.sh` 均已移除，分别改用 `make test-offline` 和 `make test-dual`。原来的 RV32I 默认核级测试对应 `make test-core ISA=rv32i`。

## 维护方式

- [Makefile](../../Makefile) 声明公开目标。同一调用中的目标顺序执行，防止多个任务覆盖同一镜像。
- [flow.yaml](../../config/flow.yaml) 定义依赖路径和测试组合。[cli.py](../../tools/flow/cli.py) 负责展开、执行、记录结果和传递失败。单个测试可以独立执行。
- [common.py](../../tools/flow/common.py) 封装子进程、固件生成和 Verilator 编译。[cpu.py](../../tools/flow/cpu.py) 管理核级及互连检查，[soc.py](../../tools/flow/soc.py) 组织固件、外设与存储介质模型。
- [xsim.py](../../tools/flow/xsim.py) 从共享文件清单加载 RTL，核对新生成的日志和通过标记。[fpga.py](../../tools/flow/fpga.py) 调用原有 Vivado Tcl，完整实现通过[报告检查](../../tools/board/check_reports.py)之后才进入位流生成。
- 扩展测试时，在相应模块添加用例，注册 Make 目标、Python 任务和适用的测试组合。运行 [工具链自测](../../verification/toolchain/test_flow.py) 检查目标映射，再单独运行用例和所在组合。

## 如何判读结果

M11.5 的完整功能回归按顺序覆盖 25 项离线检查、乘除法、5 种 CPU 配置、仿真 TAP、双仿真器、板级仿真和两项扫描链仿真。当前任务组合见 [flow.yaml](../../config/flow.yaml)。若运行中断，保留的 JSON 可能仅有部分结果。检查命令退出码，并逐项核对计划和结果。

```sh
python3 - <<'PY'
import json
from pathlib import Path
report = json.loads(Path("build/reports/regression/test.json").read_text())
results = report["results"]
if not report["plan"] or [r["task"] for r in results] != report["plan"]:
    raise SystemExit("incomplete run")
if any(r["status"] != "PASS" for r in results):
    raise SystemExit("one or more tasks did not pass")
print(len(results), "tasks passed")
PY
```

Vivado OOC、位流、依赖上代源码的 C 示例和工具链自测有独立入口。下载位流与 UART 上传应用仅由显式硬件命令触发，未包含在回归中。

## 复核记录

M11.5 当时的主工作区单次运行 `make test` 返回 0。该次报告中 36 项按计划顺序全部通过，记录耗时合计 223.2 秒（含编译缓存）。

- 旧入口逐项映射至 48 条 Make 命令。工具链 9 项自测通过，覆盖错误传递、残留日志、缓存清理、无效任务、过期位流和仅编译模式。
- 五种核级配置共 484 次运行，核对 59,640 个事件。另用 verification/rvc/compare.py 比较直通和缓冲取指的 100 组提交及数据请求记录，结果一致。上代冒泡排序 C 示例也通过。
- 独立目录从空 build 开始验证。运行中断后重跑，普通沙箱在第 32 项阻止创建仿真套接字。前 31 项与允许本机进程通信后单独跑通的 TAP、双仿真器、板级、BSCAN、DTM 共覆盖 36 项。分批报告与单次运行报告分别核对。
- 乘法器、存储、互连、debug_soc 四类 OOC 通过。M04 两个探针、M07 和 M09 在隔离目录重新生成位流。原 M09 恢复位流哈希与历史记录一致。
- M11 普通版和调试版均生成 davinci_soc.bit。普通版 WNS/WHS 为 +0.209/+0.035 ns，调试版为 +0.034/+0.035 ns。板级时序和报告判据见 [M11 记录](m11-simulation.md)。仅模拟检查了下载前置条件，未操作实板。

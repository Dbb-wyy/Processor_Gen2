# Processor_gen2

**English** · [简体中文](README.zh-CN.md)

A five-stage RISC-V SoC written in SystemVerilog for the Xilinx Artix-7 XC7A35T. It runs GCC-compiled bare-metal C programs and includes a FreeRTOS port, an SD bootloader, and a UART shell.

I built this project to explore how AI can accelerate the design, integration, and verification of complex RTL systems while I learn processor design along the way.

**Current status** · The standard build meets **100 MHz** post-route timing. [Board checks](docs/bringup/m13-standard.md) cover booting from configuration Flash, RAM loading, GDB hardware breakpoints and interactive UART on the Da Vinci Lite.

[Run a simulation](#quick-start) · [Explore the RTL](#system-design) · [Check verification results](#verification) · [Memory map](docs/memory-map.md)

## Quick start

Run the CPU regression from the repository root on Linux. It requires Python 3.9+ with PyYAML, Verilator, Make, a C++ compiler, and a bare-metal RISC-V GCC toolchain with Binutils and RV32 support. No FPGA or Vivado installation is needed.

```sh
# Override CROSS_COMPILE if your toolchain uses a different prefix.
export CROSS_COMPILE=riscv64-unknown-elf-
make test-core ISA=machine
```

The script builds firmware, simulates the five-stage core, and compares its execution trace against a [Python reference model](verification/core/reference.py). Look for this line before the Make target summary.

```text
PASS: 152 runs, 14644 trace events compared
```

## On the board

The standard bitstream includes CPU debugging. Use `DEBUG=0` only for comparison experiments. With the standard image running, try `make select APP=interactive` followed by `make dev`. This opens the terminal and loads the application into volatile RAM. Ctrl+] closes the terminal. Use `make monitor` to reconnect, or `make flash-sd` to install the selected application on the SD card. See the [RV Shell user guide (Chinese)](docs/guides/rv-shell.md) and [host and Shell guide](docs/guides/host-shell.md).

## System design

The CPU executes from on-chip memory. Instruction fetches and data accesses use separate ports. Peripheral accesses go through an AXI4-Lite to APB4 bridge. DMA and the debug module share access to main RAM through an arbiter.

| Subsystem | Implementation |
| --- | --- |
| [CPU](rtl/core/core32.sv) | Single-issue, in-order RV32IMC_Zicsr_Zifencei with forwarding, hazard detection, and machine-mode traps |
| [Memory and interconnect](rtl/bus/fabric.sv) | 16 KiB boot ROM, 4 KiB boot RAM, 128 KiB main RAM, no cache |
| [Peripherals](rtl/peripherals/) | UART, SPI, I²C, GPIO, two timers, four PWM outputs, watchdog, machine timer, and 32-source PLIC |
| [DMA](rtl/peripherals/dma8.sv) | Eight channels, with six connected to UART, SPI, and I²C and two reserved for expansion |
| [Debug](rtl/debug/) | Optional JTAG transport via BSCANE2 USER2/USER3, halt, single-step, breakpoints, and memory access |
| [FPGA top](rtl/platform/davinci_soc.sv) | ALIENTEK Da Vinci Lite, XC7A35T-FGG484-2, 50 MHz oscillator and MMCM supplying 100 MHz |

### From reset to the shell

The [boot ROM](software/boot/sd_boot.c) looks for `BOOT.BIN` on a FAT32 SD card and checks the image before transferring control to RAM. If SD boot fails, the standard build checks the application slot at Flash address 0x400000 before falling back to the [UART loader](software/boot/uart.c).

In simulation, the [FreeRTOS shell](software/rtos/shell.c) can write a file with `put hello`, read it back with `get`, and request a software reset to launch `APP.BIN` with `boot`. The [filesystem test](tools/flow/soc.py) exercises this sequence with an SD card model.

## Verification

| Scope | Verified result |
| --- | --- |
| [Physical board](docs/bringup/m12-cpu.md) | 50 MHz reset and UART recovery, 100 MHz CPU self-tests, three interrupt classes, 1,000 consecutive UART lines and native JTAG reconfiguration |
| [SoC simulation](docs/verification/m10-offline.md) | Concurrent UART and SPI DMA, SDHC and Flash models, FAT32, FreeRTOS scheduling, and OpenOCD/GDB through a simulated TAP |
| [Full-system verification](docs/verification/m11-simulation.md) | Verilator and XSim cross-checks for forwarding and peripheral traffic. Board-level XSim covers MMCM relock and UART fallback. Both debug configurations meet post-route timing |

### FPGA utilization at 100 MHz

Vivado 2025.2.1 post-route results for the full SoC. WNS and WHS are the worst setup and hold slack, respectively.

| Debug | LUT | FF | BRAM36 | DSP48E1 | WNS | WHS |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Enabled | 7,040 | 4,357 | 37 | 4 | +0.034 ns | +0.035 ns |
| Disabled | 6,067 | 3,722 | 37 | 4 | +0.209 ns | +0.035 ns |

The debug build has only 34 ps of setup margin. Recheck timing after changing RTL, constraints, or the Vivado version.

## Reproduce the full build

Use GNU Make from the repository root. Run `make help` for common commands or `make list` for individual targets. The root Vivado project is the initial scaffold. Generated files go under `build/`.

For the full regression, install OpenOCD with `remote_bitbang`, `gdb-multiarch`, and `mkfs.fat`. Load the Vivado environment for XSim and FPGA implementation. The build also uses two external source trees that are not bundled here. Set these variables to match your installation.

```sh
export FREERTOS_KERNEL=/path/to/FreeRTOS/Source  # Kernel V10.3.1
export XILFFS_SRC=/path/to/xilffs_v5_5/src       # FatFs R0.15a

make doctor             # Check full regression prerequisites
make test               # Run all bundled functional suites, including XSim and GDB
make impl DEBUG=both    # Implement both debug configurations and check reports
```

These commands run without a board and do not program the FPGA or Flash. See the [dependency notes](docs/verification/m10-offline.md) and [timing and CDC checks](docs/verification/m11-simulation.md) for details. Most design notes are in Chinese.

For a focused run, try `make test-dma`, `make test-dual`, or `make test-soc`. Use `make bit DEBUG=0` to generate the non-debug bitstream locally. Find per-target JSON results in `build/reports/` and the [command guide and migration table](tools/README.md) under tools.

## Working with the source

[Documentation index](docs/README.md) · [Build and verification tools](tools/README.md)

- Start at [io_soc.sv](rtl/soc/io_soc.sv) to trace connections between the CPU, peripherals, memory, and debug module.
- Browse [C examples](software/examples/), the [BSP](software/bsp/), and [testbenches](verification/).
- Edit [config/soc.yaml](config/soc.yaml) to change the address map. Run `python3 tools/gen_soc.py` and commit the generated SystemVerilog package, C header, and memory map together.
- See the [architecture notes](docs/architecture.md) and [roadmap](docs/roadmap.md) for design decisions and outstanding board tests.

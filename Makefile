.DEFAULT_GOAL := overview
.NOTPARALLEL:
PYTHON ?= python3
# Goals share generated images. Keep the top-level scheduler serial.
TASKS := test-tools test test-base test-offline test-soc test-cores test-core test-isa test-map \
 test-contract test-bram test-mul test-layout test-dtm-cfg test-firmware test-tap \
 test-muldiv test-rvc test-memory test-bus test-fabric test-debug test-irq-units \
 test-rx test-uart test-irq test-io test-io-soc test-dma test-sd test-flash \
 test-fs test-rtos test-legacy test-forward test-dual sim sim-boot sim-soc sim-dtm \
 sim-bscan build-shell images-m12 images-boot images-soc fs-images check-jtag generate \
 apps select status build run monitor dev debug upload flash-sd flash-shell reset test-board \
 ooc-memory ooc-fabric ooc-mul ooc-system synth impl bit build-soc build-boot \
 build-bscan build-dtm doctor clean distclean size archive program
.PHONY: overview help list $(TASKS)
overview:
	@echo "Processor_gen2  |  make apps  |  make select APP=interactive"
	@echo "  build    Compile locally        run       Load and run in RAM"
	@echo "  monitor  UART only (Ctrl+])     dev       Run with UART"
	@echo "  debug    Load RAM with GDB      status    Show host and USB state"
	@echo "  help     Commands by purpose    list      All task names"
help: overview
	@echo "Applications  APP=name overrides selection once. IMAGE=path skips compilation."
	@echo "  make run [APP=name | IMAGE=app.elf]  |  make dev [PORT=auto BAUD=115200]"
	@echo "  make upload APP=name  (UART bootloader, RAM only)"
	@echo "  make reset [MODE=auto|shell|app|flash|uart]  |  make test-board"
	@echo "SD writes     flash-sd [RUN=1] replaces APP.BIN | flash-shell replaces BOOT.BIN"
	@echo "FPGA          synth | impl | bit [DEBUG=1] | program [DEBUG=1] (FPGA SRAM)"
	@echo "Offline       doctor | build-shell | test-tools | test-core | test-soc | test"
	@echo "Maintenance   size | clean | distclean | archive [VERSION=name] | generate | see tools/README.md"
list:
	@printf '%s\n' $(sort $(TASKS))
$(TASKS):
	@$(PYTHON) -m tools.flow.cli $@

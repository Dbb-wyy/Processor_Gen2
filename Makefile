.DEFAULT_GOAL := help
.NOTPARALLEL:
PYTHON ?= python3
# Goals share generated images. Keep the top-level scheduler serial.
TASKS := test-tools test test-base test-offline test-soc test-cores test-core test-isa test-map \
 test-contract test-bram test-mul test-layout test-dtm-cfg test-firmware test-tap \
 test-muldiv test-rvc test-memory test-bus test-fabric test-debug test-irq-units \
 test-rx test-uart test-irq test-io test-io-soc test-dma test-sd test-flash \
 test-fs test-rtos test-legacy test-forward test-dual sim sim-boot sim-soc sim-dtm \
 sim-bscan images-shell images-m12 images-boot images-soc fs-images check-jtag generate firmware upload \
 ooc-memory ooc-fabric ooc-mul ooc-system synth impl bitstream build-soc build-boot \
 build-bscan build-dtm doctor clean program
.PHONY: help list $(TASKS)
help:
	@echo "make doctor | test-core [ISA=machine] | test-offline | test | test-dual"
	@echo "make firmware [APP=hello] | sim | synth | impl | bitstream [DEBUG=0|1|both]"
	@echo "make list  - all targets; see tools/README.md for dependencies and board access"
list:
	@printf '%s\n' $(sort $(TASKS))
$(TASKS):
	@$(PYTHON) -m tools.flow.cli $@

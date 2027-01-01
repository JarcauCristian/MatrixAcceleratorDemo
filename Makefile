default: sim hello_dummy_build

PROJ_ROOT = $(PWD)

include toolchain/toolchain.mk
include src/rtl.mk
include apps/apps.mk

.PHONY: v80_sources v80_elaborate
v80_sources:
	python3 scripts/v80/sources.py

v80_elaborate: v80_sources
	python3 scripts/v80/elaborate.py

.PHONY: v80_synth v80_platform v80_implement v80_xpm_test
v80_xpm_test: v80_sources v80_firmware v80_mul
	python3 -B scripts/v80/app_test.py --xpm
	timeout 120s python3 -B tests/v80/host_check.py --xpm

v80_implement: v80_platform
	cd runs/v80/platform && vivado -mode batch -nojournal -log implementation.log -source ../../../scripts/v80/implement.tcl

v80_platform: v80_sources
	test -n "$$V80_AMR"
	mkdir -p runs/v80/platform
	cd runs/v80/platform && vivado -mode batch -nojournal -source ../../../scripts/v80/platform.tcl

v80_synth: v80_sources
	mkdir -p runs/v80/synth
	cd runs/v80/synth && vivado -mode batch -nojournal -source ../../../scripts/v80/synth.tcl

export V80_RISCV ?= $(CURDIR)/runs/v80/gnu/install

.PHONY: v80_toolchain v80_isa
v80_toolchain:
	bash scripts/v80/build-toolchain.sh

v80_isa: v80_sources
	python3 scripts/v80/check_isa.py

.PHONY: v80_polymem
v80_polymem: v80_sources
	python3 scripts/v80/simulate.py polymem

.PHONY: v80_accelerator
v80_accelerator: v80_sources
	python3 scripts/v80/simulate.py splitter
	python3 scripts/v80/simulate.py dma
	python3 scripts/v80/simulate.py accelerator

V80_FW := runs/v80/firmware
V80_CC := $(V80_RISCV)/bin/riscv64-unknown-elf
.PHONY: v80_firmware v80_reproduce v80_soc v80_soc_checks v80_app_test v80_mul
v80_app_test: v80_sources v80_firmware v80_mul
	python3 -B scripts/v80/app_test.py
	timeout 120s python3 -B tests/v80/host_check.py

v80_mul:
	mkdir -p $(V80_FW)
	$(V80_CC)-gcc -march=rv64im_zicsr -mabi=lp64 -mcmodel=medany -mno-relax \
		-msmall-data-limit=0 -ffreestanding -nostdlib -static -O2 -Wall -Wextra -Werror \
		-Iapps/common/include -T apps/v80/onchip.ld -Wl,--build-id=none,-Map=$(V80_FW)/mul.map \
		apps/v80/start.S apps/v80/mul.c -o $(V80_FW)/mul.elf
	$(V80_CC)-objcopy -O binary $(V80_FW)/mul.elf $(V80_FW)/mul.bin
	$(V80_CC)-objdump -d $(V80_FW)/mul.elf > $(V80_FW)/mul.dump

v80_soc_checks: v80_soc
	python3 -B tests/v80/check_boot.py

v80_soc: v80_sources v80_firmware
	python3 scripts/v80/boot.py

v80_reproduce: v80_firmware
	cp $(V80_FW)/add.elf $(V80_FW)/first.elf
	cp $(V80_FW)/add.bin $(V80_FW)/first.bin
	$(MAKE) v80_firmware
	cmp $(V80_FW)/first.elf $(V80_FW)/add.elf
	cmp $(V80_FW)/first.bin $(V80_FW)/add.bin
	sha256sum $(V80_FW)/add.elf $(V80_FW)/add.bin

v80_firmware:
	mkdir -p $(V80_FW)
	python3 tests/v80/check_header.py
	$(V80_CC)-gcc -march=rv64im_zicsr -mabi=lp64 -mcmodel=medany -mno-relax \
		-msmall-data-limit=0 -ffreestanding -nostdlib -static -O2 -Wall -Wextra -Werror \
		-Iapps/common/include -T apps/v80/onchip.ld -Wl,--build-id=none,-Map=$(V80_FW)/add.map \
		apps/v80/start.S apps/v80/add.c -o $(V80_FW)/add.elf
	$(V80_CC)-objcopy -O binary $(V80_FW)/add.elf $(V80_FW)/add.bin
	$(V80_CC)-objdump -d $(V80_FW)/add.elf > $(V80_FW)/add.dump
	python3 tests/v80/check_firmware.py

LOG_FILE ?= sim.log
VSIM_CMD = vsim soc_tb +PRELOAD=${APP_ELF} -suppress vsim-8315

clean:
	rm -rf ${SIM_DIR}/* ${BUILD_DIR}

git_submodules:
	git submodule init 
	git submodule update

vsim_gui: vsim_build
	cd ${SIM_DIR} ; vsim -l ${LOG_PATH}/sim.log -do "${VSIM_CMD} -voptargs=+acc"

vsim_cli: vsim_build
	cd ${SIM_DIR} ; vsim -c -l ${LOG_PATH}/sim.log -do "${VSIM_CMD} -voptargs=+acc"

sim: vsim_build
	cd ${SIM_DIR} ; vsim -c -l ${LOG_PATH}/${LOG_FILE} -do "${VSIM_CMD} ; run -a"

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

export V80_RISCV ?= $(CURDIR)/runs/v80/gnu/install

.PHONY: v80_toolchain v80_isa
v80_toolchain:
	bash scripts/v80/build-toolchain.sh

v80_isa: v80_sources
	python3 scripts/v80/check_isa.py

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

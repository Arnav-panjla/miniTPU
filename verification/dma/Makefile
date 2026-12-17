SIM ?= verilator
TOPLEVEL_LANG = verilog
TOPLEVEL = tpu_dma_adapter
COCOTB_TEST_MODULES = test_dma
SIM_BUILD ?= sim_build/dma
COCOTB_RESULTS_FILE ?= $(SIM_BUILD)/results.xml

.NOTPARALLEL:

COCOTB_HDL_TIMEUNIT = 1ns
COCOTB_HDL_TIMEPRECISION = 1ps

ROOT := $(abspath $(CURDIR)/../..)
PORTFOLIO := $(abspath $(ROOT)/..)
P04 := $(PORTFOLIO)/04-axi-dma-controller

export PATH := $(PORTFOLIO)/.venv/bin:$(PORTFOLIO)/.tools/oss-cad-suite/bin:$(PATH)
export PYTHONPATH := $(ROOT):$(CURDIR):$(PYTHONPATH)

CAP_A ?= 32768
CAP_W ?= 32768
CAP_ACC ?= 16384
CAP_O ?= 16384
export CAP_A CAP_W CAP_ACC CAP_O

VERILOG_SOURCES := \
	$(ROOT)/rtl/common/tpu_pkg.sv \
	$(ROOT)/rtl/dma/tpu_dma_adapter.sv \
	$(P04)/rtl/fifo/sync_fifo.sv \
	$(P04)/rtl/control/axi_lite_ctrl.sv \
	$(P04)/rtl/mm2s/mm2s_engine.sv \
	$(P04)/rtl/s2mm/s2mm_engine.sv \
	$(P04)/rtl/dma/dma_top.sv

EXTRA_ARGS += -GCAP_A=$(CAP_A) -GCAP_W=$(CAP_W) -GCAP_ACC=$(CAP_ACC) -GCAP_O=$(CAP_O)
EXTRA_ARGS += -Wno-UNUSEDPARAM -Wno-TIMESCALEMOD -Wno-GENUNNAMED -Wno-UNUSEDSIGNAL

include $(shell cocotb-config --makefiles)/Makefile.sim
SIM ?= verilator
TOPLEVEL_LANG = verilog
TOPLEVEL = tpu_top
COCOTB_TEST_MODULES = test_top
SIM_BUILD ?= sim_build/top
COCOTB_RESULTS_FILE ?= $(SIM_BUILD)/results.xml

.NOTPARALLEL:

COCOTB_HDL_TIMEUNIT = 1ns
COCOTB_HDL_TIMEPRECISION = 1ps

ROOT := $(abspath $(CURDIR)/../..)
PORTFOLIO := $(abspath $(ROOT)/..)
P04 := $(PORTFOLIO)/04-axi-dma-controller

export PATH := $(PORTFOLIO)/.venv/bin:$(PORTFOLIO)/.tools/oss-cad-suite/bin:$(PATH)
export PYTHONPATH := $(ROOT):$(CURDIR):$(PYTHONPATH)

R ?= 8
C ?= 8
CAP_K ?= 256
CAP_A ?= 32768
CAP_W ?= 32768
CAP_ACC ?= 16384
CAP_O ?= 16384
CAP_IMEM ?= 256
export R C CAP_K CAP_A CAP_W CAP_ACC CAP_O CAP_IMEM

VERILOG_SOURCES := \
	$(ROOT)/rtl/common/tpu_pkg.sv \
	$(ROOT)/rtl/mxu/tpu_pe.sv \
	$(ROOT)/rtl/mxu/tpu_skew.sv \
	$(ROOT)/rtl/mxu/tpu_mxu.sv \
	$(ROOT)/rtl/memory/tpu_spad.sv \
	$(ROOT)/rtl/compute/tpu_tile_loader.sv \
	$(ROOT)/rtl/compute/tpu_compute.sv \
	$(ROOT)/rtl/vec/tpu_vec.sv \
	$(ROOT)/rtl/ctrl/tpu_seq.sv \
	$(ROOT)/rtl/ctrl/tpu_csr.sv \
	$(ROOT)/rtl/dma/tpu_dma_adapter.sv \
	$(ROOT)/rtl/top/tpu_top.sv \
	$(P04)/rtl/fifo/sync_fifo.sv \
	$(P04)/rtl/control/axi_lite_ctrl.sv \
	$(P04)/rtl/mm2s/mm2s_engine.sv \
	$(P04)/rtl/s2mm/s2mm_engine.sv \
	$(P04)/rtl/dma/dma_top.sv

EXTRA_ARGS += -GR=$(R) -GC=$(C)
EXTRA_ARGS += -GCAP_A=$(CAP_A) -GCAP_W=$(CAP_W)
EXTRA_ARGS += -GCAP_ACC=$(CAP_ACC) -GCAP_O=$(CAP_O)
# dma_top READ_IMPL/WRITE_IMPL default 0; tpu_dma_adapter instantiates with both 0.
EXTRA_ARGS += -Wno-UNUSEDPARAM -Wno-TIMESCALEMOD -Wno-GENUNNAMED -Wno-UNUSEDSIGNAL
EXTRA_ARGS += --x-assign fast --x-initial fast

include $(shell cocotb-config --makefiles)/Makefile.sim
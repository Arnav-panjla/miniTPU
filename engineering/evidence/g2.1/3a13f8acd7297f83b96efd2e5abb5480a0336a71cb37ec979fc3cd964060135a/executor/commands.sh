#!/bin/sh
# Executed from repo root: 05-mini-tpu
sha256sum rtl/memory/tpu_spad.sv
PYTHONDONTWRITEBYTECODE=1 make -C verification/memory
PYTHONDONTWRITEBYTECODE=1 COCOTB_RANDOM_SEED=20261217 make -j1 smoke

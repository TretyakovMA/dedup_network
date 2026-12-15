TOP_MODULE  = tdl_rx_top_tb
USE_UVM    := ON

NUM_CHANNELS = 4
TEST_DEFINES = +define+NUM_CHANNELS=$(NUM_CHANNELS)

BENCH_RUN_DIR := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
include $(BENCH_RUN_DIR)/../../../../common/scripts/questa.mk
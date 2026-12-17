TOP_MODULE  = tdl_sys_top_tb
USE_UVM    := ON

NUM_CHANNELS ?= 4
TEST_DEFINES = +define+NUM_CHANNELS=$(NUM_CHANNELS)

# Shorten power-up only. The polling interval is configured through SPI.
TEST_SETUP = -GSTARTUP_CYCLES=5000

BENCH_RUN_DIR := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
include $(BENCH_RUN_DIR)/../../../common/scripts/questa.mk

ifeq ($(GUI),OFF)
SYS_DO_COMMAND := $(DO_COMMAND)
DO_COMMAND = $(subst quit;,if {[examine -radix unsigned /$(TOP_MODULE)/test_passed] == 1} {quit -code 0} else {quit -code 1};,$(SYS_DO_COMMAND))
endif

TOP_MODULE := tdl_tx_sensor_axis_tb_top
USE_UVM := OFF

BENCH_RUN_DIR := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
include $(BENCH_RUN_DIR)/../../../../../common/scripts/questa.mk

ifneq ($(GUI),ON)
DO_COMMAND := $(filter-out quit;,$(DO_COMMAND)) if {[examine -radix unsigned /$(TOP_MODULE)/test_passed] == 1} {quit -code 0} else {quit -code 1};
endif

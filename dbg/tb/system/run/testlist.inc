SYS_LONG_TESTS := sys_cyclic_test       \
                  sys_uniform_test      \
                  sys_zipf_test         \
                  sys_hot_cold_test     \
                  sys_phase_change_test \
                  sys_scan_resistance_test \
                  sys_delayed_reuse_test \
                  sys_delayed_reuse_random_test

TESTLIST += sys_base_test $(SYS_LONG_TESTS)

# Avoid recording billions of clock transitions unless explicitly requested.
ifneq ($(filter $(SYS_LONG_TESTS),$(MAKECMDGOALS)),)
SAVE_WLF = OFF
endif

$(SYS_LONG_TESTS): TESTNAME = sys_base_test
$(SYS_LONG_TESTS): RUN_DIR = runs/$@
$(SYS_LONG_TESTS): TEST_SETUP += +I2C_FAST_DEBUG +FILL_DICT +POLL_ROUNDS=512

sys_cyclic_test:       TEST_SETUP += +MODE=CYCLIC +WORKSET_SIZE=65
sys_uniform_test:      TEST_SETUP += +MODE=UNIFORM +WORKSET_SIZE=128
sys_zipf_test:         TEST_SETUP += +MODE=ZIPF +WORKSET_SIZE=256 +ZIPF_ALPHA=1.0
sys_hot_cold_test:     TEST_SETUP += +MODE=HOT_COLD +HOT_PCT=80
sys_phase_change_test: TEST_SETUP += +MODE=PHASE_CHANGE +PHASE_LENGTH=128
sys_scan_resistance_test: TEST_SETUP += +MODE=SCAN_RESISTANCE
sys_delayed_reuse_test: TEST_SETUP += +MODE=DELAYED_REUSE
sys_delayed_reuse_random_test: TEST_SETUP += +MODE=DELAYED_REUSE_RANDOM


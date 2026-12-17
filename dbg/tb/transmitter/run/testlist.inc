TX_TRAFFIC_TESTS := tx_bypass_test        \
                    tx_refresh_test       \
                    tx_tinylfu_test       \
                    tx_slru_test          \
                    tx_clock_test         \
                    tx_lfu_test           \
                    tx_tinylfu_bf_test    \
                    tx_tinylfu_str_test   \
                    tx_tinylfu_nack_test  \
                    tx_bypass_test_dbg    \
                    tx_tinylfu_test_dbg   \
                    tx_slru_test_dbg      \
                    tx_clock_test_dbg     \
                    tx_lfu_test_dbg       \
                    tx_tinylfu_hold_low_test_dbg         \
                    tx_tinylfu_hold_medium_test_dbg      \
                    tx_tinylfu_hold_high_test_dbg        \
                    tx_tinylfu_refresh_test_dbg          \
                    tx_slru_hold_low_test_dbg            \
                    tx_slru_hold_medium_test_dbg         \
                    tx_slru_hold_high_test_dbg           \
                    tx_slru_refresh_test_dbg             \
                    tx_clock_hold_low_test_dbg           \
                    tx_clock_hold_medium_test_dbg        \
                    tx_clock_hold_high_test_dbg          \
                    tx_lfu_hold_low_test_dbg             \
                    tx_lfu_hold_medium_test_dbg          \
                    tx_lfu_hold_high_test_dbg            \
                    tx_lfu_refresh_test_dbg              \
                    tx_slru_thresh_tiny_test_dbg         \
                    tx_slru_thresh_small_test_dbg        \
                    tx_slru_thresh_balanced_test_dbg     \
                    tx_slru_thresh_large_test_dbg        \
                    tx_tinylfu_aging_off_test_dbg        \
                    tx_tinylfu_aging_very_short_test_dbg \
                    tx_tinylfu_aging_short_test_dbg      \
                    tx_tinylfu_aging_medium_test_dbg     \
                    tx_tinylfu_aging_long_test_dbg       \
                    tx_tinylfu_no_aging_test_dbg         \
                    tx_tinylfu_no_cu_test_dbg            \
                    tx_tinylfu_bf_no_cu_test_dbg         \
                    tx_tinylfu_stretch_test_dbg          \
                    tx_bypass_sdr_very_slow_test         \
                    tx_bypass_sdr_slow_test              \
                    tx_bypass_sdr_medium_test            \
                    tx_bypass_sdr_fast_test              \
                    tx_bypass_sdr_very_fast_test



TESTLIST += tx_base_test         \
            tx_reg_hw_reset_test \
            tx_reg_bit_bash_test \
            tx_traffic_test      \
            $(TX_TRAFFIC_TESTS)

$(TX_TRAFFIC_TESTS): TESTNAME = tx_traffic_test
$(TX_TRAFFIC_TESTS): RUN_DIR  = runs/$@


tx_bypass_test:      TEST_SETUP += +BYPASS_EN
tx_refresh_test:     TEST_SETUP += +ALGO=CLOCK +REFRESH_EN +I2C_FAST_DEBUG
tx_tinylfu_test:     TEST_SETUP += +ALGO=TINYLFU
tx_slru_test:        TEST_SETUP += +ALGO=SLRU
tx_clock_test:       TEST_SETUP += +ALGO=CLOCK
tx_lfu_test:         TEST_SETUP += +ALGO=LFU
tx_tinylfu_bf_test:  TEST_SETUP += +ALGO=TINYLFU +BF_EN

tx_tinylfu_nack_test: TEST_SETUP += +ALGO=TINYLFU +DRIVE_NACK +I2C_FAST_DEBUG
tx_tinylfu_str_test:  TEST_SETUP += +ALGO=TINYLFU +STRETCH_SCL +I2C_FAST_DEBUG +DRIVE_TIMEOUT

tx_bypass_test_dbg:  TEST_SETUP += +BYPASS_EN +I2C_FAST_DEBUG
tx_tinylfu_test_dbg: TEST_SETUP += +ALGO=TINYLFU +I2C_FAST_DEBUG
tx_slru_test_dbg:    TEST_SETUP += +ALGO=SLRU +I2C_FAST_DEBUG
tx_clock_test_dbg:   TEST_SETUP += +ALGO=CLOCK +I2C_FAST_DEBUG
tx_lfu_test_dbg:     TEST_SETUP += +ALGO=LFU +I2C_FAST_DEBUG

tx_tinylfu_hold_low_test_dbg:          TEST_SETUP += +ALGO=TINYLFU +TEMP_HOLD_LOW +I2C_FAST_DEBUG
tx_tinylfu_hold_medium_test_dbg:       TEST_SETUP += +ALGO=TINYLFU +TEMP_HOLD_MEDIUM +I2C_FAST_DEBUG
tx_tinylfu_hold_high_test_dbg:         TEST_SETUP += +ALGO=TINYLFU +TEMP_HOLD_HIGH +I2C_FAST_DEBUG
tx_tinylfu_refresh_test_dbg:           TEST_SETUP += +ALGO=TINYLFU +REFRESH_EN +I2C_FAST_DEBUG
tx_slru_hold_low_test_dbg:             TEST_SETUP += +ALGO=SLRU +TEMP_HOLD_LOW +I2C_FAST_DEBUG
tx_slru_hold_medium_test_dbg:          TEST_SETUP += +ALGO=SLRU +TEMP_HOLD_MEDIUM +I2C_FAST_DEBUG
tx_slru_hold_high_test_dbg:            TEST_SETUP += +ALGO=SLRU +TEMP_HOLD_HIGH +I2C_FAST_DEBUG
tx_slru_refresh_test_dbg:              TEST_SETUP += +ALGO=SLRU +REFRESH_EN +I2C_FAST_DEBUG
tx_clock_hold_low_test_dbg:            TEST_SETUP += +ALGO=CLOCK +TEMP_HOLD_LOW +I2C_FAST_DEBUG
tx_clock_hold_medium_test_dbg:         TEST_SETUP += +ALGO=CLOCK +TEMP_HOLD_MEDIUM +I2C_FAST_DEBUG
tx_clock_hold_high_test_dbg:           TEST_SETUP += +ALGO=CLOCK +TEMP_HOLD_HIGH +I2C_FAST_DEBUG
tx_lfu_hold_low_test_dbg:              TEST_SETUP += +ALGO=LFU +TEMP_HOLD_LOW +I2C_FAST_DEBUG
tx_lfu_hold_medium_test_dbg:           TEST_SETUP += +ALGO=LFU +TEMP_HOLD_MEDIUM +I2C_FAST_DEBUG
tx_lfu_hold_high_test_dbg:             TEST_SETUP += +ALGO=LFU +TEMP_HOLD_HIGH +I2C_FAST_DEBUG
tx_lfu_refresh_test_dbg:               TEST_SETUP += +ALGO=LFU +REFRESH_EN +I2C_FAST_DEBUG

tx_slru_thresh_tiny_test_dbg:          TEST_SETUP += +ALGO=SLRU +SLRU_THRESH=TINY +I2C_FAST_DEBUG
tx_slru_thresh_small_test_dbg:         TEST_SETUP += +ALGO=SLRU +SLRU_THRESH=SMALL +I2C_FAST_DEBUG
tx_slru_thresh_balanced_test_dbg:      TEST_SETUP += +ALGO=SLRU +SLRU_THRESH=BALANCED +I2C_FAST_DEBUG
tx_slru_thresh_large_test_dbg:         TEST_SETUP += +ALGO=SLRU +SLRU_THRESH=LARGE +I2C_FAST_DEBUG

tx_tinylfu_aging_off_test_dbg:         TEST_SETUP += +ALGO=TINYLFU +AGING_PERIOD=OFF +I2C_FAST_DEBUG
tx_tinylfu_aging_very_short_test_dbg:  TEST_SETUP += +ALGO=TINYLFU +AGING_PERIOD=VERY_SHORT +I2C_FAST_DEBUG
tx_tinylfu_aging_short_test_dbg:       TEST_SETUP += +ALGO=TINYLFU +AGING_PERIOD=SHORT +I2C_FAST_DEBUG
tx_tinylfu_aging_medium_test_dbg:      TEST_SETUP += +ALGO=TINYLFU +AGING_PERIOD=MEDIUM +I2C_FAST_DEBUG
tx_tinylfu_aging_long_test_dbg:        TEST_SETUP += +ALGO=TINYLFU +AGING_PERIOD=LONG +I2C_FAST_DEBUG
tx_tinylfu_no_aging_test_dbg:          TEST_SETUP += +ALGO=TINYLFU +AGING_DISABLE +I2C_FAST_DEBUG
tx_tinylfu_no_cu_test_dbg:             TEST_SETUP += +ALGO=TINYLFU +CU_DISABLE +I2C_FAST_DEBUG
tx_tinylfu_bf_no_cu_test_dbg:          TEST_SETUP += +ALGO=TINYLFU +BF_EN +CU_DISABLE +I2C_FAST_DEBUG

tx_tinylfu_stretch_test_dbg:           TEST_SETUP += +ALGO=TINYLFU +STRETCH_SCL +I2C_FAST_DEBUG

# I2C_FAST_DEBUG overrides SDR_SPEED with FAST.
tx_bypass_sdr_very_slow_test:          TEST_SETUP += +BYPASS_EN +SDR_SPEED=VERY_SLOW
tx_bypass_sdr_slow_test:               TEST_SETUP += +BYPASS_EN +SDR_SPEED=SLOW
tx_bypass_sdr_medium_test:             TEST_SETUP += +BYPASS_EN +SDR_SPEED=MEDIUM
tx_bypass_sdr_fast_test:               TEST_SETUP += +BYPASS_EN +SDR_SPEED=FAST
tx_bypass_sdr_very_fast_test:          TEST_SETUP += +BYPASS_EN +SDR_SPEED=VERY_FAST

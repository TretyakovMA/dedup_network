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
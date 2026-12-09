TX_TRAFFIC_TESTS := tx_bypass_test                            \
                    tx_tinylfu_test                           \
                    tx_slru_test                              \
                    tx_clock_test                             \
                    tx_lfu_test                               \
                    tx_tinylfu_bf_test

TESTLIST += tx_base_test         \
            tx_reg_hw_reset_test \
            tx_reg_bit_bash_test \
            tx_traffic_test      \
            $(TX_TRAFFIC_TESTS)

$(TX_TRAFFIC_TESTS): TESTNAME = tx_traffic_test
$(TX_TRAFFIC_TESTS): RUN_DIR  = runs/$@

tx_bypass_test:     TEST_SETUP = +BYPASS_EN
tx_tinylfu_test:    TEST_SETUP = +ALGO=TINYLFU
tx_slru_test:       TEST_SETUP = +ALGO=SLRU
tx_clock_test:      TEST_SETUP = +ALGO=CLOCK
tx_lfu_test:        TEST_SETUP = +ALGO=LFU
tx_tinylfu_bf_test: TEST_SETUP = +ALGO=TINYLFU +BF_EN

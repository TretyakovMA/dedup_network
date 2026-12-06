TX_TRAFFIC_TESTS := tx_bypass_test                            \
                    tx_tinylfu_test                           \
                    tx_slru_test                              \
                    tx_clock_test                             \
                    tx_lfu_test                               \
                    tx_tinylfu_bf_test                        \
                    tx_tinylfu_long_aging128_test             \
                    tx_clock_high_reuse_test                  \
                    tx_tinylfu_bf_small_pool_high_reuse_test  \
                    tx_slru_quota4_high_reuse_test            \
                    tx_lfu_dense_test                         \
                    tx_tinylfu_cu_off_dense_test              \
                    tx_tinylfu_aging_off_long_high_reuse_test \
                    tx_tinylfu_bf_rotate_only_dense_test      \
                    tx_slru_quota1_dense_high_reuse_test      \
                    tx_slru_quota255_dense_large_pool_test    \
                    tx_slru_fast_sdr_dense_no_idle_test       \
                    tx_clock_dense_large_pool_test            \
                    tx_clock_slow_sdr_dense_no_idle_test      \
                    tx_clock_long_low_reuse_test              \
                    tx_lfu_dense_large_pool_test              \
                    tx_lfu_long_small_pool_high_reuse_test    \
                    tx_lfu_low_hit_thresh_dense_high_reuse_test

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

tx_tinylfu_long_aging128_test:            TEST_SETUP = +ALGO=TINYLFU +AGING_PERIOD=128 +LONG_TRAFFIC
tx_clock_high_reuse_test:                 TEST_SETUP = +ALGO=CLOCK +LARGE_PAYLOAD_POOL
tx_tinylfu_bf_small_pool_high_reuse_test: TEST_SETUP = +ALGO=TINYLFU +BF_EN +SMALL_PAYLOAD_SIZE +LARGE_PAYLOAD_POOL
tx_slru_quota4_high_reuse_test:           TEST_SETUP = +ALGO=SLRU +SLRU_THRESH=4 +LARGE_PAYLOAD_POOL
tx_lfu_dense_test:                        TEST_SETUP = +ALGO=LFU +DENSE_TRAFFIC

tx_tinylfu_cu_off_dense_test:              TEST_SETUP = +ALGO=TINYLFU +CU_DISABLE +DENSE_TRAFFIC
tx_tinylfu_aging_off_long_high_reuse_test: TEST_SETUP = +ALGO=TINYLFU +AGING_DISABLE +AGING_PERIOD=32 \
                                                        +LONG_TRAFFIC +LARGE_PAYLOAD_POOL
tx_tinylfu_bf_rotate_only_dense_test:      TEST_SETUP = +ALGO=TINYLFU +BF_EN +AGING_DISABLE +AGING_PERIOD=64 +DENSE_TRAFFIC

tx_slru_quota1_dense_high_reuse_test:      TEST_SETUP = +ALGO=SLRU +SLRU_THRESH=1 +DENSE_TRAFFIC +LARGE_PAYLOAD_POOL
tx_slru_quota255_dense_large_pool_test:    TEST_SETUP = +ALGO=SLRU +SLRU_THRESH=255 +DENSE_TRAFFIC \
                                                     +LARGE_PAYLOAD_SIZE +LARGE_PAYLOAD_POOL
tx_slru_fast_sdr_dense_no_idle_test:       TEST_SETUP = +ALGO=SLRU +SDR_CLK_DIV=1 +DENSE_TRAFFIC +NO_WAIT_IDLE_BETWEEN_BURSTS

tx_clock_dense_large_pool_test:            TEST_SETUP = +ALGO=CLOCK +DENSE_TRAFFIC +LARGE_PAYLOAD_SIZE +LARGE_PAYLOAD_POOL
tx_clock_slow_sdr_dense_no_idle_test:      TEST_SETUP = +ALGO=CLOCK +SDR_CLK_DIV=40 +DENSE_TRAFFIC +NO_WAIT_IDLE_BETWEEN_BURSTS
tx_clock_long_low_reuse_test:              TEST_SETUP = +ALGO=CLOCK +LONG_TRAFFIC +SMALL_PAYLOAD_POOL

tx_lfu_dense_large_pool_test:                TEST_SETUP = +ALGO=LFU +DENSE_TRAFFIC +LARGE_PAYLOAD_SIZE +LARGE_PAYLOAD_POOL
tx_lfu_long_small_pool_high_reuse_test:      TEST_SETUP = +ALGO=LFU +LONG_TRAFFIC +SMALL_PAYLOAD_SIZE +LARGE_PAYLOAD_POOL
tx_lfu_low_hit_thresh_dense_high_reuse_test: TEST_SETUP = +ALGO=LFU +HIT_RATE_THRESH=32 +DENSE_TRAFFIC +LARGE_PAYLOAD_POOL

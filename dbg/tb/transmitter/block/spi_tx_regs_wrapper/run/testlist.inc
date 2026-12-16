TESTLIST += spi_base_test            \
            spi_reg_hw_reset_test    \
            spi_reg_bit_bash_test    \
            spi_irq_test             \
            spi_multi_test

spi_multi_test: TOP_MODULE := spi_multi_tb

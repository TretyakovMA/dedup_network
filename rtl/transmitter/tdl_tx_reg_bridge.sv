`ifndef TDL_TX_REG_BRIDGE
`define TDL_TX_REG_BRIDGE
// Преобразует поля CSR в настройки тракта и возвращает статусы, счётчики и события IRQ.
module tdl_tx_reg_bridge (
    input  logic                      clk,
    input  logic                      rst_n,
    input  var tx_regs_pkg::tx_regs__out_t hwif_out,
    output var tx_regs_pkg::tx_regs__in_t  hwif_in,

    input  logic                      block_new,
    input  logic                      force_accept,
    input  logic                      reset_done,
    input  logic                      datapath_clear,
    input  logic                      word_take,
    input  logic                      fifo_empty,
    input  logic                      fifo_full,
    input  logic                      tx_busy,

    input  logic [31:0]               cnt_total_words,
    input  logic [31:0]               cnt_key_frames,
    input  logic [31:0]               cnt_raw_frames,
    input  logic [31:0]               cnt_sync_frames,
    input  logic [31:0]               cnt_refresh_frames,
    input  logic [31:0]               cnt_bf_filtered,
    input  logic                      fifo_full_event,
    input  logic                      aging_event,
    input  logic                      spi_addr_err,
    input  logic [3:0]                i2c_nack_event,
    input  logic [3:0]                i2c_timeout_event,
    input  logic                      i2c_bus_err_event,
    input  logic                      i2c_busy,
    input  logic                      i2c_poll_paused,
    input  logic                      i2c_bus_recovery,

    output logic                      tx_en,
    output logic                      bypass_en,
    output logic                      refresh_en,
    output logic [1:0]                refresh_period,
    output logic [31:0]               policy_cfg,
    output logic [15:0]               sdr_clk_div,

    output logic                      i2c_en,
    output logic                      i2c_poll_en,
    output logic [15:0]               i2c_clk_div,
    output logic [7:0]                i2c_timeout,
    output logic [7:0]                i2c_poll_period,
    output logic                      i2c_poll_period_write,
    output logic [3:0]                i2c_sensor_en,
    output logic [3:0][6:0]           i2c_sensor_addr
);
    import tdl_tx_pkg::*;

    policy_cfg_t cfg;
    logic config_locked;
    logic [1:0] locked_algo_sel;
    logic [7:0] locked_n_prob;

    assign tx_en           = hwif_out.CTRL_REG.tx_en.value;
    assign bypass_en       = hwif_out.CTRL_REG.bypass_en.value;
    assign refresh_en      = hwif_out.CTRL_REG.refresh_en.value;
    assign refresh_period  = hwif_out.CTRL_REG.refresh_period.value;
    assign sdr_clk_div     = {hwif_out.SDR_CLK_DIV_HI.val.value, hwif_out.SDR_CLK_DIV_LO.val.value};
    assign policy_cfg      = cfg;

    assign i2c_en             = hwif_out.I2C_CTRL_REG.i2c_en.value;
    assign i2c_poll_en        = hwif_out.I2C_CTRL_REG.poll_en.value;
    assign i2c_clk_div        = {hwif_out.I2C_CLK_DIV_HI.val.value, hwif_out.I2C_CLK_DIV_LO.val.value};
    assign i2c_timeout        = hwif_out.I2C_TIMEOUT_REG.val.value;
    assign i2c_poll_period    = hwif_out.I2C_POLL_PERIOD_REG.period.value;
    assign i2c_poll_period_write = hwif_out.I2C_POLL_PERIOD_REG.period.swmod;
    assign i2c_sensor_en      = hwif_out.I2C_SENSOR_EN.sensor_en.value;
    assign i2c_sensor_addr[0] = hwif_out.I2C_SENSOR_ADDR0.addr.value;
    assign i2c_sensor_addr[1] = hwif_out.I2C_SENSOR_ADDR1.addr.value;
    assign i2c_sensor_addr[2] = hwif_out.I2C_SENSOR_ADDR2.addr.value;
    assign i2c_sensor_addr[3] = hwif_out.I2C_SENSOR_ADDR3.addr.value;

    // Активная пара ALGO_SEL/N_prob берётся из снимка после первого pop.
    // Настройки обслуживания остаются доступны для обновления по протоколу покоя.
    always_comb begin
        cfg.aging_period  = {hwif_out.AGING_PERIOD_HI.val.value, hwif_out.AGING_PERIOD_LO.val.value};
        cfg.n_prob        = config_locked ? locked_n_prob : hwif_out.SLRU_CFG_REG.slru_thresh.value;
        cfg.reserved      = '0;
        cfg.bf_en         = hwif_out.MODE_REG.bf_en.value;
        cfg.aging_disable = hwif_out.MODE_REG.aging_disable.value;
        cfg.cu_disable    = hwif_out.MODE_REG.cu_disable.value;
        cfg.algo_sel      = policy_algo_t'(config_locked ? locked_algo_sel : hwif_out.MODE_REG.algo_sel.value);
    end

    // Первый pop фиксирует алгоритм и квоту в том числе при Bypass.
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            config_locked   <= 1'b0;
            locked_algo_sel <= '0;
            locked_n_prob   <= '0;
        end else if (datapath_clear) begin
            // Во время DRAIN действует прежняя пара. После очистки снова видны CSR.
            config_locked   <= 1'b0;
            locked_algo_sel <= '0;
            locked_n_prob   <= '0;
        end else if (word_take && !config_locked) begin
            config_locked   <= 1'b1;
            locked_algo_sel <= hwif_out.MODE_REG.algo_sel.value;
            locked_n_prob   <= hwif_out.SLRU_CFG_REG.slru_thresh.value;
        end
    end

    always_comb begin
        hwif_in.STATUS_REG.in_fifo_empty.next   = fifo_empty;
        hwif_in.STATUS_REG.in_fifo_full.next    = fifo_full;
        hwif_in.STATUS_REG.tx_busy.next         = tx_busy;

        // Аппаратная очистка имеет приоритет над записью ПО до выхода из WAIT_INIT.
        hwif_in.CTRL_REG.tx_en.hwclr       = block_new;
        hwif_in.I2C_CTRL_REG.poll_en.hwclr = block_new;
        hwif_in.CMD_REG.soft_reset.hwset   = force_accept;
        hwif_in.CMD_REG.soft_reset.hwclr   = reset_done;

        hwif_in.CNT_TOTAL_WORDS.val.next    = cnt_total_words;
        hwif_in.CNT_KEY_FRAMES.val.next     = cnt_key_frames;
        hwif_in.CNT_RAW_FRAMES.val.next     = cnt_raw_frames;
        hwif_in.CNT_SYNC_FRAMES.val.next    = cnt_sync_frames;
        hwif_in.CNT_REFRESH_FRAMES.val.next = cnt_refresh_frames;
        hwif_in.CNT_BF_FILTERED.val.next    = cnt_bf_filtered;

        // Аппаратные источники устанавливают sticky-статусы через hwset.
        hwif_in.INT_STATUS_REG.fifo_overflow.hwset = fifo_full_event;
        hwif_in.INT_STATUS_REG.aging_event.hwset   = aging_event;
        hwif_in.INT_STATUS_REG.spi_addr_err.hwset  = spi_addr_err;

        hwif_in.I2C_SENSOR_ERR_REG.nack_0.hwset    = i2c_nack_event[0];
        hwif_in.I2C_SENSOR_ERR_REG.nack_1.hwset    = i2c_nack_event[1];
        hwif_in.I2C_SENSOR_ERR_REG.nack_2.hwset    = i2c_nack_event[2];
        hwif_in.I2C_SENSOR_ERR_REG.nack_3.hwset    = i2c_nack_event[3];
        hwif_in.I2C_SENSOR_ERR_REG.timeout_0.hwset = i2c_timeout_event[0];
        hwif_in.I2C_SENSOR_ERR_REG.timeout_1.hwset = i2c_timeout_event[1];
        hwif_in.I2C_SENSOR_ERR_REG.timeout_2.hwset = i2c_timeout_event[2];
        hwif_in.I2C_SENSOR_ERR_REG.timeout_3.hwset = i2c_timeout_event[3];

        // Сводки читаются из фактического состояния масок, включая очистку по W1C.
        hwif_in.INT_STATUS_REG.i2c_nack.next = |{
            hwif_out.I2C_SENSOR_ERR_REG.nack_3.value, hwif_out.I2C_SENSOR_ERR_REG.nack_2.value,
            hwif_out.I2C_SENSOR_ERR_REG.nack_1.value, hwif_out.I2C_SENSOR_ERR_REG.nack_0.value
        };
        hwif_in.INT_STATUS_REG.i2c_timeout.next = |{
            hwif_out.I2C_SENSOR_ERR_REG.timeout_3.value, hwif_out.I2C_SENSOR_ERR_REG.timeout_2.value,
            hwif_out.I2C_SENSOR_ERR_REG.timeout_1.value, hwif_out.I2C_SENSOR_ERR_REG.timeout_0.value
        };
        hwif_in.INT_STATUS_REG.i2c_bus_err.hwset = i2c_bus_err_event;

        hwif_in.I2C_STATUS_REG.busy.next         = i2c_busy;
        hwif_in.I2C_STATUS_REG.poll_paused.next  = i2c_poll_paused;
        hwif_in.I2C_STATUS_REG.bus_recovery.next = i2c_bus_recovery;
        hwif_in.I2C_STATUS_REG.reserved.next     = '0;
    end

`ifndef SYNTHESIS
    fixed_config_unchanged: assert property (@(posedge clk) disable iff (!rst_n)
        config_locked && $changed({hwif_out.MODE_REG.algo_sel.value, hwif_out.SLRU_CFG_REG.slru_thresh.value})
        |-> {hwif_out.MODE_REG.algo_sel.value, hwif_out.SLRU_CFG_REG.slru_thresh.value}
            == {locked_algo_sel, locked_n_prob})
        else $warning("tdl_tx_reg_bridge ignored a change to ALGO_SEL/N_prob after the first word_take");

    runtime_config_changed_in_idle: assert property (@(posedge clk) disable iff (!rst_n)
        config_locked && $changed({cfg.aging_period, cfg.bf_en, cfg.aging_disable, cfg.cu_disable})
        |-> !tx_en && !tx_busy)
        else $error("tdl_tx_reg_bridge policy settings changed outside the idle TX configuration window");
`endif

endmodule
`endif

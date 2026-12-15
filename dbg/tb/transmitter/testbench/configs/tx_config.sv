`ifndef TX_CONFIG
`define TX_CONFIG
class tx_config extends uvm_object;
    `uvm_object_utils(tx_config)

    agent_config        sdr_agent_cfg;
    agent_config        i2c_agent_cfg;
    spi_config          spi_agent_cfg;

    clock_uvc_config    clk_cfg;
    reset_uvc_config    rst_cfg;

    bit                 apply_dut_config     = 1'b1;

    bit                 tx_en                = 1'b1;
    bit                 bf_en                = 1'b0;

    bit                 bypass_en            = 1'b0;
    bit                 refresh_en           = 1'b0;
    bit [1:0]           refresh_period       = 2'b00;
    sdr_speed_t         sdr_speed            = SLOW;
    rand bit [15:0]     sdr_clk_div          = 16'h0000;

    policy_algo_t       algo_sel             = POLICY_TINYLFU;
    bit                 cu_disable           = 1'b0;
    bit                 aging_disable        = 1'b0;
    aging_period_mode_t aging_period_mode    = AGING_NORMAL;
    rand bit [15:0]     aging_period         = 16'h0400;

    slru_thresh_mode_t  slru_thresh_mode     = SLRU_NORMAL;
    rand bit [7:0]      slru_thresh          = 8'h40;

    rand bit            irq_fifo_overflow_en = 1'b0;
    rand bit            irq_aging_event_en   = 1'b0;
    rand bit            irq_spi_addr_err_en  = 1'b0;
    rand bit            irq_i2c_nack_en      = 1'b0;

    rand bit [6:0]      i2c_sensor_addrs[]   = '{7'h48};
    rand bit [7:0]      i2c_poll_period      = 8'h14;
    bit[15:0]           i2c_clk_div          = 16'h00f9;
    bit [7:0]           i2c_timeout          = 8'h40;
    bit                 i2c_en               = 1'b0;
    bit                 i2c_fast_debug       = 1'b0;
    bit                 enable_drive_nack    = 1'b0;
    bit                 enable_stretch_scl   = 1'b0;
    bit                 enable_drive_timeout = 1'b0;

    
    constraint sdr_clk_div_c {
        if (sdr_speed == VERY_SLOW)
            sdr_clk_div inside {[16'd57344:16'd65535]};
        else if (sdr_speed == SLOW)
            sdr_clk_div inside {[16'd1024:16'd12287]};
        else if (sdr_speed == MEDIUM)
            sdr_clk_div inside {[16'd256:16'd1023]};
        else if (sdr_speed == FAST)
            sdr_clk_div inside {[16'd16:16'd255]};
        else
            sdr_clk_div inside {[16'd0:16'd15]};
    }

    constraint i2c_poll_period_c {
        if (i2c_fast_debug)
            i2c_poll_period inside {[8'd0:8'd3]};
        else
            i2c_poll_period inside {[8'd10:8'd20]};
    }

    // TinyLFU counts committed words. Period zero disables aging and BF rotation.
    constraint aging_period_c {
        if (aging_period_mode == AGING_OFF)
            aging_period == 0;
        else if (aging_period_mode == AGING_VERY_SHORT)
            aging_period inside {[16'd1:16'd8]};
        else if (aging_period_mode == AGING_SHORT)
            aging_period inside {[16'd9:16'd32]};
        else if (aging_period_mode == AGING_MEDIUM)
            aging_period inside {[16'd33:16'd255]};
        else if (aging_period_mode == AGING_NORMAL)
            aging_period inside {[16'd256:16'd2048]};
        else
            aging_period inside {[16'd2049:16'd65535]};
    }

    // slru_thresh is the Probationary quota. Protected gets the remaining entries.
    constraint slru_thresh_c {
        if (slru_thresh_mode == SLRU_TINY)
            slru_thresh inside {[1:4]};
        else if (slru_thresh_mode == SLRU_SMALL)
            slru_thresh inside {[5:TX_DICT_SIZE / 8 - 1]};
        else if (slru_thresh_mode == SLRU_NORMAL)
            slru_thresh inside {[TX_DICT_SIZE / 8:3 * TX_DICT_SIZE / 8 - 1]};
        else if (slru_thresh_mode == SLRU_BALANCED)
            slru_thresh inside {[3 * TX_DICT_SIZE / 8:5 * TX_DICT_SIZE / 8]};
        else
            slru_thresh inside {[5 * TX_DICT_SIZE / 8 + 1:TX_DICT_SIZE - 1]};
    }

    constraint i2c_sensor_addrs_c {
        i2c_sensor_addrs.size() inside {[1:4]};
        foreach (i2c_sensor_addrs[i])
            i2c_sensor_addrs[i] inside {[7'h48:7'h4f]};
        unique {i2c_sensor_addrs};
    }

    function new(string name = "tx_config");
        super.new(name);

        sdr_agent_cfg  = agent_config::type_id::create("sdr_agent_cfg");
        i2c_agent_cfg  = agent_config::type_id::create("i2c_agent_cfg");
        spi_agent_cfg  = spi_config::type_id::create("spi_agent_cfg");
    endfunction

    // Clock periods are expressed in ns, as in clock_uvc_config.
    function realtime get_clk_period();
        if (clk_cfg == null)
            `uvm_fatal(get_name(), "Clock configuration is missing")

        return clk_cfg.get_period();
    endfunction

    function realtime get_sclk_period();
        return spi_agent_cfg.get_sclk_period();
    endfunction

    function realtime get_sclk_half_period();
        return spi_agent_cfg.get_sclk_half_period();
    endfunction

    // Nominal SDR timing within a frame without backpressure.
    function realtime get_sdr_half_period();
        return (int'(sdr_clk_div) + 1) * get_clk_period();
    endfunction

    function realtime get_sdr_period();
        return 2.0 * get_sdr_half_period();
    endfunction

    function realtime get_scl_period();
        int unsigned effective_div = (i2c_clk_div < 16'd64) ? 64 : int'(i2c_clk_div);
        return 2.0 * (effective_div + 1) * get_clk_period();
    endfunction

    function realtime get_i2c_timeout_time();
        int unsigned timeout_periods = (i2c_timeout == 0) ? 1 : int'(i2c_timeout);
        return timeout_periods * get_scl_period();
    endfunction

    function bit [7:0] get_ctrl_reg_value();
        return {3'b0, refresh_period, refresh_en, bypass_en, tx_en};
    endfunction

    function bit [7:0] get_mode_reg_value();
        return {3'b0, bf_en, aging_disable, cu_disable, algo_sel};
    endfunction

    function bit [7:0] get_int_enable_reg_value();
        return {4'b0, irq_i2c_nack_en, irq_spi_addr_err_en, irq_aging_event_en, irq_fifo_overflow_en};
    endfunction

    virtual function string convert2string();
        string clock_periods = "clk=unset  sdr_clk=unset";
        string reset_level = "unset";
        string i2c_slots = "";

        if (clk_cfg != null)
            clock_periods = $sformatf("clk=%0.3f ns  sdr_clk=%0.3f ns",
                                      get_clk_period(), get_sdr_period());
        if (rst_cfg != null)
            reset_level = $sformatf("%0b", rst_cfg.active_level);
        foreach (i2c_sensor_addrs[slot])
            i2c_slots = {i2c_slots, $sformatf("  slot%0d=0x%02h", slot, i2c_sensor_addrs[slot])};

        return {
            "TX configuration:",
            $sformatf("\n  Refresh:  enable=%b  period_code=%b", refresh_en, refresh_period),
            $sformatf("\n  Control:  tx_en=%0b  bypass_en=%0b  apply_dut_config=%0b",
                      tx_en, bypass_en, apply_dut_config),
            $sformatf("\n  Clocks:   %s  sdr_speed=%s  sdr_clk_div=%0d",
                      clock_periods, sdr_speed.name(), sdr_clk_div),
            $sformatf("\n  SPI:      sclk=%0.3f ns  prer=%0d  CPOL=%0b  CPHA=%0b",
                      get_sclk_period(), spi_agent_cfg.prer, spi_agent_cfg.cpol, spi_agent_cfg.cpha),
            $sformatf({"\n  I2C:      i2c_en=%0b  enable_drive_nack=%0b  enable_stretch_scl=%0b",
                       "  poll_period=%0d (10 ms units)  timeout_scl=%0d  sensors=%0d%s"},
                      i2c_en, enable_drive_nack, enable_stretch_scl, i2c_poll_period, i2c_timeout,
                      i2c_sensor_addrs.size(), i2c_slots),
            $sformatf("\n  Policy:   algo=%s  slru_thresh_mode=%s  slru_thresh=%0d",
                      algo_sel.name(), slru_thresh_mode.name(), slru_thresh),
            $sformatf("\n           aging_period_mode=%s  aging_period=%0d  aging_disable=%0b  cu_disable=%0b  bf_en=%0b",
                      aging_period_mode.name(), aging_period, aging_disable, cu_disable, bf_en),
            $sformatf("\n  IRQ:      enable=0x%02h  fifo_overflow=%0b  aging_event=%0b  spi_addr_err=%0b  i2c_nack=%0b",
                      get_int_enable_reg_value(), irq_fifo_overflow_en, irq_aging_event_en, irq_spi_addr_err_en,
                      irq_i2c_nack_en)
        };
    endfunction: convert2string
endclass
`endif

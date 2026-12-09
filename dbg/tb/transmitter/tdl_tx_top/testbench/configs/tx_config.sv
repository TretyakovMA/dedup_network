`ifndef TX_CONFIG
`define TX_CONFIG
class tx_config extends uvm_object;
    `uvm_object_utils(tx_config)

    agent_config       sdr_agent_cfg;
    agent_config       i2c_agent_cfg;
    spi_config         spi_agent_cfg;

    clock_uvc_config   clk_cfg;
    reset_uvc_config   rst_cfg;

    bit                apply_dut_config     = 1'b1;

    bit                tx_en                = 1'b1;
    bit                bf_en                = 1'b0;

    bit                bypass_en            = 1'b0;
    bit [15:0]         sdr_clk_div          = 16'h0000;

    policy_algo_t      algo_sel             = POLICY_TINYLFU;
    bit                cu_disable           = 1'b0;
    bit                aging_disable        = 1'b0;
    bit [15:0]         aging_period         = 16'h0400;

    bit [7:0]          slru_thresh          = 8'h40;
    bit [7:0]          hit_rate_thresh      = 8'h80;

    rand bit           irq_fifo_overflow_en = 1'b0;
    rand bit           irq_aging_event_en   = 1'b0;
    rand bit           irq_high_hit_rate_en = 1'b0;
    rand bit           irq_spi_addr_err_en  = 1'b0;
    rand bit [6:0]     i2c_sensor_addrs[]   = '{7'h48};
    bit                i2c_en               = 1'b0;
    bit [7:0]          i2c_poll_period      = 8'h14;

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

    function bit [7:0] get_ctrl_reg_value();
        return {6'b0, bypass_en, tx_en};
    endfunction

    function bit [7:0] get_mode_reg_value();
        return {4'b0, aging_disable, cu_disable, algo_sel};
    endfunction

    function bit [7:0] get_bf_ctrl_reg_value();
        return {7'b0, bf_en};
    endfunction

    function bit [7:0] get_int_enable_reg_value();
        return {3'b0, irq_spi_addr_err_en, irq_high_hit_rate_en,
                irq_aging_event_en, 1'b0, irq_fifo_overflow_en};
    endfunction

    virtual function string convert2string();
        string clock_periods = "clk=unset  sdr_clk=unset";
        string reset_level = "unset";

        if (clk_cfg != null)
            clock_periods = $sformatf("clk=%0.3f ns  sdr_clk=%0.3f ns",
                                      get_clk_period(), get_sdr_period());
        if (rst_cfg != null)
            reset_level = $sformatf("%0b", rst_cfg.active_level);

        return {
            "TX configuration:",
            $sformatf("\n  Control:  tx_en=%0b  bypass_en=%0b  apply_dut_config=%0b",
                      tx_en, bypass_en, apply_dut_config),
            $sformatf("\n  Clocks:   %s  sdr_clk_div=%0d", clock_periods, sdr_clk_div),
            $sformatf("\n  SPI:      sclk=%0.3f ns  prer=%0d  CPOL=%0b  CPHA=%0b",
                      get_sclk_period(), spi_agent_cfg.prer, spi_agent_cfg.cpol, spi_agent_cfg.cpha),
            $sformatf("\n  Policy:   algo=%s  slru_thresh=%0d  hit_rate_thresh=0x%02h",
                      algo_sel.name(), slru_thresh, hit_rate_thresh),
            $sformatf("\n           aging_period=%0d  aging_disable=%0b  cu_disable=%0b  bf_en=%0b",
                      aging_period, aging_disable, cu_disable, bf_en),
            $sformatf("\n  IRQ:      enable=0x%02h  fifo_overflow=%0b  aging_event=%0b  high_hit_rate=%0b  spi_addr_err=%0b",
                      get_int_enable_reg_value(), irq_fifo_overflow_en, irq_aging_event_en,
                      irq_high_hit_rate_en, irq_spi_addr_err_en)
        };
    endfunction: convert2string
endclass
`endif

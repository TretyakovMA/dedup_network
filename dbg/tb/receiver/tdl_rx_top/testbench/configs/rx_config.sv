`ifndef RX_CONFIG
`define RX_CONFIG
class rx_config extends uvm_object;
    `uvm_object_utils(rx_config)

    agent_config        sdr_agent_cfg[`NUM_CHANNELS];
    agent_config        axis_agent_cfg;
    agent_config        iolink_agent_cfg;

    function new(string name = "rx_config");
        super.new(name);

        for (int i = 0; i < `NUM_CHANNELS; i++) begin
            sdr_agent_cfg[i] = agent_config::type_id::create($sformatf("sdr_agent_cfg[%0d]", i));
        end
        axis_agent_cfg   = agent_config::type_id::create("axis_agent_cfg");
        iolink_agent_cfg = agent_config::type_id::create("iolink_agent_cfg");
    endfunction



    clock_uvc_config    clk_cfg;
    reset_uvc_config    rst_cfg;

    sdr_speed_t         sdr_speed   = SLOW;
    rand bit [15:0]     sdr_clk_div = 16'h0000;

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
            sdr_clk_div inside {[16'd3:16'd15]};
    }

    

    function realtime get_clk_period();
        if (clk_cfg == null)
            `uvm_fatal(get_name(), "Clock configuration is missing")

        return clk_cfg.get_period();
    endfunction

    // Номинальные периоды в нс без пауз по sdr_ready.
    function realtime get_sdr_clk_half_period();
        return (int'(sdr_clk_div) + 1) * get_clk_period();
    endfunction

    function realtime get_sdr_clk_period();
        return 2.0 * get_sdr_clk_half_period();
    endfunction
endclass
`endif

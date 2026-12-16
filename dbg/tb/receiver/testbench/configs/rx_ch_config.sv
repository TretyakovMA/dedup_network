`ifndef RX_CH_CONFIG
`define RX_CH_CONFIG
class rx_ch_config extends uvm_object;
    `uvm_object_utils(rx_ch_config)

    sdr_config      sdr_agent_cfg;
    realtime        clk_period;
    sdr_speed_t     sdr_speed   = SLOW;
    rand bit [15:0] sdr_clk_div = 16'h0000;

    bit [7:0]       tid_val;
    bit [31:0]      msi_data_payload;
    rand bit        crc_err_en;
    rand bit        key_oor_en;
    rand bit        invalid_key_en;
    rand bit        frame_lost_en;

    function new(string name = "rx_ch_config");
        super.new(name);
        sdr_agent_cfg = sdr_config::type_id::create("sdr_agent_cfg");
    endfunction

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

    function void post_randomize();
        sdr_agent_cfg.sdr_clk_div = sdr_clk_div;
    endfunction

    function bit [31:0] get_ch_int_enable_value();
        return {28'b0, frame_lost_en, invalid_key_en, key_oor_en, crc_err_en};
    endfunction

    // Номинальные периоды в нс без пауз по sdr_ready.
    function realtime get_sdr_clk_half_period();
        if (clk_period <= 0)
            `uvm_fatal(get_name(), "SDR requires a positive system clock period")
        return (int'(sdr_clk_div) + 1) * clk_period;
    endfunction

    function realtime get_sdr_clk_period();
        return 2.0 * get_sdr_clk_half_period();
    endfunction
endclass
`endif

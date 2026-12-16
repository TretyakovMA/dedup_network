`ifndef RX_CONFIG
`define RX_CONFIG
class rx_config extends uvm_object;
    `uvm_object_utils(rx_config)

    rand rx_ch_config   ch_cfg[`NUM_CHANNELS];
    axis_config         axis_agent_cfg;
    iolink_config       iolink_agent_cfg;

    clock_uvc_config    clk_cfg;
    reset_uvc_config    rst_cfg;

    bit                 apply_dut_config   = 1'b1;
    bit                 rx_en              = 1'b1;
    bit                 msi_en             = 1'b0;
    bit [`NUM_CHANNELS-1:0] ch_enable_mask = '1;
    bit [31:0]          msi_target_addr    = 32'hFEE0_0000;

    function new(string name = "rx_config");
        super.new(name);

        foreach (ch_cfg[i]) begin
            ch_cfg[i] = rx_ch_config::type_id::create($sformatf("ch_cfg[%0d]", i));
            ch_cfg[i].tid_val = i;
            ch_cfg[i].msi_data_payload = i;
        end
        axis_agent_cfg   = axis_config::type_id::create("axis_agent_cfg");
        iolink_agent_cfg = iolink_config::type_id::create("iolink_agent_cfg");
    endfunction

    function bit [31:0] get_global_ctrl_value();
        return {30'b0, msi_en, rx_en};
    endfunction

    function realtime get_clk_period();
        if (clk_cfg == null)
            `uvm_fatal(get_name(), "Clock configuration is missing")

        return clk_cfg.get_period();
    endfunction

    function realtime get_max_sdr_clk_period();
        realtime max_period = 0;
        foreach (ch_cfg[i]) begin
            realtime period = ch_cfg[i].get_sdr_clk_period();
            if (period > max_period)
                max_period = period;
        end
        return max_period;
    endfunction
endclass
`endif

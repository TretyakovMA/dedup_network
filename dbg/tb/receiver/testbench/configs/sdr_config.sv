`ifndef SDR_CONFIG
`define SDR_CONFIG
class sdr_config extends uvm_object;
    `uvm_object_utils(sdr_config)

    function new(string name = "sdr_config");
        super.new(name);
    endfunction: new

    uvm_active_passive_enum is_active = UVM_ACTIVE;

    realtime   clk_period  = 10ns;
    bit [15:0] sdr_clk_div = 16'h0000;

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
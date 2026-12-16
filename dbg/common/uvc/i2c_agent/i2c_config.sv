`ifndef I2C_CONFIG
`define I2C_CONFIG
class i2c_config extends uvm_object;
    `uvm_object_utils(i2c_config)

    function new(string name = "i2c_config");
        super.new(name);
    endfunction: new

    uvm_active_passive_enum is_active = UVM_ACTIVE;
    bit enable_drive_timeout = 0;
    bit enable_stretch_scl   = 0;

    realtime  clk_period  = 10ns;
    bit[15:0] i2c_clk_div = 16'h00f9;
    bit [7:0] i2c_timeout = 8'h40;
    bit [6:0] i2c_sensor_addrs[];

    function realtime get_scl_period();
        int unsigned effective_div = (i2c_clk_div < 16'd64) ? 64 : int'(i2c_clk_div);
        return 2.0 * (effective_div + 1) * clk_period;
    endfunction

    function realtime get_i2c_timeout_time();
        int unsigned timeout_periods = (i2c_timeout == 0) ? 1 : int'(i2c_timeout);
        return timeout_periods * get_scl_period();
    endfunction
endclass
`endif
`ifndef SYS_PKG
`define SYS_PKG

`include "interfaces/i2c_bus_interface.sv"

package sys_pkg;
    timeunit 1ns;
    timeprecision 1ns;

    import uvm_pkg::*;
    `include "uvm_macros.svh"

    import clock_uvc_pkg::*;
    import reset_uvc_pkg::*;
    import spi_agent_pkg::*;
    import i2c_agent_pkg::*;
    import iolink_agent_pkg::*;
    import axis_agent_pkg::*;
    import tdl_tx_pkg::*;

    import tx_reg_model::*;
    import rx_channel_reg_model::*;
    import rx_global_reg_model::*;

    `include "custom_report_server.sv"

    `include "pkgs/sys_defines.sv"
    localparam int SYS_DICT_SIZE = 256;

    `include "configs/sys_config.sv"
    `include "scoreboard/sys_ch_ref_model.sv"
    `include "scoreboard/sys_ref_model.sv"
    `include "scoreboard/sys_scoreboard.sv"
    `include "env/sys_env.sv"
    `include "sequences/sys_base_seq.sv"
    `include "sequences/sys_config_seq.sv"
    `include "sequences/sys_i2c_rsp_seq.sv"
    `include "sequences/sys_axis_traffic_seq.sv"
    `include "tests/sys_base_test.sv"
endpackage

`endif

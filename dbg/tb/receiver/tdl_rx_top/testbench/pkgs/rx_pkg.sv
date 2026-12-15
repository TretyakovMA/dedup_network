`ifndef RX_PKG
`define RX_PKG

`include "pkgs/rx_defines.sv"
`include "interfaces/sdr_interface.sv"
`include "interfaces/sdr_bus_interface.sv"
`include "interfaces/axis_interface.sv"
`include "interfaces/iolink_interface.sv"

package rx_pkg;
    timeunit 1ns;
    timeprecision 1ns;

    import uvm_pkg::*;
    `include "uvm_macros.svh"

    import clock_uvc_pkg::*;
    import reset_uvc_pkg::*;
    import tdl_tx_pkg::*;
    import rx_channel_reg_model::*;
    import rx_global_reg_model::*;

    `include "custom_report_server.sv"

    `include "pkgs/rx_types.sv"

    // configs
    `include "configs/agent_config.sv"
    `include "configs/rx_config.sv"

    // items
    `include "items/sdr_transaction.sv"
    `include "items/axis_ready_item.sv"
    `include "items/axis_transaction.sv"
    `include "items/iolink_transaction.sv"
    
    // agents
    `include "agents/sdr_agent/sdr_driver.sv"
    `include "agents/sdr_agent/sdr_monitor.sv"
    `include "agents/sdr_agent/sdr_agent.sv"

    `include "agents/axis_agent/axis_sequencer.sv"
    `include "agents/axis_agent/axis_monitor.sv"
    `include "agents/axis_agent/axis_driver.sv"
    `include "agents/axis_agent/axis_agent.sv"

    `include "agents/iolink_agent/iolink_driver.sv"
    `include "agents/iolink_agent/iolink_monitor.sv"
    `include "agents/iolink_agent/iolink_agent.sv"
    `include "agents/iolink_agent/iolink_adapter.sv"
    `include "agents/iolink_agent/iolink_predictor.sv"
    
    // scoreboards
    `include "scoreboard/rx_scoreboard.sv"

    // environments
    `include "env/rx_env.sv"

    // sequences
    

    // tests
    `include "tests/rx_base_test.sv"
endpackage
`endif

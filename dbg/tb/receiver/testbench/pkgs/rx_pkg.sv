`ifndef RX_PKG
`define RX_PKG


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
    `include "pkgs/rx_defines.sv"

    localparam int RX_DICT_SIZE = 256;

    // configs
    `include "configs/agent_config.sv"
    `include "configs/rx_ch_config.sv"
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
    
    // Reference model and scoreboard
    `include "scoreboard/rx_ch_model.sv"
    `include "scoreboard/rx_ref_model.sv"
    `include "scoreboard/rx_scoreboard.sv"

    // environments
    `include "env/rx_env.sv"

    // sequences
    `include "sequences/rx_base_seq.sv"
    `include "sequences/rx_config_ch_seq.sv"
    `include "sequences/rx_config_global_seq.sv"
    `include "sequences/rx_sdr_traffic_seq.sv"

    // tests
    `include "tests/rx_base_test.sv"
    `include "tests/rx_reg_hw_reset_test.sv"
    `include "tests/rx_reg_bit_bash_test.sv"
    `include "tests/rx_traffic_test.sv"
    `include "tests/rx_decode_test.sv"
endpackage
`endif

`ifndef TX_PKG
`define TX_PKG

`include "interfaces/axis_interface.sv"
`include "interfaces/sdr_interface.sv"

package tx_pkg;
    import uvm_pkg::*;
    import tx_reg_model::*;
    `include "uvm_macros.svh"

    import clock_uvc_pkg::*;
    import reset_uvc_pkg::*;
    import spi_agent_pkg::*;

    import tdl_tx_pkg::*;

    `include "custom_report_server.sv"

    // configs
    `include "configs/agent_config.sv"
    `include "configs/tx_config.sv"

    // items
    `include "items/axis_transaction.sv"
    `include "items/sdr_transaction.sv"
    `include "items/sdr_ready_item.sv"
    
    // agents
    `include "agents/axis_agent/axis_driver.sv"
    `include "agents/axis_agent/axis_monitor.sv"
    `include "agents/axis_agent/axis_agent.sv"

    `include "agents/sdr_agent/sdr_driver.sv"
    `include "agents/sdr_agent/sdr_monitor.sv"
    `include "agents/sdr_agent/sdr_agent.sv"


    // scoreboards
    `include "scoreboard/tx_scoreboard.sv"

    // environments
    `include "env/tx_env.sv"

    // sequences
    `include "sequences/tx_base_seq.sv"
    `include "sequences/tx_config_seq.sv"
    `include "sequences/tx_simple_seq.sv"

    // tests
    `include "tests/tx_base_test.sv"
    `include "tests/tx_simple_test.sv"
    `include "tests/tx_reg_hw_reset_test.sv"
    `include "tests/tx_reg_bit_bash_test.sv"
endpackage
`endif

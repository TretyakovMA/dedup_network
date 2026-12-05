`ifndef TX_PKG
`define TX_PKG

`include "interfaces/axis_interface.sv"
`include "interfaces/sdr_interface.sv"

package tx_pkg;
    timeunit 1ns;
    timeprecision 1ns;

    import uvm_pkg::*;
    import tx_reg_model::*;
    `include "uvm_macros.svh"

    import clock_uvc_pkg::*;
    import reset_uvc_pkg::*;
    import spi_agent_pkg::*;

    import tdl_tx_pkg::*;
    import tdl_tab_hash_pkg::*;

    `include "custom_report_server.sv"

    `include "pkgs/tx_types.sv"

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


    // Reference policies
    `include "scoreboard/policies/tx_dedup_policy.sv"
    `include "scoreboard/policies/tx_lfu_policy.sv"
    `include "scoreboard/policies/tx_clock_policy.sv"
    `include "scoreboard/policies/tx_slru_policy.sv"
    `include "scoreboard/policies/tx_tinylfu_policy.sv"

    // scoreboards
    `include "scoreboard/tx_ref_model.sv"
    `include "scoreboard/tx_scoreboard.sv"

    // environments
    `include "env/tx_env.sv"

    // sequences
    `include "sequences/tx_base_seq.sv"
    `include "sequences/tx_config_seq.sv"
    `include "sequences/tx_axis_traffic_seq.sv"

    // tests
    `include "tests/tx_base_test.sv"
    `include "tests/tx_reg_hw_reset_test.sv"
    `include "tests/tx_reg_bit_bash_test.sv"
    `include "tests/tx_bypass_test.sv"
    `include "tests/tx_dedup_base_test.sv"
    `include "tests/tx_tinylfu_test.sv"
    `include "tests/tx_slru_test.sv"
    `include "tests/tx_clock_test.sv"
    `include "tests/tx_lfu_test.sv"
endpackage
`endif

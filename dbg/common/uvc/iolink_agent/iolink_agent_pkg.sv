`ifndef IOLINK_AGENT_PKG
`define IOLINK_AGENT_PKG

`include "iolink_interface.sv"
package iolink_agent_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    `include "iolink_types.sv"
    `include "iolink_config.sv"
    `include "iolink_transaction.sv"
    `include "iolink_driver.sv"
    `include "iolink_monitor.sv"
    `include "iolink_adapter.sv"
    `include "iolink_predictor.sv"
    `include "iolink_agent.sv"
endpackage
`endif
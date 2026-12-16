`ifndef AXIS_AGENT_PKG
`define AXIS_AGENT_PKG

`include "axis_interface.sv"
package axis_agent_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    `include "axis_config.sv"
    `include "axis_transaction.sv"
    `include "axis_ready_item.sv"
    `include "axis_driver.sv"
    `include "axis_monitor.sv"
    `include "axis_sequencer.sv"
    `include "axis_agent.sv"
endpackage
`endif
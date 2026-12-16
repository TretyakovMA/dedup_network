`ifndef I2C_AGENT_PKG
`define I2C_AGENT_PKG

`include "i2c_interface.sv"
package i2c_agent_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    `include "i2c_types.sv"
    `include "i2c_config.sv"
    `include "i2c_transaction.sv"
    `include "i2c_transfer_item.sv"
    `include "i2c_driver.sv"
    `include "i2c_monitor.sv"
    `include "i2c_sequencer.sv"
    `include "i2c_agent.sv"
endpackage
`endif
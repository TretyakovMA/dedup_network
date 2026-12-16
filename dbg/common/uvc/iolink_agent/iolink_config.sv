`ifndef IOLINK_CONFIG
`define IOLINK_CONFIG
class iolink_config extends uvm_object;
    `uvm_object_utils(iolink_config)

    function new(string name = "iolink_config");
        super.new(name);
    endfunction: new

    uvm_active_passive_enum is_active = UVM_ACTIVE;
endclass
`endif
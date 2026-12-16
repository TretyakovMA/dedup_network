`ifndef AXIS_CONFIG
`define AXIS_CONFIG
class axis_config extends uvm_object;
    `uvm_object_utils(axis_config)

    function new(string name = "axis_config");
        super.new(name);
    endfunction: new

    uvm_active_passive_enum is_active = UVM_ACTIVE;
endclass
`endif
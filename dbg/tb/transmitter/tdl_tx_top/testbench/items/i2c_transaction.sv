`ifndef I2C_TRANSACTION
`define I2C_TRANSACTION
class i2c_transaction extends uvm_sequence_item;
    `uvm_object_utils(i2c_transaction)

    function new(string name = "i2c_transaction");
        super.new(name);
    endfunction

    
    i2c_op_t     op;
    logic [6:0]  addr_sensor;
    logic[7:0]   data[$];
    i2c_ack_t    ack;
    bit          addr_valid;
endclass
`endif
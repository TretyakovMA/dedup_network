`ifndef I2C_TRANSFER_ITEM
`define I2C_TRANSFER_ITEM
class i2c_transfer_item extends uvm_sequence_item;
    `uvm_object_utils(i2c_transfer_item)

    function new(string name = "i2c_transfer_item");
        super.new(name);
    endfunction

    i2c_action_t action;
    bit [6:0]    addr_sensor;
    bit          is_reg_addr; // Для ACK после записи указателя поле data содержит адрес регистра.
    bit [7:0]    data;
    i2c_ack_t    ack;

    function void do_copy(uvm_object rhs);
        i2c_transfer_item copied;
        if(!$cast(copied, rhs))
            `uvm_fatal(get_name(), "Failed to cast rhs to i2c_transfer_item")
        super.do_copy(rhs);

        this.action = copied.action;
        this.addr_sensor = copied.addr_sensor;
        this.is_reg_addr = copied.is_reg_addr;
        this.data   = copied.data;
        this.ack    = copied.ack;
    endfunction

    function i2c_transfer_item clone_me();
        i2c_transfer_item clone;
        uvm_object      tmp;
        
        tmp = this.clone();
        $cast(clone, tmp);
        return clone;
    endfunction
endclass
`endif

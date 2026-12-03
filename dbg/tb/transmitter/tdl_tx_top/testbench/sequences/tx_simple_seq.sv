class tx_simple_seq extends tx_base_seq;
    `uvm_object_utils(tx_simple_seq)

    function new(string name = "tx_simple_seq");
        super.new(name);
    endfunction: new


    task body();
        reg_block.MODE_REG.write(status, 8'hA5);
        reg_block.MODE_REG.read(status, value);
        `uvm_info(get_name(), $sformatf("MODE_REG value: 0x%0h", value), UVM_MEDIUM)
    endtask: body
endclass
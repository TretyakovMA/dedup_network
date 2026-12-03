`ifndef TX_BASE_SEQ
`define TX_BASE_SEQ
class tx_base_seq extends uvm_sequence;
    `uvm_object_utils(tx_base_seq)

    function new(string name = "tx_base_seq");
        super.new(name);
    endfunction: new

    tx_regs        reg_block;
    uvm_status_e   status;
    uvm_reg_data_t value;
    uvm_reg        registers[$];
    tx_config      cfg;

    task pre_body();
        if(!uvm_config_db #(tx_regs)::get(null, "*", "reg_block", reg_block)) begin
            `uvm_fatal(get_name(), "Failed to get reg_block from uvm_config_db")
        end
        if(!uvm_config_db #(tx_config)::get(null, "*", "tx_config", cfg)) begin
            `uvm_fatal(get_name(), "Failed to get tx_config from uvm_config_db")
        end
        reg_block.get_registers(registers);
    endtask

endclass
`endif
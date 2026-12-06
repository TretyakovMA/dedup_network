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



    int unsigned idle_timeout_sdr_cycles = 4096;

    task wait_for_idle();
        realtime       poll_period;
        realtime       timeout_duration;
        uvm_reg_data_t last_status;
        int unsigned   tx_busy_bit;

        tx_busy_bit = reg_block.STATUS_REG.tx_busy.get_lsb_pos();
        poll_period = 8 * cfg.get_sdr_period();
        timeout_duration = idle_timeout_sdr_cycles * cfg.get_sdr_period();
        if (poll_period <= 0 || timeout_duration <= 0)
            `uvm_fatal(get_name(), "wait_for_idle requires a positive SDR period and timeout")
        
        fork
            begin
                do begin
                    #(poll_period);
                    reg_block.STATUS_REG.read(status, value);
                    if (status != UVM_IS_OK)
                        `uvm_fatal(get_name(), $sformatf("STATUS_REG read failed: %s", status.name()))
                    last_status = value;
                end while (value[tx_busy_bit] !== 1'b0);
            end
            begin
                #(timeout_duration);
                `uvm_fatal("TX_IDLE_TIMEOUT", $sformatf(
                    "TX_BUSY did not clear after %0.0f ns; last STATUS_REG=0x%02h",
                    timeout_duration, last_status[7:0]))
            end
        join_any
        disable fork;
    endtask: wait_for_idle

endclass
`endif

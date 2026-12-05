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

    localparam bit [2:0] FSM_IDLE = 3'd0;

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
        bit            have_status = 0;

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
                end while (!(value[7:5] === FSM_IDLE && value[0] === 1'b1));
            end
            begin
                #(timeout_duration);
                `uvm_fatal("TX_IDLE_TIMEOUT", $sformatf(
                    "No IDLE with empty input FIFO after %0.0f ns; last STATUS_REG=0x%02h (FSM_STATE=%0d, IN_FIFO_EMPTY=%b)",
                    timeout_duration, last_status[7:0], last_status[7:5], last_status[0]))
            end
        join_any
        disable fork;
    endtask: wait_for_idle

endclass
`endif
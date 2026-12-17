`ifndef TX_SDR_TRAFFIC_SEQ
`define TX_SDR_TRAFFIC_SEQ
class tx_sdr_traffic_seq extends tx_base_seq;
    `uvm_object_utils(tx_sdr_traffic_seq)
    `uvm_declare_p_sequencer(sdr_sequencer)

    int  frame_count   = 32;
    time frame_timeout = 250ms;

    function new(string name = "tx_sdr_traffic_seq");
        super.new(name);
    endfunction

    task set_poll_enable(bit enable);
        reg_block.I2C_CTRL_REG.poll_en.set(enable);
        reg_block.I2C_CTRL_REG.update(status);
        if (status != UVM_IS_OK)
            `uvm_fatal(get_name(), $sformatf("Write to POLL_EN failed: %s", status.name()))
    endtask

    task wait_for_i2c_idle();
        int unsigned busy_bit = reg_block.I2C_STATUS_REG.busy.get_lsb_pos();
        int unsigned paused_bit = reg_block.I2C_STATUS_REG.poll_paused.get_lsb_pos();

        do begin
            reg_block.I2C_STATUS_REG.read(status, value);
            if (status != UVM_IS_OK)
                `uvm_fatal(get_name(), $sformatf("Read from I2C_STATUS_REG failed: %s", status.name()))
        end while (value[busy_bit] !== 1'b0 || value[paused_bit] !== 1'b0);
    endtask

    task read_frame_counter(uvm_reg rg);
        rg.read(status, value);
        if (status != UVM_IS_OK)
            `uvm_fatal(get_name(), $sformatf("Read from %s failed: %s", rg.get_name(), status.name()))
        `uvm_info(get_name(), $sformatf("%s = %0d", rg.get_name(), value), UVM_LOW)
    endtask

    task body();
        sdr_transaction frame;

        set_poll_enable(1'b1);
        for (int i = 0; i < frame_count; i++) begin
            fork
                p_sequencer.tr_fifo.get(frame);
                begin
                    #(frame_timeout);
                    `uvm_fatal("SDR_FRAME_TIMEOUT", $sformatf(
                        "No SDR frame within %0t after receiving %0d of %0d",
                        frame_timeout, i, frame_count))
                end
            join_any
            disable fork;
        end

        `uvm_info(get_name(), $sformatf("Received %0d SDR frames, stopping I2C polling", frame_count), UVM_LOW)
        set_poll_enable(1'b0);
        wait_for_i2c_idle();
        wait_for_idle();
        read_frame_counter(reg_block.CNT_SYNC_FRAMES);
        read_frame_counter(reg_block.CNT_RAW_FRAMES);
        read_frame_counter(reg_block.CNT_KEY_FRAMES);
        read_frame_counter(reg_block.CNT_REFRESH_FRAMES);
    endtask
endclass
`endif

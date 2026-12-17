`ifndef SYS_BASE_SEQ
`define SYS_BASE_SEQ
class sys_base_seq extends uvm_sequence;
    `uvm_object_utils(sys_base_seq)

    sys_config      cfg;
    rx_global_regs  global_reg_block;
    rx_channel_regs channel_reg_block[`NUM_CHANNELS];
    tx_regs         tx_reg_block[`NUM_CHANNELS];

    function new(string name = "sys_base_seq");
        super.new(name);
    endfunction

    task pre_body();
        super.pre_body();
        if (!uvm_config_db #(sys_config)::get(null, "*", "sys_config", cfg))
            `uvm_fatal(get_name(), "Missing sys_config")
        if (!uvm_config_db #(rx_global_regs)::get(null, "*", "global_reg_block", global_reg_block))
            `uvm_fatal(get_name(), "Missing global_reg_block")
        foreach (tx_reg_block[i]) begin
            if (!uvm_config_db #(tx_regs)::get(null, "*", $sformatf("tx_reg_block_%0d", i), tx_reg_block[i]))
                `uvm_fatal(get_name(), $sformatf("Missing TX register block %0d", i))
            if (!uvm_config_db #(rx_channel_regs)::get(null, "*", $sformatf("channel_reg_block_%0d", i), channel_reg_block[i]))
                `uvm_fatal(get_name(), $sformatf("Missing RX channel register block %0d", i))
        end
    endtask

    task write_reg(uvm_reg rg, uvm_reg_data_t data);
        uvm_status_e status;
        rg.write(status, data);
        if (status != UVM_IS_OK)
            `uvm_fatal(get_name(), $sformatf("Write to %s failed (%s)", rg.get_full_name(), status.name()))
    endtask

    task read_reg(uvm_reg rg, output uvm_reg_data_t data);
        uvm_status_e status;
        rg.read(status, data);
        if (status != UVM_IS_OK)
            `uvm_fatal(get_name(), $sformatf("Read from %s failed (%s)", rg.get_full_name(), status.name()))
    endtask

    task wait_for_idle(tx_regs tx);
        uvm_reg_data_t data;
        time deadline = $time + cfg.axis_timeout;
        do begin
            read_reg(tx.I2C_STATUS_REG, data);
            if ($time >= deadline)
                `uvm_fatal(get_name(), {"I2C idle timeout on ", tx.get_name()})
        end while (data[tx.I2C_STATUS_REG.busy.get_lsb_pos()] ||
                   data[tx.I2C_STATUS_REG.poll_paused.get_lsb_pos()]);
        do begin
            read_reg(tx.STATUS_REG, data);
            if ($time >= deadline)
                `uvm_fatal(get_name(), {"TX idle timeout on ", tx.get_name()})
        end while (data[tx.STATUS_REG.tx_busy.get_lsb_pos()]);
    endtask
endclass
`endif

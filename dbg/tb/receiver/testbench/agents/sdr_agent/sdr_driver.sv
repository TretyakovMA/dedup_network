`ifndef SDR_DRIVER
`define SDR_DRIVER
class sdr_driver extends uvm_driver #(sdr_transaction);
    `uvm_component_utils(sdr_driver)

    function new(string name = "sdr_driver", uvm_component parent = null);
        super.new(name, parent);
    endfunction

    virtual sdr_interface.driver vif;
    int unsigned                 num_channel = `NUM_CHANNELS;
    sdr_transaction              transaction;
    rx_ch_config                 cfg;

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        if (!uvm_config_db #(virtual sdr_interface.driver)::get(this, "", "vif", vif))
            `uvm_fatal(get_type_name(), "Failed to get interface")
        if (!uvm_config_db #(rx_ch_config)::get(this, "", $sformatf("rx_ch_config_%0d", num_channel), cfg) || cfg == null)
            `uvm_fatal(get_full_name(), $sformatf("Failed to get configuration for SDR channel %0d", num_channel))
    endfunction


    task reset_phase(uvm_phase phase);
        super.reset_phase(phase);
        vif.sdr_data = 0;
        vif.sdr_clk  = 0; 
    endtask

    task wait_ready();
        @(posedge vif.clk iff vif.sdr_ready == 1);
    endtask

    task generate_sdr_clk();
        for(int i = 0; i < 8; i++) begin
            wait_ready();
            vif.sdr_clk <= 1'b1;
            #(cfg.get_sdr_clk_half_period());
            
            vif.sdr_clk <= 1'b0;
            #(cfg.get_sdr_clk_half_period());
        end
    endtask

    task drive_byte(bit[7:0] data);
        foreach(data[i]) begin
            vif.sdr_data <= data[i];
            @(negedge vif.sdr_clk);
        end
    endtask

    task send_byte(bit[7:0] data);
        fork
            drive_byte(data);
            generate_sdr_clk();
        join
    endtask

    task drive_transaction();
        seq_item_port.get_next_item(transaction);

        if (transaction.data.size() == 0) begin
            `uvm_fatal(get_type_name(), "SDR frame is empty")
        end
        
        foreach(transaction.data[i]) begin
            send_byte(transaction.data[i]);
        end

        seq_item_port.item_done();
        transaction = null;
    endtask

    task wait_reset_deasserted();
        if(vif.rst_n !== 1'b1)
            @(posedge vif.clk iff vif.rst_n == 1);
    endtask

    task handle_reset();
        @(negedge vif.rst_n);

        vif.sdr_data <= 1'b0;
        vif.sdr_clk  <= 1'b0;

        if(transaction != null) begin
            seq_item_port.item_done();
            transaction = null;
        end
    endtask

    task run_phase(uvm_phase phase);
        super.run_phase(phase);

        forever begin
            wait_reset_deasserted();

            fork
                drive_transaction();
                handle_reset();
            join_any
            disable fork;
        end
    endtask
endclass
`endif

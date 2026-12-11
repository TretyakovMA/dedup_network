`ifndef I2C_DRIVER
`define I2C_DRIVER
class i2c_driver extends uvm_driver #(i2c_transfer_item);
    `uvm_component_utils(i2c_driver)

    virtual i2c_interface.driver vif;
    tx_config cfg;
    i2c_transfer_item item;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        if (!uvm_config_db#(virtual i2c_interface.driver)::get(this, "", "vif", vif))
            `uvm_fatal(get_name(), "Failed to get I2C driver interface")
        if (!uvm_config_db#(tx_config)::get(this, "", "tx_config", cfg) || cfg == null)
            `uvm_fatal(get_name(), "Failed to get TX configuration")
    endfunction

    task stretch_scl();
        forever begin
            @(negedge vif.scl);
            vif.scl_drv <= 1'b0;

            if(cfg.enable_drive_timeout)
                #($urandom_range(cfg.get_i2c_timeout_time() * 1.05));
            else
                #($urandom_range(cfg.get_scl_period() * 2));

            vif.scl_drv <= 1'b1;
        end
    endtask

    task drive_byte(i2c_transfer_item item);
        foreach (item.data[i]) begin
            vif.sda_drv <= item.data[i];
            @(negedge vif.scl);
        end
        vif.sda_drv <= 1'b1;
    endtask
    
    task drive_ack(i2c_transfer_item item);
        vif.sda_drv <= item.ack;
        `uvm_info(get_type_name(), $sformatf("Drive %s", item.ack.name()), UVM_LOW)
        @(negedge vif.scl);
        vif.sda_drv <= 1'b1;
    endtask

    task drive_transaction();
        seq_item_port.get_next_item(item);
        wait (vif.scl == 0);
        case (item.action)
            I2C_DRIVE_ACK:  drive_ack(item);
            I2C_DRIVE_DATA: drive_byte(item);
            default: `uvm_fatal(get_name(), "Unknown I2C driver action")
        endcase
        seq_item_port.item_done();
        item = null;
    endtask

    task reset_phase(uvm_phase phase);
        vif.sda_drv = 1'b1;
        vif.scl_drv = 1'b1;
    endtask

    task wait_reset_deasserted();
        if(vif.rst_n !== 1'b1)
            @(posedge vif.clk iff vif.rst_n == 1);
    endtask

    task handle_reset();
        @(negedge vif.rst_n);

        vif.sda_drv <= 1'b1;
        vif.scl_drv <= 1'b1;

        if(item != null) begin
            seq_item_port.item_done();
            item = null;
        end
    endtask

    task main_phase(uvm_phase phase);
        if(cfg.enable_stretch_scl) begin
            stretch_scl();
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

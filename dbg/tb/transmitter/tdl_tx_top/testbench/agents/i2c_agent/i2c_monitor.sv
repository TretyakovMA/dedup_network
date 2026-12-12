`ifndef I2C_MONITOR
`define I2C_MONITOR
class i2c_monitor extends uvm_monitor;
    `uvm_component_utils(i2c_monitor)

    virtual i2c_interface.monitor          vif;
    uvm_analysis_port #(i2c_transaction)   ap;
    uvm_analysis_port #(i2c_transfer_item) req_ap;
    
    i2c_transaction   tr;
    i2c_transfer_item transfer;
    tx_config         cfg;
    bit               is_repeated_start;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        ap = new("ap", this);
        req_ap = new("req_ap", this);
    endfunction

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);

        if (!uvm_config_db#(virtual i2c_interface.monitor)::get(this, "", "vif", vif))
            `uvm_fatal(get_name(), "Failed to get I2C monitor interface")
        if (!uvm_config_db#(tx_config)::get(this, "", "tx_config", cfg) || cfg == null)
            `uvm_fatal(get_name(), "Failed to get TX configuration")
    endfunction

    task wait_start();
        @(negedge vif.sda iff vif.scl);
    endtask

    task wait_stop();
        @(posedge vif.sda iff vif.scl);
    endtask

    task collect_byte(output bit [7:0] data);
        data = 8'b0;
        for (int i = 0; i < 8; i++) begin
            @(posedge vif.scl);
            data = {data[6:0], vif.sda};
        end
    endtask

    task collect_ack(output i2c_ack_t ack);
        @(posedge vif.scl);
        ack = i2c_ack_t'(vif.sda);
        if(ack == NACK) begin
            `uvm_info(get_type_name(), "Detected NACK", UVM_LOW)
        end
        @(negedge vif.scl);
    endtask


    task collect_addr_sensor(i2c_transaction tr, i2c_transfer_item transfer);
        bit [7:0] addr_byte;
        collect_byte(addr_byte);
        tr.addr_sensor = addr_byte[7:1];
        tr.op = i2c_op_t'(addr_byte[0]);
        tr.addr_valid = tr.addr_sensor inside {cfg.i2c_sensor_addrs};
        if(tr.addr_valid) begin
            transfer.addr_sensor = tr.addr_sensor;
            transfer.action = I2C_DRIVE_ACK;
            req_ap.write(transfer);
            collect_ack(tr.ack);
        end
    endtask

    task collect_write(i2c_transaction tr, i2c_transfer_item transfer);
        forever begin
            bit[7:0] data_byte;
            collect_byte(data_byte);
            tr.data.push_back(data_byte);
            transfer.action = I2C_DRIVE_ACK;
            transfer.is_reg_addr = tr.data.size() == 1;
            transfer.data = data_byte;
            req_ap.write(transfer);
            collect_ack(tr.ack);
            if(tr.ack == NACK) begin
                wait_stop();
            end
        end
    endtask

    task collect_read(i2c_transaction tr, i2c_transfer_item transfer);
        forever begin
            bit[7:0]  data_byte;
            i2c_ack_t ack;
            transfer.action = I2C_DRIVE_DATA;
            req_ap.write(transfer);
            collect_byte(data_byte);
            tr.data.push_back(data_byte);
            collect_ack(ack);
            if(ack == NACK) begin
                wait_stop();
                return;
            end
        end
    endtask


    task collect_transaction_data(i2c_transaction tr, i2c_transfer_item transfer);
        fork
            begin
                collect_addr_sensor(tr, transfer);
                if (!tr.addr_valid) begin
                    `uvm_info(get_type_name(), $sformatf("No I2C sensor configured at 0x%02h",
                                                        tr.addr_sensor), UVM_LOW)         
                end 
                else if (tr.ack == ACK) begin
                    if (tr.op == I2C_WR) collect_write(tr, transfer);
                    else                 collect_read(tr, transfer);
                end
            end

            begin
                wait_start();
                `uvm_info(get_type_name(), "Detected re-start", UVM_LOW)
                is_repeated_start = 1;
            end

            begin
                wait_stop();
                `uvm_info(get_type_name(), "Detected stop", UVM_LOW)
            end
        join_any
        disable fork;
    endtask



    task monitor_transaction();
        if(!is_repeated_start)
            wait_start();
        
        tr = i2c_transaction::type_id::create("tr");
        transfer = i2c_transfer_item::type_id::create("transfer");
        is_repeated_start = 0;

        collect_transaction_data(tr, transfer);
        if(tr.addr_valid) begin
            ap.write(tr);
        end
    endtask


    task wait_reset_deasserted();
        if(vif.rst_n !== 1'b1)
            @(posedge vif.clk iff vif.rst_n == 1);
    endtask

    task handle_reset();
        @(negedge vif.rst_n);
        is_repeated_start = 0;
    endtask

    task run_phase(uvm_phase phase);
        super.run_phase(phase);

        forever begin
            wait_reset_deasserted();
            fork
                monitor_transaction();
                handle_reset();
            join_any
            disable fork;
        end
    endtask
endclass
`endif

`ifndef AXIS_DRIVER
`define AXIS_DRIVER
class axis_driver extends uvm_driver #(axis_ready_item);
    `uvm_component_utils(axis_driver)

    function new(string name = "axis_driver", uvm_component parent = null);
        super.new(name, parent);
    endfunction

    virtual axis_interface.driver vif;
    axis_ready_item               transaction;

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        if (!uvm_config_db #(virtual axis_interface.driver)::get(this, "", "vif", vif))
            `uvm_fatal(get_type_name(), "Failed to get interface")
    endfunction


    task reset_phase(uvm_phase phase);
        super.reset_phase(phase);
        vif.tready <= 1'b1;
    endtask

    task drive_transaction();
        seq_item_port.get_next_item(transaction);

        if (transaction.num_cycles <= 0) begin
            `uvm_fatal(get_type_name(), "num_cycles must be positive")
        end

        @(negedge vif.clk);
        vif.tready <= transaction.ready;

        repeat (transaction.num_cycles) @(posedge vif.clk);

        vif.tready <= 1'b1;
        seq_item_port.item_done();
    endtask

    task wait_reset_deasserted();
        if(vif.rst_n !== 1'b1)
            @(posedge vif.clk iff vif.rst_n == 1);
    endtask

    task handle_reset();
        @(negedge vif.rst_n);

        vif.tready <= 1'b1;

        if(transaction != null) begin
            seq_item_port.item_done();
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

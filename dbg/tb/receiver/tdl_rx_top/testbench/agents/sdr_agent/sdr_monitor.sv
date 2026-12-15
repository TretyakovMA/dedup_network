`ifndef SDR_MONITOR
`define SDR_MONITOR
class sdr_monitor extends uvm_monitor;
    `uvm_component_utils(sdr_monitor)

    function new(string name = "sdr_monitor", uvm_component parent = null);
        super.new(name, parent);
    endfunction

    virtual sdr_interface.monitor vif;
    int unsigned                  num_channel = `NUM_CHANNELS;
    sdr_transaction               transaction;
    uvm_analysis_port #(sdr_transaction) ap;

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        ap = new("ap", this);
    endfunction

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        if (!uvm_config_db #(virtual sdr_interface.monitor)::get(this, "", "vif", vif))
            `uvm_fatal(get_name(), "Failed to get interface")
    endfunction

    task collect_byte(output logic [7:0] data);
        for (int bit_index = 7; bit_index >= 0; bit_index--) begin
            @(posedge vif.sdr_clk);
            data[bit_index] = vif.sdr_data;
        end
        if ($isunknown(data))
            `uvm_error(get_name(), $sformatf("Unknown bit in SDR byte %b", data))
    endtask

    task monitor_transaction();
        logic [7:0] data_byte;
        int         frame_bytes;

        collect_byte(data_byte);
        frame_bytes = sdr_transaction::frame_size_bytes(data_byte[7:6]);
        if ($isunknown(data_byte[7:6]) || frame_bytes == 0)
            `uvm_fatal(get_name(), $sformatf("Invalid SDR prefix %b", data_byte[7:6]))

        transaction = sdr_transaction::type_id::create("transaction");
        transaction.data.push_back(data_byte);
        repeat (frame_bytes - 1) begin
            collect_byte(data_byte);
            transaction.data.push_back(data_byte);
        end

        transaction.data_to_fields();

        `uvm_info(get_type_name(), {"SDR Transaction: ", transaction.convert2string()}, UVM_LOW)
        ap.write(transaction);
    endtask

    task wait_reset_deasserted();
        if(vif.rst_n !== 1'b1)
            @(posedge vif.clk iff vif.rst_n == 1);
    endtask

    task handle_reset();
        @(negedge vif.rst_n);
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

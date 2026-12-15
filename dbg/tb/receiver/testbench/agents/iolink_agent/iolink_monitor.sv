`ifndef IOLINK_MONITOR
`define IOLINK_MONITOR
class iolink_monitor extends uvm_monitor;
    `uvm_component_utils(iolink_monitor)

    virtual iolink_interface.monitor vif;
    uvm_analysis_port #(iolink_transaction) rx_ap;
    uvm_analysis_port #(iolink_transaction) tx_ap;

    function new(string name = "iolink_monitor", uvm_component parent = null);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        rx_ap = new("rx_ap", this);
        tx_ap = new("tx_ap", this);
    endfunction

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        if (!uvm_config_db #(virtual iolink_interface.monitor)::get(this, "", "vif", vif))
            `uvm_fatal(get_type_name(), "Failed to get IO-Link monitor interface")
    endfunction

    task collect_word(input bit tx, output logic [31:0] data);
        if (tx) begin
            @(posedge vif.clk iff vif.rst_n && vif.iolink_tx_val && vif.iolink_tx_rdy);
            data = vif.iolink_tx_data;
        end
        else begin
            @(posedge vif.clk iff vif.rst_n && vif.iolink_rx_val && vif.iolink_rx_rdy);
            data = vif.iolink_rx_data;
        end
        if ($isunknown(data))
            `uvm_error(get_type_name(), $sformatf("Unknown bits on %s: %h", tx ? "TX" : "RX", data))
    endtask

    task monitor_transaction(input bit tx);
        iolink_transaction transaction;
        iolink_words_t     words;
        logic [31:0]       data;

        collect_word(tx, data);
        words.push_back(data);
        repeat (iolink_transaction::packet_size_words(data[31:28]) - 1) begin
            collect_word(tx, data);
            words.push_back(data);
        end

        transaction = iolink_transaction::type_id::create("transaction");
        if (!transaction.from_words(words))
            `uvm_fatal(get_type_name(), $sformatf("Invalid packet on: %p", words))
        `uvm_info(get_type_name(), {"Iolink Transaction: ", transaction.convert2string()}, UVM_LOW)
        if (tx) tx_ap.write(transaction);
        else    rx_ap.write(transaction);
    endtask

    task wait_reset_deasserted();
        // Первое слово может быть принято уже на первом фронте после снятия сброса.
        wait (vif.rst_n === 1'b1);
    endtask

    task handle_reset();
        @(negedge vif.rst_n);
    endtask

    task run_phase(uvm_phase phase);
        super.run_phase(phase);

        forever begin
            wait_reset_deasserted();
            fork
                forever monitor_transaction(.tx(1'b0));
                forever monitor_transaction(.tx(1'b1));
                handle_reset();
            join_any
            disable fork;
        end
    endtask
endclass
`endif

`ifndef IOLINK_DRIVER
`define IOLINK_DRIVER
class iolink_driver extends uvm_driver #(iolink_transaction);
    `uvm_component_utils(iolink_driver)
    `uvm_analysis_imp_decl(_rsp)

    virtual iolink_interface.driver vif;
    uvm_analysis_imp_rsp #(iolink_transaction, iolink_driver) rsp_ap;

    int unsigned tx_stall_cycles = 0;
    local iolink_transaction pending;
    local iolink_transaction response;

    function new(string name = "iolink_driver", uvm_component parent = null);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        rsp_ap = new("rsp_ap", this);
        void'(uvm_config_db #(int unsigned)::get(this, "", "tx_stall_cycles", tx_stall_cycles));
    endfunction

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        if (!uvm_config_db #(virtual iolink_interface.driver)::get(this, "", "vif", vif))
            `uvm_fatal(get_type_name(), "Failed to get IO-Link driver interface")
    endfunction

    // Монитор передаёт на rsp_ap весь поток TX, включая MSI.
    function void write_rsp(iolink_transaction rsp);
        if (vif.rst_n !== 1'b1 || rsp.opcode == IOLINK_POSTED_WRITE)
            return;
        if (pending == null || response != null) begin
            `uvm_error(get_type_name(), {"Unexpected IO-Link response: ", rsp.convert2string()})
            return;
        end
        if (rsp.request_id !== pending.request_id ||
            rsp.opcode !== ((pending.opcode == IOLINK_READ_REQ) ? IOLINK_READ_RESP : IOLINK_WRITE_RESP)) begin
            `uvm_error(get_type_name(), {"Mismatched IO-Link response: ", rsp.convert2string()})
            return;
        end

        // Остальные подписчики монитора должны получить исходный пакет.
        response = rsp.clone_me();
    endfunction

    task drive_transaction(iolink_transaction tr);
        iolink_words_t words = tr.to_words();
        foreach (words[i]) begin
            @(negedge vif.clk);
            vif.iolink_rx_val  <= 1'b1;
            vif.iolink_rx_data <= words[i];
            @(posedge vif.clk iff vif.iolink_rx_rdy === 1'b1);
        end
        vif.iolink_rx_val  <= 1'b0;
        vif.iolink_rx_data <= '0;

        if (tr.opcode inside {IOLINK_READ_REQ, IOLINK_WRITE_REQ}) begin
            pending = tr;
            wait (response != null);
        end
    endtask

    task drive_requests();
        iolink_transaction tr;
        forever begin
            seq_item_port.get_next_item(tr);
            wait (vif.rst_n === 1'b1);
            fork
                drive_transaction(tr);
                @(negedge vif.rst_n);
            join_any
            disable fork;

            if (vif.rst_n !== 1'b1) begin
                vif.iolink_rx_val  <= 1'b0;
                vif.iolink_rx_data <= '0;
                // RAL ожидает ответ даже при прерывании запроса аппаратным сбросом.
                if (tr.opcode inside {IOLINK_READ_REQ, IOLINK_WRITE_REQ}) begin
                    response = iolink_transaction::type_id::create("reset_response");
                    response.opcode = (tr.opcode == IOLINK_READ_REQ) ? IOLINK_READ_RESP : IOLINK_WRITE_RESP;
                    response.request_id = tr.request_id;
                    response.size = (tr.opcode == IOLINK_READ_REQ) ? 1 : 0;
                    response.be = (tr.opcode == IOLINK_READ_REQ) ? 4'hF : 4'h0;
                    response.status = IOLINK_HW_ERR;
                end
            end

            if (response != null) begin
                response.set_id_info(tr);
                response.addr = tr.addr;
                if (tr.opcode == IOLINK_WRITE_REQ)
                    response.data = tr.data;
            end
            seq_item_port.item_done(response);
            pending = null;
            response = null;
        end
    endtask

    task drive_ready();
        int unsigned stall_left = 0;

        forever begin
            wait (vif.rst_n === 1'b1);
            vif.iolink_tx_rdy <= (stall_left == 0);
            @(posedge vif.clk or negedge vif.rst_n);
            if (vif.rst_n !== 1'b1) begin
                vif.iolink_tx_rdy <= 1'b0;
                stall_left = 0;
            end
            else if (vif.iolink_tx_val && vif.iolink_tx_rdy)
                stall_left = tx_stall_cycles;
            else if (stall_left != 0)
                stall_left--;
        end
    endtask

    task reset_phase(uvm_phase phase);
        vif.iolink_rx_val  = 1'b0;
        vif.iolink_rx_data = '0;
        vif.iolink_tx_rdy  = 1'b0;
    endtask

    task run_phase(uvm_phase phase);
        super.run_phase(phase);
        
        fork
            drive_requests();
            drive_ready();
        join
    endtask
endclass
`endif

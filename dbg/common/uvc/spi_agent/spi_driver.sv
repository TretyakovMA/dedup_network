`ifndef SPI_DRIVER
`define SPI_DRIVER
class spi_driver #(int NUM_SLAVES = 1) extends uvm_driver #(spi_transaction);
    `uvm_component_param_utils(spi_driver #(NUM_SLAVES))
    `uvm_analysis_imp_decl(_rsp)

    uvm_analysis_imp_rsp #(spi_transaction, spi_driver #(NUM_SLAVES)) rsp_ap;
    virtual spi_interface #(NUM_SLAVES).driver vif;
    spi_config cfg;
    local realtime sclk_half_period;
    local spi_transaction transaction, response;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        rsp_ap = new("rsp_ap", this);
    endfunction

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        if (!uvm_config_db #(virtual spi_interface #(NUM_SLAVES).driver)::get(this, "", "vif", vif))
            `uvm_fatal(get_name(), "Missing SPI driver interface")
    endfunction

    function void write_rsp(spi_transaction rsp);
        if (transaction == null || transaction.op != spi_transaction::READ ||
            rsp.slave_id != transaction.slave_id || rsp.addr != transaction.addr || response != null)
            `uvm_fatal(get_name(), {"Unexpected SPI response: ", rsp.convert2string()})
        response = rsp.clone_me();
    endfunction

    task send_byte(bit [7:0] data);
        foreach (data[i]) begin
            if (!cfg.cpha) vif.mosi <= data[i];
            #(sclk_half_period);
            vif.sclk <= !cfg.cpol;
            if (cfg.cpha) vif.mosi <= data[i];
            #(sclk_half_period);
            vif.sclk <= cfg.cpol;
        end
    endtask

    task reset_phase(uvm_phase phase);
        vif.mosi = 0;
        vif.cs_n = '1;
        vif.sclk = cfg.cpol;
    endtask

    task run_phase(uvm_phase phase);
        sclk_half_period = cfg.get_sclk_half_period();
        forever begin
            seq_item_port.get_next_item(transaction);
            if (transaction.slave_id >= NUM_SLAVES)
                `uvm_fatal(get_name(), $sformatf("Invalid SPI slave_id %0d for %0d slaves",
                                               transaction.slave_id, NUM_SLAVES))

            // Сброс соседнего TX не должен прерывать текущий обмен.
            wait (vif.rst_n[transaction.slave_id] === 1'b1);
            response = null;
            fork
                begin
                    vif.cs_n <= ~(NUM_SLAVES'(1) << transaction.slave_id);
                    send_byte({transaction.addr, transaction.op});
                    send_byte(transaction.data);
                    // Дождаться последнего изменения SCLK до снятия CS.
                    @(vif.sclk);
                end
                @(negedge vif.rst_n[transaction.slave_id]);
            join_any
            disable fork;
            vif.cs_n <= '1;
            vif.sclk <= cfg.cpol;
            if (vif.rst_n[transaction.slave_id] !== 1'b1) begin
                response = transaction.clone_me();
                response.aborted = 1;
            end
            else if (transaction.op == spi_transaction::WRITE)
                response = transaction.clone_me();

            // Монитор завершает чтение до следующего запроса на общей шине.
            #(sclk_half_period);
            if (response == null)
                `uvm_fatal(get_name(), {"Missing SPI response: ", transaction.convert2string()})
            response.set_id_info(transaction);
            seq_item_port.item_done(response);
            transaction = null;
        end
    endtask
endclass
`endif

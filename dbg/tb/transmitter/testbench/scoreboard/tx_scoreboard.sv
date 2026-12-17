`ifndef TX_SCOREBOARD
`define TX_SCOREBOARD
class tx_scoreboard extends uvm_scoreboard;
    `uvm_component_utils(tx_scoreboard)

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction: new

    `uvm_analysis_imp_decl(_spi)
    `uvm_analysis_imp_decl(_spi_irq)
    `uvm_analysis_imp_decl(_sdr)
    `uvm_analysis_imp_decl(_exp_spi)
    `uvm_analysis_imp_decl(_exp_spi_irq)
    `uvm_analysis_imp_decl(_exp_sdr)

    uvm_analysis_imp_spi #(spi_transaction, tx_scoreboard)       spi_ap;
    uvm_analysis_imp_spi_irq #(bit, tx_scoreboard)               spi_irq_ap;
    uvm_analysis_imp_sdr #(sdr_transaction, tx_scoreboard)       sdr_ap;
    uvm_analysis_imp_exp_spi #(spi_transaction, tx_scoreboard)   exp_spi_ap;
    uvm_analysis_imp_exp_spi_irq #(bit, tx_scoreboard)           exp_spi_irq_ap;
    uvm_analysis_imp_exp_sdr #(sdr_transaction, tx_scoreboard)   exp_sdr_ap;

    tx_ref_model    ref_model;
    // Ожидаемые транзакции хранятся в порядке их выдачи моделью.
    sdr_transaction exp_sdr_q[$];
    spi_transaction exp_spi_q[$];
    int unsigned    spi_irq_count = 0;
    int unsigned    exp_spi_irq_count = 0;

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        spi_ap      = new("spi_ap", this);
        spi_irq_ap  = new("spi_irq_ap", this);
        sdr_ap      = new("sdr_ap", this);
        exp_spi_ap  = new("exp_spi_ap", this);
        exp_spi_irq_ap = new("exp_spi_irq_ap", this);
        exp_sdr_ap  = new("exp_sdr_ap", this);
        ref_model   = tx_ref_model::type_id::create("ref_model", this);
    endfunction: build_phase

    function void connect_phase(uvm_phase phase);
        ref_model.exp_spi_ap.connect(this.exp_spi_ap);
        ref_model.exp_spi_irq_ap.connect(this.exp_spi_irq_ap);
        ref_model.exp_sdr_ap.connect(this.exp_sdr_ap);
    endfunction

    function void write_spi(spi_transaction tr);
        spi_transaction exp;

        if (!ref_model.is_frame_counter_read(tr))
            return;
        if (exp_spi_q.size() == 0) begin
            `uvm_error(get_name(), {"Unexpected frame counter read: ", tr.convert2string()})
            return;
        end

        exp = exp_spi_q.pop_front();
        if (!exp.compare(tr)) begin
            `uvm_error(get_name(), $sformatf("Expected %s, received %s", exp.convert2string(), tr.convert2string()))
        end
        else begin
            `uvm_info({get_name(), " mark_green"}, {"Successful check: ", tr.convert2string()}, UVM_MEDIUM)
        end
    endfunction

    function void write_spi_irq(bit irq);
        spi_irq_count += irq;
        `uvm_info(get_name(), $sformatf("SPI IRQ count = %0d", spi_irq_count), UVM_LOW)
    endfunction

    function void write_exp_spi_irq(bit irq);
        exp_spi_irq_count += irq;
    endfunction

    function void write_sdr(sdr_transaction tr);
        sdr_transaction exp;

        // Каждый принятый кадр сопоставляется с первым ожидаемым кадром.
        if (exp_sdr_q.size() == 0) begin
            `uvm_error(get_name(), {"Unexpected frame: ", tr.convert2string()})
            return;
        end

        exp = exp_sdr_q.pop_front();
        // Считаем ожидаемый тип только при выходе кадра на SDR.
        ref_model.count_frame(exp.frame_type);
        if (!exp.compare(tr)) begin
            `uvm_error(get_name(), $sformatf("Expected %s, received %s", exp.convert2string(), tr.convert2string()))
        end
        else begin
            `uvm_info({get_name(), " mark_green"}, {"Successful check: ", tr.convert2string()}, UVM_MEDIUM)
        end
    endfunction
    

    function void check_phase(uvm_phase phase);
        super.check_phase(phase);

        if (spi_irq_count != exp_spi_irq_count)
            `uvm_error(get_name(), $sformatf("Expected %0d SPI IRQ edge(s), observed %0d",
                                            exp_spi_irq_count, spi_irq_count))

        // Транзакции, оставшиеся в очередях к концу теста, считаются пропущенными.
        if (exp_sdr_q.size() != 0)
            `uvm_error(get_name(), $sformatf("Missing %0d frame(s). First expected: %s",
                                          exp_sdr_q.size(), exp_sdr_q[0].convert2string()))
        if (exp_spi_q.size() != 0)
            `uvm_error(get_name(), $sformatf("Missing %0d SPI transaction(s). First expected: %s",
                                          exp_spi_q.size(), exp_spi_q[0].convert2string()))
    endfunction

    function void write_exp_sdr(sdr_transaction tr);
        `uvm_info(get_name(), {"Get tr: ", tr.convert2string()}, UVM_FULL)
        exp_sdr_q.push_back(tr);
    endfunction

    function void write_exp_spi(spi_transaction tr);
        `uvm_info(get_name(), {"Get tr: ", tr.convert2string()}, UVM_FULL)
        exp_spi_q.push_back(tr);
    endfunction
endclass
`endif

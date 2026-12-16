`ifndef SPI_BASE_MONITOR
`define SPI_BASE_MONITOR
virtual class spi_base_monitor #(int NUM_SLAVES = 1) extends uvm_monitor;
    virtual spi_interface #(NUM_SLAVES).monitor vif;
    spi_config cfg;

    // Общий поток и отдельные потоки для предикторов регистров каждого TX.
    uvm_analysis_port #(spi_transaction) ap;
    uvm_analysis_port #(spi_transaction) slave_ap[NUM_SLAVES];

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        ap = new("ap", this);
        foreach (slave_ap[i])
            slave_ap[i] = new($sformatf("slave_ap_%0d", i), this);
    endfunction

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        if (!uvm_config_db #(virtual spi_interface #(NUM_SLAVES).monitor)::get(this, "", "vif", vif))
            `uvm_fatal(get_name(), "Missing SPI monitor interface")
    endfunction

    task collect_byte(input bit read_miso, output bit [7:0] data);
        logic sample;
        foreach (data[i]) begin
            if (cfg.cpol ^ cfg.cpha) @(negedge vif.sclk);
            else                     @(posedge vif.sclk);
            sample = read_miso ? vif.miso : vif.mosi;
            if ($isunknown(sample))
                `uvm_error(get_name(), read_miso ? "Unknown MISO" : "Unknown MOSI")
            data[i] = sample;
        end
    endtask

    pure virtual function bit select_transaction(spi_transaction tr);
    pure virtual task collect_transaction_data(spi_transaction tr);

    task collect_frame(int unsigned id);
        spi_transaction tr;
        bit [7:0] cmd;
        collect_byte(0, cmd);
        tr = spi_transaction::type_id::create("tr");
        tr.slave_id = id;
        tr.addr = cmd[7:1];
        tr.op = spi_transaction::spi_command_t'(cmd[0]);
        if (select_transaction(tr)) begin
            collect_transaction_data(tr);
            `uvm_info(get_name(), {"Get transaction: ", tr.convert2string()}, UVM_MEDIUM)
            slave_ap[id].write(tr);
            ap.write(tr);
        end
    endtask

    task run_phase(uvm_phase phase);
        int unsigned id;
        forever begin
            wait (vif.cs_n === '1);
            @(vif.cs_n);
            if ($isunknown(vif.cs_n) || !$onehot(~vif.cs_n))
                continue;
            for (int i = 0; i < NUM_SLAVES; i++)
                if (!vif.cs_n[i]) id = i;
            if (vif.rst_n[id] !== 1'b1)
                continue;

            // При раннем снятии CS или сбросе отбрасываем незаконченный кадр.
            fork
                collect_frame(id);
                @(vif.cs_n or negedge vif.rst_n[id]);
            join_any
            disable fork;
        end
    endtask
endclass
`endif

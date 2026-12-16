`ifndef SPI_READ_MONITOR
`define SPI_READ_MONITOR
class spi_read_monitor #(int NUM_SLAVES = 1) extends spi_base_monitor #(NUM_SLAVES);
    `uvm_component_param_utils(spi_read_monitor #(NUM_SLAVES))

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction: new

    uvm_analysis_port #(spi_transaction) req_ap;
    uvm_analysis_port #(spi_transaction) slave_req_ap[NUM_SLAVES];

    virtual function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        req_ap = new("req_ap", this);
        foreach (slave_req_ap[i])
            slave_req_ap[i] = new($sformatf("slave_req_ap_%0d", i), this);
    endfunction: build_phase

    virtual function bit select_transaction(spi_transaction tr);
        return (tr.op == spi_transaction::READ);
    endfunction

    task collect_transaction_data(spi_transaction tr);
        spi_transaction req = tr.clone_me();
        slave_req_ap[tr.slave_id].write(req);
        req_ap.write(req);
        collect_byte(1, tr.data);
    endtask
endclass
`endif

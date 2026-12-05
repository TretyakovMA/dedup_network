`ifndef SPI_READ_MONITOR
`define SPI_READ_MONITOR
class spi_read_monitor extends spi_base_monitor;
    `uvm_component_utils(spi_read_monitor)

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction: new

    uvm_analysis_port #(spi_transaction) req_ap;

    virtual function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        req_ap = new("req_ap", this);
    endfunction: build_phase

    virtual function bit select_transaction(spi_transaction tr);
        return (tr.op == spi_transaction::READ);
    endfunction

    task collect_transaction_data(spi_transaction tr);
        req_ap.write(tr);
        collect_miso(tr.data);
    endtask
endclass
`endif
`ifndef SPI_IRQ_MONITOR
`define SPI_IRQ_MONITOR
class spi_irq_monitor #(int NUM_SLAVES = 1) extends uvm_monitor;
    `uvm_component_param_utils(spi_irq_monitor #(NUM_SLAVES))

    virtual spi_interface #(NUM_SLAVES).irq_monitor vif;
    uvm_analysis_port #(bit) ap;
    uvm_analysis_port #(bit) slave_ap[NUM_SLAVES];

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
        if (!uvm_config_db #(virtual spi_interface #(NUM_SLAVES).irq_monitor)::get(this, "", "vif", vif))
            `uvm_fatal(get_name(), "Missing SPI IRQ interface")
    endfunction

    task monitor_irq(int unsigned id);
        logic previous_irq = 1'b0;
        forever begin
            @(negedge vif.clk[id] or negedge vif.rst_n[id]);
            if (vif.rst_n[id] !== 1'b1)
                previous_irq = 1'b0;
            else begin
                if (previous_irq === 1'b0 && vif.spi_irq[id] === 1'b1) begin
                    slave_ap[id].write(1'b1);
                    ap.write(1'b1);
                end
                previous_irq = vif.spi_irq[id];
            end
        end
    endtask

    task run_phase(uvm_phase phase);
        foreach (slave_ap[i]) begin
            automatic int unsigned id = i;
            fork
                monitor_irq(id);
            join_none
        end
        wait fork;
    endtask
endclass
`endif

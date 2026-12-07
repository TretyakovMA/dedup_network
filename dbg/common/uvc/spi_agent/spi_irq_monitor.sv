`ifndef SPI_IRQ_MONITOR
`define SPI_IRQ_MONITOR
class spi_irq_monitor extends uvm_monitor;
    `uvm_component_utils(spi_irq_monitor)

    virtual spi_interface.irq_monitor vif;
    uvm_analysis_port #(bit) ap;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        ap = new("ap", this);
    endfunction

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        if (!uvm_config_db #(virtual spi_interface.irq_monitor)::get(this, "", "vif", vif))
            `uvm_fatal(get_name(), "Failed to get SPI IRQ interface")
    endfunction

    task run_phase(uvm_phase phase);
        logic previous_irq = 1'b0;

        forever begin
            // На спаде clk линия уже стабильна после обновления регистров DUT.
            @(negedge vif.clk or negedge vif.rst_n);
            if (vif.rst_n !== 1'b1) begin
                previous_irq = 1'b0;
            end 
            else begin
                if (previous_irq === 1'b0 && vif.spi_irq === 1'b1)
                    ap.write(1'b1);
                previous_irq = vif.spi_irq;
            end
        end
    endtask
endclass
`endif

`ifndef SPI_INTERFACE
`define SPI_INTERFACE
interface spi_interface #(
    parameter int NUM_SLAVES = 1
) (
    // Драйвер и мониторы выбирают домен по номеру активного CS.
    input logic [NUM_SLAVES-1:0] clk,
    input logic [NUM_SLAVES-1:0] rst_n
);
    logic                  sclk;
    logic [NUM_SLAVES-1:0] cs_n;
    logic                  mosi;
    wire                   miso;
    wire  [NUM_SLAVES-1:0] spi_irq;

    // Между обращениями к разным TX мастер должен снять все CS.
    logic [NUM_SLAVES-1:0] previous_cs_n = '1;
    always @(cs_n) begin
        assert (!$isunknown(cs_n) && $onehot0(~cs_n))
            else uvm_pkg::uvm_report_error("SPI_CS", $sformatf("Invalid SPI selection: cs_n=%b", cs_n));
        assert (previous_cs_n == '1 || cs_n == '1)
            else uvm_pkg::uvm_report_error("SPI_CS", "SPI slave changed without releasing CS");
        previous_cs_n = cs_n;
    end

    // Проверяем разрешённое значение шины после обновления всех драйверов MISO.
    always @(cs_n or miso)
        assert final (cs_n !== '1 || miso === 1'bz)
            else uvm_pkg::uvm_report_error("SPI_MISO", "MISO driven while all CS are inactive");

    modport driver(
        input  clk,
        input  rst_n,
        
        output sclk,
        output cs_n,
        output mosi,
        input  miso
    );

    modport monitor(
        input  clk,
        input  rst_n,
        input  cs_n,

        input  sclk,
        input  miso, // Данные, отправленные dut
        input  mosi  // Данные, отправленные driver
    );

    modport irq_monitor(
        input clk,
        input rst_n,
        input spi_irq
    );

endinterface
`endif

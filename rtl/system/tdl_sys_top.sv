`ifndef TDL_SYS_TOP
`define TDL_SYS_TOP
// Структурная модель системы для совместной проверки передатчиков и приёмника.
module tdl_sys_top #(
    parameter int NUM_CHANNELS     = 4,
    parameter int SAMPLE_WIDTH     = 13,
    parameter int AXIS_DATA_WIDTH  = 32,
    parameter int DICT_SIZE        = 256,
    parameter int INPUT_FIFO_DEPTH = 16,
    parameter int RX_FIFO_DEPTH    = 16,
    parameter int SYS_CLK_HZ       = 50_000_000
) (
    // У каждого устройства свой генератор и аппаратный сброс.
    input  logic [NUM_CHANNELS-1:0]    tx_clk,
    input  logic [NUM_CHANNELS-1:0]    tx_rst_n,
    input  logic                       rx_clk,
    input  logic                       rx_rst_n,

    // Отдельная шина датчиков на каждый TX. Подтяжки задаёт тестбенч.
    inout  wire  [NUM_CHANNELS-1:0]    i2c_scl,
    inout  wire  [NUM_CHANNELS-1:0]    i2c_sda,

    // Общая шина SPI. Только выбранный TX управляет MISO, остальные выдают Z.
    input  logic                       spi_sclk,
    input  logic [NUM_CHANNELS-1:0]    spi_cs_n,
    input  logic                       spi_mosi,
    output wire                        spi_miso,
    output wire  [NUM_CHANNELS-1:0]    spi_irq,

    // Выход измерений и управление RX в домене rx_clk.
    output wire  [AXIS_DATA_WIDTH-1:0] m_axis_out_tdata,
    output wire  [7:0]                 m_axis_out_tid,
    output wire                        m_axis_out_tvalid,
    input  logic                       m_axis_out_tready,
    output wire                        m_axis_out_tlast,

    input  logic                       iolink_rx_val,
    input  logic [31:0]                iolink_rx_data,
    output wire                        iolink_rx_rdy,
    output wire                        iolink_tx_val,
    output wire  [31:0]                iolink_tx_data,
    input  logic                       iolink_tx_rdy
);

    // TX[i] подключён к каналу RX[i]. Синхронизаторы находятся внутри устройств.
    wire [NUM_CHANNELS-1:0] sdr_clk, sdr_data, sdr_ready;

    generate
        for (genvar i = 0; i < NUM_CHANNELS; i++) begin : gen_tx
            tdl_tx_top #(
                .SAMPLE_WIDTH     (SAMPLE_WIDTH),
                .INPUT_FIFO_DEPTH (INPUT_FIFO_DEPTH),
                .DICT_SIZE        (DICT_SIZE),
                .SYS_CLK_HZ       (SYS_CLK_HZ)
            ) u_tx (
                .clk       (tx_clk[i]),
                .rst_n     (tx_rst_n[i]),
                .i2c_scl   (i2c_scl[i]),
                .i2c_sda   (i2c_sda[i]),
                .sdr_data  (sdr_data[i]),
                .sdr_clk   (sdr_clk[i]),
                .sdr_ready (sdr_ready[i]),
                .spi_sclk  (spi_sclk),
                .spi_cs_n  (spi_cs_n[i]),
                .spi_mosi  (spi_mosi),
                .spi_miso  (spi_miso),
                .spi_irq   (spi_irq[i])
            );
        end
    endgenerate

    tdl_rx_top #(
        .NUM_CHANNELS    (NUM_CHANNELS),
        .SAMPLE_WIDTH    (SAMPLE_WIDTH),
        .AXIS_DATA_WIDTH (AXIS_DATA_WIDTH),
        .DICT_SIZE       (DICT_SIZE),
        .RX_FIFO_DEPTH   (RX_FIFO_DEPTH),
        .SYS_CLK_HZ      (SYS_CLK_HZ)
    ) u_rx (
        .clk   (rx_clk),
        .rst_n (rx_rst_n),
        .sdr_clk,
        .sdr_data,
        .sdr_ready,
        .m_axis_out_tdata,
        .m_axis_out_tid,
        .m_axis_out_tvalid,
        .m_axis_out_tready,
        .m_axis_out_tlast,
        .iolink_rx_val,
        .iolink_rx_data,
        .iolink_rx_rdy,
        .iolink_tx_val,
        .iolink_tx_data,
        .iolink_tx_rdy
    );

endmodule
`endif

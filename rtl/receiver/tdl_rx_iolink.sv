`ifndef TDL_RX_IOLINK
`define TDL_RX_IOLINK
// Обрабатывает запросы ЦПУ к CSR и сериализует ответы и записи MSI.
module tdl_rx_iolink #(
    parameter int NUM_CHANNELS = 4
) (
    input  logic                         clk,
    input  logic                         rst_n,

    input  logic                         iolink_rx_val,
    input  logic [31:0]                  iolink_rx_data,
    output logic                         iolink_rx_rdy,
    output logic                         iolink_tx_val,
    output logic [31:0]                  iolink_tx_data,
    input  logic                         iolink_tx_rdy,

    // Банк 0 — глобальный, банк i+1 — канал i. Каналы используют addr[5:0].
    output logic [NUM_CHANNELS:0]        s_cpuif_req,
    output logic                         s_cpuif_req_is_wr,
    output logic [7:0]                   s_cpuif_addr,
    output logic [31:0]                  s_cpuif_wr_data,
    output logic [31:0]                  s_cpuif_wr_biten,
    input  logic [NUM_CHANNELS:0]        s_cpuif_req_stall_rd,
    input  logic [NUM_CHANNELS:0]        s_cpuif_req_stall_wr,
    input  logic [NUM_CHANNELS:0]        s_cpuif_rd_ack,
    input  logic [NUM_CHANNELS:0]        s_cpuif_rd_err,
    input  wire  [NUM_CHANNELS:0][31:0]  s_cpuif_rd_data,
    input  logic [NUM_CHANNELS:0]        s_cpuif_wr_ack,
    input  logic [NUM_CHANNELS:0]        s_cpuif_wr_err,

    input  logic                         msi_req_valid,
    output logic                         msi_req_ready,
    input  logic [7:0]                   msi_req_id,
    input  logic [31:0]                  msi_req_addr,
    input  logic [31:0]                  msi_req_data,
    output logic                         msi_sent,
    output logic                         msi_resp_valid,
    output logic [7:0]                   msi_resp_id,
    output logic [3:0]                   msi_resp_status
);

    localparam logic [3:0] READ_REQ     = 4'h1;
    localparam logic [3:0] WRITE_REQ    = 4'h2;
    localparam logic [3:0] POSTED_WRITE = 4'h3;
    localparam logic [3:0] READ_RESP    = 4'h8;
    localparam logic [3:0] WRITE_RESP   = 4'h9;
    localparam logic [3:0] OKAY         = 4'h0;
    localparam logic [3:0] DECERR       = 4'h1;

    localparam logic [31:0] CHANNEL_BASE = 32'h100;
    localparam logic [31:0] CHANNEL_END  = CHANNEL_BASE + 32'h40 * NUM_CHANNELS;
    localparam int BANK_WIDTH = $clog2(NUM_CHANNELS + 1);

    typedef enum logic [2:0] {
        RX_HEADER, RX_ADDRESS, RX_DATA, RX_SKIP, CSR_REQUEST, CSR_WAIT, CSR_ERROR
    } rx_state_t;
    typedef enum logic [2:0] {
        TX_IDLE, TX_CSR_HEADER, TX_CSR_DATA, TX_MSI_HEADER, TX_MSI_ADDR, TX_MSI_DATA
    } tx_state_t;

    rx_state_t rx_state_q;
    tx_state_t tx_state_q;

    logic [3:0] rx_opcode;
    logic [3:0] rx_size;
    logic       rx_transfer;
    logic       rx_at_boundary;
    logic       rx_is_csr;
    logic       rx_is_msi_resp;
    logic [3:0] csr_opcode_q;
    logic [7:0] csr_id_q;
    logic [3:0] csr_be_q;
    logic [3:0] words_left_q;
    logic       csr_invalid_q;

    logic                  addr_is_global;
    logic                  addr_valid;
    logic [31:0]           channel_offset;
    logic [BANK_WIDTH-1:0] bank_q;
    logic [7:0]            addr_q;
    logic [31:0]           write_data_q;
    logic                  bank_stall;
    logic                  bank_ack;
    logic                  bank_err;
    logic                  csr_done;
    logic                  csr_error;

    logic        csr_response_valid_q;
    logic [31:0] csr_header_q;
    logic [31:0] csr_data_q;
    logic        prefer_msi_q;
    logic        start_csr;
    logic        start_msi;
    logic        tx_transfer;
    logic [31:0] tx_header_q;
    logic [31:0] tx_addr_q;
    logic [31:0] tx_data_q;

    assign rx_opcode = iolink_rx_data[31:28];
    assign rx_size   = iolink_rx_data[19:16];
    assign rx_is_csr = (rx_opcode == READ_REQ) || (rx_opcode == WRITE_REQ) || (rx_opcode == POSTED_WRITE);
    assign rx_is_msi_resp = (rx_opcode == WRITE_RESP) && (rx_size == 4'd0);
    // После завершения входного пакета подтверждение MSI не занимает место запроса CSR.
    assign rx_at_boundary = (rx_state_q == RX_HEADER) || (rx_state_q == CSR_REQUEST) ||
                            (rx_state_q == CSR_WAIT) || (rx_state_q == CSR_ERROR);
    assign iolink_rx_rdy = rst_n && ((rx_state_q == RX_ADDRESS) || (rx_state_q == RX_DATA) ||
                                   (rx_state_q == RX_SKIP) || ((rx_state_q == RX_HEADER) && !csr_response_valid_q) ||
                                   (rx_at_boundary && rx_is_msi_resp));
    assign rx_transfer = iolink_rx_val && iolink_rx_rdy;

    assign msi_resp_valid  = rx_transfer && rx_at_boundary && rx_is_msi_resp;
    assign msi_resp_id     = iolink_rx_data[27:20];
    assign msi_resp_status = iolink_rx_data[15:12];

    assign addr_is_global = iolink_rx_data < CHANNEL_BASE;
    assign addr_valid     = (iolink_rx_data[1:0] == 2'b00) && (iolink_rx_data < CHANNEL_END);
    assign channel_offset = iolink_rx_data - CHANNEL_BASE;

    always_comb begin
        s_cpuif_req = '0;
        if (rst_n && (rx_state_q == CSR_REQUEST)) begin
            s_cpuif_req[bank_q] = 1'b1;
        end
    end

    assign s_cpuif_req_is_wr = csr_opcode_q != READ_REQ;
    assign s_cpuif_addr      = addr_q;
    assign s_cpuif_wr_data   = write_data_q;
    for (genvar b = 0; b < 4; b++) begin : gen_write_mask
        assign s_cpuif_wr_biten[8*b +: 8] = {8{csr_be_q[b]}};
    end

    assign bank_stall = s_cpuif_req_is_wr ? s_cpuif_req_stall_wr[bank_q] : s_cpuif_req_stall_rd[bank_q];
    assign bank_ack   = s_cpuif_req_is_wr ? s_cpuif_wr_ack[bank_q] : s_cpuif_rd_ack[bank_q];
    assign bank_err   = s_cpuif_req_is_wr ? s_cpuif_wr_err[bank_q] : s_cpuif_rd_err[bank_q];
    assign csr_done   = (rx_state_q == CSR_ERROR) ||
                        (bank_ack && ((rx_state_q == CSR_WAIT) || ((rx_state_q == CSR_REQUEST) && !bank_stall)));
    assign csr_error  = (rx_state_q == CSR_ERROR) || bank_err;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rx_state_q    <= RX_HEADER;
            csr_opcode_q  <= READ_REQ;
            csr_id_q      <= '0;
            csr_be_q      <= '0;
            words_left_q  <= '0;
            csr_invalid_q <= 1'b0;
            bank_q        <= '0;
            addr_q        <= '0;
            write_data_q  <= '0;
        end
        else begin
            case (rx_state_q)
                RX_HEADER: begin
                    if (rx_transfer && rx_is_csr) begin
                        csr_opcode_q  <= rx_opcode;
                        csr_id_q      <= iolink_rx_data[27:20];
                        csr_be_q      <= iolink_rx_data[11:8];
                        words_left_q  <= rx_size;
                        csr_invalid_q <= (rx_opcode == READ_REQ) ? (rx_size != 4'd0) : (rx_size != 4'd1);
                        rx_state_q    <= RX_ADDRESS;
                    end
                    else if (rx_transfer && (rx_size != 4'd0)) begin
                        words_left_q <= rx_size;
                        rx_state_q   <= RX_SKIP;
                    end
                end
                RX_ADDRESS: begin
                    if (rx_transfer) begin
                        bank_q        <= (addr_valid && !addr_is_global) ?
                                         BANK_WIDTH'(channel_offset[31:6]) + 1'b1 : '0;
                        addr_q        <= addr_is_global ? iolink_rx_data[7:0] : {2'b00, iolink_rx_data[5:0]};
                        csr_invalid_q <= csr_invalid_q || !addr_valid;
                        if (words_left_q != 4'd0) begin
                            rx_state_q <= RX_DATA;
                        end
                        else begin
                            rx_state_q <= (csr_invalid_q || !addr_valid) ? CSR_ERROR : CSR_REQUEST;
                        end
                    end
                end
                RX_DATA, RX_SKIP: begin
                    if (rx_transfer) begin
                        words_left_q <= words_left_q - 4'd1;
                        if (words_left_q == 4'd1) begin
                            if (rx_state_q == RX_SKIP) begin
                                rx_state_q <= RX_HEADER;
                            end
                            else begin
                                write_data_q <= iolink_rx_data;
                                rx_state_q   <= csr_invalid_q ? CSR_ERROR : CSR_REQUEST;
                            end
                        end
                    end
                end
                CSR_REQUEST: begin
                    if (!bank_stall) begin
                        rx_state_q <= bank_ack ? RX_HEADER : CSR_WAIT;
                    end
                end
                CSR_WAIT, CSR_ERROR: begin
                    if (csr_done) begin
                        rx_state_q <= RX_HEADER;
                    end
                end
                default: rx_state_q <= RX_HEADER;
            endcase
        end
    end

    // Один готовый ответ CSR может ждать, пока выход занят другим пакетом.
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            csr_response_valid_q <= 1'b0;
            csr_header_q         <= '0;
            csr_data_q           <= '0;
        end
        else if (csr_done && (csr_opcode_q != POSTED_WRITE)) begin
            csr_response_valid_q <= 1'b1;
            csr_header_q <= {(csr_opcode_q == READ_REQ) ? READ_RESP : WRITE_RESP, csr_id_q,
                             (csr_opcode_q == READ_REQ) ? 4'd1 : 4'd0, csr_error ? DECERR : OKAY, 12'd0};
            csr_data_q <= ((csr_opcode_q == READ_REQ) && !csr_error) ? s_cpuif_rd_data[bank_q] : 32'd0;
        end
        else if (start_csr) begin
            csr_response_valid_q <= 1'b0;
        end
    end

    assign msi_req_ready = rst_n && (tx_state_q == TX_IDLE) && (!csr_response_valid_q || prefer_msi_q);
    assign start_msi = msi_req_valid && msi_req_ready;
    assign start_csr = rst_n && (tx_state_q == TX_IDLE) && csr_response_valid_q && !start_msi;

    assign iolink_tx_val = rst_n && (tx_state_q != TX_IDLE);
    assign tx_transfer   = iolink_tx_val && iolink_tx_rdy;
    assign msi_sent      = tx_transfer && (tx_state_q == TX_MSI_DATA);

    always_comb begin
        case (tx_state_q)
            TX_CSR_HEADER, TX_MSI_HEADER: iolink_tx_data = tx_header_q;
            TX_MSI_ADDR:                  iolink_tx_data = tx_addr_q;
            TX_CSR_DATA, TX_MSI_DATA:     iolink_tx_data = tx_data_q;
            default:                      iolink_tx_data = 32'd0;
        endcase
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            tx_state_q   <= TX_IDLE;
            prefer_msi_q <= 1'b0;
            tx_header_q  <= '0;
            tx_addr_q    <= '0;
            tx_data_q    <= '0;
        end
        else if (start_csr) begin
            tx_header_q <= csr_header_q;
            tx_data_q   <= csr_data_q;
            tx_state_q  <= TX_CSR_HEADER;
        end
        else if (start_msi) begin
            tx_header_q <= {WRITE_REQ, msi_req_id, 4'd1, 4'd0, 4'hF, 8'd0};
            tx_addr_q   <= msi_req_addr;
            tx_data_q   <= msi_req_data;
            tx_state_q  <= TX_MSI_HEADER;
        end
        else if (tx_transfer) begin
            case (tx_state_q)
                TX_CSR_HEADER: begin
                    if (tx_header_q[31:28] == READ_RESP) begin
                        tx_state_q <= TX_CSR_DATA;
                    end
                    else begin
                        tx_state_q   <= TX_IDLE;
                        prefer_msi_q <= 1'b1;
                    end
                end
                TX_CSR_DATA: begin
                    tx_state_q   <= TX_IDLE;
                    prefer_msi_q <= 1'b1;
                end
                TX_MSI_HEADER: tx_state_q <= TX_MSI_ADDR;
                TX_MSI_ADDR:   tx_state_q <= TX_MSI_DATA;
                TX_MSI_DATA: begin
                    tx_state_q   <= TX_IDLE;
                    prefer_msi_q <= 1'b0;
                end
                default: tx_state_q <= TX_IDLE;
            endcase
        end
    end

`ifndef SYNTHESIS
    initial begin
        assert ((NUM_CHANNELS >= 1) && (NUM_CHANNELS <= 4))
            else $error("tdl_rx_iolink requires 1 <= NUM_CHANNELS <= 4");
    end
`endif

endmodule
`endif

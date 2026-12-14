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
    input  logic [31:0]                  msi_req_addr,
    input  logic [31:0]                  msi_req_data,
    output logic                         msi_sent
);

    localparam logic [3:0] READ_REQ     = 4'h1;
    localparam logic [3:0] WRITE_REQ    = 4'h2;
    localparam logic [3:0] POSTED_WRITE = 4'h3;
    localparam logic [3:0] READ_RESP    = 4'h8;
    localparam logic [3:0] WRITE_RESP   = 4'h9;
    localparam logic [3:0] OKAY         = 4'h0;
    localparam logic [3:0] DECERR       = 4'h1;
    localparam logic [3:0] HW_ERR       = 4'h2;

    localparam logic [31:0] MSI_HEADER   = {POSTED_WRITE, 8'd0, 4'd1, OKAY, 4'hF, 8'd0};
    localparam logic [31:0] CHANNEL_BASE = 32'h100;
    localparam logic [31:0] CHANNEL_END  = CHANNEL_BASE + 32'h40 * NUM_CHANNELS;
    localparam int BANK_WIDTH = $clog2(NUM_CHANNELS + 1);

    typedef enum logic [2:0] {
        RX_HEADER, RX_ADDRESS, RX_DATA, RX_WAIT_ACK, RX_WAIT_RESP, RX_SKIP_DATA, RX_LOCKED
    } rx_state_t;
    typedef enum logic [2:0] {
        TX_IDLE, TX_CSR_HEADER, TX_CSR_DATA, TX_MSI_HEADER, TX_MSI_ADDR, TX_MSI_DATA
    } tx_state_t;

    rx_state_t rx_state_q;
    tx_state_t tx_state_q, tx_word;

    logic [3:0] rx_opcode;
    logic [3:0] rx_size;
    logic       rx_transfer;
    logic       rx_is_csr;
    logic [3:0] csr_opcode_q;
    logic [7:0] csr_id_q;
    logic [3:0] csr_be_q;
    logic       bad_header_q;

    logic                  addr_is_global, addr_valid, addr_valid_q;
    logic [31:0]           channel_offset;
    logic [BANK_WIDTH-1:0] addr_bank, bank, bank_q;
    logic [7:0]            local_addr, addr_q;
    logic                  valid_target, posted_allowed;
    logic                  last_request_word, bank_request;
    logic                  bank_stall, bank_ack, bank_err;
    logic                  csr_done, tx_csr_done;
    logic [3:0]            csr_status;

    logic [31:0] csr_header_q;
    logic [31:0] csr_data_q;
    logic        prefer_msi_q;
    logic        csr_pending;
    logic        start_msi;
    logic        tx_transfer;
    logic [31:0] msi_addr_q, msi_data_q;

    assign rx_opcode = iolink_rx_data[31:28];
    assign rx_size   = iolink_rx_data[19:16];
    assign rx_is_csr = (rx_opcode == READ_REQ) || (rx_opcode == WRITE_REQ) || (rx_opcode == POSTED_WRITE);

    always_comb begin
        iolink_rx_rdy = 1'b0;
        if (rst_n) begin
            case (rx_state_q)
                RX_HEADER, RX_SKIP_DATA: iolink_rx_rdy = 1'b1;
                RX_ADDRESS, RX_DATA:     iolink_rx_rdy = !bank_request || !bank_stall;
                default: iolink_rx_rdy = 1'b0;
            endcase
        end
    end
    assign rx_transfer = iolink_rx_val && iolink_rx_rdy;

    // Карта v1.6 непрерывна до CNT_AXIS_OUT и CNT_CH_INVALID_KEY включительно.
    // Отсекаем резерв и отсутствующие банки до обращения к массивам CPUIF.
    assign addr_is_global = iolink_rx_data < CHANNEL_BASE;
    assign channel_offset = iolink_rx_data - CHANNEL_BASE;
    assign local_addr     = addr_is_global ? iolink_rx_data[7:0] : {2'b0, iolink_rx_data[5:0]};
    assign addr_valid     = (iolink_rx_data[1:0] == 2'b00) && (iolink_rx_data < CHANNEL_END) &&
                            (local_addr <= (addr_is_global ? 8'h14 : 8'h24));
    assign addr_bank      = (addr_valid && !addr_is_global) ? BANK_WIDTH'(channel_offset[31:6]) + 1'b1 : '0;
    assign bank           = (rx_state_q == RX_ADDRESS) ? addr_bank : bank_q;
    assign valid_target   = (rx_state_q == RX_ADDRESS) ? addr_valid : addr_valid_q;

    assign s_cpuif_req_is_wr = (csr_opcode_q != READ_REQ);
    assign s_cpuif_addr      = (rx_state_q == RX_ADDRESS) ? local_addr : addr_q;
    assign s_cpuif_wr_data   = iolink_rx_data;
    for (genvar b = 0; b < 4; b++) begin : gen_write_mask
        assign s_cpuif_wr_biten[8*b +: 8] = {8{csr_be_q[b]}};
    end

    // POSTED_WRITE не имеет доступа к командам WO, W1C или полям RO.
    assign posted_allowed = (bank == '0) ?
                            ((s_cpuif_addr == 8'h00) || (s_cpuif_addr == 8'h0C) || (s_cpuif_addr == 8'h10)) :
                            ((s_cpuif_addr == 8'h08) || (s_cpuif_addr == 8'h10) || (s_cpuif_addr == 8'h14));
    assign last_request_word = (rx_state_q == RX_DATA) ||
                               ((rx_state_q == RX_ADDRESS) && !s_cpuif_req_is_wr);
    // Банк принимает чтение на фронте адреса, а запись на фронте данных.
    assign bank_request = rst_n && iolink_rx_val && last_request_word && !bad_header_q &&
                          valid_target && ((csr_opcode_q != POSTED_WRITE) || posted_allowed);
    always_comb begin
        s_cpuif_req = '0;
        if (bank_request) s_cpuif_req[bank] = 1'b1;
    end

    assign bank_stall = s_cpuif_req_is_wr ? s_cpuif_req_stall_wr[bank] : s_cpuif_req_stall_rd[bank];
    assign bank_ack   = s_cpuif_req_is_wr ? s_cpuif_wr_ack[bank] : s_cpuif_rd_ack[bank];
    assign bank_err   = s_cpuif_req_is_wr ? s_cpuif_wr_err[bank] : s_cpuif_rd_err[bank];
    assign csr_done = (rx_transfer && last_request_word && (!bank_request || bank_ack)) ||
                      ((rx_state_q == RX_WAIT_ACK) && bank_ack);

    always_comb begin
        csr_status = OKAY;
        if (bad_header_q) begin
            csr_status = HW_ERR;
        end
        else if (!valid_target) begin
            csr_status = DECERR;
        end
        else if (bank_err && (bank_request || (rx_state_q == RX_WAIT_ACK))) begin
            // У CH_CMD адрес существует; ошибка банка означает отказ команды.
            csr_status = ((bank != '0) && (s_cpuif_addr == 8'h00) && s_cpuif_req_is_wr) ? HW_ERR : DECERR;
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rx_state_q   <= RX_HEADER;
            csr_opcode_q <= READ_REQ;
            csr_id_q     <= '0;
            csr_be_q     <= '0;
            bad_header_q <= 1'b0;
            addr_valid_q <= 1'b0;
            bank_q       <= '0;
            addr_q       <= '0;
        end
        else begin
            case (rx_state_q)
                RX_HEADER: begin
                    if (rx_transfer) begin
                        if (rx_is_csr) begin
                            csr_opcode_q <= rx_opcode;
                            csr_id_q     <= iolink_rx_data[27:20];
                            csr_be_q     <= iolink_rx_data[11:8];
                            bad_header_q <= (iolink_rx_data[15:12] != '0) || (iolink_rx_data[7:0] != '0) ||
                                            ((rx_opcode == READ_REQ) ?
                                             ((rx_size != 4'd0) || (iolink_rx_data[11:8] != 4'hF)) :
                                             (rx_size != 4'd1));
                            rx_state_q <= RX_ADDRESS;
                        end
                        else if (rx_opcode == READ_RESP) begin
                            rx_state_q <= RX_SKIP_DATA;
                        end
                        else if (rx_opcode != WRITE_RESP) begin
                            rx_state_q <= RX_LOCKED;
                        end
                    end
                end
                RX_ADDRESS, RX_DATA: begin
                    if (rx_transfer) begin
                        if (rx_state_q == RX_ADDRESS) begin
                            bank_q       <= addr_bank;
                            addr_q       <= local_addr;
                            addr_valid_q <= addr_valid;
                        end
                        if (!last_request_word) begin
                            rx_state_q <= RX_DATA;
                        end
                        else if (csr_done) begin
                            rx_state_q <= (csr_opcode_q == POSTED_WRITE) ? RX_HEADER : RX_WAIT_RESP;
                        end
                        else begin
                            rx_state_q <= RX_WAIT_ACK;
                        end
                    end
                end
                RX_WAIT_ACK: begin
                    if (csr_done) rx_state_q <= (csr_opcode_q == POSTED_WRITE) ? RX_HEADER : RX_WAIT_RESP;
                end
                RX_WAIT_RESP: begin
                    if (tx_csr_done) rx_state_q <= RX_HEADER;
                end
                RX_SKIP_DATA: begin
                    if (rx_transfer) rx_state_q <= RX_HEADER;
                end
                RX_LOCKED: begin
                end
                default: rx_state_q <= RX_LOCKED;
            endcase
        end
    end

    // До конца ответа RX_WAIT_RESP блокирует новый запрос. Одного снимка
    // достаточно и для ожидания занятого выхода, и для передачи двух слов.
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            csr_header_q <= '0;
            csr_data_q   <= '0;
        end
        else if (csr_done && (csr_opcode_q != POSTED_WRITE)) begin
            csr_header_q <= {s_cpuif_req_is_wr ? WRITE_RESP : READ_RESP, csr_id_q,
                             s_cpuif_req_is_wr ? 4'd0 : 4'd1, csr_status,
                             s_cpuif_req_is_wr ? 4'd0 : 4'hF, 8'd0};
            csr_data_q <= (!s_cpuif_req_is_wr && (csr_status == OKAY)) ? s_cpuif_rd_data[bank] : 32'd0;
        end
    end

    // Обоим классам доступен первый свободный такт. При паузе на заголовке
    // выбор фиксируется до конца пакета, даже если изменился приоритет заявок.
    assign csr_pending   = (rx_state_q == RX_WAIT_RESP);
    assign msi_req_ready = rst_n && (tx_state_q == TX_IDLE) && (!csr_pending || prefer_msi_q);
    assign start_msi     = msi_req_valid && msi_req_ready;

    always_comb begin
        tx_word = tx_state_q;
        if (tx_state_q == TX_IDLE) begin
            if (start_msi)        tx_word = TX_MSI_HEADER;
            else if (csr_pending) tx_word = TX_CSR_HEADER;
        end
        case (tx_word)
            TX_CSR_HEADER: iolink_tx_data = csr_header_q;
            TX_CSR_DATA:   iolink_tx_data = csr_data_q;
            TX_MSI_HEADER: iolink_tx_data = MSI_HEADER;
            TX_MSI_ADDR:   iolink_tx_data = msi_addr_q;
            TX_MSI_DATA:   iolink_tx_data = msi_data_q;
            default:       iolink_tx_data = 32'd0;
        endcase
    end

    assign iolink_tx_val = rst_n && (tx_word != TX_IDLE);
    assign tx_transfer   = iolink_tx_val && iolink_tx_rdy;
    assign tx_csr_done   = tx_transfer && ((tx_word == TX_CSR_DATA) ||
                           ((tx_word == TX_CSR_HEADER) && (csr_header_q[31:28] == WRITE_RESP)));
    assign msi_sent      = tx_transfer && (tx_word == TX_MSI_DATA);

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            tx_state_q   <= TX_IDLE;
            prefer_msi_q <= 1'b0;
            msi_addr_q   <= '0;
            msi_data_q   <= '0;
        end
        else begin
            if (start_msi) begin
                msi_addr_q <= msi_req_addr;
                msi_data_q <= msi_req_data;
            end
            if (tx_csr_done || msi_sent) begin
                tx_state_q   <= TX_IDLE;
                prefer_msi_q <= tx_csr_done;
            end
            else if (tx_transfer) begin
                case (tx_word)
                    TX_CSR_HEADER: tx_state_q <= TX_CSR_DATA;
                    TX_MSI_HEADER: tx_state_q <= TX_MSI_ADDR;
                    TX_MSI_ADDR:   tx_state_q <= TX_MSI_DATA;
                    default:       tx_state_q <= TX_IDLE;
                endcase
            end
            else begin
                tx_state_q <= tx_word;
            end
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

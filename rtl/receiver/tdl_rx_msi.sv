`ifndef TDL_RX_MSI
`define TDL_RX_MSI
// Формирует дескрипторы MSI из канальных флагов CSR.
module tdl_rx_msi #(
    parameter int NUM_CHANNELS = 4
) (
    input  logic                         clk,
    input  logic                         rst_n,

    input  logic                         msi_en,
    input  logic                         any_channel_irq_en,
    input  logic [NUM_CHANNELS-1:0]      key_oor_en,
    input  logic [NUM_CHANNELS-1:0]      fifo_ovf_en,
    input  logic [NUM_CHANNELS-1:0]      key_oor_stat,
    input  logic [NUM_CHANNELS-1:0]      fifo_ovf_stat,
    input  logic [31:0]                  msi_target_addr,
    input  wire  [NUM_CHANNELS-1:0][31:0] channel_msi_vector,

    output logic                         msi_req_valid,
    input  logic                         msi_req_ready,
    output logic [7:0]                   msi_req_id,
    output logic [31:0]                  msi_req_addr,
    output logic [31:0]                  msi_req_data,
    input  logic                         msi_sent,
    input  logic                         msi_resp_valid,
    input  logic [7:0]                   msi_resp_id,
    input  logic [3:0]                   msi_resp_status
);

    localparam int INDEX_WIDTH = (NUM_CHANNELS > 1) ? $clog2(NUM_CHANNELS) : 1;
    typedef logic [INDEX_WIDTH-1:0] channel_index_t;
    localparam channel_index_t LAST_CHANNEL = channel_index_t'(NUM_CHANNELS - 1);

    typedef enum logic [1:0] {MSI_IDLE, MSI_OFFER, MSI_SEND, MSI_WAIT_RESP} msi_state_t;

    msi_state_t     state_q;
    channel_index_t priority_q;
    channel_index_t selected;

    logic                    globally_enabled;
    logic [NUM_CHANNELS-1:0] key_seen_q;
    logic [NUM_CHANNELS-1:0] fifo_seen_q;
    logic [NUM_CHANNELS-1:0] new_key;
    logic [NUM_CHANNELS-1:0] new_fifo;
    logic [NUM_CHANNELS-1:0] pending_key_q;
    logic [NUM_CHANNELS-1:0] pending_fifo_q;
    logic [NUM_CHANNELS-1:0] eligible;
    logic [NUM_CHANNELS-1:0] launch;
    logic                    response_done;

    function automatic channel_index_t next_channel(input channel_index_t index);
        return (index == LAST_CHANNEL) ? '0 : index + 1'b1;
    endfunction

    assign globally_enabled = msi_en && any_channel_irq_en;
    assign new_key  = globally_enabled ? key_oor_stat & key_oor_en & ~key_seen_q : '0;
    assign new_fifo = globally_enabled ? fifo_ovf_stat & fifo_ovf_en & ~fifo_seen_q : '0;
    assign eligible = (pending_key_q & key_oor_en) | (pending_fifo_q & fifo_ovf_en);

    always_comb begin : select_pending_channel
        channel_index_t index;

        selected = '0;
        launch   = '0;
        index    = priority_q;
        if ((state_q == MSI_IDLE) && globally_enabled) begin
            for (int offset = 0; offset < NUM_CHANNELS; offset++) begin
                if (eligible[index]) begin
                    selected      = index;
                    launch[index] = 1'b1;
                    break;
                end
                index = next_channel(index);
            end
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            key_seen_q     <= '0;
            fifo_seen_q    <= '0;
            pending_key_q  <= '0;
            pending_fifo_q <= '0;
        end
        else begin
            // Повторное разрешение удерживаемого флага не создаёт второе уведомление.
            key_seen_q  <= (key_seen_q & key_oor_stat) | new_key;
            fifo_seen_q <= (fifo_seen_q & fifo_ovf_stat) | new_fifo;

            // При запуске забираем разрешённые причины выбранного канала. Новая причина
            // на этом же фронте остаётся в ожидании следующей передачи.
            pending_key_q  <= (pending_key_q & ~(launch & key_oor_en)) | new_key;
            pending_fifo_q <= (pending_fifo_q & ~(launch & fifo_ovf_en)) | new_fifo;
        end
    end

    assign msi_req_valid = rst_n && (state_q == MSI_OFFER);
    assign response_done = msi_resp_valid && (msi_resp_id == msi_req_id) &&
                           ((state_q == MSI_WAIT_RESP) || ((state_q == MSI_SEND) && msi_sent));

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state_q      <= MSI_IDLE;
            priority_q   <= '0;
            msi_req_id   <= '0;
            msi_req_addr <= '0;
            msi_req_data <= '0;
        end
        else if (response_done) begin
            // Любой статус со своим тегом завершает попытку. Флаг CSR остаётся у ПО.
            state_q    <= MSI_IDLE;
            msi_req_id <= msi_req_id + 8'd1;
        end
        else begin
            case (state_q)
                MSI_IDLE: begin
                    if (|launch) begin
                        priority_q   <= next_channel(selected);
                        msi_req_addr <= msi_target_addr;
                        msi_req_data <= channel_msi_vector[selected];
                        state_q      <= MSI_OFFER;
                    end
                end
                MSI_OFFER: begin
                    if (msi_req_ready) state_q <= MSI_SEND;
                end
                MSI_SEND: begin
                    if (msi_sent) state_q <= MSI_WAIT_RESP;
                end
                MSI_WAIT_RESP: begin
                end
                default: state_q <= MSI_IDLE;
            endcase
        end
    end

`ifndef SYNTHESIS
    initial begin
        assert ((NUM_CHANNELS >= 1) && (NUM_CHANNELS <= 4))
            else $error("tdl_rx_msi requires 1 <= NUM_CHANNELS <= 4");
    end

    always @(posedge clk) begin
        if (rst_n && response_done && (msi_resp_status != 4'd0)) begin
            $warning("tdl_rx_msi WRITE_RESP id=0x%02h status=0x%01h", msi_resp_id, msi_resp_status);
        end
    end
`endif

endmodule
`endif

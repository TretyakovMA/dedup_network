`ifndef TDL_RX_MSI
`define TDL_RX_MSI
// Формирует один запрос MSI на все ожидающие причины выбранного канала.
module tdl_rx_msi #(
    parameter int NUM_CHANNELS = 4
) (
    input  logic                          clk,
    input  logic                          rst_n,

    input  logic                          msi_en,
    input  wire  [NUM_CHANNELS-1:0][3:0]  ch_int_enable,
    input  wire  [NUM_CHANNELS-1:0][3:0]  ch_int_status,
    input  logic [31:0]                   msi_target_addr,
    input  wire  [NUM_CHANNELS-1:0][31:0] channel_msi_vector,

    output logic                          msi_req_valid,
    input  logic                          msi_req_ready,
    output logic [31:0]                   msi_req_addr,
    output logic [31:0]                   msi_req_data,
    input  logic                          msi_sent
);

    localparam int INDEX_WIDTH = (NUM_CHANNELS > 1) ? $clog2(NUM_CHANNELS) : 1;
    typedef logic [INDEX_WIDTH-1:0] channel_index_t;
    localparam channel_index_t LAST_CHANNEL = channel_index_t'(NUM_CHANNELS - 1);

    typedef logic [NUM_CHANNELS-1:0][3:0] causes_t;
    causes_t causes, prev_q, pending_q, waiting;
    channel_index_t rr_ptr_q, selected;
    logic busy_q, msi_start;

    function automatic channel_index_t next_channel(input channel_index_t index);
        return (index == LAST_CHANNEL) ? '0 : index + 1'b1;
    endfunction

    // Учитываем фронт каждой разрешённой причины, в том числе при снятии маски.
    // До старта W1C или отключение источника отменяет ожидание по этому биту.
    assign causes  = msi_en ? (ch_int_status & ch_int_enable) : '0;
    assign waiting = (pending_q | (causes & ~prev_q)) & causes;

    always_comb begin : select_pending_channel
        channel_index_t index;

        selected      = '0;
        msi_req_valid = 1'b0;
        index         = rr_ptr_q;
        if (rst_n && !busy_q) begin
            for (int offset = 0; offset < NUM_CHANNELS; offset++) begin
                if (|waiting[index]) begin
                    selected      = index;
                    msi_req_valid = 1'b1;
                    break;
                end
                index = next_channel(index);
            end
        end
    end

    // До первого выставления заголовка iolink видит актуальные поля CSR.
    assign msi_req_addr = msi_target_addr;
    assign msi_req_data = channel_msi_vector[selected];
    assign msi_start    = msi_req_valid && msi_req_ready;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            prev_q    <= '0;
            pending_q <= '0;
            rr_ptr_q  <= '0;
            busy_q    <= 1'b0;
        end
        else begin
            prev_q <= causes;
            for (int i = 0; i < NUM_CHANNELS; i++) begin
                pending_q[i] <= (msi_start && (selected == channel_index_t'(i))) ? '0 : waiting[i];
            end
            if (msi_start) begin
                rr_ptr_q <= next_channel(selected);
                busy_q   <= 1'b1;
            end
            else if (msi_sent) begin
                busy_q <= 1'b0;
            end
        end
    end

`ifndef SYNTHESIS
    initial begin
        assert ((NUM_CHANNELS >= 1) && (NUM_CHANNELS <= 4))
            else $error("tdl_rx_msi requires 1 <= NUM_CHANNELS <= 4");
    end
`endif

endmodule
`endif

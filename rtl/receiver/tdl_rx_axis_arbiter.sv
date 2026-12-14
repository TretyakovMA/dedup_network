`ifndef TDL_RX_AXIS_ARBITER
`define TDL_RX_AXIS_ARBITER
// Циклически извлекает измерения из канальных FIFO в выходной регистр AXI.
module tdl_rx_axis_arbiter #(
    parameter int NUM_CHANNELS    = 4,
    parameter int SAMPLE_WIDTH    = 13,
    parameter int AXIS_DATA_WIDTH = 32
) (
    input  logic                                     clk,
    input  logic                                     rst_n,

    input  logic [NUM_CHANNELS-1:0]                  fifo_valid,
    input  wire  [NUM_CHANNELS-1:0][SAMPLE_WIDTH-1:0] fifo_data,
    input  wire  [NUM_CHANNELS-1:0][7:0]             channel_tid,
    output logic [NUM_CHANNELS-1:0]                  fifo_pop,

    output logic [AXIS_DATA_WIDTH-1:0]               m_axis_out_tdata,
    output logic [7:0]                               m_axis_out_tid,
    output logic                                     m_axis_out_tvalid,
    input  logic                                     m_axis_out_tready,
    output logic                                     m_axis_out_tlast
);

    localparam int INDEX_WIDTH = (NUM_CHANNELS > 1) ? $clog2(NUM_CHANNELS) : 1;
    typedef logic [INDEX_WIDTH-1:0] channel_index_t;
    localparam channel_index_t LAST_CHANNEL = channel_index_t'(NUM_CHANNELS - 1);

    channel_index_t rr_ptr_q;
    channel_index_t out_ch_q;
    channel_index_t search_start;
    channel_index_t candidate;
    logic           candidate_valid;
    logic           transfer;
    logic           can_load;

    function automatic channel_index_t next_channel(input channel_index_t index);
        return (index == LAST_CHANNEL) ? '0 : index + 1'b1;
    endfunction

    assign m_axis_out_tlast = 1'b0;
    assign transfer         = rst_n && m_axis_out_tvalid && m_axis_out_tready;
    assign can_load         = rst_n && (!m_axis_out_tvalid || transfer);
    assign search_start     = transfer ? next_channel(out_ch_q) : rr_ptr_q;

    always_comb begin : choose_channel
        channel_index_t index;

        index           = search_start;
        candidate       = '0;
        candidate_valid = 1'b0;
        fifo_pop        = '0;
        if (can_load) begin
            for (int offset = 0; offset < NUM_CHANNELS; offset++) begin
                if (!candidate_valid && fifo_valid[index]) begin
                    candidate       = index;
                    candidate_valid = 1'b1;
                    fifo_pop[index] = 1'b1;
                end
                index = next_channel(index);
            end
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rr_ptr_q          <= '0;
            out_ch_q          <= '0;
            m_axis_out_tvalid <= 1'b0;
            m_axis_out_tdata  <= '0;
            m_axis_out_tid    <= '0;
        end
        else begin
            if (transfer) begin
                rr_ptr_q <= next_channel(out_ch_q);
            end
            if (can_load) begin
                m_axis_out_tvalid <= candidate_valid;
                if (candidate_valid) begin
                    out_ch_q         <= candidate;
                    m_axis_out_tdata <= AXIS_DATA_WIDTH'(fifo_data[candidate]);
                    m_axis_out_tid   <= channel_tid[candidate];
                end
            end
        end
    end

`ifndef SYNTHESIS
    initial begin
        assert ((NUM_CHANNELS >= 1) && (NUM_CHANNELS <= 4))
            else $error("tdl_rx_axis_arbiter requires 1 <= NUM_CHANNELS <= 4");
        assert (SAMPLE_WIDTH == 13 && AXIS_DATA_WIDTH == 32)
            else $error("tdl_rx_axis_arbiter requires SAMPLE_WIDTH=13 and AXIS_DATA_WIDTH=32");
    end
`endif

endmodule
`endif

`ifndef TDL_TX_PKG
`define TDL_TX_PKG
// Общие константы формата TX, типы кадров и политик, снимок конфигурации.
package tdl_tx_pkg;
    // Ширина ключа в дескрипторе и кадре не зависит от размера словаря.
    localparam int SAMPLE_WIDTH = 13;
    localparam int KEY_WIDTH    = 8;

    // Полная длина кадра в битах с учётом CRC.
    localparam int FRAME_SHORT_W = 16; // KEY
    localparam int FRAME_LONG_W  = 32; // RAW, SYNC, REFRESH_SYNC

    // В длинных кадрах код занимает [31:29]. В KEY передаются только [2:1],
    // за ними сразу следует старший бит ключа.
    typedef enum logic [2:0] {
        FRAME_REFRESH_SYNC = 3'b000,
        FRAME_SYNC         = 3'b001,
        FRAME_RAW          = 3'b010,
        FRAME_KEY          = 3'b110
    } frame_t;

    // Коды алгоритмов совпадают с MODE_REG.ALGO_SEL.
    typedef enum logic [1:0] {
        POLICY_TINYLFU = 2'b00,
        POLICY_SLRU    = 2'b01,
        POLICY_CLOCK   = 2'b10,
        POLICY_LFU     = 2'b11
    } policy_algo_t;

    // Packed layout shared by the CSR bridge, controller snapshot and policy.
    typedef struct packed {
        logic [15:0] aging_period;
        logic [7:0]  n_prob;
        logic [2:0]  reserved;
        logic        bf_en;
        logic        aging_disable;
        logic        cu_disable;
        policy_algo_t algo_sel;
    } policy_cfg_t;
endpackage
`endif

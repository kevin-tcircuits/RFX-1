// SPDX-License-Identifier: Apache-2.0
// RFX-1 Global Package Defines
// All opcodes, tile type encodings, grid parameters, register map offsets,
// and config bitfield widths.

`ifndef RFX_PKG_V
`define RFX_PKG_V

// ============================================================
// Grid Parameters
// ============================================================
`define RFX_NUM_COLS        8
`define RFX_NUM_ROWS        5
`define RFX_NUM_TILES       40    // 8 x 5
`define RFX_BUS_SEGS        2     // H-bus/V-bus segments (was 4, reduced for area)

// ============================================================
// Tile Type Encodings
// ============================================================
`define RFX_TILE_COMPUTE    3'd0
`define RFX_TILE_MULTIPLY   3'd1
`define RFX_TILE_SELECT     3'd2
`define RFX_TILE_STATE      3'd3
`define RFX_TILE_ITER       3'd4

// Column-to-tile-type mapping (8 columns)
// Col 0,2,4,6 -> COMPUTE  (4 cols x 5 = 20 tiles)
// Col 1       -> SELECT   (1 col  x 5 =  5 tiles)
// Col 3       -> MULTIPLY (1 col  x 5 =  5 tiles)
// Col 5       -> STATE    (1 col  x 5 =  5 tiles)
// Col 7       -> ITER     (1 col  x 5 =  5 tiles)

// ============================================================
// COMPUTE Tile Opcodes (4-bit, 16 opcodes)
// ============================================================
`define RFX_OP_ADD      4'd0
`define RFX_OP_SUB      4'd1
`define RFX_OP_CMP      4'd2
`define RFX_OP_AND      4'd3
`define RFX_OP_OR       4'd4
`define RFX_OP_XOR      4'd5
`define RFX_OP_SHL      4'd6
`define RFX_OP_SHR      4'd7
`define RFX_OP_SAR      4'd8
`define RFX_OP_NEG      4'd9
`define RFX_OP_ABS      4'd10
`define RFX_OP_MIN      4'd11
`define RFX_OP_MAX      4'd12
`define RFX_OP_PASS_A   4'd13
`define RFX_OP_PASS_B   4'd14
`define RFX_OP_NOP      4'd15

// ============================================================
// CMP Sub-modes (3-bit)
// ============================================================
`define RFX_CMP_EQ      3'd0   // a == b
`define RFX_CMP_NE      3'd1   // a != b
`define RFX_CMP_LT      3'd2   // a < b  (signed)
`define RFX_CMP_LE      3'd3   // a <= b (signed)
`define RFX_CMP_GT      3'd4   // a > b  (signed)
`define RFX_CMP_GE      3'd5   // a >= b (signed)

// ============================================================
// COMPUTE Flags Bit Positions
// ============================================================
`define RFX_FLAG_CARRY      0
`define RFX_FLAG_ZERO       1
`define RFX_FLAG_NEGATIVE   2
`define RFX_FLAG_OVERFLOW   3

// ============================================================
// SELECT Tile Modes (2-bit)
// ============================================================
`define RFX_SEL_MUX2    2'd0
`define RFX_SEL_MUX4    2'd1
`define RFX_SEL_WIDE    2'd2

// ============================================================
// STATE Tile Modes (2-bit)
// ============================================================
`define RFX_STATE_VARIABLE  2'd0
`define RFX_STATE_COUNTER   2'd1
`define RFX_STATE_HOLD      2'd2

// STATE register bank
`define RFX_STATE_NUM_REGS  4

// ============================================================
// MULTIPLY Tile Modes (2-bit)
// ============================================================
`define RFX_MUL_MUL     2'd0   // a[15:0] * b[15:0]
`define RFX_MUL_SCALE   2'd1   // a[15:0] * cfg_const[15:0]
`define RFX_MUL_MAC     2'd2   // accumulate: acc + a[15:0]*b[15:0]

// ============================================================
// ITER Tile Modes (3-bit)
// ============================================================
`define RFX_ITER_DIV        3'd0   // 16-cycle radix-4 division
`define RFX_ITER_DIV_CONST  3'd1   // divide by constant
`define RFX_ITER_DIV_SHIFT  3'd2   // 1-cycle barrel shift (power-of-2 divide)
`define RFX_ITER_RECIP      3'd3   // 1-cycle (a*const)>>16
`define RFX_ITER_MOD        3'd4   // modulo operation

// ITER FSM states
`define RFX_ITER_IDLE       2'd0
`define RFX_ITER_DIVIDING   2'd1
`define RFX_ITER_DONE       2'd2

// Division cycle count (radix-4: 16 iterations for 32-bit)
`define RFX_DIV_CYCLES      5'd15

// ============================================================
// Routing Mux Select Encodings (3-bit, 8 sources)
// ============================================================
`define RFX_MUX_NORTH   3'd0
`define RFX_MUX_SOUTH   3'd1
`define RFX_MUX_EAST    3'd2
`define RFX_MUX_WEST    3'd3
`define RFX_MUX_HBUS    3'd4
`define RFX_MUX_VBUS    3'd5
`define RFX_MUX_LOCAL   3'd6
`define RFX_MUX_ZERO    3'd7

// Routing config bitfield positions
`define RFX_RCFG_MUX_A_SEL     2:0
`define RFX_RCFG_MUX_B_SEL     5:3
`define RFX_RCFG_MUX_C_SEL     8:6
`define RFX_RCFG_HBUS_DRV      9
`define RFX_RCFG_VBUS_DRV      10
`define RFX_RCFG_BYPASS_EN     11
`define RFX_RCFG_OUT_DIR_EN    15:12
`define RFX_RCFG_HBUS_SEG      17:16
`define RFX_RCFG_VBUS_SEG      19:18
`define RFX_RCFG_MUX_REG_EN    22:20

// Direction enable bit positions within OUT_DIR_EN
`define RFX_DIR_NORTH   0
`define RFX_DIR_SOUTH   1
`define RFX_DIR_EAST    2
`define RFX_DIR_WEST    3

// ============================================================
// Bus Parameters
// ============================================================
`define RFX_HBUS_SEGMENTS   4
`define RFX_VBUS_SEGMENTS   4
`define RFX_DATA_WIDTH      32

// ============================================================
// Wishbone Register Map Offsets (byte addresses)
// ============================================================
`define RFX_REG_CTRL        12'h000
`define RFX_REG_STATUS      12'h004
`define RFX_REG_IRQ_EN      12'h008
`define RFX_REG_IRQ_FLAGS   12'h00C
`define RFX_REG_CTX_SEL     12'h010
`define RFX_REG_RATE_DIV0   12'h014
`define RFX_REG_RATE_DIV1   12'h018
`define RFX_REG_RATE_DIV2   12'h01C
`define RFX_REG_RATE_DIV3   12'h020

// Peripheral config range
`define RFX_REG_PERIPH_BASE 12'h040
`define RFX_REG_PERIPH_END  12'h05F

// Fabric I/O range
`define RFX_REG_FIO_BASE    12'h080
`define RFX_REG_FIO_END     12'h0BF

// Context SRAM range (4 slots x 256 words = 1024 words)
`define RFX_REG_CTX_BASE    12'h100
`define RFX_REG_CTX_END     12'h4FF

// CTRL register bits
`define RFX_CTRL_ENABLE     0
`define RFX_CTRL_CTX_LOAD   1
`define RFX_CTRL_CTX_SWITCH 2
`define RFX_CTRL_SOFT_RST   3

// STATUS register bits
`define RFX_STAT_RUNNING    0
`define RFX_STAT_CTX_BUSY   1
`define RFX_STAT_CTX_ID     3:2

// IRQ source bits
`define RFX_IRQ_EXEC_DONE   0
`define RFX_IRQ_FAULT       1
`define RFX_IRQ_CAN_RX      2
`define RFX_IRQ_WATCHDOG     3

// ============================================================
// Context SRAM Parameters
// ============================================================
`define RFX_CTX_SLOTS       4
`define RFX_CTX_WORDS_PER_SLOT  256
`define RFX_CTX_TOTAL_WORDS 1024  // 4 * 256
`define RFX_CTX_ADDR_WIDTH  10    // ceil(log2(1024))

// ============================================================
// Config Controller Parameters
// ============================================================
`define RFX_CFG_DATA_WIDTH  76
`define RFX_CFG_ADDR_WIDTH  6     // 40 tiles < 64
`define RFX_TILE_ADDR_WIDTH 6

// Config switch FSM states
`define RFX_CFG_IDLE        3'd0
`define RFX_CFG_SAVE_STATE  3'd1
`define RFX_CFG_LOAD_CFG    3'd2
`define RFX_CFG_RESTORE_STATE 3'd3
`define RFX_CFG_DONE        3'd4

// Save/restore: 5 STATE tiles x 4 regs = 20 cycles
`define RFX_STATE_SAVE_CYCLES   8'd20
`define RFX_STATE_RESTORE_CYCLES 8'd20
// Config load: 40 tiles
`define RFX_CFG_LOAD_CYCLES     8'd40

// ============================================================
// Clock Control
// ============================================================
`define RFX_RATE_DIV_WIDTH  16

// ============================================================
// Pin Mux Parameters
// ============================================================
`define RFX_NUM_GPIO        38
`define RFX_PIN_FUNC_WIDTH  4     // 4-bit function select per pin

// Pin function encodings
`define RFX_PIN_GPIO        4'd0
`define RFX_PIN_FOC_PWM     4'd1
`define RFX_PIN_QEI         4'd2
`define RFX_PIN_PWM         4'd3
`define RFX_PIN_CAN         4'd4
`define RFX_PIN_SPI         4'd5
`define RFX_PIN_I2C         4'd6
`define RFX_PIN_FABRIC_IO   4'd7

// ============================================================
// FOC PWM Parameters
// ============================================================
`define RFX_FOC_DEAD_TIME_WIDTH 10
`define RFX_FOC_PERIOD_WIDTH    16
`define RFX_FOC_DUTY_WIDTH      16
`define RFX_FOC_NUM_PHASES      3

// ============================================================
// QEI Parameters
// ============================================================
`define RFX_QEI_POS_WIDTH   32
`define RFX_QEI_VEL_WIDTH   32

// ============================================================
// CAN Parameters
// ============================================================
`define RFX_CAN_FIFO_DEPTH  8
`define RFX_CAN_ID_WIDTH    29    // Extended frame
`define RFX_CAN_DATA_WIDTH  64    // 8 bytes

// ============================================================
// SPI Parameters
// ============================================================
`define RFX_SPI_DATA_WIDTH  16

// ============================================================
// I2C Parameters
// ============================================================
`define RFX_I2C_ADDR_WIDTH  7

// ============================================================
// Shared LUT Parameters
// ============================================================
`define RFX_LUT_DEPTH       64
`define RFX_LUT_DATA_WIDTH  16
`define RFX_LUT_ADDR_WIDTH  6

// LUT modes
`define RFX_LUT_RAW         1'd0
`define RFX_LUT_TRIG        1'd1

// ============================================================
// Peripheral Instance Counts
// ============================================================
`define RFX_NUM_FOC_PWM     1
`define RFX_NUM_QEI         1
`define RFX_NUM_PWM_SINGLE  3
`define RFX_NUM_CAN         1
`define RFX_NUM_SPI         1
`define RFX_NUM_I2C         0
`define RFX_NUM_LUT         1

`endif // RFX_PKG_V

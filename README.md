# RFX-1: Configurable Hard-IP Fabric for Real-Time Control

[![License](https://img.shields.io/badge/License-Apache%202.0-blue.svg)](https://opensource.org/licenses/Apache-2.0)

RFX-1 is a domain-specific configurable hard-IP fabric designed for real-time motor control and signal processing applications. Built on the SKY130 130nm process for the Efabless Caravel chipIgnite shuttle.

## Chip Layout

<p align="center">
<img src="chip_layout_v4.png" width="70%" alt="RFX-1 Chip Layout">
</p>
<p align="center">
<em>Composite GDS layout showing all 8 column macros and 2 SRAM banks placed on the 2920&times;3520 &mu;m die</em>
</p>

## Architecture

The fabric consists of a **40-tile heterogeneous grid (8 columns x 5 rows)** with 5 specialized tile types:

| Column | Type | Count | Function |
|--------|------|-------|----------|
| 0, 2, 4, 6 | **COMPUTE** | 20 | ALU operations (add, sub, shift, logic, compare) |
| 1 | **SELECT** | 5 | Conditional data routing (mux, min, max, abs) |
| 3 | **MULTIPLY** | 5 | 16x16 hardware multiplication with accumulate |
| 5 | **STATE** | 5 | Registers, counters, integrators for control loops |
| 7 | **ITER** | 5 | Iterative division, reciprocal, square root |

### Key Features

- **4 context slots** with hardware save/restore for fast task switching
- **Nearest-neighbor + horizontal bus routing** between tiles
- **Wishbone B4 bus interface** for configuration and data access
- **Peripheral suite**: FOC PWM, QEI encoder, 3x single PWM, CAN, SPI, shared LUT
- **40 MHz target clock** (25ns period) at 130nm

## Chip Floorplan

<p align="center">
<img src="macro_layout_v4.png" width="60%" alt="RFX-1 Floorplan">
</p>
<p align="center">
<em>Macro-level floorplan showing tile grid, SRAM banks, and peripheral block</em>
</p>

## Column Macro Layouts

The fabric uses hierarchical hardening with each column type built as an independent macro:

<p align="center">
<img src="docs/rfx_col_compute_layout.png" width="15%" alt="COMPUTE Column">
<img src="docs/rfx_col_select_layout.png" width="15%" alt="SELECT Column">
<img src="docs/rfx_col_multiply_layout.png" width="15%" alt="MULTIPLY Column">
<img src="docs/rfx_col_state_layout.png" width="15%" alt="STATE Column">
<img src="docs/rfx_col_iter_layout.png" width="15%" alt="ITER Column">
</p>
<p align="center">
<em>Left to right: COMPUTE (x4), SELECT, MULTIPLY, STATE, ITER &mdash; each 350&times;1600 &mu;m</em>
</p>

## Physical Design Summary

| Macro | Die Area (&mu;m) | Cells | DRC | Timing |
|-------|-----------|-------|-----|--------|
| rfx_col_compute | 350 x 1600 | ~14.5K | Clean | Met |
| rfx_col_select | 350 x 1600 | ~13K | Clean | Met |
| rfx_col_multiply | 350 x 1600 | ~25K | Clean | Met |
| rfx_col_state | 350 x 1600 | ~13K | Clean | Met |
| rfx_col_iter | 400 x 1600 | ~22K | Clean | -0.15ns (marginal) |

- **Process**: SKY130 (sky130_fd_sc_hd standard cell library)
- **SRAM**: 2x sky130_sram_2kbyte_1rw1r_32x512_8 (4KB total context storage)
- **Top-level die**: 2920 x 3520 &mu;m (Caravel user project wrapper)

## Project Structure

```
verilog/rtl/           # RTL source files
  tiles/               # Tile implementations (compute, select, multiply, state, iter)
  grid/                # Column wrappers, grid, tile wrapper, buses
  routing/             # Routing blocks and muxes
  config/              # Configuration controller, context SRAM interface
  periph/              # Peripherals (PWM, QEI, CAN, SPI, etc.)
openlane/              # OpenLane hardening configs
  rfx_col_compute/     # COMPUTE column macro
  rfx_col_select/      # SELECT column macro
  rfx_col_multiply/    # MULTIPLY column macro
  rfx_col_state/       # STATE column macro
  rfx_col_iter/        # ITER column macro
  user_proj_example/   # Top-level integration
gds/                   # GDSII layout files
lef/                   # LEF abstract views
lib/                   # Liberty timing models
```

## Building

Requires [OpenLane](https://github.com/The-OpenROAD-Project/OpenLane) with SKY130 PDK.

```bash
# Harden individual column macros
make rfx_col_compute
make rfx_col_select
make rfx_col_multiply
make rfx_col_state
make rfx_col_iter

# Harden top-level design (after all columns complete)
make user_proj_example
```

## License

Apache License 2.0

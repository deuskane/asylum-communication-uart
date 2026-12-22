<!-- README model: https://github.com/deuskane/asylum-project/blob/main/doc/readme-model.md -->
[![Version](https://img.shields.io/github/v/tag/deuskane/asylum-communication-uart?filter=asylum-communication-uart-*&label=version&color=blue)](https://github.com/deuskane/asylum-communication-uart/tags)
[![License](https://img.shields.io/github/license/deuskane/asylum-communication-uart)](LICENSE)

[![CI](https://github.com/deuskane/asylum-communication-uart/actions/workflows/ci.yml/badge.svg)](https://github.com/deuskane/asylum-communication-uart/actions/workflows/ci.yml)
[![lint](https://img.shields.io/endpoint?url=https%3A%2F%2Fraw.githubusercontent.com%2Fdeuskane%2Fasylum-communication-uart%2Fbadges%2Flint.json)](https://github.com/deuskane/asylum-communication-uart/actions/workflows/ci.yml)
[![sim](https://img.shields.io/endpoint?url=https%3A%2F%2Fraw.githubusercontent.com%2Fdeuskane%2Fasylum-communication-uart%2Fbadges%2Fsim.json)](https://github.com/deuskane/asylum-communication-uart/actions/workflows/ci.yml)
[![syn](https://img.shields.io/endpoint?url=https%3A%2F%2Fraw.githubusercontent.com%2Fdeuskane%2Fasylum-communication-uart%2Fbadges%2Fsyn.json)](https://github.com/deuskane/asylum-communication-uart/actions/workflows/ci.yml)

# UART

**A small, readable UART in VHDL: TX and RX FIFOs, even / odd parity, CTS# / RTS# flow control, RX error detection and 8 interrupt sources.**

Part of the [Asylum project](https://github.com/deuskane/asylum-project), a collection of small IP cores, written to be read and learned from.

## Table of Contents

1. [Overview](#overview)
2. [Features](#features)
3. [Block Diagram](#block-diagram)
4. [Getting Started](#getting-started)
5. [Hardware Interfaces](#hardware-interfaces)
6. [Configuration](#configuration)
7. [Resources](#resources)
8. [Theory of Operation](#theory-of-operation)
9. [Registers](#registers)
10. [Programmer's Guide](#programmers-guide)
11. [Design Verification](#design-verification)
12. [Dependencies and Related IPs](#dependencies-and-related-ips)
13. [License](#license)

## Overview

This IP is a serial port with 8-bit frames. Software writes bytes to the `data` register: they go through a TX FIFO to the transmitter. Received bytes go into an RX FIFO, and software reads them from the same `data` register. The FIFO state and the receive errors are 8 interrupt sources, which software can also poll.

The transmitter and the receiver, without registers, form `uart_core`. A design can use it alone, with a valid/ready interface.

## Features

- Frame: start bit, 8 data bits LSB first, optional even or odd parity, 1 stop bit
- Baud rate set by generics, or by software with a 16-bit divider; at least 8 clock cycles per bit
- TX and RX FIFOs of configurable depth
- Hardware flow control: CTS# and RTS#
- RX errors: parity, framing, break, overrun; glitches rejected
- Choice of what to do with a byte that has a parity error: keep, drop, or halt RX
- Serial loopback and echo mode, for self-test
- TX or RX removable at elaboration
- Seven 8-bit registers on the SBI bus

## Block Diagram

![Block diagram of sbi_UART](doc/uart-Overview.png)

## Getting Started

Add `asylum:communication:uart` to the `depend` list of your core (FuseSoC setup: [using an Asylum IP](https://github.com/deuskane/asylum-project/blob/main/doc/using-an-ip.md)), then instantiate `sbi_UART`:

```vhdl
library asylum;
use     asylum.sbi_pkg.all;
use     asylum.uart_pkg.all;

  ins_uart : sbi_UART
    generic map
    ( NAME         => "UART0"
     ,BAUD_RATE    => 115200
     ,CLOCK_FREQ   => 50000000
     ,DEPTH_TX     => 16
     ,DEPTH_RX     => 16
    )
    port map
    ( clk_i        => clk
     ,arst_b_i     => arst_b
     ,sbi_ini_i    => sbi_ini        -- 3 address bits, 8-bit data
     ,sbi_tgt_o    => sbi_tgt
     ,uart_tx_o    => uart_tx
     ,uart_rx_i    => uart_rx
     ,uart_cts_b_i => uart_cts_b
     ,uart_rts_b_o => uart_rts_b
     ,it_o         => it_uart
     ,debug_o      => open
    );
```

## Hardware Interfaces

Top-level entity: **`sbi_UART`** ([hdl/sbi_uart.vhd](hdl/sbi_uart.vhd)).

| Group | Name | Direction | Type | Description |
|-------|------|-----------|------|-------------|
| Clock, reset | `clk_i` | in | std_logic | Clock, the only clock of the IP |
| | `arst_b_i` | in | std_logic | Asynchronous reset, active low |
| Bus | `sbi_ini_i` | in | sbi_ini_t | SBI request: 3 address bits, 8-bit data |
| | `sbi_tgt_o` | out | sbi_tgt_t | SBI response |
| UART | `uart_tx_o` | out | std_logic | Serial output, idle high |
| | `uart_rx_i` | in | std_logic | Serial input, idle high. Asynchronous: synchronized inside |
| | `uart_cts_b_i` | in | std_logic | Clear To Send, active low. Asynchronous: synchronized inside |
| | `uart_rts_b_o` | out | std_logic | Request To Send, active low, registered (see [Flow control](#loopback-and-flow-control)) |
| Interrupt | `it_o` | out | std_logic | OR of the `isr` bits enabled in `imr` |
| Debug | `debug_o` | out | uart_debug_t | TX and RX FSM state, RX bit counter, last parity error |

Connect the asynchronous inputs directly to the pads.

### uart_core: UART without registers

[hdl/uart_core.vhd](hdl/uart_core.vhd) holds the transmitter and the receiver, each with its baud rate generator, and the input synchronizers. It has no registers, FIFOs or interrupts. `sbi_UART` is built on it.

| Generic | Type | Default | Description |
|---------|------|---------|-------------|
| `TX_ENABLE`, `RX_ENABLE` | boolean | `true` | `false`: no logic for this direction, constant outputs |
| `WIDTH` | natural | `8` | Data bits per frame |
| `BAUD_TICK_CNT_WIDTH` | natural | `16` | Width of `cfg_baud_tick_cnt_max_i` |

| Name | Direction | Description |
|------|-----------|-------------|
| `clk_i`, `arst_b_i` | in | Clock, asynchronous reset active low |
| `cfg_baud_tick_cnt_max_i` | in | Clock cycles per bit - 1, at least 7 with the receiver. Change it while both directions are disabled |
| `cfg_tx_enable_i`, `cfg_rx_enable_i` | in | `'0'`: the direction is held in reset |
| `cfg_<dir>_parity_enable_i`, `cfg_<dir>_parity_odd_i` | in | Parity of each direction; odd: 1, even: 0 |
| `s_axis_tdata_i`, `s_axis_tvalid_i`, `s_axis_tready_o` | in, in, out | Byte to send |
| `m_axis_tdata_o`, `m_axis_tvalid_o`, `m_axis_tready_i` | out, out, in | Byte received |
| `m_axis_parity_error_o` | out | Parity error of the byte on `m_axis_tdata_o` |
| `err_overrun_o`, `err_parity_o`, `err_framing_o`, `err_break_o` | out | One-cycle error pulses at the end of a frame |
| `uart_tx_o`, `uart_rx_i`, `uart_cts_b_i`, `debug_o` | | Same as `sbi_UART` |

A removed direction drives idle outputs: `uart_tx_o = '1'`, no received byte, no error. Without a transmitter, `s_axis_tready_o = '1'`: bytes are accepted and dropped, so a producer never blocks.

## Configuration

| Name | Type | Default | Description |
|------|------|---------|-------------|
| `NAME` | string | `""` | Instance name, visible in `sbi_tgt_o.info` |
| `CLOCK_FREQ` | integer | `50000000` | Frequency of `clk_i` in Hz |
| `BAUD_RATE` | integer | `115200` | Baud rate after reset. Needs `CLOCK_FREQ / BAUD_RATE >= 8` |
| `BAUD_TICK_CNT_WIDTH` | integer | `16` | Width of the divider. Keep 16 (two 8-bit registers) |
| `USER_DEFINE_BAUD_TICK` | boolean | `true` | `true`: software can write the divider. `false`: fixed to `CLOCK_FREQ / BAUD_RATE - 1` |
| `UART_TX_ENABLE` | boolean | `true` | `false`: no transmitter. Writes to `data` are dropped |
| `UART_RX_ENABLE` | boolean | `true` | `false`: no receiver |
| `DEPTH_TX`, `DEPTH_RX` | positive | `1` | FIFO depths, minimum 1. They set most of the area |
| `RX_PARITY_ERROR` | string | `"keep"` | `"keep"`, `"drop"` or `"halt"`: see [Parity error policy](#parity-error-policy) |
| `FILENAME_TX`, `FILENAME_RX` | string | `"dump_uart_tx.txt"`, `"dump_uart_rx.txt"` | Simulation only: dump of the sent and received bytes |

## Resources

**SkyWater sky130, objective area, version 4.0.0**

| Rule | Description | Area (µm²) | kGE | Fmax (MHz) |
|---|---|---|---|---|
| `syn_default` | default generics, FIFOs 1 / 1 | 7948 | 2.12 | 342.3 |
| `syn_fifo16` | FIFOs 16 / 16 | 17944 | 4.78 | 282.0 |
| `syn_tx_only` | TX only, TX FIFO 4 | 5449 | 1.45 | 349.3 |
| `syn_rx_only` | RX only, RX FIFO 4 | 6903 | 1.84 | 342.3 |
| `syn_fixed_baud` | FIFOs 1 / 1, fixed divider | 6776 | 1.80 | 324.7 |
| `syn_parity_drop` | FIFOs 1 / 1, `RX_PARITY_ERROR = "drop"` | 7973 | 2.12 | 342.3 |
| `syn_parity_halt` | FIFOs 1 / 1, `RX_PARITY_ERROR = "halt"` | 7966 | 2.12 | 342.3 |
| `syn_core` | `uart_core`, TX and RX | 5039 | 1.34 | 342.3 |
| `syn_core_tx_only` | `uart_core`, TX only | 1939 | 0.52 | 376.6 |

**SkyWater sky130, objective speed, version 4.0.0**

| Rule | Description | Area (µm²) | kGE | Fmax (MHz) |
|---|---|---|---|---|
| `syn_default` | default generics, FIFOs 1 / 1 | 8645 | 2.30 | 420.6 |
| `syn_fifo16` | FIFOs 16 / 16 | 18292 | 4.87 | 339.5 |
| `syn_tx_only` | TX only, TX FIFO 4 | 5619 | 1.50 | 428.4 |
| `syn_rx_only` | RX only, RX FIFO 4 | 7367 | 1.96 | 432.5 |
| `syn_fixed_baud` | FIFOs 1 / 1, fixed divider | 6928 | 1.85 | 391.0 |
| `syn_parity_drop` | FIFOs 1 / 1, `RX_PARITY_ERROR = "drop"` | 8645 | 2.30 | 403.8 |
| `syn_parity_halt` | FIFOs 1 / 1, `RX_PARITY_ERROR = "halt"` | 8616 | 2.29 | 403.8 |
| `syn_core` | `uart_core`, TX and RX | 5625 | 1.50 | 428.7 |
| `syn_core_tx_only` | `uart_core`, TX only | 2028 | 0.54 | 431.6 |

**Lattice ECP5, objective area, version 4.0.0**

| Rule | Description | LUT4 | FF | CCU2C | LUTRAM | MUX | BRAM | DSP | Fmax (MHz) |
|---|---|---|---|---|---|---|---|---|---|
| `syn_default` | default generics, FIFOs 1 / 1 | 280 | 167 | 23 | 0 | 8 | 0 | 0 | 166.3 |
| `syn_fifo16` | FIFOs 16 / 16 | 318 | 171 | 43 | 4 | 10 | 0 | 0 | 145.7 |
| `syn_tx_only` | TX only, TX FIFO 4 | 176 | 92 | 8 | 2 | 4 | 0 | 0 | 183.7 |
| `syn_rx_only` | RX only, RX FIFO 4 | 227 | 115 | 15 | 2 | 3 | 0 | 0 | 165.2 |
| `syn_fixed_baud` | FIFOs 1 / 1, fixed divider | 232 | 151 | 16 | 0 | 8 | 0 | 0 | 174.3 |
| `syn_parity_drop` | FIFOs 1 / 1, `RX_PARITY_ERROR = "drop"` | 281 | 168 | 23 | 0 | 7 | 0 | 0 | 155.9 |
| `syn_parity_halt` | FIFOs 1 / 1, `RX_PARITY_ERROR = "halt"` | 282 | 167 | 23 | 0 | 8 | 0 | 0 | 161.1 |
| `syn_core` | `uart_core`, TX and RX | 142 | 103 | 23 | 0 | 3 | 0 | 0 | 167.6 |
| `syn_core_tx_only` | `uart_core`, TX only | 55 | 42 | 8 | 0 | 1 | 0 | 0 | 216.6 |

**Lattice ECP5, objective speed, version 4.0.0**

| Rule | Description | LUT4 | FF | CCU2C | LUTRAM | MUX | BRAM | DSP | Fmax (MHz) |
|---|---|---|---|---|---|---|---|---|---|
| `syn_default` | default generics, FIFOs 1 / 1 | 291 | 167 | 23 | 0 | 21 | 0 | 0 | 156.4 |
| `syn_fifo16` | FIFOs 16 / 16 | 342 | 171 | 43 | 4 | 29 | 0 | 0 | 150.5 |
| `syn_tx_only` | TX only, TX FIFO 4 | 260 | 92 | 8 | 2 | 87 | 0 | 0 | 208.6 |
| `syn_rx_only` | RX only, RX FIFO 4 | 239 | 115 | 15 | 2 | 16 | 0 | 0 | 152.9 |
| `syn_fixed_baud` | FIFOs 1 / 1, fixed divider | 347 | 151 | 16 | 0 | 94 | 0 | 0 | 182.3 |
| `syn_parity_drop` | FIFOs 1 / 1, `RX_PARITY_ERROR = "drop"` | 294 | 168 | 23 | 0 | 20 | 0 | 0 | 161.5 |
| `syn_parity_halt` | FIFOs 1 / 1, `RX_PARITY_ERROR = "halt"` | 291 | 167 | 23 | 0 | 19 | 0 | 0 | 158.5 |
| `syn_core` | `uart_core`, TX and RX | 150 | 103 | 23 | 0 | 12 | 0 | 0 | 160.6 |
| `syn_core_tx_only` | `uart_core`, TX only | 109 | 42 | 8 | 0 | 58 | 0 | 0 | 205.8 |

[How the figures are measured](https://github.com/deuskane/asylum-project/blob/main/doc/resources.md). The FIFOs are in LUTRAM on ECP5 and in flip-flops on sky130; a FIFO of depth 1 is in flip-flops.

## Theory of Operation

| File | Unit | Role |
|------|------|------|
| [hdl/sbi_uart.vhd](hdl/sbi_uart.vhd) | `sbi_UART` | Top level: registers, loopback and echo, parity error policy, RTS#, interrupts |
| [hdl/uart_core.vhd](hdl/uart_core.vhd) | `uart_core` | Transmitter and receiver, synchronizers, removed directions |
| [hdl/uart_tx_axis.vhd](hdl/uart_tx_axis.vhd) | `uart_tx_axis` | Transmitter: shift register, parity, CTS# |
| [hdl/uart_rx_axis.vhd](hdl/uart_rx_axis.vhd) | `uart_rx_axis` | Receiver: FSM, parity, stop bit and overrun checks |
| [hdl/uart_baud_rate_gen.vhd](hdl/uart_baud_rate_gen.vhd) | `uart_baud_rate_gen` | Bit tick and mid-bit tick, one per direction |
| `hdl/csr/UART_csr.vhd` | `UART_registers` | Register bank and FIFOs, generated by regtool from [hdl/csr/UART.hjson](hdl/csr/UART.hjson) |

### Data path

A write to `data` pushes a byte into the TX FIFO; a read pops a byte from the RX FIFO. Both are **blocking**: the access holds the bus until the FIFO has room or a byte (see [Never stall the bus](#never-stall-the-bus)).

### Frame and baud rate

![UART frame](doc/uart-frame.svg)

One bit lasts `baud_tick_cnt_max + 1` clock cycles. After reset, `baud_tick_cnt_max = CLOCK_FREQ / BAUD_RATE - 1`: 433 for 115200 baud at 50 MHz. Write it while TX and RX are disabled: each enable holds its direction in reset.

The receiver starts its baud rate generator on the falling edge of the start bit and samples each bit in its middle, within one clock cycle. It accepts a sender up to 2 % faster or slower. It needs **at least 8 clock cycles per bit**: below, it receives nothing. At 50 MHz this gives up to 6.25 Mbaud.

### Transmitter

The transmitter takes a byte from the TX FIFO when it is enabled, idle, and CTS# is low (or `ctrl_tx.cts_enable = 0`). Otherwise the bytes wait in the TX FIFO. Back-to-back bytes give back-to-back frames.

### Receiver

![FSM of uart_rx_axis](doc/uart-FSM.png)

- **IDLE**: waits for the start bit. After a framing error, it first waits for the line to go back to 1, so a break gives a single byte.
- **START**: samples the start bit in its middle. A 1 is a glitch: back to IDLE.
- **ACTIVE**: shifts in the data bits, the parity bit and the stop bit.
- **STOP**: checks parity and stop bit, flags the errors, and delivers the byte. If the previous byte is still pending, the new byte is dropped (overrun).

### Parity error policy

`RX_PARITY_ERROR` sets what happens to a byte received with a parity error:

- `"keep"`: the byte is stored. `isr` bit 6 says that an error occurred, not which byte had it.
- `"drop"`: the byte is dropped and `isr` bit 6 is set.
- `"halt"`: the byte is stored and RX stops until software clears `isr` bit 6. The bad byte is the last one in the RX FIFO. Software drains the FIFO by polling, then clears bit 6 to resume.

### Loopback and flow control

- `ctrl_rx.rx_use_loopback = 1`: serial loopback, TX is connected to RX.
- `ctrl_tx.tx_use_loopback = 1`: echo mode. Received bytes are sent back and do not reach the RX FIFO.
- `ctrl_rx.rts_enable = 1`: RTS# goes high when the RX FIFO holds `max(DEPTH_RX - 2, 1)` bytes or more, or while RX is halted. The remote sender can still send 2 bytes without overrun.

Both loopbacks need TX and RX.

### Interrupts

| Bit | Source | Kind |
|-----|--------|------|
| 0 | TX FIFO empty | level |
| 1 | TX FIFO full | level |
| 2 | RX FIFO not empty | level |
| 3 | RX FIFO full | level |
| 4 | RX overrun: a received byte was dropped | event |
| 5 | RX framing error: stop bit at 0 | event |
| 6 | RX parity error | event |
| 7 | RX break: every bit of a frame at 0 | event |

An active source sets its `isr` bit, even when masked. `it_o = OR(isr and imr)`. Software clears a bit by writing 1; if the source is active in the same cycle, the bit stays set. A level bit is set again while its source is active.

TX FIFO empty rises when the last byte leaves the FIFO, while it is still being sent: an interrupt-driven driver can write the next bytes in time.

## Registers

Seven 8-bit registers: `isr` (0x0), `imr` (0x1), `data` (0x2), `ctrl_tx` (0x4), `ctrl_rx` (0x5), `baud_tick_cnt_max_lsb` (0x6), `baud_tick_cnt_max_msb` (0x7). The last two exist only with `USER_DEFINE_BAUD_TICK = true`.

- Documentation: **[hdl/csr/UART_csr.md](hdl/csr/UART_csr.md)**
- C header: [hdl/csr/UART_csr.h](hdl/csr/UART_csr.h)
- Source: [hdl/csr/UART.hjson](hdl/csr/UART.hjson)

## Programmer's Guide

1. Disable TX and RX (`ctrl_tx`, `ctrl_rx`).
2. Write the divider `f_clk / baud - 1` to `baud_tick_cnt_max_lsb` and `_msb`.
3. Write `ctrl_tx` and `ctrl_rx`: enable, parity, loopback, flow control.
4. Write `isr = 0xFF` to clear old events, then `imr`.

### Never stall the bus

A read of an empty RX FIFO, or a write to a full TX FIFO, holds the bus, and the CPU, until the UART moves. If TX is disabled, a write to a full TX FIFO never completes. Poll `isr` instead: write 1 to bits 3:0, then read `isr`. Read `data` only when bit 2 is set; write it only when bit 1 is clear.

```c
#include <stdint.h>
#include "UART_csr.h"

#define UART_BASE ((uintptr_t)0x40002000u)   // example base address

static inline void reg_wr(uintptr_t base, uint32_t offset, uint8_t data)
{
  *(volatile uint8_t *)(base + offset) = data;
}

static inline uint8_t reg_rd(uintptr_t base, uint32_t offset)
{
  return *(volatile uint8_t *)(base + offset);
}

static inline void uart_wr(uint32_t offset, uint8_t data)
{
  reg_wr(UART_BASE, offset, data);
}

static inline uint8_t uart_rd(uint32_t offset)
{
  return reg_rd(UART_BASE, offset);
}

#define UART_TX_FULL      (1u << 1)
#define UART_RX_NOT_EMPTY (1u << 2)

// 8 data bits, no parity, no flow control
void uart_init(uint32_t f_clk, uint32_t baud)
{
  uint16_t cnt_max = (uint16_t)(f_clk / baud - 1);

  uart_wr(UART_CTRL_TX, 0);
  uart_wr(UART_CTRL_RX, 0);
  uart_wr(UART_BAUD_TICK_CNT_MAX_LSB, cnt_max & 0xFF);
  uart_wr(UART_BAUD_TICK_CNT_MAX_MSB, cnt_max >> 8);
  uart_wr(UART_CTRL_TX, 1 << UART_CTRL_TX_TX_ENABLE);
  uart_wr(UART_CTRL_RX, 1 << UART_CTRL_RX_RX_ENABLE);
  uart_wr(UART_ISR, 0xFF);
}

// FIFO state: clear the level bits 3:0, then read isr
static uint8_t uart_state(void)
{
  uart_wr(UART_ISR, 0x0F);
  return uart_rd(UART_ISR);
}

void uart_putc(uint8_t c)
{
  while (uart_state() & UART_TX_FULL)
    ;
  uart_wr(UART_DATA, c);
}

// Returns the received byte, or -1 if none
int uart_getc(void)
{
  if (!(uart_state() & UART_RX_NOT_EMPTY))
    return -1;
  return uart_rd(UART_DATA);
}
```

## Design Verification

Two testbenches. The header of each scenario package (`sim/<dir>/tb_*_<name>_pkg.vhd`) gives the details.

| Testbench | DUT | Configurations (targets) |
|-----------|-----|--------------------------|
| [sim/basic/tb_UART.vhd](sim/basic/tb_UART.vhd): SBI BFM, UART BFM and monitor, 115200 baud | `sbi_UART` | FIFOs 16: `sim_basic_<name>` (`"keep"`), `sim_rx_parity_drop`, `sim_rx_parity_halt`; FIFOs 1: `sim_depth1_<name>` |
| [sim/core/tb_uart_core.vhd](sim/core/tb_uart_core.vhd): UVVM UART BFM, 8 to 434 clock cycles per bit | `uart_core` | TX and RX: `sim_core_<name>`; `sim_core_tx_only`, `sim_core_rx_only`, `sim_core_disabled` |

Scenarios of `tb_UART`:

| Scenario | Checks |
|----------|--------|
| `reset_values` | Reset values of the pads and registers |
| `rx`, `rx_drift`, `rx_glitch` | Reception, bit period ± 3 %, glitch rejected |
| `rx_parity`, `parity_policy` | Parity even and odd, the three policies |
| `tx` | Every bit of the frames, with and without parity |
| `loopback`, `echo` | Serial loopback, echo mode |
| `tx_flow`, `rts` | CTS# and RTS# |
| `rx_overrun`, `rx_pending` | Full RX FIFO: overrun, no byte lost or duplicated |
| `rx_errors`, `rx_error_ack` | Framing, break, parity events; an event in the cycle of its clear is kept |
| `tx_irq` | TX FIFO state in `isr`, TX FIFO empty interrupt |
| `baud` | Divider written by software |

Scenarios of `tb_uart_core`: `tx`, `rx`, `loopback`, `cts`, `rx_errors`, `tx_disabled`, `rx_disabled`, `rx_sampling` (each bit sampled within one cycle of its middle, 8 to 434 cycles per bit) and `rx_baud_mismatch` (sender ± 2 %).

Not simulated: `UART_TX_ENABLE` / `UART_RX_ENABLE` = false and `USER_DEFINE_BAUD_TICK` = false. These are covered by the `lint_ghdl_synth_*` and `syn_*` targets. Both testbenches were checked with RTL mutants: see [sim/README.md](sim/README.md). How to run, list runs and CI: [verification flow](https://github.com/deuskane/asylum-project/blob/main/doc/verification.md).

## Dependencies and Related IPs

| Core | Repository | Purpose |
|------|------------|---------|
| `asylum:utils:generators` (>= 2.12.0) | [asylum-utils-generators](https://github.com/deuskane/asylum-utils-generators) | regtool and CSR blocks (`csr_reg`, `csr_fifo`); `ghdl_synth` and `yosys_synth` for the lint and syn targets |
| `asylum:component:fifo` | [asylum-component-fifo](https://github.com/deuskane/asylum-component-fifo) | FIFOs of `data` |
| `asylum:system:GIC` (>= 3.0.0) | [asylum-system-gic](https://github.com/deuskane/asylum-system-gic) | `GIC_core`: `isr`, `imr`, `it_o` |
| `asylum:target:techmap` | [asylum-target-techmap](https://github.com/deuskane/asylum-target-techmap) | `sync2dffrn` synchronizers |
| `asylum:utils:pkg` (>= 1.10.0 for the testbenches) | [asylum-utils-pkg](https://github.com/deuskane/asylum-utils-pkg) | `sbi_pkg`, `math_pkg`, `string_pkg` |
| `bitvis:verification:uvvm` | [UVVM](https://github.com/UVVM/UVVM) | Verification library, SBI and UART BFMs |

Used by [PicoSoC](https://github.com/deuskane/asylum-soc-picosoc). Other communication IPs: [SPI](https://github.com/deuskane/asylum-communication-spi), [I2C](https://github.com/deuskane/asylum-communication-i2c). All the IPs: [asylum-project](https://github.com/deuskane/asylum-project).

## License

Apache License 2.0, see [LICENSE](LICENSE).

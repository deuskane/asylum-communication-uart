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

This IP is a serial port with 8 data bits per frame. Software writes bytes to the `data` register: they go through a TX FIFO to the transmitter. Received bytes go into an RX FIFO, and software reads them from the same `data` register. The FIFO state and the receive errors are 8 interrupt sources, which software can also poll.

The transmitter and the receiver, without registers, form `uart_core`, which a design can use alone with a valid/ready interface.

## Features

- Frame: start bit, 8 data bits LSB first, optional even or odd parity, 1 stop bit
- Baud rate set by generics, or by software with a 16-bit divider; at least 8 clock cycles per bit
- TX and RX FIFOs of configurable depth
- Hardware flow control: CTS# and RTS#
- RX errors: parity (byte kept, dropped, or RX halted), framing, break, overrun; glitches rejected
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
| | `uart_rx_i` | in | std_logic | Serial input, idle high |
| | `uart_cts_b_i` | in | std_logic | Clear To Send, active low. Ignored while `ctrl_tx.cts_enable = 0` |
| | `uart_rts_b_o` | out | std_logic | Request To Send, active low, registered (see [Flow control](#loopback-and-flow-control)) |
| Interrupt | `it_o` | out | std_logic | OR of the `isr` bits enabled in `imr` |
| Debug | `debug_o` | out | uart_debug_t | TX and RX state, RX bit counter and sampling tick, last parity error |

> [!NOTE]
> `uart_rx_i` and `uart_cts_b_i` are synchronized inside: connect them directly to the pads.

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
| `BAUD_RATE` | integer | `115200` | Baud rate after reset. `CLOCK_FREQ / BAUD_RATE` must be from 8 to 65536 |
| `BAUD_TICK_CNT_WIDTH` | integer | `16` | Width of the divider. Keep 16 (two 8-bit registers) |
| `USER_DEFINE_BAUD_TICK` | boolean | `true` | `true`: software can write the divider. `false`: fixed to `CLOCK_FREQ / BAUD_RATE - 1` |
| `UART_TX_ENABLE` | boolean | `true` | `false`: no transmitter. Writes to `data` are dropped |
| `UART_RX_ENABLE` | boolean | `true` | `false`: no receiver. A read of `data` never completes |
| `DEPTH_TX`, `DEPTH_RX` | positive | `1` | FIFO depths: a power of 2, 1 included |
| `RX_PARITY_ERROR` | string | `"keep"` | `"keep"`, `"drop"` or `"halt"`: see [Parity error policy](#parity-error-policy) |
| `FILENAME_TX`, `FILENAME_RX` | string | `"dump_uart_tx.txt"`, `"dump_uart_rx.txt"` | Simulation only: files with the sent and received bytes. Use other names for each instance |

## Resources

**SkyWater sky130, version 4.0.0**

| Rule | Description | Objective | Area (µm²) | kGE | Fmax (MHz) |
|---|---|---|---|---|---|
| `syn_default` | `sbi_UART` | speed<br>area | 8645<br>7948 | 2.30<br>2.12 | 420.6<br>342.3 |
| `syn_fifo16` | `sbi_UART`, `DEPTH_TX = 16`, `DEPTH_RX = 16` | speed<br>area | 18293<br>17943 | 4.87<br>4.78 | 339.5<br>282.0 |
| `syn_tx_only` | `sbi_UART`, `UART_RX_ENABLE = false`, `DEPTH_TX = 4` | speed<br>area | 5619<br>5449 | 1.50<br>1.45 | 428.4<br>349.3 |
| `syn_rx_only` | `sbi_UART`, `UART_TX_ENABLE = false`, `DEPTH_RX = 4` | speed<br>area | 7367<br>6903 | 1.96<br>1.84 | 432.5<br>342.3 |
| `syn_fixed_baud` | `sbi_UART`, `USER_DEFINE_BAUD_TICK = false` | speed<br>area | 6928<br>6776 | 1.85<br>1.80 | 391.0<br>324.7 |
| `syn_parity_drop` | `sbi_UART`, `RX_PARITY_ERROR = "drop"` | speed<br>area | 8645<br>7973 | 2.30<br>2.12 | 403.8<br>342.3 |
| `syn_parity_halt` | `sbi_UART`, `RX_PARITY_ERROR = "halt"` | speed<br>area | 8616<br>7966 | 2.29<br>2.12 | 403.8<br>342.3 |
| `syn_core` | `uart_core` | speed<br>area | 5625<br>5039 | 1.50<br>1.34 | 428.7<br>342.3 |
| `syn_core_tx_only` | `uart_core`, `RX_ENABLE = false` | speed<br>area | 2028<br>1939 | 0.54<br>0.52 | 431.6<br>376.6 |

**Lattice ECP5, version 4.0.0**

| Rule | Description | Objective | LUT4 | FF | CCU2C | LUTRAM | MUX | BRAM | DSP | Fmax (MHz) |
|---|---|---|---|---|---|---|---|---|---|---|
| `syn_default` | `sbi_UART` | speed<br>area | 291<br>280 | 167<br>167 | 23<br>23 | 0<br>0 | 21<br>8 | 0<br>0 | 0<br>0 | 156.4<br>166.3 |
| `syn_fifo16` | `sbi_UART`, `DEPTH_TX = 16`, `DEPTH_RX = 16` | speed<br>area | 342<br>318 | 171<br>171 | 43<br>43 | 4<br>4 | 29<br>10 | 0<br>0 | 0<br>0 | 150.5<br>145.7 |
| `syn_tx_only` | `sbi_UART`, `UART_RX_ENABLE = false`, `DEPTH_TX = 4` | speed<br>area | 260<br>176 | 92<br>92 | 8<br>8 | 2<br>2 | 87<br>4 | 0<br>0 | 0<br>0 | 208.6<br>183.7 |
| `syn_rx_only` | `sbi_UART`, `UART_TX_ENABLE = false`, `DEPTH_RX = 4` | speed<br>area | 239<br>227 | 115<br>115 | 15<br>15 | 2<br>2 | 16<br>3 | 0<br>0 | 0<br>0 | 152.9<br>165.2 |
| `syn_fixed_baud` | `sbi_UART`, `USER_DEFINE_BAUD_TICK = false` | speed<br>area | 347<br>232 | 151<br>151 | 16<br>16 | 0<br>0 | 94<br>8 | 0<br>0 | 0<br>0 | 182.3<br>174.3 |
| `syn_parity_drop` | `sbi_UART`, `RX_PARITY_ERROR = "drop"` | speed<br>area | 294<br>281 | 168<br>168 | 23<br>23 | 0<br>0 | 20<br>7 | 0<br>0 | 0<br>0 | 161.5<br>155.9 |
| `syn_parity_halt` | `sbi_UART`, `RX_PARITY_ERROR = "halt"` | speed<br>area | 291<br>282 | 167<br>167 | 23<br>23 | 0<br>0 | 19<br>8 | 0<br>0 | 0<br>0 | 158.5<br>161.1 |
| `syn_core` | `uart_core` | speed<br>area | 150<br>142 | 103<br>103 | 23<br>23 | 0<br>0 | 12<br>3 | 0<br>0 | 0<br>0 | 160.6<br>167.6 |
| `syn_core_tx_only` | `uart_core`, `RX_ENABLE = false` | speed<br>area | 109<br>55 | 42<br>42 | 8<br>8 | 0<br>0 | 58<br>1 | 0<br>0 | 0<br>0 | 205.8<br>216.6 |

[How the figures are measured](https://github.com/deuskane/asylum-project/blob/main/doc/resources.md). A FIFO of depth 1 is in flip-flops.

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

A write to `data` pushes a byte into the TX FIFO; a read pops a byte from the RX FIFO. Both are **blocking**: the access holds the bus until the FIFO has room or a byte (see the warning of the [Programmer's Guide](#programmers-guide)).

### Frame and baud rate

![UART frame](doc/uart-frame.svg)

One bit lasts `baud_tick_cnt_max + 1` clock cycles. After reset, `baud_tick_cnt_max = CLOCK_FREQ / BAUD_RATE - 1`: 433 for 115200 baud at 50 MHz. The division is rounded down, so check the result when a bit has few clock cycles: 3 Mbaud at 50 MHz gives 16 cycles per bit, 4 % too fast.

> [!IMPORTANT]
> Write `baud_tick_cnt_max` while TX and RX are disabled: an enable at 0 holds its direction in reset.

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
- `"halt"`: the byte is stored and RX stops until software clears `isr` bit 6. The bad byte is the last one in the RX FIFO: the next byte waits in the receiver, the following ones are overruns. Software drains the FIFO by polling, then clears bit 6 to resume.

### Loopback and flow control

- `ctrl_rx.rx_use_loopback = 1`: serial loopback, TX is connected to RX. `uart_rx_i` is ignored, and the bytes still go out on `uart_tx_o`.
- `ctrl_tx.tx_use_loopback = 1`: echo mode. Received bytes are sent back and do not reach the RX FIFO. Writes to `data` are dropped. With `cts_enable = 1`, TX follows the internal RTS#, not `uart_cts_b_i`.
- `ctrl_rx.rts_enable = 1`: RTS# goes high when the RX FIFO holds `max(DEPTH_RX - 2, 1)` bytes or more, or while RX is halted. The remote sender can still send 3 bytes without overrun, 2 with `DEPTH_RX = 2`, and only 1 with `DEPTH_RX = 1` or while RX is halted. RTS# is low after reset, before RX is enabled.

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

TX FIFO empty rises when the last byte leaves the FIFO, while it is still being sent: an interrupt-driven driver can write the next bytes in time, and masks this bit when it has nothing to send.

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

Before you disable TX or change the baud rate, wait for TX FIFO empty, then for 12 bit times. No flag shows the end of the last frame, and clearing `tx_enable` cuts it.

> [!WARNING]
> A read of an empty RX FIFO, or a write to a full TX FIFO, holds the bus, and the CPU, until the UART moves. If the direction is disabled, the access never completes. Poll `isr` instead: write 1 to bits 3:0, then read `isr`. Read `data` only when bit 2 is set; write it only when bit 1 is clear.

### Example

```c
#include <stdint.h>
#include "UART_csr.h"

#define UART_BASE ((uintptr_t)0x40002000u)   // example base address: use the address map of your SoC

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

[sim/basic/tb_UART.vhd](sim/basic/tb_UART.vhd) tests `sbi_UART` with the SBI BFM, a UART BFM and a monitor, at 115200 baud. It runs with FIFOs of depth 16 and the three parity policies (`sim_basic_<name>` with `"keep"`, `sim_rx_parity_drop`, `sim_rx_parity_halt`), and with FIFOs of depth 1 (`sim_depth1_<name>`, every scenario but `parity_policy`).

Scenarios of `tb_UART`:

| Scenario | Checks |
|----------|--------|
| `reset_values` | Reset values of the pads and registers |
| `rx` | Reception without parity, every pattern |
| `rx_drift` | Reception with a bit period 3 % longer, then 3 % shorter |
| `rx_glitch` | A glitch shorter than half a bit is not a start bit; RX interrupt and mask |
| `rx_parity` | Even and odd parity, corrupted parity bit |
| `tx` | Every bit of the frames, without and with parity, back-to-back frames |
| `loopback` | Serial loopback, without and with parity |
| `tx_flow` | Bytes wait in the TX FIFO while TX is disabled or CTS# is inactive |
| `rx_overrun` | Overrun of a byte received while the RX FIFO is full; the pending byte is kept |
| `rx_pending` | A byte waiting for room in the RX FIFO: no overrun, no duplicate |
| `rx_errors` | Framing, break and parity error events |
| `tx_irq` | TX FIFO state in `isr`, TX FIFO empty interrupt |
| `rts` | RTS# inactive with a full RX FIFO, active again once it is read |
| `echo` | Echo mode: received bytes sent back, not stored |
| `parity_policy` | `"keep"`, `"drop"` and `"halt"` on a byte with a parity error |
| `baud` | Divider written by software |
| `rx_error_ack` | An error in the cycle of its `isr` clear is kept |

[sim/core/tb_uart_core.vhd](sim/core/tb_uart_core.vhd) tests `uart_core` with the UVVM UART BFM, from 8 to 434 clock cycles per bit. It runs with TX and RX (`sim_core_<name>`), then with one direction or none (`sim_core_tx_only`, `sim_core_rx_only`, `sim_core_disabled`).

Scenarios of `tb_uart_core`:

| Scenario | Checks |
|----------|--------|
| `tx` | Every bit of the frames, without and with parity; `cfg_tx_enable_i = 0` holds TX in reset |
| `rx` | Reception without and with parity, corrupted parity bit; `cfg_rx_enable_i = 0` holds RX in reset |
| `loopback` | `uart_tx_o` looped to `uart_rx_i` at two baud rates; different TX and RX parities |
| `cts` | No byte taken while CTS# is inactive; a frame in progress ends |
| `rx_errors` | Framing error, break, overrun: one pulse each |
| `tx_disabled` | `TX_ENABLE = false`: idle line, bytes accepted and dropped |
| `rx_disabled` | `RX_ENABLE = false`: no byte and no error, whatever comes on `uart_rx_i` |
| `rx_sampling` | Each bit sampled within one cycle of its middle, 8 to 434 cycles per bit |
| `rx_baud_mismatch` | A sender 2 % faster or slower is received |

Not simulated: `UART_TX_ENABLE = false`, `UART_RX_ENABLE = false` and `USER_DEFINE_BAUD_TICK = false`, covered by the `lint_ghdl_synth_*` and `syn_*` targets only; `WIDTH` of `uart_core` other than 8. Both testbenches were checked with RTL mutants: see [sim/README.md](sim/README.md). How to run the targets or a list of scenarios, and the CI: [verification flow](https://github.com/deuskane/asylum-project/blob/main/doc/verification.md).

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

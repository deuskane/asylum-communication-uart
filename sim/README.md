# Mutation testing of the UART testbenches

The testbenches were checked by mutation: a small change of the RTL (a mutant) must make at least
one scenario fail. Each scenario was run alone, in every configuration where it applies.

## tb_uart_core

24 RTL mutants of `uart_core`: removed direction driving its outputs, baud rate generators
swapped, RX parity taken from the TX configuration and back, enables ignored, error outputs
swapped, CTS# ignored, RX generator free running, synchronizers.

- 21 are killed.
- 3 are equivalent in simulation:
  - RX synchronizer bypassed, and CTS# synchronizer bypassed: 2 clock cycles less of latency.
  - RX synchronized without the inversion: the line is seen at `'0'` during the reset and 2 cycles
    after, while the testbench holds the receiver in reset with `cfg_rx_enable_i = 0`.

7 mutants of the sampling point: no compensation (4 cycles late), 2 and 1 cycles late, 1 and 2
cycles early, each bit sampled 4 cycles after its start, each bit sampled at its end (on
`baud_tick`). Each one is killed by `rx_sampling` and by `rx_baud_mismatch`.

## tb_UART

42 RTL mutants: transmitter, receiver, baud rate generator, `sbi_UART`, register map. Each one was
run scenario by scenario in the three configurations `"keep"`, `"drop"` and `"halt"`.

- 40 are killed.
- 2 do not change the function: receiver synchronizer bypassed (now in `uart_core`), first RX
  sample one clock cycle earlier. Rerun on `sbi_UART` built on `uart_core` with its
  synchronizers, every mutant is killed by the same scenarios.

The configuration with the FIFO depths 1 (`sim_depth1_*`) was checked with 4 mutants that no
`sim_basic_*` target kills:

| Mutant | Killed by |
|--------|-----------|
| RTS# level `max(DEPTH_RX - 2, 2)`: RTS# never inactive at depth 1 | `sim_depth1_rts`, `_rx_overrun`, `_echo` |
| RTS# level `DEPTH_RX - 2`: RTS# always inactive at depth 1 | `sim_depth1_rts`, `_rx_overrun`, `_echo` |
| `fifo_sync` of depth 1 never empty nor full | 11 `sim_depth1_*` targets |
| `fifo_sync` of depth 1 never full | `sim_depth1_echo`, `_rx_errors`, `_rx_glitch`, `_rx_overrun`, `_rx_pending`, `_tx_irq` |

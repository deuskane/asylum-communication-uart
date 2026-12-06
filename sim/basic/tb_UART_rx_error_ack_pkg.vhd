-------------------------------------------------------------------------------
-- Title      : tb_UART_rx_error_ack_pkg
-- Project    : Asylum
-------------------------------------------------------------------------------
-- File       : tb_UART_rx_error_ack_pkg.vhd
-- Author     : Mathieu Rosiere
-- Company    :
-- Created    : 2026-12-04
-- Platform   :
-- Standard   : VHDL'08
-------------------------------------------------------------------------------
-- Description:
--  Scenario rx_error_ack of tb_UART, from reset : frames with a stop bit at 0
--  (RX framing error, isr bit 5, a one cycle event), driven on uart_rx_i as a
--  waveform, and the write of 1 to isr bit 5 swept around the error. Only
--  bit 5 is unmasked : it_o rises the edge after the one that sets isr bit 5,
--  which gives the edge of the event (monitors of tb_UART). A first frame
--  measures the delay from the start bit to the error. An error before the
--  write is cleared by it ; an error in the cycle of the write, or after it,
--  stays in isr (rw1c with priority "hw"). Each of the three orders is
--  reached at least once.
-------------------------------------------------------------------------------
-- Copyright (c) 2026
-------------------------------------------------------------------------------
-- Revisions  :
-- Date        Version  Author   Description
-- 2026-12-04  1.0      mrosiere Created
-------------------------------------------------------------------------------

library ieee;
use     ieee.std_logic_1164.all;

library uvvm_util;
context uvvm_util.uvvm_util_context;

library bitvis_vip_sbi;
use     bitvis_vip_sbi.sbi_bfm_pkg.all;

library asylum;
use     asylum.UART_csr_pkg.all;

library work;
use     work.tb_UART_bfm_pkg.all;

package tb_UART_rx_error_ack_pkg is

  -- RX framing error swept around the write of 1 to isr bit 5
  procedure run
    (signal   clk      : in    std_logic
    ;signal   sbi_if   : inout t_sbi_if
    ;signal   rx       : out   std_logic  -- uart_rx_i
    ;signal   mon      : in    t_tb_mon
    );

end package tb_UART_rx_error_ack_pkg;

package body tb_UART_rx_error_ack_pkg is

  -- Write of isr from C_SWEEP_BEFORE cycles before to C_SWEEP_AFTER cycles
  -- after the measured error edge
  constant C_SWEEP_BEFORE : natural := 8;
  constant C_SWEEP_AFTER  : natural := 4;
  constant C_FRAMING      : byte_t  := x"20";             -- isr bit 5

  -----------------------------------------------------------------------------
  -- Frame of 0x55 with a stop bit at 0 from now (a falling edge), as a
  -- waveform : the sequencer goes on during the frame
  -----------------------------------------------------------------------------
  procedure bad_frame
    (signal   rx       : out   std_logic
    ) is
    constant C_DATA : byte_t := x"55";
  begin
    rx <= '0'                                ,               -- start bit
          C_DATA(0) after 1*C_BIT_PERIOD     ,
          C_DATA(1) after 2*C_BIT_PERIOD     ,
          C_DATA(2) after 3*C_BIT_PERIOD     ,
          C_DATA(3) after 4*C_BIT_PERIOD     ,
          C_DATA(4) after 5*C_BIT_PERIOD     ,
          C_DATA(5) after 6*C_BIT_PERIOD     ,
          C_DATA(6) after 7*C_BIT_PERIOD     ,
          C_DATA(7) after 8*C_BIT_PERIOD     ,
          '0'       after 9*C_BIT_PERIOD     ,               -- stop bit at 0
          '1'       after 10*C_BIT_PERIOD;                   -- idle
  end procedure;

  -----------------------------------------------------------------------------
  -- Read and empty the RX FIFO, clear isr bits 5 (framing) and 2 (RX not
  -- empty)
  -----------------------------------------------------------------------------
  procedure flush
    (signal   clk      : in    std_logic
    ;signal   sbi_if   : inout t_sbi_if
    ) is
    variable v_data : byte_t;
  begin
    rd(UART_DATA, v_data, "Byte of the frame with a framing error", clk, sbi_if);
    wr(UART_ISR , x"24", "Clear the framing error and RX not empty", clk, sbi_if);
  end procedure;

  procedure run
    (signal   clk      : in    std_logic
    ;signal   sbi_if   : inout t_sbi_if
    ;signal   rx       : out   std_logic
    ;signal   mon      : in    t_tb_mon
    ) is
    variable v_start   : natural;
    variable v_offset  : natural;                         -- Start bit to framing error, in edges
    variable v_isr     : byte_t;
    variable v_order   : integer;                         -- Event edge - write edge
    variable v_before  : natural := 0;
    variable v_same    : natural := 0;
    variable v_after   : natural := 0;
  begin
    log(ID_SEQUENCER, "rx_error_ack : RX framing error around the write of 1 to isr bit 5", C_TB_SCOPE);
    wr(UART_CTRL_RX, CTRL_EN   , "Enable UART RX without parity"   , clk, sbi_if);
    wr(UART_ISR    , x"FF"     , "Clear isr"                        , clk, sbi_if);
    wr(UART_IMR    , C_FRAMING , "Unmask the RX framing error only", clk, sbi_if);

    -- Delay from the start bit to the error : it_o rises one edge after it
    wait until falling_edge(clk);
    v_start  := mon.cycle;
    bad_frame(rx);
    wait for 12*C_BIT_PERIOD;
    v_offset := mon.it_cyc - 1 - v_start;
    log(ID_SEQUENCER, "Framing error " & to_string(v_offset) & " edges after the start bit", C_TB_SCOPE);
    flush(clk, sbi_if);

    for delay in v_offset - C_SWEEP_BEFORE to v_offset + C_SWEEP_AFTER loop
      -- Frame from this falling edge, write of isr delay cycles later
      wait until falling_edge(clk);
      bad_frame(rx);
      cycles(delay, clk);
      wr(UART_ISR, C_FRAMING, "Write 1 to isr bit 5, " & to_string(delay) & " cycles after the start bit", clk, sbi_if);
      wait for 3*C_BIT_PERIOD;                            -- End of the frame

      v_order := (mon.it_cyc - 1) - mon.write_cyc;
      rd(UART_ISR, v_isr, "isr", clk, sbi_if);
      if    v_order < 0
      then
        v_before := v_before + 1;
        chk_bit(v_isr(5), '0', "Framing error before the write of 1 : cleared");
      elsif v_order = 0
      then
        v_same   := v_same   + 1;
        chk_bit(v_isr(5), '1', "Framing error in the cycle of the write of 1 : kept");
      else
        v_after  := v_after  + 1;
        chk_bit(v_isr(5), '1', "Framing error after the write of 1 : latched");
      end if;
      flush(clk, sbi_if);
    end loop;

    check_value(v_before > 0, TB_ERROR, "An error before the write of 1"         , C_TB_SCOPE);
    check_value(v_same   > 0, TB_ERROR, "An error in the cycle of the write of 1", C_TB_SCOPE);
    check_value(v_after  > 0, TB_ERROR, "An error after the write of 1"          , C_TB_SCOPE);
  end procedure;

end package body tb_UART_rx_error_ack_pkg;

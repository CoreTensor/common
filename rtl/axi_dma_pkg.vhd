-- SPDX-FileCopyrightText: 2026 CoreTensor Inc.
-- SPDX-License-Identifier: CERN-OHL-P-2.0
--
-- axi_dma_pkg.vhd
-- Standard: VHDL-2008
-- Shared DMA channel record types for N-channel arbiters.
-- Used by NVMe, AHCI, and other DMA subsystems to reduce
-- code duplication in arbiter implementations.

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

use work.safe_numeric_pkg.all;

package axi_dma_pkg is

    ---------------------------------------------------------------------------
    -- DMA Read Request (from requester to arbiter)
    ---------------------------------------------------------------------------
    type dma_rd_req_t is record
        valid : std_logic;
        addr  : std_logic_vector(63 downto 0);
        len   : std_logic_vector(8 downto 0);  -- beat count (1-256)
    end record dma_rd_req_t;

    constant DMA_RD_REQ_INIT : dma_rd_req_t := (
        valid => '0',
        addr  => (others => '0'),
        len   => (others => '0')
    );

    ---------------------------------------------------------------------------
    -- DMA Read Response (from arbiter to requester)
    ---------------------------------------------------------------------------
    type dma_rd_resp_t is record
        ready       : std_logic;
        data_valid  : std_logic;
        data        : std_logic_vector(127 downto 0);
        data_last   : std_logic;
        data_ready  : std_logic;
        rresp_error : std_logic;   -- '1' if rresp != OKAY
    end record dma_rd_resp_t;

    constant DMA_RD_RESP_INIT : dma_rd_resp_t := (
        ready       => '0',
        data_valid  => '0',
        data        => (others => '0'),
        data_last   => '0',
        data_ready  => '0',
        rresp_error => '0'
    );

    ---------------------------------------------------------------------------
    -- DMA Write Request (from requester to arbiter)
    ---------------------------------------------------------------------------
    type dma_wr_req_t is record
        valid : std_logic;
        addr  : std_logic_vector(63 downto 0);
        len   : std_logic_vector(8 downto 0);  -- beat count (1-256)
    end record dma_wr_req_t;

    constant DMA_WR_REQ_INIT : dma_wr_req_t := (
        valid => '0',
        addr  => (others => '0'),
        len   => (others => '0')
    );

    ---------------------------------------------------------------------------
    -- DMA Write Data (from requester to arbiter)
    ---------------------------------------------------------------------------
    type dma_wr_data_t is record
        valid : std_logic;
        data  : std_logic_vector(127 downto 0);
        strb  : std_logic_vector(15 downto 0);
        last  : std_logic;
    end record dma_wr_data_t;

    constant DMA_WR_DATA_INIT : dma_wr_data_t := (
        valid => '0',
        data  => (others => '0'),
        strb  => (others => '1'),
        last  => '0'
    );

    ---------------------------------------------------------------------------
    -- DMA Write Response (from arbiter to requester)
    ---------------------------------------------------------------------------
    type dma_wr_resp_t is record
        req_ready   : std_logic;
        data_ready  : std_logic;
        bresp_valid : std_logic;   -- write response available
        bresp_error : std_logic;   -- '1' if bresp != OKAY
    end record dma_wr_resp_t;

    constant DMA_WR_RESP_INIT : dma_wr_resp_t := (
        req_ready   => '0',
        data_ready  => '0',
        bresp_valid => '0',
        bresp_error => '0'
    );

    ---------------------------------------------------------------------------
    -- Array types for N-channel arbiters
    ---------------------------------------------------------------------------
    type dma_rd_req_array_t  is array (natural range <>) of dma_rd_req_t;
    type dma_rd_resp_array_t is array (natural range <>) of dma_rd_resp_t;
    type dma_wr_req_array_t  is array (natural range <>) of dma_wr_req_t;
    type dma_wr_data_array_t is array (natural range <>) of dma_wr_data_t;
    type dma_wr_resp_array_t is array (natural range <>) of dma_wr_resp_t;

    ---------------------------------------------------------------------------
    -- AXI protocol constants
    ---------------------------------------------------------------------------
    constant AXI_RESP_OKAY     : std_logic_vector(1 downto 0) := "00";
    constant AXI_SIZE_128      : std_logic_vector(2 downto 0) := "100";  -- 16 bytes
    constant AXI_BURST_INCR    : std_logic_vector(1 downto 0) := "01";
    constant AXI_PROT_DEFAULT  : std_logic_vector(2 downto 0) := "000";
    constant AXI_BEAT_BYTES    : natural := 16;

    ---------------------------------------------------------------------------
    -- Utility functions for DMA engines
    ---------------------------------------------------------------------------

    -- Byte-accurate write strobe from remaining byte count.
    -- remain_bytes=0 or >=16 → xFFFF, 1→x0001, 2→x0003, ..., 15→x7FFF.
    function compute_wstrb(remain_bytes : unsigned) return std_logic_vector;

    -- Safe burst beat count respecting page boundary and AXI max burst.
    -- Returns min(remain_beats, beats_to_page_boundary, max_burst).
    function burst_page_limit(
        addr         : unsigned(63 downto 0);
        remain_beats : unsigned;
        page_size    : unsigned;
        max_burst    : positive
    ) return unsigned;

    -- Convert byte count to beat count: ceil(bytes / AXI_BEAT_BYTES), min 1.
    function bytes_to_beats(byte_count : unsigned) return unsigned;

end package axi_dma_pkg;

package body axi_dma_pkg is

    ---------------------------------------------------------------------------
    function compute_wstrb(remain_bytes : unsigned) return std_logic_vector is
        variable partial : natural;
        variable result  : std_logic_vector(15 downto 0);
    begin
        partial := safe_to_nat(remain_bytes) mod AXI_BEAT_BYTES;
        if partial = 0 then
            return x"FFFF";
        end if;
        result := (others => '0');
        for i in 0 to 15 loop
            if i < partial then
                result(i) := '1';
            end if;
        end loop;
        return result;
    end function;

    ---------------------------------------------------------------------------
    function burst_page_limit(
        addr         : unsigned(63 downto 0);
        remain_beats : unsigned;
        page_size    : unsigned;
        max_burst    : positive
    ) return unsigned is
        variable offset_in_page  : unsigned(addr'range);
        variable bytes_to_bdry   : unsigned(addr'range);
        variable beats_to_bdry   : unsigned(remain_beats'range);
        variable result           : unsigned(remain_beats'range);
    begin
        -- Bytes from current address to next page boundary
        -- Use bitwise AND with (page_size-1) instead of mod — page_size is always power-of-two
        offset_in_page := addr and resize(page_size - 1, addr'length);
        bytes_to_bdry  := resize(page_size, addr'length) - offset_in_page;
        beats_to_bdry  := resize(
            shift_right(bytes_to_bdry, 4)(remain_beats'length-1 downto 0),
            remain_beats'length);
        -- If addr is page-aligned, beats_to_bdry = page_size/16
        if beats_to_bdry = 0 then
            beats_to_bdry := resize(shift_right(resize(page_size, addr'length), 4),
                                    remain_beats'length);
        end if;

        -- Start with remain_beats
        result := remain_beats;

        -- Clamp to page boundary
        if result > beats_to_bdry then
            result := beats_to_bdry;
        end if;

        -- Clamp to max_burst
        if result > to_unsigned(max_burst, result'length) then
            result := to_unsigned(max_burst, result'length);
        end if;

        -- Minimum 1 beat
        if result = 0 then
            result := to_unsigned(1, result'length);
        end if;

        return result;
    end function;

    ---------------------------------------------------------------------------
    function bytes_to_beats(byte_count : unsigned) return unsigned is
        variable beats     : unsigned(byte_count'range);
        variable remainder : unsigned(3 downto 0);
    begin
        beats     := shift_right(byte_count, 4);
        remainder := byte_count(3 downto 0);
        if remainder /= 0 then
            beats := beats + 1;
        end if;
        if beats = 0 then
            beats := to_unsigned(1, beats'length);
        end if;
        return beats;
    end function;

end package body axi_dma_pkg;

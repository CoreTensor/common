-- SPDX-FileCopyrightText: 2026 CoreTensor Inc.
-- SPDX-License-Identifier: CERN-OHL-P-2.0
--
-- axi4_pkg.vhd
-- Standard: VHDL-2008
-- Unified AXI4-Full bus types: 64-bit address, 128-bit data, 4-bit ID.
-- Replaces: pkg_axi4, axi4_40addr_pkg, axi4_64addr_pkg, axi4_128_pkg, spirit_axi4_pkg

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

use work.safe_numeric_pkg.all;

package axi4_pkg is

    ---------------------------------------------------------------------------
    -- Width Constants
    ---------------------------------------------------------------------------
    constant AXI4_ADDR_WIDTH : natural := 64;
    constant AXI4_DATA_WIDTH : natural := 128;
    constant AXI4_STRB_WIDTH : natural := 16;
    constant AXI4_ID_WIDTH   : natural := 4;

    ---------------------------------------------------------------------------
    -- Response Codes (BRESP, RRESP)
    ---------------------------------------------------------------------------
    constant AXI_RESP_OKAY   : std_logic_vector(1 downto 0) := "00";
    constant AXI_RESP_EXOKAY : std_logic_vector(1 downto 0) := "01";
    constant AXI_RESP_SLVERR : std_logic_vector(1 downto 0) := "10";
    constant AXI_RESP_DECERR : std_logic_vector(1 downto 0) := "11";

    ---------------------------------------------------------------------------
    -- Burst Types (AxBURST)
    ---------------------------------------------------------------------------
    constant AXI_BURST_FIXED : std_logic_vector(1 downto 0) := "00";
    constant AXI_BURST_INCR  : std_logic_vector(1 downto 0) := "01";
    constant AXI_BURST_WRAP  : std_logic_vector(1 downto 0) := "10";

    ---------------------------------------------------------------------------
    -- Burst Length (AxLEN) — Common values
    ---------------------------------------------------------------------------
    constant AXI_LEN_1  : std_logic_vector(7 downto 0) := x"00";
    constant AXI_LEN_2  : std_logic_vector(7 downto 0) := x"01";
    constant AXI_LEN_4  : std_logic_vector(7 downto 0) := x"03";
    constant AXI_LEN_8  : std_logic_vector(7 downto 0) := x"07";
    constant AXI_LEN_16 : std_logic_vector(7 downto 0) := x"0F";

    ---------------------------------------------------------------------------
    -- Burst Size Encoding (AxSIZE) — 2^n bytes per beat
    ---------------------------------------------------------------------------
    constant AXI_SIZE_1   : std_logic_vector(2 downto 0) := "000";
    constant AXI_SIZE_2   : std_logic_vector(2 downto 0) := "001";
    constant AXI_SIZE_4   : std_logic_vector(2 downto 0) := "010";
    constant AXI_SIZE_8   : std_logic_vector(2 downto 0) := "011";
    constant AXI_SIZE_16  : std_logic_vector(2 downto 0) := "100";
    constant AXI_SIZE_32  : std_logic_vector(2 downto 0) := "101";

    ---------------------------------------------------------------------------
    -- Lock Types (AxLOCK)
    ---------------------------------------------------------------------------
    constant AXI_LOCK_NORMAL    : std_logic := '0';
    constant AXI_LOCK_EXCLUSIVE : std_logic := '1';

    ---------------------------------------------------------------------------
    -- Cache Encoding (AxCACHE)
    ---------------------------------------------------------------------------
    constant AXI_CACHE_DEVICE_NON_BUF : std_logic_vector(3 downto 0) := "0000";
    constant AXI_CACHE_DEVICE_BUF     : std_logic_vector(3 downto 0) := "0001";
    constant AXI_CACHE_NORMAL_NC_NB   : std_logic_vector(3 downto 0) := "0010";
    constant AXI_CACHE_NORMAL_NC      : std_logic_vector(3 downto 0) := "0011";
    constant AXI_CACHE_WT_RD_ALLOC    : std_logic_vector(3 downto 0) := "0110";
    constant AXI_CACHE_WB_RD_ALLOC    : std_logic_vector(3 downto 0) := "0111";
    constant AXI_CACHE_WT_RW_ALLOC    : std_logic_vector(3 downto 0) := "1110";
    constant AXI_CACHE_WB_RW_ALLOC    : std_logic_vector(3 downto 0) := "1111";

    ---------------------------------------------------------------------------
    -- Protection Encoding (AxPROT)
    ---------------------------------------------------------------------------
    constant AXI_PROT_UNPRIV_SEC_DATA : std_logic_vector(2 downto 0) := "000";
    constant AXI_PROT_PRIV_SEC_DATA   : std_logic_vector(2 downto 0) := "001";

    ---------------------------------------------------------------------------
    -- Master to Slave (M2S)
    ---------------------------------------------------------------------------
    type axi4_m2s_t is record
        -- Write address channel (AW)
        awid    : std_logic_vector(AXI4_ID_WIDTH-1 downto 0);
        awaddr  : std_logic_vector(AXI4_ADDR_WIDTH-1 downto 0);
        awlen   : std_logic_vector(7 downto 0);
        awsize  : std_logic_vector(2 downto 0);
        awburst : std_logic_vector(1 downto 0);
        awlock  : std_logic;
        awcache : std_logic_vector(3 downto 0);
        awprot  : std_logic_vector(2 downto 0);
        awqos   : std_logic_vector(3 downto 0);
        awvalid : std_logic;
        -- Write data channel (W)
        wdata   : std_logic_vector(AXI4_DATA_WIDTH-1 downto 0);
        wstrb   : std_logic_vector(AXI4_STRB_WIDTH-1 downto 0);
        wlast   : std_logic;
        wvalid  : std_logic;
        -- Write response channel (B) — master side
        bready  : std_logic;
        -- Read address channel (AR)
        arid    : std_logic_vector(AXI4_ID_WIDTH-1 downto 0);
        araddr  : std_logic_vector(AXI4_ADDR_WIDTH-1 downto 0);
        arlen   : std_logic_vector(7 downto 0);
        arsize  : std_logic_vector(2 downto 0);
        arburst : std_logic_vector(1 downto 0);
        arlock  : std_logic;
        arcache : std_logic_vector(3 downto 0);
        arprot  : std_logic_vector(2 downto 0);
        arqos   : std_logic_vector(3 downto 0);
        arvalid : std_logic;
        -- Read data channel (R) — master side
        rready  : std_logic;
    end record axi4_m2s_t;

    ---------------------------------------------------------------------------
    -- Slave to Master (S2M)
    ---------------------------------------------------------------------------
    type axi4_s2m_t is record
        -- Write address channel (AW) — slave side
        awready : std_logic;
        -- Write data channel (W) — slave side
        wready  : std_logic;
        -- Write response channel (B)
        bid     : std_logic_vector(AXI4_ID_WIDTH-1 downto 0);
        bresp   : std_logic_vector(1 downto 0);
        bvalid  : std_logic;
        -- Read address channel (AR) — slave side
        arready : std_logic;
        -- Read data channel (R)
        rid     : std_logic_vector(AXI4_ID_WIDTH-1 downto 0);
        rdata   : std_logic_vector(AXI4_DATA_WIDTH-1 downto 0);
        rresp   : std_logic_vector(1 downto 0);
        rlast   : std_logic;
        rvalid  : std_logic;
    end record axi4_s2m_t;

    ---------------------------------------------------------------------------
    -- Convenience Subtypes
    ---------------------------------------------------------------------------
    subtype axi4_master_in_t is axi4_s2m_t;

    ---------------------------------------------------------------------------
    -- Array Types (for crossbar / multi-port)
    ---------------------------------------------------------------------------
    type axi4_m2s_array_t is array (natural range <>) of axi4_m2s_t;
    type axi4_s2m_array_t is array (natural range <>) of axi4_s2m_t;

    ---------------------------------------------------------------------------
    -- Initial/Reset Values
    ---------------------------------------------------------------------------
    constant AXI4_M2S_INIT : axi4_m2s_t := (
        awid    => (others => '0'),
        awaddr  => (others => '0'),
        awlen   => AXI_LEN_1,
        awsize  => AXI_SIZE_16,
        awburst => AXI_BURST_INCR,
        awlock  => '0',
        awcache => AXI_CACHE_NORMAL_NC,
        awprot  => AXI_PROT_UNPRIV_SEC_DATA,
        awqos   => (others => '0'),
        awvalid => '0',
        wdata   => (others => '0'),
        wstrb   => (others => '0'),
        wlast   => '1',
        wvalid  => '0',
        bready  => '0',
        arid    => (others => '0'),
        araddr  => (others => '0'),
        arlen   => AXI_LEN_1,
        arsize  => AXI_SIZE_16,
        arburst => AXI_BURST_INCR,
        arlock  => '0',
        arcache => AXI_CACHE_NORMAL_NC,
        arprot  => AXI_PROT_UNPRIV_SEC_DATA,
        arqos   => (others => '0'),
        arvalid => '0',
        rready  => '0'
    );

    constant AXI4_S2M_INIT : axi4_s2m_t := (
        awready => '0',
        wready  => '0',
        bid     => (others => '0'),
        bresp   => AXI_RESP_OKAY,
        bvalid  => '0',
        arready => '0',
        rid     => (others => '0'),
        rdata   => (others => '0'),
        rresp   => AXI_RESP_OKAY,
        rlast   => '1',
        rvalid  => '0'
    );

    ---------------------------------------------------------------------------
    -- Byte Strobe Helpers
    ---------------------------------------------------------------------------
    constant AXI_STRB_FULL : std_logic_vector(AXI4_STRB_WIDTH-1 downto 0) := (others => '1');

    ---------------------------------------------------------------------------
    -- Protocol Utility Functions
    ---------------------------------------------------------------------------
    -- Bytes per beat: 2^size
    function axi_burst_increment(size : std_logic_vector(2 downto 0)) return natural;

    -- Actual beat count: len + 1
    function axi_burst_beats(len : std_logic_vector(7 downto 0)) return natural;

end package axi4_pkg;

package body axi4_pkg is

    function axi_burst_increment(size : std_logic_vector(2 downto 0)) return natural is
    begin
        case size is
            when "000"  => return 1;
            when "001"  => return 2;
            when "010"  => return 4;
            when "011"  => return 8;
            when "100"  => return 16;
            when "101"  => return 32;
            when "110"  => return 64;
            when "111"  => return 128;
            when others => return 4;
        end case;
    end function;

    function axi_burst_beats(len : std_logic_vector(7 downto 0)) return natural is
    begin
        return safe_to_nat(unsigned(len)) + 1;
    end function;

end package body axi4_pkg;

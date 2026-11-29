-- SPDX-FileCopyrightText: 2026 CoreTensor Inc.
-- SPDX-License-Identifier: CERN-OHL-P-2.0
--
-- CoreTensor AXI4-Lite Bus Package
-- VHDL-2008
--
-- Type definitions for AXI4-Lite MMIO interface.
-- Used for peripheral access: 0x8000_0000 - 0xFFFF_FFFF
--
-- Example memory map (the i686 SoC in the soc repository; see its docs):
--   0x8000_0000 - 0x8FFF_FFFF: PCIe MMIO (device BARs)
--   0x9000_0000 - 0x900F_FFFF: PCIe ECAM (config space)
--   0xA000_0000 - 0xA000_FFFF: Root Complex Control
--   0xF000_0000 - 0xFFFF_FFFF: CPU Local (LAPIC, etc.)
--
-- AXI4-Lite simplifications vs AXI4-Full:
-- - No bursts (always single-beat)
-- - No IDs
-- - Fixed 32-bit data width
-- - No AxLEN, AxSIZE, AxBURST, AxCACHE, AxLOCK, AxQOS, AxREGION

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

package axi4lite_pkg is

    ---------------------------------------------------------------------------
    -- AXI4-Lite Response Codes (same as AXI4-Full)
    ---------------------------------------------------------------------------
    constant AXIL_RESP_OKAY   : std_logic_vector(1 downto 0) := "00";  -- Normal access success
    constant AXIL_RESP_EXOKAY : std_logic_vector(1 downto 0) := "01";  -- Exclusive (not used in Lite)
    constant AXIL_RESP_SLVERR : std_logic_vector(1 downto 0) := "10";  -- Slave error
    constant AXIL_RESP_DECERR : std_logic_vector(1 downto 0) := "11";  -- Decode error

    ---------------------------------------------------------------------------
    -- AXI4-Lite Protection Encoding (same as AXI4-Full)
    ---------------------------------------------------------------------------
    constant AXIL_PROT_UNPRIV_SEC_DATA : std_logic_vector(2 downto 0) := "000";
    constant AXIL_PROT_PRIV_SEC_DATA   : std_logic_vector(2 downto 0) := "001";

    ---------------------------------------------------------------------------
    -- AXI4-Lite Master Output (Master → Slave)
    ---------------------------------------------------------------------------
    type axi4lite_master_out_t is record
        -- Write address channel (AW)
        awaddr  : std_logic_vector(31 downto 0);  -- Write address
        awvalid : std_logic;                       -- Write address valid
        awprot  : std_logic_vector(2 downto 0);   -- Protection type

        -- Write data channel (W)
        wdata   : std_logic_vector(31 downto 0);  -- Write data
        wstrb   : std_logic_vector(3 downto 0);   -- Write strobes (byte enables)
        wvalid  : std_logic;                       -- Write data valid

        -- Write response channel (B) - master side
        bready  : std_logic;                       -- Write response ready

        -- Read address channel (AR)
        araddr  : std_logic_vector(31 downto 0);  -- Read address
        arvalid : std_logic;                       -- Read address valid
        arprot  : std_logic_vector(2 downto 0);   -- Protection type

        -- Read data channel (R) - master side
        rready  : std_logic;                       -- Read data ready
    end record axi4lite_master_out_t;

    ---------------------------------------------------------------------------
    -- AXI4-Lite Slave Output (Slave → Master)
    ---------------------------------------------------------------------------
    type axi4lite_slave_out_t is record
        -- Write address channel (AW) - slave side
        awready : std_logic;                       -- Write address ready

        -- Write data channel (W) - slave side
        wready  : std_logic;                       -- Write data ready

        -- Write response channel (B)
        bresp   : std_logic_vector(1 downto 0);   -- Write response
        bvalid  : std_logic;                       -- Write response valid

        -- Read address channel (AR) - slave side
        arready : std_logic;                       -- Read address ready

        -- Read data channel (R)
        rdata   : std_logic_vector(31 downto 0);  -- Read data
        rresp   : std_logic_vector(1 downto 0);   -- Read response
        rvalid  : std_logic;                       -- Read data valid
    end record axi4lite_slave_out_t;

    ---------------------------------------------------------------------------
    -- Initial/Reset Values
    ---------------------------------------------------------------------------
    constant AXIL_MASTER_OUT_INIT : axi4lite_master_out_t := (
        awaddr  => (others => '0'),
        awvalid => '0',
        awprot  => AXIL_PROT_UNPRIV_SEC_DATA,
        wdata   => (others => '0'),
        wstrb   => (others => '0'),
        wvalid  => '0',
        bready  => '0',
        araddr  => (others => '0'),
        arvalid => '0',
        arprot  => AXIL_PROT_UNPRIV_SEC_DATA,
        rready  => '0'
    );

    constant AXIL_SLAVE_OUT_INIT : axi4lite_slave_out_t := (
        awready => '0',
        wready  => '0',
        bresp   => AXIL_RESP_OKAY,
        bvalid  => '0',
        arready => '0',
        rdata   => (others => '0'),
        rresp   => AXIL_RESP_OKAY,
        rvalid  => '0'
    );

    ---------------------------------------------------------------------------
    -- Master Input Type (alias for slave output - for readability at master)
    ---------------------------------------------------------------------------
    subtype axi4lite_master_in_t is axi4lite_slave_out_t;
    constant AXIL_MASTER_IN_INIT : axi4lite_master_in_t := AXIL_SLAVE_OUT_INIT;

    ---------------------------------------------------------------------------
    -- Slave Input Type (alias for master output - for readability at slave)
    ---------------------------------------------------------------------------
    subtype axi4lite_slave_in_t is axi4lite_master_out_t;
    constant AXIL_SLAVE_IN_INIT : axi4lite_slave_in_t := AXIL_MASTER_OUT_INIT;

    ---------------------------------------------------------------------------
    -- Array Types (for parameterized interconnect)
    ---------------------------------------------------------------------------
    type axi4lite_master_out_array_t is array (natural range <>) of axi4lite_master_out_t;
    type axi4lite_slave_out_array_t  is array (natural range <>) of axi4lite_slave_out_t;

    ---------------------------------------------------------------------------
    -- Compatibility Aliases (for code using AXI4LITE_ prefix)
    ---------------------------------------------------------------------------
    constant AXI4LITE_RESP_OKAY   : std_logic_vector(1 downto 0) := AXIL_RESP_OKAY;
    constant AXI4LITE_RESP_EXOKAY : std_logic_vector(1 downto 0) := AXIL_RESP_EXOKAY;
    constant AXI4LITE_RESP_SLVERR : std_logic_vector(1 downto 0) := AXIL_RESP_SLVERR;
    constant AXI4LITE_RESP_DECERR : std_logic_vector(1 downto 0) := AXIL_RESP_DECERR;

    constant AXI4LITE_MASTER_OUT_INIT : axi4lite_master_out_t := AXIL_MASTER_OUT_INIT;
    constant AXI4LITE_SLAVE_OUT_INIT  : axi4lite_slave_out_t  := AXIL_SLAVE_OUT_INIT;
    constant AXI4LITE_SLAVE_IN_INIT   : axi4lite_slave_in_t   := AXIL_SLAVE_IN_INIT;

    ---------------------------------------------------------------------------
    -- Bus Region Types (for parameterized address decode)
    ---------------------------------------------------------------------------
    type bus_region_t is record
        base : std_logic_vector(31 downto 0);
        mask : std_logic_vector(31 downto 0);
    end record bus_region_t;

    type bus_region_array_t is array (natural range <>) of bus_region_t;

    ---------------------------------------------------------------------------
    -- BAR Routing Types (for parameterized PCI BAR decode)
    ---------------------------------------------------------------------------
    type bar_info_t is record
        base    : std_logic_vector(31 downto 0);
        size    : natural;  -- bytes (power of 2)
        enabled : std_logic;
    end record bar_info_t;

    constant BAR_INFO_INIT : bar_info_t := (
        base    => (others => '0'),
        size    => 0,
        enabled => '0'
    );

    type bar_info_array_t is array (natural range <>) of bar_info_t;

    -- Check if address falls within a BAR range
    function addr_in_bar(
        addr : std_logic_vector(31 downto 0);
        bar  : bar_info_t
    ) return boolean;

    ---------------------------------------------------------------------------
    -- Byte Strobe Helpers (same as AXI4-Full)
    ---------------------------------------------------------------------------
    function axil_strb_byte(addr : std_logic_vector(1 downto 0)) return std_logic_vector;
    function axil_strb_half(addr : std_logic_vector(1 downto 0)) return std_logic_vector;
    constant AXIL_STRB_WORD : std_logic_vector(3 downto 0) := "1111";

    ---------------------------------------------------------------------------
    -- MMIO Address Range Checks
    ---------------------------------------------------------------------------
    -- Check if address is in MMIO range (>= 0x8000_0000)
    function is_mmio_address(addr : std_logic_vector(31 downto 0)) return boolean;

    -- MMIO region decode
    function is_pcie_mmio(addr : std_logic_vector(31 downto 0)) return boolean;
    function is_pcie_ecam(addr : std_logic_vector(31 downto 0)) return boolean;
    function is_root_complex_ctrl(addr : std_logic_vector(31 downto 0)) return boolean;
    function is_cpu_local(addr : std_logic_vector(31 downto 0)) return boolean;

end package axi4lite_pkg;

package body axi4lite_pkg is

    function axil_strb_byte(addr : std_logic_vector(1 downto 0)) return std_logic_vector is
    begin
        case addr is
            when "00"   => return "0001";
            when "01"   => return "0010";
            when "10"   => return "0100";
            when "11"   => return "1000";
            when others => return "0001";
        end case;
    end function;

    function axil_strb_half(addr : std_logic_vector(1 downto 0)) return std_logic_vector is
    begin
        case addr(1) is
            when '0'    => return "0011";
            when '1'    => return "1100";
            when others => return "0011";
        end case;
    end function;

    function is_mmio_address(addr : std_logic_vector(31 downto 0)) return boolean is
    begin
        -- MMIO: 0x8000_0000 - 0xFFFF_FFFF (bit 31 = 1)
        return addr(31) = '1';
    end function;

    function is_pcie_mmio(addr : std_logic_vector(31 downto 0)) return boolean is
        variable addr_u : unsigned(31 downto 0);
    begin
        addr_u := unsigned(addr);
        -- PCIe MMIO: 0x8000_0000 - 0x8FFF_FFFF
        return addr_u >= x"80000000" and addr_u < x"90000000";
    end function;

    function is_pcie_ecam(addr : std_logic_vector(31 downto 0)) return boolean is
        variable addr_u : unsigned(31 downto 0);
    begin
        addr_u := unsigned(addr);
        -- PCIe ECAM: 0x9000_0000 - 0x900F_FFFF (1MB)
        return addr_u >= x"90000000" and addr_u < x"90100000";
    end function;

    function is_root_complex_ctrl(addr : std_logic_vector(31 downto 0)) return boolean is
        variable addr_u : unsigned(31 downto 0);
    begin
        addr_u := unsigned(addr);
        -- Root Complex Control: 0xA000_0000 - 0xA000_FFFF (64KB)
        return addr_u >= x"A0000000" and addr_u < x"A0010000";
    end function;

    function is_cpu_local(addr : std_logic_vector(31 downto 0)) return boolean is
        variable addr_u : unsigned(31 downto 0);
    begin
        addr_u := unsigned(addr);
        -- CPU Local: 0xF000_0000 - 0xFFFF_FFFF
        return addr_u >= x"F0000000";
    end function;

    function addr_in_bar(
        addr : std_logic_vector(31 downto 0);
        bar  : bar_info_t
    ) return boolean is
        variable addr_u : unsigned(31 downto 0);
        variable base_u : unsigned(31 downto 0);
    begin
        addr_u := unsigned(addr);
        base_u := unsigned(bar.base);
        return bar.enabled = '1' and
               addr_u >= base_u and
               addr_u < base_u + to_unsigned(bar.size, 32);
    end function;

end package body axi4lite_pkg;

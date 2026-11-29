-- SPDX-FileCopyrightText: 2026 CoreTensor Inc.
-- SPDX-License-Identifier: CERN-OHL-P-2.0
--
-- File: pci_pkg.vhd
-- Standard: VHDL-2008
-- PCIe configuration space constants (Type 0 header)

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

package pci_pkg is
    -- PCIe config space base constants
    constant PCI_CFG_DWORD_BYTES : integer := 4;
    constant PCI_CFG_SIZE_BYTES  : integer := 256;

    -- Vendor/Device IDs (placeholders)
    constant PCI_VENDOR_ID       : std_logic_vector(15 downto 0) := x"1234";
    constant PCI_DEVICE_ID       : std_logic_vector(15 downto 0) := x"5678";

    -- PCI class codes for xHCI (0x0C0330)
    constant PCI_CLASS_CODE      : std_logic_vector(23 downto 0) := x"0C0330";
    constant PCI_REV_ID          : std_logic_vector(7 downto 0)  := x"01";

    -- PCI header type
    constant PCI_HEADER_TYPE_0   : std_logic_vector(7 downto 0)  := x"00";

    -- BAR layout
    constant PCI_BAR0_SIZE_BYTES : integer := 65536; -- 64KB MMIO
    constant PCI_BAR0_MASK       : std_logic_vector(31 downto 0) := x"FFFF0000";
    constant PCI_BAR0_PREFETCH   : std_logic := '0';
    constant PCI_BAR0_TYPE_64    : std_logic := '0';
    constant PCI_BAR0_IO_SPACE   : std_logic := '0';

    -- Config space offsets (DWORD addresses)
    constant PCI_CFG_VENDOR_DEVICE  : std_logic_vector(7 downto 0) := x"00";
    constant PCI_CFG_COMMAND_STATUS : std_logic_vector(7 downto 0) := x"04";
    constant PCI_CFG_REV_CLASS      : std_logic_vector(7 downto 0) := x"08";
    constant PCI_CFG_HEADER_BIST    : std_logic_vector(7 downto 0) := x"0C";
    constant PCI_CFG_BAR0           : std_logic_vector(7 downto 0) := x"10";
    constant PCI_CFG_SUBSYS_IDS     : std_logic_vector(7 downto 0) := x"2C";
    constant PCI_CFG_CAP_PTR        : std_logic_vector(7 downto 0) := x"34";

    -- Command register bits
    constant PCI_CMD_IO_EN          : integer := 0;
    constant PCI_CMD_MEM_EN         : integer := 1;
    constant PCI_CMD_BUS_MASTER     : integer := 2;
    constant PCI_CMD_INTX_DISABLE   : integer := 10;

    -- Status register bits
    constant PCI_STATUS_CAP_LIST    : integer := 4;

    -- Capabilities
    constant PCI_CAP_PTR_NONE       : std_logic_vector(7 downto 0) := x"00";
end package pci_pkg;

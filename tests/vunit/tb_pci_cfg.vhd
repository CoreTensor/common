-- SPDX-FileCopyrightText: 2026 CoreTensor Inc.
-- SPDX-License-Identifier: CERN-OHL-P-2.0
--
-- PCIe Config Space Testbench
-- VHDL-2008

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

use work.pci_pkg.all;

entity tb_pci_cfg is
end entity tb_pci_cfg;

architecture sim of tb_pci_cfg is
    signal clk       : std_logic := '0';
    signal rst       : std_logic := '0';
    signal cfg_addr  : std_logic_vector(7 downto 0) := (others => '0');
    signal cfg_wen   : std_logic := '0';
    signal cfg_wdata : std_logic_vector(31 downto 0) := (others => '0');
    signal cfg_be    : std_logic_vector(3 downto 0) := (others => '0');
    signal cfg_rdata : std_logic_vector(31 downto 0);
    signal bar0_base_64 : std_logic_vector(63 downto 0);
    signal bar0_base : std_logic_vector(31 downto 0);
    signal cmd_mem_en     : std_logic;
    signal cmd_bus_master : std_logic;
    signal intx_disable   : std_logic;

    procedure check(cond : boolean; msg : string) is
    begin
        assert cond report "FAIL: " & msg severity failure;
    end procedure;

    procedure cfg_write(
        addr : std_logic_vector(7 downto 0);
        data : std_logic_vector(31 downto 0);
        strb : std_logic_vector(3 downto 0);
        signal cfg_addr  : out std_logic_vector(7 downto 0);
        signal cfg_wdata : out std_logic_vector(31 downto 0);
        signal cfg_be    : out std_logic_vector(3 downto 0);
        signal cfg_wen   : out std_logic
    ) is
    begin
        cfg_addr  <= addr;
        cfg_wdata <= data;
        cfg_be    <= strb;
        cfg_wen   <= '1';
        wait for 10 ns;
        cfg_wen   <= '0';
        cfg_be    <= (others => '0');
        wait for 10 ns;
    end procedure;

begin
    clk <= not clk after 5 ns;

    bar0_base <= bar0_base_64(31 downto 0);

    dut : entity work.pci_cfg_msix
        generic map (
            G_BAR0_MASK => x"FFFF0000"
        )
        port map (
            clk            => clk,
            rst            => rst,
            cfg_addr       => cfg_addr,
            cfg_wdata      => cfg_wdata,
            cfg_wen        => cfg_wen,
            cfg_ren        => '1',
            cfg_be         => cfg_be,
            cfg_rdata      => cfg_rdata,
            bar0_base      => bar0_base_64,
            bar0_enabled   => open,
            bar2_base      => open,
            bar2_enabled   => open,
            cmd_mem_en     => cmd_mem_en,
            bus_master_en  => cmd_bus_master,
            intx_disable   => intx_disable,
            msix_enable    => open,
            msix_func_mask => open,
            irq_pending    => '0'
        );

    stim : process
    begin
        rst <= '1';
        wait for 20 ns;
        rst <= '0';
        wait for 10 ns;

        -- Vendor/Device read
        cfg_addr <= PCI_CFG_VENDOR_DEVICE;
        wait for 10 ns;
        check(cfg_rdata(15 downto 0) = PCI_VENDOR_ID, "Vendor ID");
        check(cfg_rdata(31 downto 16) = PCI_DEVICE_ID, "Device ID");

        -- Command register write
        cfg_write(PCI_CFG_COMMAND_STATUS, x"00000006", "0011",
                  cfg_addr, cfg_wdata, cfg_be, cfg_wen);
        cfg_addr <= PCI_CFG_COMMAND_STATUS;
        wait for 10 ns;
        check(cfg_rdata(1) = '1', "MEM enable");
        check(cfg_rdata(2) = '1', "Bus master enable");

        -- BAR0 write/read
        cfg_write(PCI_CFG_BAR0, x"80000000", "1111",
                  cfg_addr, cfg_wdata, cfg_be, cfg_wen);
        cfg_addr <= PCI_CFG_BAR0;
        wait for 10 ns;
        check(cfg_rdata = x"80000000", "BAR0 readback");
        check(bar0_base = x"80000000", "BAR0 base output");

        report "=== ALL PCI CFG TESTS PASSED ===" severity note;
        wait for 10 ns;
        std.env.stop(0);
    end process;
end architecture;

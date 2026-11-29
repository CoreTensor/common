-- SPDX-FileCopyrightText: 2026 CoreTensor Inc.
-- SPDX-License-Identifier: CERN-OHL-P-2.0
--
-- pci_cfg_msix.vhd
-- Standard: VHDL-2008
-- Generic PCI Type 0 config space with optional MSI-X and PM capabilities.
-- Replaces per-device pci_*_cfg.vhd implementations.
--
-- Features controlled via generics:
--   BAR0 (32 or 64-bit), optional BAR2 (32 or 64-bit)
--   MSI-X capability (configurable vector count, table/PBA offsets)
--   Power Management capability
--   Flexible capability chain ordering

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

use work.safe_numeric_pkg.all;

entity pci_cfg_msix is
    generic (
        -- Device identification
        G_VENDOR_ID         : std_logic_vector(15 downto 0) := x"1234";
        G_DEVICE_ID         : std_logic_vector(15 downto 0) := x"5678";
        G_REVISION          : std_logic_vector(7 downto 0)  := x"01";
        G_CLASS_CODE        : std_logic_vector(23 downto 0) := x"0C0330";
        G_SUBSYS_VENDOR     : std_logic_vector(15 downto 0) := x"1234";
        G_SUBSYS_ID         : std_logic_vector(15 downto 0) := x"0001";

        -- BAR0 configuration (0 = no BAR)
        G_BAR0_MASK         : std_logic_vector(31 downto 0) := x"00000000";
        G_BAR0_IS_64BIT     : boolean := false;

        -- BAR2 configuration (optional, 0 = disabled)
        G_BAR2_MASK         : std_logic_vector(31 downto 0) := x"00000000";
        G_BAR2_IS_64BIT     : boolean := false;

        -- MSI-X (0 = no MSI-X)
        G_NUM_MSIX_VECTORS  : natural := 0;
        G_MSIX_CAP_OFFSET   : natural := 16#50#;
        G_MSIX_NEXT_CAP     : natural := 0;
        G_MSIX_TABLE_OFFSET : natural := 16#2000#;
        G_MSIX_PBA_OFFSET   : natural := 16#3000#;

        -- Power Management (false = no PM cap)
        G_HAS_PM_CAP        : boolean := false;
        G_PM_CAP_OFFSET     : natural := 16#60#;
        G_PM_NEXT_CAP       : natural := 0;

        -- First capability pointer (0 = no caps)
        G_CAP_PTR           : natural := 0
    );
    port (
        clk   : in  std_logic;
        rst   : in  std_logic;

        -- Config space access (byte-addressed, DWORD-aligned)
        cfg_addr  : in  std_logic_vector(7 downto 0);
        cfg_wdata : in  std_logic_vector(31 downto 0);
        cfg_wen   : in  std_logic;
        cfg_ren   : in  std_logic;
        cfg_be    : in  std_logic_vector(3 downto 0);
        cfg_rdata : out std_logic_vector(31 downto 0);

        -- BAR0 output (64-bit, upper 32 zero if 32-bit BAR)
        bar0_base    : out std_logic_vector(63 downto 0);
        bar0_enabled : out std_logic;

        -- BAR2 output (64-bit, all zero if disabled)
        bar2_base    : out std_logic_vector(63 downto 0);
        bar2_enabled : out std_logic;

        -- Command register outputs
        cmd_mem_en    : out std_logic;
        bus_master_en : out std_logic;
        intx_disable  : out std_logic;

        -- MSI-X control (active only when G_NUM_MSIX_VECTORS > 0)
        msix_enable    : out std_logic;
        msix_func_mask : out std_logic;

        -- Interrupt status feedback
        irq_pending : in  std_logic
    );
end entity pci_cfg_msix;

architecture rtl of pci_cfg_msix is

    ---------------------------------------------------------------------------
    -- Standard PCI Type 0 config space offsets
    ---------------------------------------------------------------------------
    constant CFG_VENDOR_ID   : natural := 16#00#;
    constant CFG_COMMAND     : natural := 16#04#;
    constant CFG_REV_CLASS   : natural := 16#08#;
    constant CFG_CACHE_HDR   : natural := 16#0C#;
    constant CFG_BAR0        : natural := 16#10#;
    constant CFG_BAR1        : natural := 16#14#;
    constant CFG_BAR2        : natural := 16#18#;
    constant CFG_BAR3        : natural := 16#1C#;
    constant CFG_BAR4        : natural := 16#20#;
    constant CFG_BAR5        : natural := 16#24#;
    constant CFG_SUBSYS      : natural := 16#2C#;
    constant CFG_CAP_PTR     : natural := 16#34#;
    constant CFG_INT_LINE    : natural := 16#3C#;

    -- Capability IDs
    constant PM_CAP_ID   : std_logic_vector(7 downto 0) := x"01";
    constant MSIX_CAP_ID : std_logic_vector(7 downto 0) := x"11";

    -- BAR type bits: [0]=IO, [2:1]=type(00=32,10=64), [3]=prefetch
    function bar_type(is_64 : boolean) return std_logic_vector is
    begin
        if is_64 then return "0100"; else return "0000"; end if;
    end function;
    constant BAR0_TYPE_BITS : std_logic_vector(3 downto 0) := bar_type(G_BAR0_IS_64BIT);
    constant BAR2_TYPE_BITS : std_logic_vector(3 downto 0) := bar_type(G_BAR2_IS_64BIT);

    -- Status register: capability list present when we have capabilities
    constant HAS_CAPS : boolean := (G_CAP_PTR /= 0);

    ---------------------------------------------------------------------------
    -- Registers
    ---------------------------------------------------------------------------
    signal reg_command   : std_logic_vector(15 downto 0) := (others => '0');
    signal reg_bar0_lo   : std_logic_vector(31 downto 0) := (others => '0');
    signal reg_bar0_hi   : std_logic_vector(31 downto 0) := (others => '0');
    signal reg_bar2_lo   : std_logic_vector(31 downto 0) := (others => '0');
    signal reg_bar2_hi   : std_logic_vector(31 downto 0) := (others => '0');
    signal reg_int_line  : std_logic_vector(7 downto 0)  := x"00";
    signal msix_ctrl     : std_logic_vector(15 downto 0) := (others => '0');
    signal reg_pmcsr     : std_logic_vector(1 downto 0)  := "00";
    signal rdata_r       : std_logic_vector(31 downto 0) := (others => '0');

    -- Status register (combinational)
    signal reg_status : std_logic_vector(15 downto 0);

begin

    ---------------------------------------------------------------------------
    -- Output Assignments
    ---------------------------------------------------------------------------
    cfg_rdata <= rdata_r;

    -- Command outputs
    cmd_mem_en    <= reg_command(1);
    bus_master_en <= reg_command(2);
    intx_disable  <= reg_command(10);

    -- BAR0 base: apply mask, upper 32 from bar0_hi if 64-bit
    gen_bar0_64 : if G_BAR0_MASK /= x"00000000" and G_BAR0_IS_64BIT generate
        bar0_base <= reg_bar0_hi & (reg_bar0_lo and G_BAR0_MASK);
    end generate;
    gen_bar0_32 : if G_BAR0_MASK /= x"00000000" and not G_BAR0_IS_64BIT generate
        bar0_base <= x"00000000" & (reg_bar0_lo and G_BAR0_MASK);
    end generate;
    gen_bar0_none : if G_BAR0_MASK = x"00000000" generate
        bar0_base <= (others => '0');
    end generate;
    bar0_enabled <= reg_command(1) when G_BAR0_MASK /= x"00000000" else '0';

    -- BAR2 base
    gen_bar2_64 : if G_BAR2_MASK /= x"00000000" and G_BAR2_IS_64BIT generate
        bar2_base <= reg_bar2_hi & (reg_bar2_lo and G_BAR2_MASK);
    end generate;
    gen_bar2_32 : if G_BAR2_MASK /= x"00000000" and not G_BAR2_IS_64BIT generate
        bar2_base <= x"00000000" & (reg_bar2_lo and G_BAR2_MASK);
    end generate;
    gen_bar2_none : if G_BAR2_MASK = x"00000000" generate
        bar2_base <= (others => '0');
    end generate;
    bar2_enabled <= reg_command(1) when G_BAR2_MASK /= x"00000000" else '0';

    -- MSI-X outputs
    msix_enable    <= msix_ctrl(15) when G_NUM_MSIX_VECTORS > 0 else '0';
    msix_func_mask <= msix_ctrl(14) when G_NUM_MSIX_VECTORS > 0 else '0';

    -- Status register: bit 4 = Capabilities List, bit 3 = Interrupt Status
    reg_status <= "00000000000" & '1' & irq_pending & "000" when HAS_CAPS else
                  "00000000000" & '0' & irq_pending & "000";

    -- MSI-X control reset value: table size = NUM_VECTORS-1
    -- msix_ctrl(10:0) = table_size, (14) = func_mask, (15) = enable

    ---------------------------------------------------------------------------
    -- Config Space Read/Write
    ---------------------------------------------------------------------------
    process(clk)
        variable addr_v : natural;
    begin
        if rising_edge(clk) then
            if rst = '1' then
                reg_command  <= (others => '0');
                reg_bar0_lo  <= (others => '0');
                reg_bar0_hi  <= (others => '0');
                reg_bar2_lo  <= (others => '0');
                reg_bar2_hi  <= (others => '0');
                reg_int_line <= x"00";
                reg_pmcsr    <= "00";
                rdata_r      <= (others => '0');
                -- MSI-X control: table size in bits 10:0, rest clear
                if G_NUM_MSIX_VECTORS > 0 then
                    msix_ctrl <= std_logic_vector(to_unsigned(G_NUM_MSIX_VECTORS - 1, 16));
                else
                    msix_ctrl <= (others => '0');
                end if;
            else
                addr_v := safe_to_nat(unsigned(cfg_addr(7 downto 2) & "00"));

                ---------------------------------------------------------------
                -- Read
                ---------------------------------------------------------------
                if cfg_ren = '1' then
                    case addr_v is
                        when CFG_VENDOR_ID =>
                            rdata_r <= G_DEVICE_ID & G_VENDOR_ID;

                        when CFG_COMMAND =>
                            rdata_r <= reg_status & reg_command;

                        when CFG_REV_CLASS =>
                            rdata_r <= G_CLASS_CODE & G_REVISION;

                        when CFG_CACHE_HDR =>
                            rdata_r <= x"00" & x"00" & x"00" & x"00";

                        when CFG_BAR0 =>
                            if G_BAR0_MASK /= x"00000000" then
                                rdata_r <= (reg_bar0_lo and G_BAR0_MASK) or
                                           (x"0000000" & BAR0_TYPE_BITS);
                            else
                                rdata_r <= (others => '0');
                            end if;

                        when CFG_BAR1 =>
                            if G_BAR0_IS_64BIT and G_BAR0_MASK /= x"00000000" then
                                rdata_r <= reg_bar0_hi;
                            else
                                rdata_r <= (others => '0');
                            end if;

                        when CFG_BAR2 =>
                            if G_BAR2_MASK /= x"00000000" then
                                rdata_r <= (reg_bar2_lo and G_BAR2_MASK) or
                                           (x"0000000" & BAR2_TYPE_BITS);
                            else
                                rdata_r <= (others => '0');
                            end if;

                        when CFG_BAR3 =>
                            if G_BAR2_IS_64BIT and G_BAR2_MASK /= x"00000000" then
                                rdata_r <= reg_bar2_hi;
                            else
                                rdata_r <= (others => '0');
                            end if;

                        when CFG_BAR4 | CFG_BAR5 =>
                            rdata_r <= (others => '0');

                        when CFG_SUBSYS =>
                            rdata_r <= G_SUBSYS_ID & G_SUBSYS_VENDOR;

                        when CFG_CAP_PTR =>
                            rdata_r <= x"000000" &
                                std_logic_vector(to_unsigned(G_CAP_PTR, 8));

                        when CFG_INT_LINE =>
                            rdata_r <= x"0000" & x"01" & reg_int_line;

                        when others =>
                            rdata_r <= (others => '0');

                            -- MSI-X capability registers
                            if G_NUM_MSIX_VECTORS > 0 then
                                if addr_v = G_MSIX_CAP_OFFSET then
                                    rdata_r <= msix_ctrl &
                                        std_logic_vector(to_unsigned(G_MSIX_NEXT_CAP, 8)) &
                                        MSIX_CAP_ID;
                                elsif addr_v = G_MSIX_CAP_OFFSET + 4 then
                                    rdata_r <= std_logic_vector(to_unsigned(G_MSIX_TABLE_OFFSET, 32));
                                elsif addr_v = G_MSIX_CAP_OFFSET + 8 then
                                    rdata_r <= std_logic_vector(to_unsigned(G_MSIX_PBA_OFFSET, 32));
                                end if;
                            end if;

                            -- PM capability registers
                            if G_HAS_PM_CAP then
                                if addr_v = G_PM_CAP_OFFSET then
                                    rdata_r <= x"0003" &
                                        std_logic_vector(to_unsigned(G_PM_NEXT_CAP, 8)) &
                                        PM_CAP_ID;
                                elsif addr_v = G_PM_CAP_OFFSET + 4 then
                                    rdata_r <= x"0000000" & "00" & reg_pmcsr;
                                end if;
                            end if;
                    end case;
                end if;

                ---------------------------------------------------------------
                -- Write
                ---------------------------------------------------------------
                if cfg_wen = '1' then
                    case addr_v is
                        when CFG_COMMAND =>
                            if cfg_be(0) = '1' then
                                reg_command(7 downto 0) <= cfg_wdata(7 downto 0);
                            end if;
                            if cfg_be(1) = '1' then
                                reg_command(15 downto 8) <= cfg_wdata(15 downto 8);
                            end if;

                        when CFG_BAR0 =>
                            if G_BAR0_MASK /= x"00000000" then
                                if cfg_wdata = x"FFFFFFFF" then
                                    reg_bar0_lo <= G_BAR0_MASK or
                                                   (x"0000000" & BAR0_TYPE_BITS);
                                else
                                    reg_bar0_lo <= (cfg_wdata and G_BAR0_MASK) or
                                                   (x"0000000" & BAR0_TYPE_BITS);
                                end if;
                            end if;

                        when CFG_BAR1 =>
                            if G_BAR0_IS_64BIT and G_BAR0_MASK /= x"00000000" then
                                if cfg_wdata = x"FFFFFFFF" then
                                    reg_bar0_hi <= x"FFFFFFFF";
                                else
                                    reg_bar0_hi <= cfg_wdata;
                                end if;
                            end if;

                        when CFG_BAR2 =>
                            if G_BAR2_MASK /= x"00000000" then
                                if cfg_wdata = x"FFFFFFFF" then
                                    reg_bar2_lo <= G_BAR2_MASK or
                                                   (x"0000000" & BAR2_TYPE_BITS);
                                else
                                    reg_bar2_lo <= (cfg_wdata and G_BAR2_MASK) or
                                                   (x"0000000" & BAR2_TYPE_BITS);
                                end if;
                            end if;

                        when CFG_BAR3 =>
                            if G_BAR2_IS_64BIT and G_BAR2_MASK /= x"00000000" then
                                if cfg_wdata = x"FFFFFFFF" then
                                    reg_bar2_hi <= x"FFFFFFFF";
                                else
                                    reg_bar2_hi <= cfg_wdata;
                                end if;
                            end if;

                        when CFG_INT_LINE =>
                            if cfg_be(0) = '1' then
                                reg_int_line <= cfg_wdata(7 downto 0);
                            end if;

                        when others =>
                            -- MSI-X control write
                            if G_NUM_MSIX_VECTORS > 0 and addr_v = G_MSIX_CAP_OFFSET then
                                if cfg_be(2) = '1' then
                                    msix_ctrl(7 downto 0) <= cfg_wdata(23 downto 16);
                                end if;
                                if cfg_be(3) = '1' then
                                    msix_ctrl(15) <= cfg_wdata(31);
                                    msix_ctrl(14) <= cfg_wdata(30);
                                end if;
                            end if;

                            -- PM PMCSR write
                            if G_HAS_PM_CAP and addr_v = G_PM_CAP_OFFSET + 4 then
                                if cfg_be(0) = '1' then
                                    reg_pmcsr <= cfg_wdata(1 downto 0);
                                end if;
                            end if;
                    end case;
                end if;
            end if;
        end if;
    end process;

end architecture rtl;

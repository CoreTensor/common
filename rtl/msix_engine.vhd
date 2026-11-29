-- SPDX-FileCopyrightText: 2026 CoreTensor Inc.
-- SPDX-License-Identifier: CERN-OHL-P-2.0
--
-- msix_engine.vhd
-- Standard: VHDL-2008
-- Unified MSI-X interrupt engine for all PCI devices
-- Parameterized by NUM_VECTORS; stores MSI-X table + PBA in registers.
-- Delivers MSI-X messages via AXI4-Lite master (32-bit address).
-- Reference: PCI Express 3.0, MSI-X Capability Structure

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

use work.axi4lite_pkg.all;
use work.safe_numeric_pkg.all;

entity msix_engine is
    generic (
        NUM_VECTORS : positive := 1
    );
    port (
        clk             : in  std_logic;
        rst             : in  std_logic;

        -- MSI-X enable from PCIe config
        msix_enable     : in  std_logic;
        msix_func_mask  : in  std_logic;

        -- MSI-X table access (from BAR0 MMIO)
        tbl_addr        : in  std_logic_vector(7 downto 0);
        tbl_wr_en       : in  std_logic;
        tbl_wr_data     : in  std_logic_vector(31 downto 0);
        tbl_rd_data     : out std_logic_vector(31 downto 0);

        -- PBA access (read-only)
        pba_rd_data     : out std_logic_vector(31 downto 0);

        -- Interrupt request/acknowledge per vector
        irq_req         : in  std_logic_vector(NUM_VECTORS - 1 downto 0);
        irq_ack         : out std_logic_vector(NUM_VECTORS - 1 downto 0);

        -- AXI4-Lite master for MSI-X writes
        m_axi_out       : out axi4lite_master_out_t;
        m_axi_in        : in  axi4lite_master_in_t
    );
end entity msix_engine;

architecture rtl of msix_engine is

    -- MSI-X table entry (16 bytes each per PCI spec)
    type msix_entry_t is record
        addr_lo : std_logic_vector(31 downto 0);
        addr_hi : std_logic_vector(31 downto 0);
        data    : std_logic_vector(31 downto 0);
        masked  : std_logic;
    end record;

    type msix_table_t is array (0 to NUM_VECTORS - 1) of msix_entry_t;
    signal msix_table : msix_table_t := (others => (
        addr_lo => (others => '0'),
        addr_hi => (others => '0'),
        data    => (others => '0'),
        masked  => '1'
    ));

    -- Pending bit array
    signal pba : std_logic_vector(NUM_VECTORS - 1 downto 0) := (others => '0');

    -- IRQ delivery state machine
    type irq_state_t is (ST_IDLE, ST_ADDR, ST_DATA, ST_RESP);
    signal state : irq_state_t := ST_IDLE;

    -- Current vector being delivered
    function vec_bits return natural is
    begin
        if NUM_VECTORS = 1 then return 1;
        else
            for i in 1 to 31 loop
                if 2**i >= NUM_VECTORS then return i; end if;
            end loop;
            return 5;
        end if;
    end function;

    signal cur_vector    : unsigned(vec_bits - 1 downto 0) := (others => '0');
    signal pending_mask  : std_logic_vector(NUM_VECTORS - 1 downto 0) := (others => '0');

    -- Table address decode
    signal tbl_entry_idx : unsigned(3 downto 0);
    signal tbl_entry_off : unsigned(1 downto 0);

    -- AXI master output signals (decomposed — GHDL synthesis workaround)
    signal mo_awaddr  : std_logic_vector(31 downto 0) := (others => '0');
    signal mo_awvalid : std_logic := '0';
    signal mo_awprot  : std_logic_vector(2 downto 0) := (others => '0');
    signal mo_wdata   : std_logic_vector(31 downto 0) := (others => '0');
    signal mo_wstrb   : std_logic_vector(3 downto 0) := (others => '0');
    signal mo_wvalid  : std_logic := '0';
    signal mo_bready  : std_logic := '0';

    -- Safe integer conversion (avoid X-propagation in simulation)
    function safe_to_int(v : unsigned) return natural is
    begin
        for i in v'range loop
            case v(i) is
                when '0' | '1' | 'L' | 'H' => null;
                when others => return 0;
            end case;
        end loop;
        return to_integer(v);
    end function;

begin

    m_axi_out <= (awaddr  => mo_awaddr, awvalid => mo_awvalid,
                   awprot  => mo_awprot, wdata => mo_wdata,
                   wstrb   => mo_wstrb, wvalid => mo_wvalid,
                   bready  => mo_bready,
                   araddr  => (others => '0'), arvalid => '0',
                   arprot  => (others => '0'), rready => '0');

    tbl_entry_idx <= unsigned(tbl_addr(7 downto 4));
    tbl_entry_off <= unsigned(tbl_addr(3 downto 2));

    pba_rd_data <= (31 downto NUM_VECTORS => '0') & pba;

    -- Table read (combinational)
    process(tbl_entry_idx, tbl_entry_off, msix_table)
        variable idx : integer;
    begin
        tbl_rd_data <= (others => '0');
        idx := safe_to_int(tbl_entry_idx);

        if idx < NUM_VECTORS then
            case tbl_entry_off is
                when "00" => tbl_rd_data <= msix_table(idx).addr_lo;
                when "01" => tbl_rd_data <= msix_table(idx).addr_hi;
                when "10" => tbl_rd_data <= msix_table(idx).data;
                when "11" => tbl_rd_data <= (0 => msix_table(idx).masked, others => '0');
                when others => null;
            end case;
        end if;
    end process;

    -- Table write
    process(clk)
        variable idx : integer;
    begin
        if rising_edge(clk) then
            if rst = '1' then
                msix_table <= (others => (
                    addr_lo => (others => '0'),
                    addr_hi => (others => '0'),
                    data    => (others => '0'),
                    masked  => '1'
                ));
            elsif tbl_wr_en = '1' then
                idx := safe_to_nat(tbl_entry_idx);
                if idx < NUM_VECTORS then
                    case tbl_entry_off is
                        when "00" => msix_table(idx).addr_lo <= tbl_wr_data;
                        when "01" => msix_table(idx).addr_hi <= tbl_wr_data;
                        when "10" => msix_table(idx).data    <= tbl_wr_data;
                        when "11" => msix_table(idx).masked  <= tbl_wr_data(0);
                        when others => null;
                    end case;
                end if;
            end if;
        end if;
    end process;

    -- IRQ delivery state machine
    process(clk)
        variable found : boolean;
    begin
        if rising_edge(clk) then
            if rst = '1' then
                state        <= ST_IDLE;
                cur_vector   <= (others => '0');
                pending_mask <= (others => '0');
                pba          <= (others => '0');
                irq_ack      <= (others => '0');
                mo_awaddr  <= (others => '0');
                mo_awvalid <= '0';
                mo_awprot  <= (others => '0');
                mo_wdata   <= (others => '0');
                mo_wstrb   <= (others => '0');
                mo_wvalid  <= '0';
                mo_bready  <= '0';
            else
                irq_ack <= (others => '0');

                -- Capture new IRQ requests
                for i in 0 to NUM_VECTORS - 1 loop
                    if irq_req(i) = '1' then
                        pending_mask(i) <= '1';
                        pba(i) <= '1';
                    end if;
                end loop;

                case state is
                    when ST_IDLE =>
                        mo_awvalid <= '0';
                        mo_wvalid  <= '0';
                        mo_bready  <= '0';

                        if msix_enable = '1' and msix_func_mask = '0' then
                            found := false;
                            for i in 0 to NUM_VECTORS - 1 loop
                                if pending_mask(i) = '1' and
                                   msix_table(i).masked = '0' and not found then
                                    cur_vector <= to_unsigned(i, vec_bits);
                                    found := true;
                                end if;
                            end loop;

                            if found then
                                state <= ST_ADDR;
                            end if;
                        end if;

                    when ST_ADDR =>
                        mo_awaddr  <= msix_table(safe_to_nat(cur_vector)).addr_lo;
                        mo_awvalid <= '1';
                        mo_awprot  <= "000";

                        if mo_awvalid = '1' and m_axi_in.awready = '1' then
                            mo_awvalid <= '0';
                            state <= ST_DATA;
                        end if;

                    when ST_DATA =>
                        mo_wdata  <= msix_table(safe_to_nat(cur_vector)).data;
                        mo_wstrb  <= "1111";
                        mo_wvalid <= '1';

                        if mo_wvalid = '1' and m_axi_in.wready = '1' then
                            mo_wvalid <= '0';
                            state <= ST_RESP;
                        end if;

                    when ST_RESP =>
                        mo_bready <= '1';

                        if mo_bready = '1' and m_axi_in.bvalid = '1' then
                            mo_bready <= '0';
                            pending_mask(safe_to_nat(cur_vector)) <= '0';
                            pba(safe_to_nat(cur_vector)) <= '0';
                            irq_ack(safe_to_nat(cur_vector)) <= '1';
                            state <= ST_IDLE;
                        end if;

                    when others =>
                        state <= ST_IDLE;
                end case;
            end if;
        end if;
    end process;

end architecture rtl;

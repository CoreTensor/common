-- SPDX-FileCopyrightText: 2026 CoreTensor Inc.
-- SPDX-License-Identifier: CERN-OHL-P-2.0
--
-- eth_bram_axi_slave.vhd
-- Standard: VHDL-2008
-- BRAM-backed AXI4 slave with burst read/write support.
-- Byte-addressable SRAM, 128-bit (16 byte) AXI data bus.
-- Supports INCR bursts. DA port unchanged (byte-addressed, 1-cycle).
--
-- BRAM inference: dual SRAM copies (sram_da + sram_axi), each with
-- one write port and one sync read port -> 2 x DP16KD. Both copies
-- receive all writes (DA and AXI) to stay coherent.
--
-- Write priority: DA writes always win over AXI writes. The mux is
-- a concurrent assignment outside the FSM process, so no VHDL
-- last-assignment-wins contention.

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.axi4_pkg.all;

entity eth_bram_axi_slave is
    generic (
        G_ADDR_BITS : natural := 10  -- 2^10 = 1024 bytes
    );
    port (
        clk      : in  std_logic;
        rst      : in  std_logic;
        -- AXI4 slave interface (uses axi4_pkg types)
        axi_in   : in  axi4_m2s_t;
        axi_out  : out axi4_s2m_t;
        -- Direct access port (for FSM pre-loading/readback)
        da_addr  : in  std_logic_vector(G_ADDR_BITS - 1 downto 0);
        da_wdata : in  std_logic_vector(7 downto 0);
        da_wen   : in  std_logic;
        da_rdata : out std_logic_vector(7 downto 0)
    );
end entity eth_bram_axi_slave;

architecture rtl of eth_bram_axi_slave is

    type sram_t is array (0 to 2**G_ADDR_BITS - 1) of std_logic_vector(7 downto 0);
    signal sram_da  : sram_t := (others => x"00");
    signal sram_axi : sram_t := (others => x"00");

    type state_t is (ST_IDLE,
                     ST_RD_BURST, ST_RD_LAST, ST_RD_PRESENT,
                     ST_WR_BEAT, ST_WR_BYTES, ST_WR_RESP);
    signal state : state_t := ST_IDLE;

    -- Burst tracking
    signal burst_addr : unsigned(G_ADDR_BITS - 1 downto 0) := (others => '0');
    signal burst_len  : unsigned(7 downto 0) := (others => '0');
    signal beat_idx   : unsigned(7 downto 0) := (others => '0');
    signal byte_idx   : natural range 0 to 15 := 0;

    -- Latched write beat data for serialization
    signal wr_beat_data : std_logic_vector(127 downto 0) := (others => '0');
    signal wr_beat_strb : std_logic_vector(15 downto 0) := (others => '0');
    signal wr_beat_last : std_logic := '0';

    -- Read burst assembly: collect 16 bytes into 128-bit word
    signal rd_word : std_logic_vector(127 downto 0) := (others => '0');

    -- AXI output registers
    signal r_awready : std_logic := '0';
    signal r_wready  : std_logic := '0';
    signal r_bvalid  : std_logic := '0';
    signal r_bresp   : std_logic_vector(1 downto 0) := "00";
    signal r_arready : std_logic := '0';
    signal r_rvalid  : std_logic := '0';
    signal r_rdata   : std_logic_vector(127 downto 0) := (others => '0');
    signal r_rlast   : std_logic := '0';

    -- AXI write signals (driven by FSM, muxed with DA outside)
    signal axi_wr_en   : std_logic := '0';
    signal axi_wr_addr : unsigned(G_ADDR_BITS - 1 downto 0) := (others => '0');
    signal axi_wr_data : std_logic_vector(7 downto 0) := (others => '0');

    -- Merged write port (DA priority over AXI, concurrent mux)
    signal wr_en   : std_logic;
    signal wr_addr : unsigned(G_ADDR_BITS - 1 downto 0);
    signal wr_data : std_logic_vector(7 downto 0);

    -- BRAM read outputs
    signal da_bram_rdata  : std_logic_vector(7 downto 0);
    signal axi_bram_rdata : std_logic_vector(7 downto 0);

    -- AXI read address (driven by FSM)
    signal axi_rd_addr : unsigned(G_ADDR_BITS - 1 downto 0) := (others => '0');

begin

    -- Write port mux: DA has priority over AXI (concurrent, not in FSM)
    wr_en   <= da_wen      when da_wen = '1' else axi_wr_en;
    wr_addr <= unsigned(da_addr) when da_wen = '1' else axi_wr_addr;
    wr_data <= da_wdata    when da_wen = '1' else axi_wr_data;

    -- BRAM process A: DA port (write + sync read)
    p_bram_da : process(clk)
    begin
        if rising_edge(clk) then
            if wr_en = '1' then
                sram_da(to_integer(wr_addr)) <= wr_data;
            end if;
            da_bram_rdata <= sram_da(to_integer(unsigned(da_addr)));
        end if;
    end process;

    -- BRAM process B: AXI port (write + sync read)
    p_bram_axi : process(clk)
    begin
        if rising_edge(clk) then
            if wr_en = '1' then
                sram_axi(to_integer(wr_addr)) <= wr_data;
            end if;
            axi_bram_rdata <= sram_axi(to_integer(axi_rd_addr));
        end if;
    end process;

    -- DA read output
    da_rdata <= da_bram_rdata;

    -- AXI output assignments
    axi_out.awready <= r_awready;
    axi_out.wready  <= r_wready;
    axi_out.bid     <= (others => '0');
    axi_out.bresp   <= r_bresp;
    axi_out.bvalid  <= r_bvalid;
    axi_out.arready <= r_arready;
    axi_out.rid     <= (others => '0');
    axi_out.rdata   <= r_rdata;
    axi_out.rresp   <= AXI_RESP_OKAY;
    axi_out.rlast   <= r_rlast;
    axi_out.rvalid  <= r_rvalid;

    -- Main FSM
    process(clk)
    begin
        if rising_edge(clk) then
            -- Default: no AXI write
            axi_wr_en <= '0';

            if rst = '1' then
                state       <= ST_IDLE;
                r_awready   <= '0';
                r_wready    <= '0';
                r_bvalid    <= '0';
                r_bresp     <= "00";
                r_arready   <= '0';
                r_rvalid    <= '0';
                r_rdata     <= (others => '0');
                r_rlast     <= '0';
                burst_addr  <= (others => '0');
                burst_len   <= (others => '0');
                beat_idx    <= (others => '0');
                byte_idx    <= 0;
                rd_word     <= (others => '0');
                axi_rd_addr <= (others => '0');
                wr_beat_data <= (others => '0');
                wr_beat_strb <= (others => '0');
                wr_beat_last <= '0';
            else
                -- Defaults
                r_awready <= '0';
                r_arready <= '0';

                case state is

                    when ST_IDLE =>
                        r_rvalid  <= '0';
                        r_rlast   <= '0';
                        r_bvalid  <= '0';
                        r_wready  <= '0';
                        r_awready <= '1';
                        r_arready <= '1';

                        if axi_in.arvalid = '1' then
                            -- Start read burst
                            burst_addr <= unsigned(axi_in.araddr(G_ADDR_BITS - 1 downto 0));
                            burst_len  <= unsigned(axi_in.arlen);
                            beat_idx   <= (others => '0');
                            byte_idx   <= 0;
                            r_arready  <= '1';
                            r_awready  <= '0';
                            -- Prime first BRAM read
                            axi_rd_addr <= unsigned(axi_in.araddr(G_ADDR_BITS - 1 downto 0));
                            state <= ST_RD_BURST;

                        elsif axi_in.awvalid = '1' then
                            -- Start write burst
                            burst_addr <= unsigned(axi_in.awaddr(G_ADDR_BITS - 1 downto 0));
                            burst_len  <= unsigned(axi_in.awlen);
                            beat_idx   <= (others => '0');
                            r_awready  <= '1';
                            r_arready  <= '0';
                            r_wready   <= '1';
                            state      <= ST_WR_BEAT;
                        end if;

                    when ST_RD_BURST =>
                        -- Read 16 bytes from SRAM one at a time, assemble 128-bit word.
                        -- axi_bram_rdata has 1-cycle latency, so byte_idx=0 is the
                        -- priming cycle (no valid data yet).
                        if byte_idx = 0 then
                            -- BRAM was primed last cycle; advance to byte 1
                            axi_rd_addr <= burst_addr + 1;
                            byte_idx <= 1;
                        elsif byte_idx <= 14 then
                            -- Latch previous byte into rd_word
                            case byte_idx is
                                when 1  => rd_word(  7 downto   0) <= axi_bram_rdata;
                                when 2  => rd_word( 15 downto   8) <= axi_bram_rdata;
                                when 3  => rd_word( 23 downto  16) <= axi_bram_rdata;
                                when 4  => rd_word( 31 downto  24) <= axi_bram_rdata;
                                when 5  => rd_word( 39 downto  32) <= axi_bram_rdata;
                                when 6  => rd_word( 47 downto  40) <= axi_bram_rdata;
                                when 7  => rd_word( 55 downto  48) <= axi_bram_rdata;
                                when 8  => rd_word( 63 downto  56) <= axi_bram_rdata;
                                when 9  => rd_word( 71 downto  64) <= axi_bram_rdata;
                                when 10 => rd_word( 79 downto  72) <= axi_bram_rdata;
                                when 11 => rd_word( 87 downto  80) <= axi_bram_rdata;
                                when 12 => rd_word( 95 downto  88) <= axi_bram_rdata;
                                when 13 => rd_word(103 downto  96) <= axi_bram_rdata;
                                when 14 => rd_word(111 downto 104) <= axi_bram_rdata;
                                when others => null;
                            end case;
                            -- Issue next BRAM read address
                            axi_rd_addr <= burst_addr + to_unsigned(byte_idx + 1, G_ADDR_BITS);
                            byte_idx <= byte_idx + 1;
                        else
                            -- byte_idx = 15: latch byte 14, then go to ST_RD_LAST
                            -- where byte 15 data will be available from BRAM pipeline
                            rd_word(119 downto 112) <= axi_bram_rdata;
                            state <= ST_RD_LAST;
                        end if;

                    when ST_RD_LAST =>
                        -- Byte 15 data now available from BRAM pipeline
                        rd_word(127 downto 120) <= axi_bram_rdata;
                        r_rdata  <= axi_bram_rdata & rd_word(119 downto 0);
                        r_rvalid <= '1';
                        if beat_idx = burst_len then
                            r_rlast <= '1';
                        else
                            r_rlast <= '0';
                        end if;
                        state <= ST_RD_PRESENT;

                    when ST_RD_PRESENT =>
                        -- Hold rvalid until rready
                        r_rvalid <= '1';
                        if axi_in.rready = '1' then
                            r_rvalid <= '0';
                            if r_rlast = '1' then
                                r_rlast <= '0';
                                state   <= ST_IDLE;
                            else
                                -- Next beat
                                beat_idx   <= beat_idx + 1;
                                burst_addr <= burst_addr + 16;
                                byte_idx   <= 0;
                                axi_rd_addr <= burst_addr + 16;
                                state      <= ST_RD_BURST;
                            end if;
                        end if;

                    when ST_WR_BEAT =>
                        r_wready <= '1';
                        if axi_in.wvalid = '1' then
                            -- Latch beat data for serialized write
                            wr_beat_data <= axi_in.wdata;
                            wr_beat_strb <= axi_in.wstrb;
                            wr_beat_last <= axi_in.wlast;
                            r_wready     <= '0';
                            byte_idx     <= 0;
                            state        <= ST_WR_BYTES;
                        end if;

                    when ST_WR_BYTES =>
                        -- Serialize 16 bytes from latched beat data (1 byte/cycle)
                        case byte_idx is
                            when 0  => if wr_beat_strb( 0) = '1' then axi_wr_en <= '1';
                                axi_wr_addr <= burst_addr; axi_wr_data <= wr_beat_data(  7 downto   0); end if;
                            when 1  => if wr_beat_strb( 1) = '1' then axi_wr_en <= '1';
                                axi_wr_addr <= burst_addr + 1; axi_wr_data <= wr_beat_data( 15 downto   8); end if;
                            when 2  => if wr_beat_strb( 2) = '1' then axi_wr_en <= '1';
                                axi_wr_addr <= burst_addr + 2; axi_wr_data <= wr_beat_data( 23 downto  16); end if;
                            when 3  => if wr_beat_strb( 3) = '1' then axi_wr_en <= '1';
                                axi_wr_addr <= burst_addr + 3; axi_wr_data <= wr_beat_data( 31 downto  24); end if;
                            when 4  => if wr_beat_strb( 4) = '1' then axi_wr_en <= '1';
                                axi_wr_addr <= burst_addr + 4; axi_wr_data <= wr_beat_data( 39 downto  32); end if;
                            when 5  => if wr_beat_strb( 5) = '1' then axi_wr_en <= '1';
                                axi_wr_addr <= burst_addr + 5; axi_wr_data <= wr_beat_data( 47 downto  40); end if;
                            when 6  => if wr_beat_strb( 6) = '1' then axi_wr_en <= '1';
                                axi_wr_addr <= burst_addr + 6; axi_wr_data <= wr_beat_data( 55 downto  48); end if;
                            when 7  => if wr_beat_strb( 7) = '1' then axi_wr_en <= '1';
                                axi_wr_addr <= burst_addr + 7; axi_wr_data <= wr_beat_data( 63 downto  56); end if;
                            when 8  => if wr_beat_strb( 8) = '1' then axi_wr_en <= '1';
                                axi_wr_addr <= burst_addr + 8; axi_wr_data <= wr_beat_data( 71 downto  64); end if;
                            when 9  => if wr_beat_strb( 9) = '1' then axi_wr_en <= '1';
                                axi_wr_addr <= burst_addr + 9; axi_wr_data <= wr_beat_data( 79 downto  72); end if;
                            when 10 => if wr_beat_strb(10) = '1' then axi_wr_en <= '1';
                                axi_wr_addr <= burst_addr + 10; axi_wr_data <= wr_beat_data( 87 downto  80); end if;
                            when 11 => if wr_beat_strb(11) = '1' then axi_wr_en <= '1';
                                axi_wr_addr <= burst_addr + 11; axi_wr_data <= wr_beat_data( 95 downto  88); end if;
                            when 12 => if wr_beat_strb(12) = '1' then axi_wr_en <= '1';
                                axi_wr_addr <= burst_addr + 12; axi_wr_data <= wr_beat_data(103 downto  96); end if;
                            when 13 => if wr_beat_strb(13) = '1' then axi_wr_en <= '1';
                                axi_wr_addr <= burst_addr + 13; axi_wr_data <= wr_beat_data(111 downto 104); end if;
                            when 14 => if wr_beat_strb(14) = '1' then axi_wr_en <= '1';
                                axi_wr_addr <= burst_addr + 14; axi_wr_data <= wr_beat_data(119 downto 112); end if;
                            when 15 => if wr_beat_strb(15) = '1' then axi_wr_en <= '1';
                                axi_wr_addr <= burst_addr + 15; axi_wr_data <= wr_beat_data(127 downto 120); end if;
                        end case;

                        if byte_idx = 15 then
                            -- All 16 bytes written
                            if wr_beat_last = '1' then
                                r_bvalid <= '1';
                                r_bresp  <= AXI_RESP_OKAY;
                                state    <= ST_WR_RESP;
                            else
                                beat_idx   <= beat_idx + 1;
                                burst_addr <= burst_addr + 16;
                                r_wready   <= '1';
                                state      <= ST_WR_BEAT;
                            end if;
                        else
                            byte_idx <= byte_idx + 1;
                        end if;

                    when ST_WR_RESP =>
                        r_bvalid <= '1';
                        if axi_in.bready = '1' then
                            r_bvalid <= '0';
                            state    <= ST_IDLE;
                        end if;

                end case;
            end if;
        end if;
    end process;

end architecture rtl;

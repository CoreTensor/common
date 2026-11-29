-- SPDX-FileCopyrightText: 2026 CoreTensor Inc.
-- SPDX-License-Identifier: CERN-OHL-P-2.0
--
-- dma_arbiter.vhd
-- Standard: VHDL-2008
-- Generic N-channel DMA arbiter: multiplexes read/write DMA channels to a
-- single AXI4 master interface. Supports round-robin or fixed-priority
-- arbitration modes. Uses record arrays from axi_dma_pkg.
--
-- Channel mapping for arbitration scan:
--   0 .. G_NUM_RD_CH-1            = read channels
--   G_NUM_RD_CH .. TOTAL_CH-1     = write channels
--
-- Fixed priority: lower index = higher priority.
-- Round-robin: fair scan from last granted channel.

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

use work.axi_dma_pkg.all;
use work.axi4_pkg.all;

entity dma_arbiter is
    generic (
        G_NUM_RD_CH   : positive := 2;
        G_NUM_WR_CH   : positive := 2;
        G_ROUND_ROBIN : boolean  := false
    );
    port (
        clk            : in  std_logic;
        rst            : in  std_logic;

        -- Read channels
        rd_req         : in  dma_rd_req_array_t(0 to G_NUM_RD_CH - 1);
        rd_resp        : out dma_rd_resp_array_t(0 to G_NUM_RD_CH - 1);
        rd_data_ready  : in  std_logic_vector(0 to G_NUM_RD_CH - 1)
                             := (others => '1');

        -- Write channels
        wr_req         : in  dma_wr_req_array_t(0 to G_NUM_WR_CH - 1);
        wr_data        : in  dma_wr_data_array_t(0 to G_NUM_WR_CH - 1);
        wr_resp        : out dma_wr_resp_array_t(0 to G_NUM_WR_CH - 1);
        wr_bresp_ready : in  std_logic_vector(0 to G_NUM_WR_CH - 1)
                             := (others => '1');

        -- AXI4 master
        m_axi_out      : out axi4_m2s_t;
        m_axi_in       : in  axi4_s2m_t;

        -- Error latch
        axi_error      : out std_logic
    );
end entity dma_arbiter;

architecture rtl of dma_arbiter is

    constant TOTAL_CH : positive := G_NUM_RD_CH + G_NUM_WR_CH;

    type arb_state_t is (
        ARB_IDLE,
        ARB_READ_AR,
        ARB_READ_DATA,
        ARB_WRITE_AW,
        ARB_WRITE_DATA,
        ARB_WRITE_RESP,
        ARB_WRITE_BRESP_FWD
    );

    signal state : arb_state_t := ARB_IDLE;

    signal active_rd_ch : natural range 0 to G_NUM_RD_CH - 1 := 0;
    signal active_wr_ch : natural range 0 to G_NUM_WR_CH - 1 := 0;

    signal cur_len      : unsigned(8 downto 0) := (others => '0');
    signal beats_remain : unsigned(8 downto 0) := (others => '0');

    signal axi_error_r : std_logic := '0';

    -- Round-robin grant pointer
    signal last_grant : unsigned(7 downto 0) := (others => '1');

    -- AXI output register — individual signals (GHDL synthesis workaround:
    -- driving a record + plain signals from one process corrupts outputs)
    signal mo_arvalid : std_logic := '0';
    signal mo_araddr  : std_logic_vector(63 downto 0) := (others => '0');
    signal mo_arlen   : std_logic_vector(7 downto 0) := (others => '0');
    signal mo_arsize  : std_logic_vector(2 downto 0) := "000";
    signal mo_arburst : std_logic_vector(1 downto 0) := "00";
    signal mo_awvalid : std_logic := '0';
    signal mo_awaddr  : std_logic_vector(63 downto 0) := (others => '0');
    signal mo_awlen   : std_logic_vector(7 downto 0) := (others => '0');
    signal mo_awsize  : std_logic_vector(2 downto 0) := "000";
    signal mo_awburst : std_logic_vector(1 downto 0) := "00";
    signal mo_wvalid  : std_logic := '0';
    signal mo_wdata   : std_logic_vector(127 downto 0) := (others => '0');
    signal mo_wstrb   : std_logic_vector(15 downto 0) := (others => '0');
    signal mo_wlast   : std_logic := '0';
    signal mo_rready  : std_logic := '0';
    signal mo_bready  : std_logic := '0';

    -- Read response — individual signal arrays (GHDL synthesis workaround)
    type data128_array_t is array (natural range <>) of
        std_logic_vector(127 downto 0);

    signal rr_ready       : std_logic_vector(0 to G_NUM_RD_CH - 1)
                                := (others => '0');
    signal rr_data_valid  : std_logic_vector(0 to G_NUM_RD_CH - 1)
                                := (others => '0');
    signal rr_data        : data128_array_t(0 to G_NUM_RD_CH - 1)
                                := (others => (others => '0'));
    signal rr_data_last   : std_logic_vector(0 to G_NUM_RD_CH - 1)
                                := (others => '0');
    signal rr_rresp_error : std_logic_vector(0 to G_NUM_RD_CH - 1)
                                := (others => '0');

    -- Write response — individual signal arrays (GHDL synthesis workaround)
    signal wr_req_ready_r   : std_logic_vector(0 to G_NUM_WR_CH - 1)
                                  := (others => '0');
    signal wr_data_ready_r  : std_logic_vector(0 to G_NUM_WR_CH - 1)
                                  := (others => '0');
    signal wr_bresp_valid_r : std_logic_vector(0 to G_NUM_WR_CH - 1)
                                  := (others => '0');
    signal wr_bresp_error_r : std_logic_vector(0 to G_NUM_WR_CH - 1)
                                  := (others => '0');

begin

    ---------------------------------------------------------------------------
    -- Concurrent record aggregation (GHDL workaround)
    ---------------------------------------------------------------------------
    m_axi_out.arvalid <= mo_arvalid;
    m_axi_out.araddr  <= mo_araddr;
    m_axi_out.arlen   <= mo_arlen;
    m_axi_out.arsize  <= mo_arsize;
    m_axi_out.arburst <= mo_arburst;
    m_axi_out.arid    <= (others => '0');
    m_axi_out.arlock  <= '0';
    m_axi_out.arcache <= (others => '0');
    m_axi_out.arprot  <= (others => '0');
    m_axi_out.arqos   <= (others => '0');
    m_axi_out.awvalid <= mo_awvalid;
    m_axi_out.awaddr  <= mo_awaddr;
    m_axi_out.awlen   <= mo_awlen;
    m_axi_out.awsize  <= mo_awsize;
    m_axi_out.awburst <= mo_awburst;
    m_axi_out.awid    <= (others => '0');
    m_axi_out.awlock  <= '0';
    m_axi_out.awcache <= (others => '0');
    m_axi_out.awprot  <= (others => '0');
    m_axi_out.awqos   <= (others => '0');
    m_axi_out.wvalid  <= mo_wvalid;
    m_axi_out.wdata   <= mo_wdata;
    m_axi_out.wstrb   <= mo_wstrb;
    m_axi_out.wlast   <= mo_wlast;
    m_axi_out.rready  <= mo_rready;
    m_axi_out.bready  <= mo_bready;

    -- Read response record aggregation
    gen_rd_resp : for i in 0 to G_NUM_RD_CH - 1 generate
        rd_resp(i).ready       <= rr_ready(i);
        rd_resp(i).data_valid  <= rr_data_valid(i);
        rd_resp(i).data        <= rr_data(i);
        rd_resp(i).data_last   <= rr_data_last(i);
        rd_resp(i).data_ready  <= '0';
        rd_resp(i).rresp_error <= rr_rresp_error(i);
    end generate;

    -- Write response record aggregation
    gen_wr_resp : for i in 0 to G_NUM_WR_CH - 1 generate
        wr_resp(i).req_ready   <= wr_req_ready_r(i);
        wr_resp(i).data_ready  <= wr_data_ready_r(i);
        wr_resp(i).bresp_valid <= wr_bresp_valid_r(i);
        wr_resp(i).bresp_error <= wr_bresp_error_r(i);
    end generate;

    axi_error <= axi_error_r;

    process(clk)
        variable check_v : unsigned(7 downto 0);
        variable ch_v    : natural;
        variable granted : boolean;
    begin
        if rising_edge(clk) then
            if rst = '1' then
                state        <= ARB_IDLE;
                active_rd_ch <= 0;
                active_wr_ch <= 0;
                cur_len      <= (others => '0');
                beats_remain <= (others => '0');
                axi_error_r  <= '0';
                last_grant   <= (others => '1');
                mo_arvalid   <= '0';
                mo_araddr    <= (others => '0');
                mo_arlen     <= (others => '0');
                mo_arsize    <= "000";
                mo_arburst   <= "00";
                mo_awvalid   <= '0';
                mo_awaddr    <= (others => '0');
                mo_awlen     <= (others => '0');
                mo_awsize    <= "000";
                mo_awburst   <= "00";
                mo_wvalid    <= '0';
                mo_wdata     <= (others => '0');
                mo_wstrb     <= (others => '0');
                mo_wlast     <= '0';
                mo_rready    <= '0';
                mo_bready    <= '0';
                rr_ready       <= (others => '0');
                rr_data_valid  <= (others => '0');
                rr_data        <= (others => (others => '0'));
                rr_data_last   <= (others => '0');
                rr_rresp_error <= (others => '0');
                wr_req_ready_r   <= (others => '0');
                wr_data_ready_r  <= (others => '0');
                wr_bresp_valid_r <= (others => '0');
                wr_bresp_error_r <= (others => '0');
            else
                -- Default: clear per-cycle pulse signals
                for i in 0 to G_NUM_RD_CH - 1 loop
                    rr_ready(i)       <= '0';
                    rr_data_valid(i)  <= '0';
                    rr_data_last(i)   <= '0';
                    rr_rresp_error(i) <= '0';
                end loop;
                for i in 0 to G_NUM_WR_CH - 1 loop
                    wr_req_ready_r(i)  <= '0';
                    wr_data_ready_r(i) <= '0';
                    -- bresp_valid/bresp_error NOT cleared here;
                    -- managed by WRITE_RESP/BRESP_FWD states
                end loop;

                case state is
                    ---------------------------------------------------
                    -- IDLE: Scan channels for pending requests
                    ---------------------------------------------------
                    when ARB_IDLE =>
                        mo_awvalid <= '0';
                        mo_arvalid <= '0';
                        mo_wvalid  <= '0';
                        mo_bready  <= '0';
                        mo_rready  <= '0';
                        granted := false;

                        for i in 0 to TOTAL_CH - 1 loop
                            if G_ROUND_ROBIN then
                                check_v := resize(last_grant + 1, 8)
                                           + to_unsigned(i, 8);
                                if check_v >= TOTAL_CH then
                                    check_v := check_v - TOTAL_CH;
                                end if;
                                if check_v >= TOTAL_CH then
                                    check_v := check_v - TOTAL_CH;
                                end if;
                            else
                                check_v := to_unsigned(i, 8);
                            end if;
                            ch_v := to_integer(check_v);

                            if not granted then
                                if ch_v < G_NUM_RD_CH then
                                    -- Read channel
                                    if rd_req(ch_v).valid = '1' then
                                        mo_araddr <= rd_req(ch_v).addr;
                                        cur_len      <= unsigned(
                                                          rd_req(ch_v).len);
                                        beats_remain <= unsigned(
                                                          rd_req(ch_v).len);
                                        active_rd_ch <= ch_v;
                                        rr_ready(ch_v) <= '1';
                                        last_grant <= check_v;
                                        state      <= ARB_READ_AR;
                                        granted    := true;
                                    end if;
                                else
                                    -- Write channel
                                    ch_v := ch_v - G_NUM_RD_CH;
                                    if wr_req(ch_v).valid = '1' then
                                        mo_awaddr <= wr_req(ch_v).addr;
                                        cur_len      <= unsigned(
                                                          wr_req(ch_v).len);
                                        beats_remain <= unsigned(
                                                          wr_req(ch_v).len);
                                        active_wr_ch <= ch_v;
                                        wr_req_ready_r(ch_v) <= '1';
                                        last_grant <= check_v;
                                        state      <= ARB_WRITE_AW;
                                        granted    := true;
                                    end if;
                                end if;
                            end if;
                        end loop;

                    ---------------------------------------------------
                    -- READ_AR: Issue AXI read address
                    ---------------------------------------------------
                    when ARB_READ_AR =>
                        mo_arlen   <= std_logic_vector(
                                             resize(cur_len - 1, 8));
                        mo_arsize  <= work.axi4_pkg.AXI_SIZE_16;
                        mo_arburst <= work.axi4_pkg.AXI_BURST_INCR;
                        mo_arvalid <= '1';

                        if mo_arvalid = '1' and
                           m_axi_in.arready = '1' then
                            mo_arvalid <= '0';
                            mo_rready  <= rd_data_ready(active_rd_ch);
                            state         <= ARB_READ_DATA;
                        end if;

                    ---------------------------------------------------
                    -- READ_DATA: Forward AXI read data
                    ---------------------------------------------------
                    when ARB_READ_DATA =>
                        mo_rready <= rd_data_ready(active_rd_ch);

                        if m_axi_in.rvalid = '1' and
                           mo_rready = '1' then
                            rr_data(active_rd_ch)
                                <= m_axi_in.rdata;
                            rr_data_valid(active_rd_ch) <= '1';
                            beats_remain <= beats_remain - 1;

                            if m_axi_in.rresp /=
                               work.axi4_pkg.AXI_RESP_OKAY then
                                axi_error_r <= '1';
                                rr_rresp_error(active_rd_ch)
                                    <= '1';
                            end if;

                            if m_axi_in.rlast = '1' or
                               beats_remain = 1 then
                                rr_data_last(active_rd_ch)
                                    <= '1';
                                mo_rready <= '0';
                                state <= ARB_IDLE;
                            end if;
                        end if;

                    ---------------------------------------------------
                    -- WRITE_AW: Issue AXI write address
                    ---------------------------------------------------
                    when ARB_WRITE_AW =>
                        mo_awlen   <= std_logic_vector(
                                             resize(cur_len - 1, 8));
                        mo_awsize  <= work.axi4_pkg.AXI_SIZE_16;
                        mo_awburst <= work.axi4_pkg.AXI_BURST_INCR;
                        mo_awvalid <= '1';

                        if mo_awvalid = '1' and
                           m_axi_in.awready = '1' then
                            mo_awvalid <= '0';
                            wr_data_ready_r(active_wr_ch) <= '1';
                            state <= ARB_WRITE_DATA;
                        end if;

                    ---------------------------------------------------
                    -- WRITE_DATA: Forward write data (wready-gated)
                    ---------------------------------------------------
                    when ARB_WRITE_DATA =>
                        if mo_wvalid = '0' or
                           m_axi_in.wready = '1' then
                            if wr_data(active_wr_ch).valid = '1' then
                                mo_wdata  <=
                                    wr_data(active_wr_ch).data;
                                mo_wstrb  <=
                                    wr_data(active_wr_ch).strb;
                                mo_wvalid <= '1';
                                beats_remain <= beats_remain - 1;

                                if wr_data(active_wr_ch).last = '1' or
                                   beats_remain = 1 then
                                    mo_wlast  <= '1';
                                    wr_data_ready_r(active_wr_ch)
                                        <= '1';
                                    state        <= ARB_WRITE_RESP;
                                else
                                    mo_wlast <= '0';
                                    wr_data_ready_r(active_wr_ch)
                                        <= '1';
                                end if;
                            else
                                mo_wvalid <= '0';
                                wr_data_ready_r(active_wr_ch)
                                    <= '1';
                            end if;
                        end if;

                    ---------------------------------------------------
                    -- WRITE_RESP: Complete last W beat, collect B resp
                    ---------------------------------------------------
                    when ARB_WRITE_RESP =>
                        -- Hold wvalid/wlast until slave accepts the
                        -- last beat; only then assert bready for bresp.
                        if mo_wvalid = '1' then
                            if m_axi_in.wready = '1' then
                                mo_wvalid <= '0';
                                mo_wlast  <= '0';
                                mo_bready <= '1';
                            end if;
                        else
                            mo_bready <= '1';
                            if m_axi_in.bvalid = '1' then
                                mo_bready <= '0';
                                wr_bresp_valid_r(active_wr_ch)
                                    <= '1';
                                if m_axi_in.bresp /=
                                   work.axi4_pkg.AXI_RESP_OKAY then
                                    axi_error_r <= '1';
                                    wr_bresp_error_r(active_wr_ch)
                                        <= '1';
                                end if;
                                state <= ARB_WRITE_BRESP_FWD;
                            end if;
                        end if;

                    ---------------------------------------------------
                    -- WRITE_BRESP_FWD: Hold bresp until acknowledged
                    ---------------------------------------------------
                    when ARB_WRITE_BRESP_FWD =>
                        if wr_bresp_ready(active_wr_ch) = '1' then
                            wr_bresp_valid_r(active_wr_ch) <= '0';
                            wr_bresp_error_r(active_wr_ch) <= '0';
                            state <= ARB_IDLE;
                        end if;

                    when others =>
                        state <= ARB_IDLE;
                end case;
            end if;
        end if;
    end process;

end architecture rtl;

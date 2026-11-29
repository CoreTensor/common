-- SPDX-FileCopyrightText: 2026 CoreTensor Inc.
-- SPDX-License-Identifier: CERN-OHL-P-2.0
--
-- rv32i_base_pkg.vhd
-- Standard: VHDL-2008
-- Common RV32I base ISA constants, immediate extraction, and instruction
-- encoding functions shared by all embedded policy processors (AHCI APP,
-- NVMe NPP, USB APP, Ethernet EPP).

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

package rv32i_base_pkg is

    ---------------------------------------------------------------------------
    -- Instruction field positions
    ---------------------------------------------------------------------------
    constant RV_OPCODE_LO   : natural := 0;
    constant RV_OPCODE_HI   : natural := 6;
    constant RV_RD_LO       : natural := 7;
    constant RV_RD_HI       : natural := 11;
    constant RV_FUNCT3_LO   : natural := 12;
    constant RV_FUNCT3_HI   : natural := 14;
    constant RV_RS1_LO      : natural := 15;
    constant RV_RS1_HI      : natural := 19;
    constant RV_RS2_LO      : natural := 20;
    constant RV_RS2_HI      : natural := 24;
    constant RV_FUNCT7_LO   : natural := 25;
    constant RV_FUNCT7_HI   : natural := 31;

    ---------------------------------------------------------------------------
    -- RV32I opcodes (7-bit)
    ---------------------------------------------------------------------------
    constant RV_OP_LOAD     : std_logic_vector(6 downto 0) := "0000011";
    constant RV_OP_STORE    : std_logic_vector(6 downto 0) := "0100011";
    constant RV_OP_OP_IMM   : std_logic_vector(6 downto 0) := "0010011";
    constant RV_OP_OP       : std_logic_vector(6 downto 0) := "0110011";
    constant RV_OP_LUI      : std_logic_vector(6 downto 0) := "0110111";
    constant RV_OP_AUIPC    : std_logic_vector(6 downto 0) := "0010111";
    constant RV_OP_JAL      : std_logic_vector(6 downto 0) := "1101111";
    constant RV_OP_JALR     : std_logic_vector(6 downto 0) := "1100111";
    constant RV_OP_BRANCH   : std_logic_vector(6 downto 0) := "1100011";
    constant RV_OP_SYSTEM   : std_logic_vector(6 downto 0) := "1110011";
    constant RV_OP_MISC_MEM : std_logic_vector(6 downto 0) := "0001111";
    constant RV_OP_CUSTOM_0 : std_logic_vector(6 downto 0) := "0001011";
    constant RV_OP_CUSTOM_1 : std_logic_vector(6 downto 0) := "0101011";
    constant RV_OP_CUSTOM_2 : std_logic_vector(6 downto 0) := "1011011";
    constant RV_OP_CUSTOM_3 : std_logic_vector(6 downto 0) := "1111011";

    ---------------------------------------------------------------------------
    -- Funct3: ALU (OP-IMM / OP)
    ---------------------------------------------------------------------------
    constant RV_F3_ADD      : std_logic_vector(2 downto 0) := "000";
    constant RV_F3_SLL      : std_logic_vector(2 downto 0) := "001";
    constant RV_F3_SLT      : std_logic_vector(2 downto 0) := "010";
    constant RV_F3_SLTU     : std_logic_vector(2 downto 0) := "011";
    constant RV_F3_XOR      : std_logic_vector(2 downto 0) := "100";
    constant RV_F3_SRL      : std_logic_vector(2 downto 0) := "101";
    constant RV_F3_OR       : std_logic_vector(2 downto 0) := "110";
    constant RV_F3_AND      : std_logic_vector(2 downto 0) := "111";

    -- Long-name aliases (backward compatibility)
    constant RV_FUNCT3_ADD_SUB  : std_logic_vector(2 downto 0) := RV_F3_ADD;
    constant RV_FUNCT3_SLL      : std_logic_vector(2 downto 0) := RV_F3_SLL;
    constant RV_FUNCT3_SLT      : std_logic_vector(2 downto 0) := RV_F3_SLT;
    constant RV_FUNCT3_SLTU     : std_logic_vector(2 downto 0) := RV_F3_SLTU;
    constant RV_FUNCT3_XOR      : std_logic_vector(2 downto 0) := RV_F3_XOR;
    constant RV_FUNCT3_SRL_SRA  : std_logic_vector(2 downto 0) := RV_F3_SRL;
    constant RV_FUNCT3_OR       : std_logic_vector(2 downto 0) := RV_F3_OR;
    constant RV_FUNCT3_AND      : std_logic_vector(2 downto 0) := RV_F3_AND;

    ---------------------------------------------------------------------------
    -- Funct3: Branch
    ---------------------------------------------------------------------------
    constant RV_F3_BEQ      : std_logic_vector(2 downto 0) := "000";
    constant RV_F3_BNE      : std_logic_vector(2 downto 0) := "001";
    constant RV_F3_BLT      : std_logic_vector(2 downto 0) := "100";
    constant RV_F3_BGE      : std_logic_vector(2 downto 0) := "101";
    constant RV_F3_BLTU     : std_logic_vector(2 downto 0) := "110";
    constant RV_F3_BGEU     : std_logic_vector(2 downto 0) := "111";

    constant RV_FUNCT3_BEQ      : std_logic_vector(2 downto 0) := RV_F3_BEQ;
    constant RV_FUNCT3_BNE      : std_logic_vector(2 downto 0) := RV_F3_BNE;
    constant RV_FUNCT3_BLT      : std_logic_vector(2 downto 0) := RV_F3_BLT;
    constant RV_FUNCT3_BGE      : std_logic_vector(2 downto 0) := RV_F3_BGE;
    constant RV_FUNCT3_BLTU     : std_logic_vector(2 downto 0) := RV_F3_BLTU;
    constant RV_FUNCT3_BGEU     : std_logic_vector(2 downto 0) := RV_F3_BGEU;

    ---------------------------------------------------------------------------
    -- Funct3: Load/Store
    ---------------------------------------------------------------------------
    constant RV_F3_BYTE     : std_logic_vector(2 downto 0) := "000";
    constant RV_F3_HALF     : std_logic_vector(2 downto 0) := "001";
    constant RV_F3_WORD     : std_logic_vector(2 downto 0) := "010";

    constant RV_FUNCT3_LB_SB    : std_logic_vector(2 downto 0) := RV_F3_BYTE;
    constant RV_FUNCT3_LH_SH    : std_logic_vector(2 downto 0) := RV_F3_HALF;
    constant RV_FUNCT3_LW_SW    : std_logic_vector(2 downto 0) := RV_F3_WORD;
    constant RV_FUNCT3_LBU      : std_logic_vector(2 downto 0) := "100";
    constant RV_FUNCT3_LHU      : std_logic_vector(2 downto 0) := "101";

    ---------------------------------------------------------------------------
    -- Funct7
    ---------------------------------------------------------------------------
    constant RV_FUNCT7_NORMAL   : std_logic_vector(6 downto 0) := "0000000";
    constant RV_FUNCT7_ALT      : std_logic_vector(6 downto 0) := "0100000";

    ---------------------------------------------------------------------------
    -- Immediate extraction
    ---------------------------------------------------------------------------
    function rv_imm_i(instr : std_logic_vector(31 downto 0)) return signed;
    function rv_imm_s(instr : std_logic_vector(31 downto 0)) return signed;
    function rv_imm_b(instr : std_logic_vector(31 downto 0)) return signed;
    function rv_imm_u(instr : std_logic_vector(31 downto 0)) return signed;
    function rv_imm_j(instr : std_logic_vector(31 downto 0)) return signed;

    ---------------------------------------------------------------------------
    -- Field extraction (return slv, for decode logic)
    ---------------------------------------------------------------------------
    function rv_opcode(instr : std_logic_vector(31 downto 0))
        return std_logic_vector;
    function rv_rd(instr : std_logic_vector(31 downto 0))
        return std_logic_vector;
    function rv_funct3(instr : std_logic_vector(31 downto 0))
        return std_logic_vector;
    function rv_rs1(instr : std_logic_vector(31 downto 0))
        return std_logic_vector;
    function rv_rs2(instr : std_logic_vector(31 downto 0))
        return std_logic_vector;
    function rv_funct7(instr : std_logic_vector(31 downto 0))
        return std_logic_vector;

    ---------------------------------------------------------------------------
    -- Instruction type builders
    ---------------------------------------------------------------------------
    function rv_r_type(
        opcode : std_logic_vector(6 downto 0);
        rd     : natural;
        funct3 : std_logic_vector(2 downto 0);
        rs1    : natural;
        rs2    : natural;
        funct7 : std_logic_vector(6 downto 0)
    ) return std_logic_vector;

    function rv_i_type(
        opcode : std_logic_vector(6 downto 0);
        rd     : natural;
        funct3 : std_logic_vector(2 downto 0);
        rs1    : natural;
        imm    : integer
    ) return std_logic_vector;

    function rv_s_type(
        opcode : std_logic_vector(6 downto 0);
        funct3 : std_logic_vector(2 downto 0);
        rs1    : natural;
        rs2    : natural;
        imm    : integer
    ) return std_logic_vector;

    function rv_b_type(
        funct3 : std_logic_vector(2 downto 0);
        rs1    : natural;
        rs2    : natural;
        imm    : integer
    ) return std_logic_vector;

    ---------------------------------------------------------------------------
    -- Pseudo-instructions
    ---------------------------------------------------------------------------
    function rv_nop return std_logic_vector;
    function rv_li(rd : natural; imm : integer) return std_logic_vector;
    function rv_lui(rd : natural; imm20 : integer) return std_logic_vector;
    function rv_mv(rd : natural; rs : natural) return std_logic_vector;
    function rv_j(offset : integer) return std_logic_vector;
    function rv_jal(rd : natural; offset : integer) return std_logic_vector;
    function rv_beqz(rs : natural; offset : integer) return std_logic_vector;
    function rv_bnez(rs : natural; offset : integer) return std_logic_vector;
    function rv_beq(rs1 : natural; rs2 : natural; offset : integer) return std_logic_vector;
    function rv_bne(rs1 : natural; rs2 : natural; offset : integer) return std_logic_vector;
    function rv_ebreak return std_logic_vector;

    ---------------------------------------------------------------------------
    -- ABI register names (x0-x31)
    ---------------------------------------------------------------------------
    constant RV_REG_ZERO : natural := 0;
    constant RV_REG_RA   : natural := 1;
    constant RV_REG_SP   : natural := 2;
    constant RV_REG_GP   : natural := 3;
    constant RV_REG_TP   : natural := 4;
    constant RV_REG_T0   : natural := 5;
    constant RV_REG_T1   : natural := 6;
    constant RV_REG_T2   : natural := 7;
    constant RV_REG_S0   : natural := 8;
    constant RV_REG_S1   : natural := 9;
    constant RV_REG_A0   : natural := 10;
    constant RV_REG_A1   : natural := 11;
    constant RV_REG_A2   : natural := 12;
    constant RV_REG_A3   : natural := 13;
    constant RV_REG_A4   : natural := 14;
    constant RV_REG_A5   : natural := 15;
    constant RV_REG_A6   : natural := 16;
    constant RV_REG_A7   : natural := 17;
    constant RV_REG_S2   : natural := 18;
    constant RV_REG_S3   : natural := 19;
    constant RV_REG_S4   : natural := 20;
    constant RV_REG_S5   : natural := 21;
    constant RV_REG_S6   : natural := 22;
    constant RV_REG_S7   : natural := 23;
    constant RV_REG_S8   : natural := 24;
    constant RV_REG_S9   : natural := 25;
    constant RV_REG_S10  : natural := 26;
    constant RV_REG_S11  : natural := 27;
    constant RV_REG_T3   : natural := 28;
    constant RV_REG_T4   : natural := 29;
    constant RV_REG_T5   : natural := 30;
    constant RV_REG_T6   : natural := 31;

    ---------------------------------------------------------------------------
    -- Additional instruction builders
    ---------------------------------------------------------------------------
    function rv_u_type(
        opcode : std_logic_vector(6 downto 0);
        rd     : natural;
        imm    : integer
    ) return std_logic_vector;

    function rv_sw(rs2 : natural; rs1 : natural; offset : integer) return std_logic_vector;
    function rv_lw(rd : natural; rs1 : natural; offset : integer) return std_logic_vector;
    function rv_blt(rs1 : natural; rs2 : natural; offset : integer) return std_logic_vector;
    function rv_bge(rs1 : natural; rs2 : natural; offset : integer) return std_logic_vector;
    function rv_bgt(rs1 : natural; rs2 : natural; offset : integer) return std_logic_vector;

end package rv32i_base_pkg;

package body rv32i_base_pkg is

    ---------------------------------------------------------------------------
    -- Immediate extraction
    ---------------------------------------------------------------------------
    function rv_imm_i(instr : std_logic_vector(31 downto 0)) return signed is
    begin
        return resize(signed(instr(31 downto 20)), 32);
    end function;

    function rv_imm_s(instr : std_logic_vector(31 downto 0)) return signed is
        variable raw : std_logic_vector(11 downto 0);
    begin
        raw := instr(31 downto 25) & instr(11 downto 7);
        return resize(signed(raw), 32);
    end function;

    function rv_imm_b(instr : std_logic_vector(31 downto 0)) return signed is
        variable raw : std_logic_vector(12 downto 0);
    begin
        raw := instr(31) & instr(7) & instr(30 downto 25) & instr(11 downto 8) & '0';
        return resize(signed(raw), 32);
    end function;

    function rv_imm_u(instr : std_logic_vector(31 downto 0)) return signed is
    begin
        return signed(instr(31 downto 12) & x"000");
    end function;

    function rv_imm_j(instr : std_logic_vector(31 downto 0)) return signed is
        variable imm : signed(20 downto 0);
    begin
        imm := (others => instr(31));
        imm(19 downto 12) := signed(instr(19 downto 12));
        imm(10 downto 5)  := signed(instr(30 downto 25));
        imm(4 downto 1)   := signed(instr(24 downto 21));
        imm(11)           := instr(20);
        imm(0)            := '0';
        return resize(imm, 32);
    end function;

    ---------------------------------------------------------------------------
    -- Field extraction
    ---------------------------------------------------------------------------
    function rv_opcode(instr : std_logic_vector(31 downto 0))
        return std_logic_vector is
    begin
        return instr(6 downto 0);
    end function;

    function rv_rd(instr : std_logic_vector(31 downto 0))
        return std_logic_vector is
    begin
        return instr(11 downto 7);
    end function;

    function rv_funct3(instr : std_logic_vector(31 downto 0))
        return std_logic_vector is
    begin
        return instr(14 downto 12);
    end function;

    function rv_rs1(instr : std_logic_vector(31 downto 0))
        return std_logic_vector is
    begin
        return instr(19 downto 15);
    end function;

    function rv_rs2(instr : std_logic_vector(31 downto 0))
        return std_logic_vector is
    begin
        return instr(24 downto 20);
    end function;

    function rv_funct7(instr : std_logic_vector(31 downto 0))
        return std_logic_vector is
    begin
        return instr(31 downto 25);
    end function;

    ---------------------------------------------------------------------------
    -- Instruction type builders
    ---------------------------------------------------------------------------
    function rv_r_type(
        opcode : std_logic_vector(6 downto 0);
        rd     : natural;
        funct3 : std_logic_vector(2 downto 0);
        rs1    : natural;
        rs2    : natural;
        funct7 : std_logic_vector(6 downto 0)
    ) return std_logic_vector is
        variable instr : std_logic_vector(31 downto 0);
    begin
        instr := (others => '0');
        instr(6 downto 0)   := opcode;
        instr(11 downto 7)  := std_logic_vector(to_unsigned(rd, 5));
        instr(14 downto 12) := funct3;
        instr(19 downto 15) := std_logic_vector(to_unsigned(rs1, 5));
        instr(24 downto 20) := std_logic_vector(to_unsigned(rs2, 5));
        instr(31 downto 25) := funct7;
        return instr;
    end function;

    function rv_i_type(
        opcode : std_logic_vector(6 downto 0);
        rd     : natural;
        funct3 : std_logic_vector(2 downto 0);
        rs1    : natural;
        imm    : integer
    ) return std_logic_vector is
        variable instr : std_logic_vector(31 downto 0);
        variable imm_v : std_logic_vector(11 downto 0);
    begin
        imm_v := std_logic_vector(to_signed(imm, 12));
        instr := (others => '0');
        instr(6 downto 0)   := opcode;
        instr(11 downto 7)  := std_logic_vector(to_unsigned(rd, 5));
        instr(14 downto 12) := funct3;
        instr(19 downto 15) := std_logic_vector(to_unsigned(rs1, 5));
        instr(31 downto 20) := imm_v;
        return instr;
    end function;

    function rv_s_type(
        opcode : std_logic_vector(6 downto 0);
        funct3 : std_logic_vector(2 downto 0);
        rs1    : natural;
        rs2    : natural;
        imm    : integer
    ) return std_logic_vector is
        variable instr : std_logic_vector(31 downto 0);
        variable imm_v : std_logic_vector(11 downto 0);
    begin
        imm_v := std_logic_vector(to_signed(imm, 12));
        instr := (others => '0');
        instr(6 downto 0)   := opcode;
        instr(11 downto 7)  := imm_v(4 downto 0);
        instr(14 downto 12) := funct3;
        instr(19 downto 15) := std_logic_vector(to_unsigned(rs1, 5));
        instr(24 downto 20) := std_logic_vector(to_unsigned(rs2, 5));
        instr(31 downto 25) := imm_v(11 downto 5);
        return instr;
    end function;

    function rv_b_type(
        funct3 : std_logic_vector(2 downto 0);
        rs1    : natural;
        rs2    : natural;
        imm    : integer
    ) return std_logic_vector is
        variable instr : std_logic_vector(31 downto 0);
        variable imm_v : std_logic_vector(12 downto 0);
    begin
        imm_v := std_logic_vector(to_signed(imm, 13));
        instr := (others => '0');
        instr(6 downto 0)   := RV_OP_BRANCH;
        instr(7)            := imm_v(11);
        instr(11 downto 8)  := imm_v(4 downto 1);
        instr(14 downto 12) := funct3;
        instr(19 downto 15) := std_logic_vector(to_unsigned(rs1, 5));
        instr(24 downto 20) := std_logic_vector(to_unsigned(rs2, 5));
        instr(30 downto 25) := imm_v(10 downto 5);
        instr(31)           := imm_v(12);
        return instr;
    end function;

    ---------------------------------------------------------------------------
    -- Pseudo-instructions
    ---------------------------------------------------------------------------
    function rv_nop return std_logic_vector is
    begin
        return rv_i_type(RV_OP_OP_IMM, 0, RV_F3_ADD, 0, 0);
    end function;

    function rv_li(rd : natural; imm : integer) return std_logic_vector is
    begin
        return rv_i_type(RV_OP_OP_IMM, rd, RV_F3_ADD, 0, imm);
    end function;

    function rv_lui(rd : natural; imm20 : integer) return std_logic_vector is
        variable instr : std_logic_vector(31 downto 0);
    begin
        instr := (others => '0');
        instr(6 downto 0)   := RV_OP_LUI;
        instr(11 downto 7)  := std_logic_vector(to_unsigned(rd, 5));
        instr(31 downto 12) := std_logic_vector(to_unsigned(imm20, 20));
        return instr;
    end function;

    function rv_mv(rd : natural; rs : natural) return std_logic_vector is
    begin
        return rv_i_type(RV_OP_OP_IMM, rd, RV_F3_ADD, rs, 0);
    end function;

    function rv_j(offset : integer) return std_logic_vector is
    begin
        return rv_jal(0, offset);
    end function;

    function rv_jal(rd : natural; offset : integer) return std_logic_vector is
        variable instr : std_logic_vector(31 downto 0);
        variable imm_v : std_logic_vector(20 downto 0);
    begin
        imm_v := std_logic_vector(to_signed(offset, 21));
        instr := (others => '0');
        instr(6 downto 0)   := RV_OP_JAL;
        instr(11 downto 7)  := std_logic_vector(to_unsigned(rd, 5));
        instr(19 downto 12) := imm_v(19 downto 12);
        instr(20)           := imm_v(11);
        instr(30 downto 21) := imm_v(10 downto 1);
        instr(31)           := imm_v(20);
        return instr;
    end function;

    function rv_beqz(rs : natural; offset : integer) return std_logic_vector is
    begin
        return rv_beq(rs, 0, offset);
    end function;

    function rv_bnez(rs : natural; offset : integer) return std_logic_vector is
    begin
        return rv_bne(rs, 0, offset);
    end function;

    function rv_beq(rs1 : natural; rs2 : natural; offset : integer) return std_logic_vector is
    begin
        return rv_b_type(RV_F3_BEQ, rs1, rs2, offset);
    end function;

    function rv_bne(rs1 : natural; rs2 : natural; offset : integer) return std_logic_vector is
    begin
        return rv_b_type(RV_F3_BNE, rs1, rs2, offset);
    end function;

    function rv_ebreak return std_logic_vector is
    begin
        return rv_i_type(RV_OP_SYSTEM, 0, "000", 0, 1);
    end function;

    ---------------------------------------------------------------------------
    -- Additional instruction builders
    ---------------------------------------------------------------------------
    function rv_u_type(
        opcode : std_logic_vector(6 downto 0);
        rd     : natural;
        imm    : integer
    ) return std_logic_vector is
        variable instr : std_logic_vector(31 downto 0);
    begin
        instr := (others => '0');
        instr(6 downto 0)   := opcode;
        instr(11 downto 7)  := std_logic_vector(to_unsigned(rd, 5));
        instr(31 downto 12) := std_logic_vector(to_signed(imm, 20));
        return instr;
    end function;

    function rv_sw(rs2 : natural; rs1 : natural; offset : integer) return std_logic_vector is
    begin
        return rv_s_type(RV_OP_STORE, RV_FUNCT3_LW_SW, rs1, rs2, offset);
    end function;

    function rv_lw(rd : natural; rs1 : natural; offset : integer) return std_logic_vector is
    begin
        return rv_i_type(RV_OP_LOAD, rd, RV_FUNCT3_LW_SW, rs1, offset);
    end function;

    function rv_blt(rs1 : natural; rs2 : natural; offset : integer) return std_logic_vector is
    begin
        return rv_b_type(RV_F3_BLT, rs1, rs2, offset);
    end function;

    function rv_bge(rs1 : natural; rs2 : natural; offset : integer) return std_logic_vector is
    begin
        return rv_b_type(RV_F3_BGE, rs1, rs2, offset);
    end function;

    function rv_bgt(rs1 : natural; rs2 : natural; offset : integer) return std_logic_vector is
    begin
        return rv_b_type(RV_F3_BLT, rs2, rs1, offset);
    end function;

end package body rv32i_base_pkg;

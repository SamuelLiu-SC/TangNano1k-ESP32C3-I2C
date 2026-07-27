library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity i2c_slave_byte is
    generic (
        SLAVE_ADDR : std_logic_vector(6 downto 0) := "1000010" -- 7-bit address: 0x42
    );
    port (
        clk           : in  std_logic;
        resetn        : in  std_logic;
        scl_i         : in  std_logic;
        sda_i         : in  std_logic;
        sda_drive_low : out std_logic;
        operand_a     : out std_logic_vector(15 downto 0);
        operand_b     : out std_logic_vector(15 downto 0);
        product_in    : in  std_logic_vector(31 downto 0)
    );
end entity;

architecture rtl of i2c_slave_byte is
    type t_state is (IDLE, ADDR, ADDR_ACK, RX_DATA, RX_ACK, TX_DATA, TX_ACK);

    constant REG_INPUT_A_B : std_logic_vector(7 downto 0) := x"10";
    constant REG_PRODUCT   : std_logic_vector(7 downto 0) := x"20";

    signal state : t_state := IDLE;

    signal scl_ff1  : std_logic := '1';
    signal scl_ff2  : std_logic := '1';
    signal scl_prev : std_logic := '1';

    signal sda_ff1  : std_logic := '1';
    signal sda_ff2  : std_logic := '1';
    signal sda_prev : std_logic := '1';

    signal rx_shift       : std_logic_vector(7 downto 0) := (others => '0');
    signal op_a_reg       : std_logic_vector(15 downto 0) := (others => '0');
    signal op_b_reg       : std_logic_vector(15 downto 0) := (others => '0');
    signal reg_ptr        : std_logic_vector(7 downto 0) := (others => '0');
    signal tx_data_reg    : std_logic_vector(7 downto 0) := (others => '0');
    signal waiting_reg    : std_logic := '1';
    signal bit_cnt        : integer range 0 to 7 := 0;
    signal tx_bit         : integer range 0 to 7 := 7;
    signal addr_match     : std_logic := '0';
    signal rw_read        : std_logic := '0';
    signal ack_phase      : std_logic := '0';
    signal master_ack     : std_logic := '1';
    signal drive_low_int  : std_logic := '0';
begin
    sda_drive_low <= drive_low_int;
    operand_a <= op_a_reg;
    operand_b <= op_b_reg;

    process (clk, resetn)
        variable start_cond : boolean;
        variable stop_cond  : boolean;
        variable scl_rising : boolean;
        variable scl_falling: boolean;
        variable byte_in    : std_logic_vector(7 downto 0);
        variable next_reg   : std_logic_vector(7 downto 0);
        variable tx_byte    : std_logic_vector(7 downto 0);
    begin
        if resetn = '0' then
            state <= IDLE;
            scl_ff1 <= '1';
            scl_ff2 <= '1';
            scl_prev <= '1';
            sda_ff1 <= '1';
            sda_ff2 <= '1';
            sda_prev <= '1';
            rx_shift <= (others => '0');
            op_a_reg <= (others => '0');
            op_b_reg <= (others => '0');
            reg_ptr <= REG_INPUT_A_B;
            tx_data_reg <= (others => '0');
            waiting_reg <= '1';
            bit_cnt <= 0;
            tx_bit <= 7;
            addr_match <= '0';
            rw_read <= '0';
            ack_phase <= '0';
            master_ack <= '1';
            drive_low_int <= '0';
        elsif rising_edge(clk) then
            -- Synchronize I2C inputs into clk domain.
            scl_ff1 <= scl_i;
            scl_ff2 <= scl_ff1;
            sda_ff1 <= sda_i;
            sda_ff2 <= sda_ff1;

            scl_rising := (scl_prev = '0') and (scl_ff2 = '1');
            scl_falling := (scl_prev = '1') and (scl_ff2 = '0');
            start_cond := (sda_prev = '1') and (sda_ff2 = '0') and (scl_ff2 = '1');
            stop_cond := (sda_prev = '0') and (sda_ff2 = '1') and (scl_ff2 = '1');

            scl_prev <= scl_ff2;
            sda_prev <= sda_ff2;

            if stop_cond then
                state <= IDLE;
                drive_low_int <= '0';
                ack_phase <= '0';
                waiting_reg <= '1';
            elsif start_cond then
                state <= ADDR;
                bit_cnt <= 0;
                addr_match <= '0';
                rw_read <= '0';
                drive_low_int <= '0';
                ack_phase <= '0';
                waiting_reg <= '1';
            else
                case state is
                    when IDLE =>
                        drive_low_int <= '0';

                    when ADDR =>
                        if scl_rising then
                            rx_shift <= rx_shift(6 downto 0) & sda_ff2;
                            if bit_cnt = 7 then
                                byte_in := rx_shift(6 downto 0) & sda_ff2;
                                if byte_in(7 downto 1) = SLAVE_ADDR then
                                    addr_match <= '1';
                                    rw_read <= byte_in(0);
                                else
                                    addr_match <= '0';
                                end if;
                                state <= ADDR_ACK;
                                ack_phase <= '0';
                                bit_cnt <= 0;
                            else
                                bit_cnt <= bit_cnt + 1;
                            end if;
                        end if;

                    when ADDR_ACK =>
                        if scl_falling then
                            if ack_phase = '0' then
                                if addr_match = '1' then
                                    drive_low_int <= '1';
                                else
                                    drive_low_int <= '0';
                                end if;
                                ack_phase <= '1';
                            else
                                drive_low_int <= '0';
                                ack_phase <= '0';
                                if addr_match = '1' then
                                    if rw_read = '1' then
                                        case reg_ptr is
                                            when x"10" => tx_byte := op_a_reg(15 downto 8);
                                            when x"11" => tx_byte := op_a_reg(7 downto 0);
                                            when x"12" => tx_byte := op_b_reg(15 downto 8);
                                            when x"13" => tx_byte := op_b_reg(7 downto 0);
                                            when x"20" => tx_byte := product_in(31 downto 24);
                                            when x"21" => tx_byte := product_in(23 downto 16);
                                            when x"22" => tx_byte := product_in(15 downto 8);
                                            when x"23" => tx_byte := product_in(7 downto 0);
                                            when others => tx_byte := (others => '0');
                                        end case;
                                        tx_data_reg <= tx_byte;
                                        state <= TX_DATA;
                                        tx_bit <= 7;
                                        if tx_byte(7) = '0' then
                                            drive_low_int <= '1';
                                        else
                                            drive_low_int <= '0';
                                        end if;
                                    else
                                        state <= RX_DATA;
                                        bit_cnt <= 0;
                                    end if;
                                else
                                    state <= IDLE;
                                end if;
                            end if;
                        end if;

                    when RX_DATA =>
                        if scl_rising then
                            rx_shift <= rx_shift(6 downto 0) & sda_ff2;
                            if bit_cnt = 7 then
                                byte_in := rx_shift(6 downto 0) & sda_ff2;
                                if waiting_reg = '1' then
                                    reg_ptr <= byte_in;
                                    waiting_reg <= '0';
                                else
                                    case reg_ptr is
                                        when x"10" => op_a_reg(15 downto 8) <= byte_in;
                                        when x"11" => op_a_reg(7 downto 0) <= byte_in;
                                        when x"12" => op_b_reg(15 downto 8) <= byte_in;
                                        when x"13" => op_b_reg(7 downto 0) <= byte_in;
                                        when others => null;
                                    end case;
                                    reg_ptr <= std_logic_vector(unsigned(reg_ptr) + 1);
                                end if;
                                state <= RX_ACK;
                                ack_phase <= '0';
                                bit_cnt <= 0;
                            else
                                bit_cnt <= bit_cnt + 1;
                            end if;
                        end if;

                    when RX_ACK =>
                        if scl_falling then
                            if ack_phase = '0' then
                                drive_low_int <= '1';
                                ack_phase <= '1';
                            else
                                drive_low_int <= '0';
                                ack_phase <= '0';
                                state <= RX_DATA;
                                bit_cnt <= 0;
                            end if;
                        end if;

                    when TX_DATA =>
                        if scl_falling then
                            if tx_data_reg(tx_bit) = '0' then
                                drive_low_int <= '1';
                            else
                                drive_low_int <= '0';
                            end if;
                        elsif scl_rising then
                            if tx_bit = 0 then
                                state <= TX_ACK;
                                ack_phase <= '0';
                            else
                                tx_bit <= tx_bit - 1;
                            end if;
                        end if;

                    when TX_ACK =>
                        if scl_falling then
                            if ack_phase = '0' then
                                drive_low_int <= '0';
                                ack_phase <= '1';
                            else
                                ack_phase <= '0';
                                if master_ack = '0' then
                                    next_reg := std_logic_vector(unsigned(reg_ptr) + 1);
                                    reg_ptr <= next_reg;
                                    case next_reg is
                                        when x"10" => tx_byte := op_a_reg(15 downto 8);
                                        when x"11" => tx_byte := op_a_reg(7 downto 0);
                                        when x"12" => tx_byte := op_b_reg(15 downto 8);
                                        when x"13" => tx_byte := op_b_reg(7 downto 0);
                                        when x"20" => tx_byte := product_in(31 downto 24);
                                        when x"21" => tx_byte := product_in(23 downto 16);
                                        when x"22" => tx_byte := product_in(15 downto 8);
                                        when x"23" => tx_byte := product_in(7 downto 0);
                                        when others => tx_byte := (others => '0');
                                    end case;
                                    tx_data_reg <= tx_byte;
                                    state <= TX_DATA;
                                    tx_bit <= 7;
                                    if tx_byte(7) = '0' then
                                        drive_low_int <= '1';
                                    else
                                        drive_low_int <= '0';
                                    end if;
                                else
                                    state <= IDLE;
                                end if;
                            end if;
                        elsif scl_rising then
                            if ack_phase = '1' then
                                master_ack <= sda_ff2;
                            end if;
                        end if;

                    when others =>
                        state <= IDLE;
                        drive_low_int <= '0';
                end case;
            end if;
        end if;
    end process;
end architecture;

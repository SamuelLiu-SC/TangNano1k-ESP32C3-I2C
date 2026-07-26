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
        data_byte     : out std_logic_vector(7 downto 0);
        data_word     : out std_logic_vector(15 downto 0)
    );
end entity;

architecture rtl of i2c_slave_byte is
    type t_state is (IDLE, ADDR, ADDR_ACK, RX_DATA, RX_ACK, TX_DATA, TX_ACK);

    signal state : t_state := IDLE;

    signal scl_ff1  : std_logic := '1';
    signal scl_ff2  : std_logic := '1';
    signal scl_prev : std_logic := '1';

    signal sda_ff1  : std_logic := '1';
    signal sda_ff2  : std_logic := '1';
    signal sda_prev : std_logic := '1';

    signal rx_shift       : std_logic_vector(7 downto 0) := (others => '0');
    signal data_reg       : std_logic_vector(7 downto 0) := (others => '0');
    signal data_low       : std_logic_vector(7 downto 0) := (others => '0');
    signal data_high      : std_logic_vector(7 downto 0) := (others => '0');
    signal byte_cnt       : integer range 0 to 1 := 0;
    signal bit_cnt        : integer range 0 to 7 := 0;
    signal tx_bit         : integer range 0 to 7 := 7;
    signal addr_match     : std_logic := '0';
    signal rw_read        : std_logic := '0';
    signal ack_phase      : std_logic := '0';
    signal master_ack     : std_logic := '1';
    signal drive_low_int  : std_logic := '0';
begin
    sda_drive_low <= drive_low_int;
    data_byte <= data_reg;
    data_word <= data_high & data_low;

    process (clk, resetn)
        variable start_cond : boolean;
        variable stop_cond  : boolean;
        variable scl_rising : boolean;
        variable scl_falling: boolean;
        variable byte_in    : std_logic_vector(7 downto 0);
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
            data_reg <= (others => '0');
            data_low <= (others => '0');
            data_high <= (others => '0');
            byte_cnt <= 0;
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
            elsif start_cond then
                state <= ADDR;
                bit_cnt <= 0;
                byte_cnt <= 0;
                addr_match <= '0';
                rw_read <= '0';
                drive_low_int <= '0';
                ack_phase <= '0';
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
                                        state <= TX_DATA;
                                        tx_bit <= 7;
                                        if data_reg(7) = '0' then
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
                                data_reg <= rx_shift(6 downto 0) & sda_ff2;
                                if byte_cnt = 0 then
                                    data_high <= rx_shift(6 downto 0) & sda_ff2;
                                else
                                    data_low <= rx_shift(6 downto 0) & sda_ff2;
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
                                if byte_cnt = 0 then
                                    byte_cnt <= 1;
                                    state <= RX_DATA;
                                    bit_cnt <= 0;
                                else
                                    -- After 2 bytes received, release SDA and wait for STOP
                                    byte_cnt <= 0;
                                    state <= IDLE;
                                end if;
                            end if;
                        end if;

                    when TX_DATA =>
                        if scl_falling then
                            if data_reg(tx_bit) = '0' then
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
                                    state <= TX_DATA;
                                    tx_bit <= 7;
                                    if data_reg(7) = '0' then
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

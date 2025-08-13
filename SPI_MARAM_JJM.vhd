--------------------------------------------------------------------------------
-- Company: <Name>
--
-- File: SPI_MARAM_JJM.vhd
-- File history:
--      <Revision number>: <Date>: <Comments>
--      <Revision number>: <Date>: <Comments>
--      <Revision number>: <Date>: <Comments>
--
-- Description: 
--
-- <Description here>
--
-- Targeted device: <Family::PolarFire> <Die::MPF100T> <Package::FCSG325>
-- Author: <Name>
--
--------------------------------------------------------------------------------

library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.STD_LOGIC_ARITH.ALL;
use IEEE.STD_LOGIC_UNSIGNED.ALL;

entity SPI_MARAM_JJM is
port (
	CLKIN		 		: IN  std_logic;  --40M
	RST_n		 		: IN  std_logic;
	config_start 		: IN  std_logic; --重构文件传输开始标识
	config_end			: IN  std_logic; --重构文件传输结束标识
	load_or_fresh		: IN  std_logic; --加载或刷新
	verification_order	: IN  std_logic; --校验
	recon_data	 		: IN  std_logic;
	recon_data_vd		: IN  std_logic;
	trans_err			: IN  std_logic;
	MRAM_MISO	 		: IN  std_logic;
	MRAM_SCK	 		: OUT std_logic; 
	MRAM_MOSI	 		: OUT std_logic;  --IO0 
	MRAM_CSn 	 		: OUT std_logic;   
	MRAM_WPn 	 		: OUT std_logic; --写保护 
	MRAM_RSTn 	 		: OUT std_logic;
	verification_crc	: OUT std_logic;
	crc_data			: OUT std_logic;
	crc_en				: OUT std_logic;
	crc_flash			: OUT std_logic_vector(15 downto 0);
	TM_trans_status		: OUT std_logic_vector(7 downto 0);
	data_byte_out		: OUT std_logic_vector(7 downto 0);
	data_out_done		: OUT std_logic
);
end SPI_MARAM_JJM;
architecture architecture_SPI_MARAM_JJM of SPI_MARAM_JJM is

	component crc_32 
	port (
		CLKIN 		: in STD_LOGIC;                      -- 时钟信号
        RST_n 		: in STD_LOGIC;                      -- 复位信号
		rst_order   : in STD_LOGIC;
        en	    	: in STD_LOGIC;                      -- 输入使能信号
        data_in 	: in STD_LOGIC;                      -- 输入数据 (单比特)
        crc_out 	: out STD_LOGIC_VECTOR(15 downto 0); -- CRC16 输出结果
		done		: out STD_LOGIC
	);
	end component;

   	signal recon_data_d0,recon_data_d1,data_out_done_t: std_logic:='0';
	signal recon_data_vd_d0,recon_data_vd_d1: std_logic:='0';
	signal wr_addr : std_logic_vector(23 downto 0):=(others=>'0'); 
	signal spi_rstn : std_logic :='1';
	signal spi_csn ,spi_wpn: std_logic:='1' ;
	signal spi_data_out,rd_crc_flag: std_logic :='0';
	signal wr_en_reg : std_logic_vector(7 downto 0):=X"06"; 
	signal rd_en_reg : std_logic_vector(7 downto 0):=X"03"; 
	signal continue_flag,recon_start_flag,verification_flag,busy: std_logic :='0';
	signal bit_cnt_end ,cnt_byte:integer range 0 to 63:=0;
	signal cnt  :integer range 0 to 131071:=0;
	signal data_cnt :integer range 0 to 8191:=0;
	signal data_buf : std_logic_vector(47 downto 0):=(others=>'0'); 
	signal wr_addr_reg: std_logic_vector(31 downto 0):=(others=>'0'); 
	signal rd_start,last_flag : std_logic:='0';
	signal rd_addr  : std_logic_vector(23 downto 0):=(others=>'0'); 
	signal test_cnt: std_logic_vector(23 downto 0);
	signal rd_length: std_logic_vector(9 downto 0):=(others=>'0'); 
	signal rd_reg,rd_status_reg,mcu_order_cnt_d0 : std_logic_vector(31 downto 0); 
	signal rd_data_reg  : std_logic_vector(7 downto 0); 
	type WR_STATE is(MRAM_RESET,WAIT_STATE,RD_ID,RD_ID_DATA,RD_STATUS_ORDER,RD_STATUS,IDLE,ERASE,RD_EN_CRC,RD_DATA_CRC,WR_ORDER,WR_DATA,WR_ERROR_DONE,RD_EN,RD_DATA);
	signal state,pre_state:WR_STATE:=MRAM_RESET;
	signal rd_id_order: std_logic_vector(7 downto 0):=X"9F"; 
	signal wr_erase_order: std_logic_vector(7 downto 0); 
	signal erase_sector_order: std_logic_vector(31 downto 0);
	signal rd_data_id,flash_id: std_logic_vector(7 downto 0):=(others=>'1'); 
	signal rd_data_status,rd_data_dfim: std_logic_vector(7 downto 0):=(others=>'0'); 
	signal wr_status_reg: std_logic_vector(47 downto 0):=(others=>'0'); 
	signal data_out_cnt:integer range 0 to 7:=0;
	signal byte_cnt : std_logic_vector(23 downto 0):=(others=>'0'); 
	signal CRC_INIT,rd_crc : std_logic_vector(15 downto 0); 
	signal cnt_1h : std_logic_vector(39 downto 0):=(others=>'0') ; --25ns 计数1小时 X"218711A000"
	signal byte_cnt_crc : std_logic_vector(23 downto 0):=(others=>'0'); 
	signal data_to_crc,data_to_crc_vd: std_logic :='0';
	
begin
	
	crc_32_inst:crc_32
	port map(
		CLKIN 		=>CLKIN	,	
		RST_n 		=>RST_n,
		rst_order   =>config_start,
		en	    	=>data_to_crc_vd,
		data_in 	=>data_to_crc,
		crc_out 	=>CRC_INIT,
		done	    =>open
	);
	
	data_to_crc		<=recon_data 	when byte_cnt_crc<=X"AE956D" else '0';	
	data_to_crc_vd	<=recon_data_vd when byte_cnt_crc<=X"AE956D" else '0';
	
	
	process(CLKIN,RST_n)
	begin
        if(RST_n='0')then
			cnt_byte<=0;
		elsif(rising_edge(CLKIN))then
			if(config_start='1' or cnt_byte=7)then
				cnt_byte<=0;
			elsif (recon_data_vd='1')then
				cnt_byte<=cnt_byte+1;
			end if;
		end if;
	end process;
	
	process(CLKIN,RST_n)
	begin
        if(RST_n='0')then
			byte_cnt_crc<=(others=>'0');
		elsif(rising_edge(CLKIN))then
			if(config_start='1')then
				byte_cnt_crc<=(others=>'0');
			elsif(cnt_byte=7)then
				byte_cnt_crc<=byte_cnt_crc+'1';
			else
				byte_cnt_crc<=byte_cnt_crc;
			end if;
		end if;
	end process;			
	
	process(CLKIN,RST_n)
	begin
        if(RST_n='0')then
			recon_data_d0	<='0';
			recon_data_d1	<='0';
			recon_data_vd_d0<='0';
			recon_data_vd_d1<='0';
		elsif(rising_edge(CLKIN))then
			recon_data_d0	<=recon_data;
			recon_data_d1	<=recon_data_d0;
			recon_data_vd_d0<=recon_data_vd;
			recon_data_vd_d1<=recon_data_vd_d0;
		end if;
	end process;
	
	process(CLKIN,RST_n)
	begin
        if(RST_n='0')then
			recon_start_flag<='0';
		elsif(rising_edge(CLKIN))then
			if(config_start='1')then
				recon_start_flag<='1';
			elsif(pre_state= IDLE and state = ERASE)then
				recon_start_flag<='0';
			else
				recon_start_flag<=recon_start_flag;
			end if;
		end if;
	end process;
	
	process(CLKIN,RST_n)
	begin
        if(RST_n='0')then
			verification_flag<='0';
		elsif(rising_edge(CLKIN))then
			if(verification_order='1')then
				verification_flag<='1';
			elsif(pre_state= IDLE and state = RD_STATUS_ORDER)then
				verification_flag<='0';
			else
				verification_flag<=verification_flag;
			end if;
		end if;
	end process;
				
	
	process(CLKIN,RST_n)
	begin
        if(RST_n='0')then
			continue_flag<='0';
		elsif(rising_edge(CLKIN))then
			if(recon_data_vd='0'and recon_data_vd_d0='1')then
				continue_flag<='1';
			elsif(bit_cnt_end=47)then
				continue_flag<='0';
			end if;
		end if;
	end process;
	
	process(CLKIN,RST_n)
	begin
        if(RST_n='0')then
			bit_cnt_end<=0;
		elsif(rising_edge(CLKIN))then
			if(bit_cnt_end=47)then
				bit_cnt_end<=0;	
			elsif(continue_flag='1')then
				bit_cnt_end<=bit_cnt_end+1;	
			end if;
		end if;
	end process;	
	
	process(CLKIN,RST_n)
	begin
        if(RST_n='0')then
			data_buf<=(others=>'0');
		elsif(rising_edge(CLKIN))then
			if(recon_data_vd_d0='1'or continue_flag='1')then
				data_buf<=data_buf(46 downto 0)&recon_data_d0;
			else
				data_buf<=(others=>'0');
			end if;
		end if;
	end process;
	
	process(CLKIN,RST_n)
	begin
        if(RST_n='0')then
			wr_addr<=(others=>'0');
		elsif(rising_edge(CLKIN))then
			if(config_start='1')then
				wr_addr<=X"000400";--写mram初始地址
			elsif (recon_data_vd='0'and recon_data_vd_d0='1')then --下降沿+X100
				wr_addr<=wr_addr+X"000100";
			else
				wr_addr<=wr_addr;
			end if;
		end if;
	end process;
	
	process(CLKIN,RST_n)
	begin
        if(RST_n='0')then
			data_cnt<=0;
		elsif(rising_edge(CLKIN))then
			if(recon_data_vd_d0='1')then
				data_cnt<=data_cnt+1;
			else
				data_cnt<=0;
			end if;
		end if;
	end process;
				
	
	process(CLKIN,RST_n)
	begin
		if(rising_edge(CLKIN))then
			pre_state<=state;
		end if;
	end process;
					
	process(CLKIN,RST_n)
	begin
        if(RST_n='0')then
			state<=MRAM_RESET;
			cnt<=0;
			busy<='0';
			cnt_1h<=(others=>'0');
			verification_crc<='0';
		elsif(rising_edge(CLKIN))then
			case state is
				when MRAM_RESET=> --上电先给MRAM硬复位
					if(cnt=1050)then
						state<=IDLE;
						cnt<=0;
					else
						cnt<=cnt+1;
						state<=state;
					end if;					
				when RD_STATUS_ORDER=>--读CRC
					verification_crc<='0';
					if(cnt=31)then
						state<=RD_STATUS;
						cnt<=0;
					else
						cnt<=cnt+1;
						state<=state;
					end if;	
				when RD_STATUS=>
					if(cnt=15)then
						state<=IDLE;
						cnt<=0;
					else
						cnt<=cnt+1;
						state<=state;
					end if;	
				when RD_ID=>
					if(cnt=7)then
						state<=RD_ID_DATA;
						cnt<=0;
					else
						cnt<=cnt+1;
						state<=state;
					end if;
				when RD_ID_DATA=>
					if(cnt=7)then
						state<=WAIT_STATE;
						cnt<=0;
					else
						cnt<=cnt+1;
						state<=state;
					end if;
				when IDLE=>
					cnt<=0;
					cnt_1h<=cnt_1h+'1';
					verification_crc<='0';
					if(recon_start_flag='1')then
						state<=ERASE;
						busy<='1';
					elsif(recon_data_vd='1')then
						state<=WR_ORDER;
					elsif (busy='0' and load_or_fresh='1')then
						state<=RD_EN;
						busy<='1';
					elsif (busy='0' and (verification_flag='1' or cnt_1h=X"218711A000"))then
						state<=RD_STATUS_ORDER;
						cnt_1h<=(others=>'0');
						busy<='1';
						verification_crc<='1';
					elsif (rd_crc_flag='1')then
						state<=RD_EN_CRC;
						busy<='1';
					else
						state<=state;
					end if;										
				when WAIT_STATE=>
					if(cnt=39999)then
						cnt<=0;	
						state<=RD_ID;
					elsif(cnt>1000)then
						if(TM_trans_status(0)='0')then--不busy了进IDLE等指令
							state<=IDLE;
							cnt<=0;	
						else
							cnt<=cnt+1;
							state<=state;
						end if;
					else
						cnt<=cnt+1;
						state<=state;
					end if;					
				when ERASE=>
					if(cnt=23)then
						cnt<=0;	
						state<=WAIT_STATE;
					else	
						cnt<=cnt+1;
						state<=state;
					end if;	
				when WR_ORDER=>--06+delay+02+addr
					if(cnt=47 )then
						state<=WR_DATA;
						cnt<=0;
					else
						cnt<=cnt+1;
						state<=state;
					end if;
				when WR_DATA=>
					if(recon_data_vd_d0='1'or continue_flag='1')then--拉高后40个时钟写指令写地址，所以continue32
						state<=state;
						cnt<=cnt+1;
					else
						--cnt<=cnt+1;
						if(recon_data_vd='1' and recon_data_vd_d0='0')then--下一个上升沿
							state<=WR_ORDER;
							cnt<=0;
						-- elsif(trans_err='1')then--传输故障wr_status_reg<=X"06+02"&X"0000FF"&X"C2";
							-- state<=WR_ERROR_DONE;
							-- cnt<=0;
						elsif(config_end='1')then  --有最后一帧指令wr_status_reg<=X"06+02"&X"0000FF"&X"D3";48
							state<=WR_ERROR_DONE;
							cnt<=0;
							busy<='0';
						end if;
					end if;
				when WR_ERROR_DONE=>
					if(cnt=63)then
						cnt<=0;
						state<=IDLE;
					else
						cnt<=cnt+1;
						state<=state;
					end if;
				when RD_EN=>  
					if(cnt=31 )then
						state<=RD_DATA;
						cnt<=0;
					else	
						cnt<=cnt+1;
						state<=state;
					end if;
				when RD_DATA=>					
					if(byte_cnt=X"AE9D9C")then
						state<=IDLE;
						busy<='0';
					else
						state<=state;
					end if;	
				when RD_EN_CRC=>  
					if(cnt=31 )then
						state<=RD_DATA_CRC;
						cnt<=0;
					else	
						cnt<=cnt+1;
						state<=state;
					end if;	
				when RD_DATA_CRC=>				
					if(byte_cnt=X"AE956D" and data_out_cnt=6)then
						state<=IDLE;
						busy<='0';
					else
						state<=state;
					end if;			
				when others=>
					state<=IDLE;
			end case;
		end if;
	end process;
					
	process(CLKIN,RST_n)
	begin
        if(RST_n='0')then
			spi_csn<='1';
			spi_wpn<='1';
			spi_data_out<='0';
			rd_id_order<=X"05";	
			wr_erase_order<=X"C7";		
			wr_en_reg<=X"06";
			rd_status_reg<=rd_en_reg&X"0000FE";
			last_flag<='0';
			rd_crc_flag<='0';
		elsif(rising_edge(CLKIN))then
			if(state=MRAM_RESET)then
				if(cnt>=500 and cnt<=510)then
					spi_rstn<='0';
				else
					spi_rstn<='1';
				end if;
			elsif (state=RD_STATUS_ORDER)then
				spi_csn<='0';
				spi_data_out<=rd_status_reg(31);
				rd_status_reg<=rd_status_reg(30 downto 0)&'0';
			elsif (state=RD_STATUS)then	
				spi_csn<='0';
				spi_data_out<='0';
				rd_crc_flag<='1';
			elsif(state=RD_ID)then
				spi_csn<='0';
				spi_data_out<=rd_id_order(7);
				rd_id_order<=rd_id_order(6 downto 0)&'0';
			elsif(state=RD_ID_DATA)then
				spi_data_out<='0';
				spi_csn<='0';	
			elsif(state=IDLE)then
				spi_csn<='1';
				rd_id_order<=X"05";--读状态寄存器
				wr_erase_order<=X"C7";
				rd_en_reg<=X"03";
				wr_en_reg<=X"06";
				rd_reg<=rd_en_reg&X"000400";
				last_flag<='0';
				rd_status_reg<=rd_en_reg&X"0000FE";
				if(recon_start_flag='1')then
					wr_erase_order<=X"C7";
				elsif (busy='0' and load_or_fresh='1')then--
					rd_reg<=rd_en_reg&X"000400";
				elsif (busy='0' and (verification_flag='1' or cnt_1h=X"218711A000"))then
					rd_reg<=rd_en_reg&X"000400";
				elsif (rd_crc_flag='1')then
					rd_crc_flag<='0';
				end if;				
			elsif(state=ERASE)then
				if(cnt>=0 and cnt<=7)then --写使能
					spi_csn<='0';
					spi_data_out<=wr_en_reg(7);
					wr_en_reg<=wr_en_reg(6 downto 0)&'0';
				elsif(cnt>7 and cnt<=15)then --暂停
					spi_csn<='1';
					spi_data_out<='0';
					wr_en_reg<=X"06";
					wr_erase_order<=X"C7";
					rd_id_order<=X"05";
				else
					spi_csn<='0';  --擦除
					spi_data_out<=wr_erase_order(7);
					wr_erase_order<=wr_erase_order(6 downto 0)&'0';
				end if;
			elsif(state=WAIT_STATE)then
				spi_csn<='1';
				wr_en_reg<=X"06";
				spi_data_out<='0';
				wr_erase_order<=X"C7";
				rd_id_order<=X"05";					
			elsif(state=WR_ORDER)then
				if (cnt<=7)then
					spi_csn<='0';
					spi_data_out<=wr_en_reg(7);
					wr_en_reg<=wr_en_reg(6 downto 0)&'0';
				elsif(cnt>7 and cnt<=15)then
					spi_csn<='1';
					wr_en_reg<=X"06";
					spi_data_out<='0';
					wr_addr_reg<=X"02"&wr_addr;
				else
					spi_csn<='0';	
					spi_data_out<=wr_addr_reg(31);
					wr_addr_reg<=wr_addr_reg(30 downto 0)&'0';	
				end if;
			elsif(state=WR_DATA)then
				if(recon_data_vd_d0='1'or continue_flag='1')then--拉高后时钟写指令写地址，所以continue
					spi_csn<='0';
					spi_data_out<=data_buf(47);
					wr_addr_reg<=X"02"&wr_addr; --写指令+写地址
				else
					if(trans_err='1')then--传输故障
						wr_status_reg<=X"02"&X"0000FE"&CRC_INIT;
					elsif(config_end='1')then  --有最后一帧指令
						wr_status_reg<=X"02"&X"0000FE"&CRC_INIT; 
					end if;
					spi_data_out<='0';
					spi_csn<='1';
				end if;	
			elsif (state=WR_ERROR_DONE)then
				if(cnt<=7)then
					spi_csn<='0';
					spi_data_out<=wr_en_reg(7);
					wr_en_reg<=wr_en_reg(6 downto 0)&'0';
				elsif(cnt>7 and cnt<=15)then
					spi_csn<='1';
					wr_en_reg<=X"06";
				else
					spi_csn<='0';
					spi_data_out<=wr_status_reg(47);
					wr_status_reg<=wr_status_reg(46 downto 0)&'0';
				end if;
			elsif (state=RD_EN)then
				spi_csn<='0';
				spi_data_out<=rd_reg(31);
				rd_reg<=rd_reg(30 downto 0)&'0';
			elsif (state=RD_DATA)then
				spi_data_out<='0';
				if(byte_cnt=X"AE9D9C")then --11443612+1
					spi_csn<='1';
					last_flag<='1';
				else
					spi_csn<='0';
					last_flag<='0';
				end if;
			elsif (state=RD_EN_CRC)then
				spi_csn<='0';
				spi_data_out<=rd_reg(31);
				rd_reg<=rd_reg(30 downto 0)&'0';
			elsif (state=RD_DATA_CRC)then
				spi_data_out<='0';
				if(byte_cnt=X"AE956D" and data_out_cnt=6)then --11443612+1
					spi_csn<='1';
					last_flag<='1';
				else
					spi_csn<='0';
					last_flag<='0';
				end if;
			
			end if;	
		end if;
	end process;
		
	process(CLKIN,RST_n)
	begin
        if(RST_n='0')then
			rd_data_id<=(others=>'1');
			TM_trans_status<=(others=>'1');
		elsif(rising_edge(CLKIN))then
			if(config_start='1')then
				TM_trans_status<=(others=>'1');
				rd_data_id<=(others=>'1');
			elsif(pre_state=RD_ID_DATA)then
				rd_data_id<=rd_data_id(6 downto 0)&MRAM_MISO;
				TM_trans_status<=TM_trans_status;
			else
				TM_trans_status<=rd_data_id;
			end if;
		end if;
	end process;
	
	process(CLKIN,RST_n)
	begin
        if(RST_n='0')then
			rd_data_status<=(others=>'0');
		elsif(rising_edge(CLKIN))then
			if(pre_state=RD_ID_DATA)then	
				rd_data_status<=rd_data_status(6 downto 0)&MRAM_MISO;
			end if;
		end if;
	end process;
	
	process(CLKIN,RST_n)
	begin
        if(RST_n='0')then
			rd_crc<=(others=>'0');
			crc_flash<=(others=>'0');
		elsif(rising_edge(CLKIN))then
			if(pre_state=RD_STATUS)then	
				rd_crc<=rd_crc(14 downto 0)&MRAM_MISO;
				crc_flash<=crc_flash;
			else
				crc_flash<=rd_crc;
			end if;
		end if;
	end process;
	
	process(CLKIN,RST_n)
	begin
        if(RST_n='0')then
			rd_data_reg<=(others=>'0');
			data_out_cnt<=0;
			crc_data<='0';
			crc_en<='0';
		elsif(rising_edge(CLKIN))then
			if(pre_state=RD_DATA)then
				crc_data<='0';
				crc_en	<='0';
				rd_data_reg<=rd_data_reg(6 downto 0)&MRAM_MISO;
				if(data_out_cnt=7)then
					data_out_cnt<=0;
				else
					data_out_cnt<=data_out_cnt+1;
				end if;
			elsif (pre_state=RD_DATA_CRC)then
				crc_data<=MRAM_MISO;
				crc_en <='1';
				rd_data_reg<=rd_data_reg(6 downto 0)&MRAM_MISO;
				if(data_out_cnt=7)then
					data_out_cnt<=0;
				else
					data_out_cnt<=data_out_cnt+1;
				end if;
			else
				data_out_cnt<=0;
				rd_data_reg<=(others=>'0');
				crc_data<='0';
				crc_en<='0';
			end if;
		end if;
	end process;
	
	process(CLKIN,RST_n)
	begin
        if(RST_n='0')then		
			data_out_done_t<='0';
		elsif(rising_edge(CLKIN))then
			if(pre_state=RD_DATA or pre_state=RD_DATA_CRC )then
				if(data_out_cnt=7)then
					data_out_done_t<='1';
				else
					data_out_done_t<='0';
				end if;
			else
				data_out_done_t<='0';
			end if;
		end if;
	end process;	

	process(CLKIN,RST_n)
	begin
        if(RST_n='0')then
			data_byte_out<=(others=>'0');
			data_out_done<='0';
		elsif(rising_edge(CLKIN))then
			if(pre_state=RD_DATA or pre_state=RD_DATA_CRC)then
				data_out_done<=data_out_done_t;
				if(data_out_done_t='1')then
					data_byte_out<=rd_data_reg;
				else
					data_byte_out<=data_byte_out;
				end if;
			
			end if;
		end if;
	end process;
	
	process(CLKIN,RST_n)
	begin
        if(RST_n='0')then
			byte_cnt<=(others=>'0');
		elsif(rising_edge(CLKIN))then
			if (data_out_done='1')then
				byte_cnt<=byte_cnt+'1';
			elsif(pre_state= IDLE)then
				byte_cnt<=(others=>'0');
			else
				byte_cnt<=byte_cnt;
			end if;
		end if;
	end process;
				
	MRAM_CSn<=spi_csn;
	MRAM_SCK<=not CLKIN ;--when spi_csn='0' else '0';
	MRAM_MOSI<=spi_data_out;
	MRAM_RSTn<=spi_rstn;
	MRAM_WPn<='1';
   -- architecture body
end architecture_SPI_MARAM_JJM;

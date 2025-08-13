--------------------------------------------------------------------------------
-- Company: <Name>
--
-- File: CFG_SELECTMAP.vhd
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

entity CFG_SELECTMAP is
port (

	CLKIN		 		: IN  std_logic;  --40M
	RST_n		 		: IN  std_logic;	
	UPDATE_ORDER		: IN  std_logic;
	BACK_ORDER			: IN  std_logic;
	test_order 			: IN  std_logic;
	TM_CFG_CNT			: OUT std_logic_vector(3 downto 0);
	TM_FRESH_ERR		: OUT std_logic;--0正常 1异常
	load_area			: OUT std_logic_vector(1 downto 0);
	FLASH_DATA			: IN std_logic_vector(7 downto 0);
	FLASH_DATA_DONE 	: IN  std_logic;  --每读出一个字节done拉高一个时钟周期
	FLASH_START_RD_CG   : OUT std_logic;
	FLASH_START_RD_BF1  : OUT std_logic;
	CCLK				: OUT std_logic;
	RDWR				: OUT std_logic;
	CSn					: OUT std_logic;
	DATA_OUT			: INOUT std_logic_vector(7 downto 0);
	PROG				: OUT std_logic;
	CFG_DONE			: IN  std_logic;
	INIT				: IN  std_logic
);
end CFG_SELECTMAP;
architecture architecture_CFG_SELECTMAP of CFG_SELECTMAP is

	type CFG_STATE is(IDLE,CFG_START,WAIT_INIT,CFG_PREPARE,REFRESH,CSN_PRE,WAIT_RD,RD_OEDER_STATE,WAIT_DATAIN,RD_FARDATA,RD_STATDATA,WAIT_OUT,HEAD_DATA,LOAD_STREAM,SEND_STREAM,WAIT_DONE,WAIT_FRESH_DONE,CFG_FINISH);
	signal state,pre_state:CFG_STATE;
	signal program_r,csn_r,rdwr_r,cclk_r,flash_start_r,init_r,load_flag,back_flag :std_logic;
	signal data_out_r : std_logic_vector(7 downto 0) ; 
	signal cnt,cnt_init :integer range 0 to 900000:=0;
	signal cnt_div:integer range 0 to 15:=0;
	signal cfg_err_cnt: std_logic_vector(7 downto 0) ; 
	signal cfg_cnt: std_logic_vector(3 downto 0) ; 
	signal index:integer range 0 to 127:=0;
	signal cnt_delay:integer range 0 to 8191:=0;
	signal byte_size  : std_logic_vector(23 downto 0) ; 
	signal time_cnt,back_cnt: std_logic_vector(39 downto 0) ; --2min =11E1A3000,3min=1AD274800,20s=2FAF0800,10s=17D78400
	signal test_flag_1,test_flag_2,test_flag_3:std_logic;
	signal cclk_t,rd_far_flag,far_stat_err,cfg_err_flag,cfg_done_t:std_logic;
	signal far_data_reg,far_data,stat_data_reg,stat_data : std_logic_vector(55 downto 0) ;
	type data_array is array (59 downto 0) of std_logic_vector(7 downto 0);
	type data_array_bin is array (99 downto 0) of std_logic_vector(7 downto 0);
	constant rd_far_order : data_array := (
        x"FF", x"FF", x"FF", x"FF",
        x"00", x"00", x"00", x"BB",
        x"11", x"22", x"00", x"44",
        x"FF", x"FF", x"FF", x"FF",
        x"AA", x"99", x"55", x"66",
        x"20", x"00", x"00", x"00",
        x"30", x"00", x"80", x"01",
        x"00", x"00", x"00", x"07",
        x"30", x"00", x"20", x"01",
        x"00", x"37", x"C1", x"00",
        x"28", x"00", x"20", x"01",
        x"20", x"00", x"00", x"00",
        x"20", x"00", x"00", x"00",
        x"20", x"00", x"00", x"00",
        x"20", x"00", x"00", x"00"
    );
	constant rd_status_order: data_array := (
		  x"FF", x"FF", x"FF", x"FF",
		  x"00", x"00", x"00", x"BB",
		  x"11", x"22", x"00", x"44",
		  x"FF", x"FF", x"FF", x"FF",
		  x"AA", x"99", x"55", x"66",
		  x"20", x"00", x"00", x"00",
		  x"20", x"00", x"00", x"00",
		  x"20", x"00", x"00", x"00",
		  x"20", x"00", x"00", x"00",
		  x"20", x"00", x"00", x"00",
		  x"28", x"00", x"E0", x"01",
		  x"20", x"00", x"00", x"00",
		  x"20", x"00", x"00", x"00",
		  x"20", x"00", x"00", x"00",
		  x"20", x"00", x"00", x"00"
    );
	constant data_replace : data_array_bin := (
        x"FF", x"FF", x"FF", x"FF",
        x"00", x"00", x"00", x"BB",
        x"11", x"22", x"00", x"44",
        x"FF", x"FF", x"FF", x"FF",
        x"AA", x"99", x"55", x"66",
        x"20", x"00", x"00", x"00",
        x"30", x"00", x"80", x"01",
        x"00", x"00", x"00", x"07",
        x"20", x"00", x"00", x"00",
        x"20", x"00", x"00", x"00",
        x"30", x"01", x"80", x"01",
        x"03", x"65", x"10", x"93",
        x"30", x"00", x"C0", x"01",
        x"00", x"00", x"01", x"09",
        x"30", x"00", x"A0", x"01",
        x"00", x"00", x"00", x"09",
        x"30", x"00", x"80", x"01",
        x"00", x"00", x"00", x"06",
        x"20", x"00", x"00", x"00",
        x"30", x"00", x"20", x"01",
        x"00", x"00", x"00", x"00",
        x"30", x"00", x"80", x"01",
        x"00", x"00", x"00", x"01",
        x"30", x"00", x"40", x"00",
        x"50", x"22", x"BF", x"1A"
    );
	
	
	
begin

	process(CLKIN,RST_n)
	begin
		if(RST_n='0')then
			init_r<='1';
		elsif(rising_edge (CLKIN))then
			init_r<=INIT;
		end if;
	end process;
	
	process(CLKIN,RST_n)
	begin
		if(rising_edge (CLKIN))then
			pre_state<=state;
		end if;
	end process;
	
	process(CLKIN,RST_n)
	begin
		if(RST_n='0')then
			load_flag<='0';
		elsif(rising_edge (CLKIN))then
			if(pre_state=CFG_FINISH and state=IDLE)then
				load_flag<='0';
			elsif(UPDATE_ORDER ='1' or BACK_ORDER='1' or cfg_err_flag ='1' or back_cnt=X"04C4B400")then--连续三次加载不成功就去加载重构区
				load_flag<='1';
			elsif (time_cnt=X"1AD274800" or test_order='1')then
				load_flag<='0';			
			else
				load_flag<=load_flag;
			end if;
		end if;
	end process;
	
	process (CLKIN,RST_n)
	begin
		if(RST_n='0')then
			load_area<="00";--00加载基础区 11重构区
		elsif(rising_edge(CLKIN))then
			if(BACK_ORDER='1')then
				load_area	<="00";
			elsif (UPDATE_ORDER='1')then
				load_area	<="11";
			elsif(load_area ="00" and cfg_err_cnt=X"03")then
				load_area	<="11";  
			elsif(load_area ="11" and cfg_err_cnt=X"03") then
				load_area	<="00";
			else
				load_area<=load_area;
			end if;		
		end if;
	end process;
	
	
	process(CLKIN,RST_n)
	begin
		if(RST_n='0')then
			back_cnt<=(others=>'0');
		elsif(rising_edge (CLKIN))then
			if(back_cnt=X"04C4B401")then --上电计数2s加载备份区
				back_cnt<=back_cnt;
			else
				back_cnt<=back_cnt+'1';
			end if;
		end if;
	end process;
	
	process(CLKIN,RST_n)
	begin
		if(RST_n='0')then
			program_r		<='1';
			csn_r			<='1';
			rdwr_r			<='1';
			cclk_r			<='0';
			data_out_r		<=(others=>'0');
			state			<=IDLE;
			byte_size		<=(others=>'0');
			flash_start_r	<='0';
			time_cnt   		<=(others=>'0');
			test_flag_1		<='0';
			test_flag_2		<='0';
			test_flag_3		<='0';
			rd_far_flag		<='0';
			cnt_delay  		<=0;
			cfg_err_cnt		<=(others=>'0');
			cfg_err_flag 	<='0';
		elsif(rising_edge (CLKIN))then
			case state is
				when IDLE =>	
					program_r		<='1';
					csn_r			<='1';
					rdwr_r			<='1';
					cclk_r			<='0';
					data_out_r		<=(others=>'0');	
					byte_size		<=(others=>'0');	
					flash_start_r	<='0';		
					test_flag_1		<='0';
					test_flag_2		<='0';
					test_flag_3		<='0';
					rd_far_flag		<='0';
					cnt_delay		<=0;
					if(UPDATE_ORDER ='1' or BACK_ORDER='1' or cfg_err_flag ='1' or back_cnt=X"04C4B400")then
						state<=CFG_START;
						time_cnt<=(others=>'0');
					elsif(time_cnt=X"1AD274800")then --3min刷新一次 1AD274800
						time_cnt<=(others=>'0');
						state<=REFRESH;
					elsif(	test_order='1')then
						state<=REFRESH;
						time_cnt<=(others=>'0');
					else
						time_cnt<=time_cnt+'1';
						state<=state;
					end if;
				when CFG_START =>	
					if (cnt<899997)then
						program_r<='0';
						state<=state;
						cnt<=cnt+1;
					else
						cnt<=0;
						program_r<='1';
						state<=WAIT_INIT;
					end if;
				when WAIT_INIT =>
					csn_r<='1';
					cclk_r<='0';
					data_out_r<=(others=>'0');	
					if(init_r='1')then
						flash_start_r<='1';
						state<=CFG_PREPARE;
					else
						state<=state;
					end if;
				when CFG_PREPARE =>
					flash_start_r<='0';
					rdwr_r<='0';
					state<=LOAD_STREAM;
				when LOAD_STREAM =>
					if(FLASH_DATA_DONE='1')then
						cnt<=0;
						state<=SEND_STREAM;
					else
						if(cnt>2000)then --超时跳到结束状态
							cnt<=0;
							state<= CFG_FINISH;
						else
							cnt<=cnt+1;
							state<= LOAD_STREAM;
						end if;
					end if;
				when SEND_STREAM =>
					if (load_flag='1' and byte_size <=X"AE9D9D")then--11443612+1
						if(cnt=0)then
							csn_r<='0';
							cclk_r<='0';
							cnt<=cnt+1;
							data_out_r<=FLASH_DATA;
						elsif(cnt=5)then
							cclk_r<='1';
							byte_size<= byte_size + '1';
							state<=LOAD_STREAM;
						else
							cnt<=cnt +1;
						end if;										
					elsif(load_flag='0' and byte_size <=X"0000EB")then--刷新
						csn_r<='1';
						cclk_r<='0';
						test_flag_1<='1';
						if(cnt=0)then
							cnt<=cnt+1;
							data_out_r<=X"00";
						elsif(cnt=5)then
							byte_size<= byte_size + '1';
							state<=LOAD_STREAM;
						else
							cnt<=cnt +1;
						end if;
					elsif(load_flag='0' and byte_size >X"0000EB" and byte_size<=X"AE956B")then--c
						if(cnt=0)then
							csn_r<='0';
							cclk_r<='0';
							cnt<=cnt+1;
							data_out_r<=FLASH_DATA;
						elsif(cnt=5)then
							cclk_r<='1';
							byte_size<= byte_size + '1';
							state<=LOAD_STREAM;
						else
							cnt<=cnt +1;
						end if;	
					elsif (load_flag='0' and  byte_size>X"AE956B")then
						state<=WAIT_FRESH_DONE;
						csn_r<='1';
						rdwr_r<='1';
					else
						state<=WAIT_DONE;
						csn_r<='1';
					end if;
				when REFRESH =>
					cclk_r<=cclk_t;
					rdwr_r<='1';
					if(cnt_init=15 or cnt_init=96)then
						state<=CSN_PRE;
						csn_r<='0';						
					else
						state<=state;
					end if;
				when CSN_PRE=>
					cclk_r<=cclk_t;
					test_flag_2<='1';
					if (cnt_init=17 or cnt_init=98)then
						rdwr_r<='0';
					elsif(cnt_init=19 or cnt_init=100)then
						csn_r<='1';
					elsif (cnt_init=31 or cnt_init=112)then
						csn_r<='1';
						state<=WAIT_RD;
					end if;
				when WAIT_RD=>
					cclk_r<='0';
					cnt<=cnt+1;
					if(cnt=15)then
						cnt<=0;
						state<=RD_OEDER_STATE;
					end if;		
				when RD_OEDER_STATE=>
					cclk_r<=cclk_t;
					rdwr_r<='0';
					if(index>=1)then
						csn_r<='0';
					else
						csn_r<='1';
					end if;
					if(rd_far_flag='0')then
						if(cclk_t='0' and cclk_r='1')then
							data_out_r<=rd_far_order(59-index)(7 downto 0);
						elsif(index=60 and cnt_div=7)then
							state<=WAIT_DATAIN;
							csn_r<='1';
						end if;
					elsif(rd_far_flag='1')then
						if(cclk_t='0' and cclk_r='1')then
							data_out_r<=rd_status_order(59-index)(7 downto 0);
						elsif(index=60 and cnt_div=7)then
							state<=WAIT_DATAIN;
							csn_r<='1';
						end if;
					end if;						
				when WAIT_DATAIN=>
					cclk_r<=cclk_t;
					if(rd_far_flag='0')then--读FAR
						if(cnt_init=62 )then
							rdwr_r<='1';
						elsif(cnt_init=73 )then						
							rdwr_r<='1';
							state<=RD_FARDATA;
							test_flag_2<='0';
						end if;
					elsif(rd_far_flag='1')then--读完FAR标志，去读status
						if(cnt_init=62)then
							rdwr_r<='1';
						elsif(cnt_init=73)then						
							rdwr_r<='1';
							state<=RD_STATDATA;
						end if;
					end if;						
				when RD_FARDATA=>
					csn_r<='0';
					cclk_r<=cclk_t;
					if(cnt_init=80  and cnt_div=6)then
						csn_r<='1';
						state<=REFRESH;
						rd_far_flag<='1';
					end if;
				when RD_STATDATA=>
					csn_r<='0';
					cclk_r<=cclk_t;
					rdwr_r<='1';
					if(cnt_init=80  and cnt_div=6)then
						csn_r<='1';
						state<=WAIT_OUT;
						rd_far_flag<='0';
					end if;		
				when WAIT_OUT=>					
					cnt<=cnt+1;
					cclk_r<=cclk_t;
					if(cnt>=158 and cnt<=193)then
						csn_r<='0';
						if(cnt=174)then
							rdwr_r<='0';
						end if;
					elsif(cnt=194)then
						csn_r<='1';
					elsif (cnt=270)then
						cnt<=0;
						state<=HEAD_DATA;	
						test_flag_3<='1';
					else
						csn_r<='1';
						--rdwr_r<='0';
					end if;	
				when HEAD_DATA=>
					cclk_r<=cclk_t;
					if(index>=1)then
						csn_r<='0';
					else
						csn_r<='1';
					end if;
					
					if(cclk_t='0' and cclk_r='1')then
						data_out_r<=data_replace(99-index)(7 downto 0);
					elsif(index=100 and cnt_div=7)then
						test_flag_3<='0';
						state<=WAIT_INIT;
						csn_r<='1';
					end if;
				when WAIT_DONE =>
					if(cnt=0)then
						cclk_r<='0';
						cnt<=cnt+1;
					elsif(cnt=5)then
						cclk_r<='1';
						cnt<=cnt+1;
					elsif (cnt=9)then
						cnt_delay<=cnt_delay+1;						
						if(cnt_delay<=15)then
							state<=WAIT_DONE;
							cnt<=0;
						elsif(cnt_delay>15 and CFG_DONE='1')then
							state		 <=CFG_FINISH;
							cnt			 <=0;
							cnt_delay    <=0;
							cfg_err_cnt  <=(others=>'0');
							cfg_err_flag <='0';
						elsif(cnt_delay=8191)then
							state		 <=CFG_FINISH;
							cnt			 <=0;
							cnt_delay	 <=0;
							cfg_err_cnt  <=cfg_err_cnt+'1';
							cfg_err_flag <='1';
						end if;
					else
						cnt<=cnt+1;
					end if;
				when WAIT_FRESH_DONE=>
					test_flag_1<='0';
					cclk_r<=cclk_t;
					if(cclk_t='0' and cclk_r='1')then
						cnt_delay<=cnt_delay+1;
					end if;
					if (cnt_delay=17)then
						csn_r<='0';
					elsif(cnt_delay=19)then
						rdwr_r<='0';
					elsif(cnt_delay=21)then
						csn_r<='1';
					elsif(cnt_delay=34)then
						rdwr_r<='1';
						state<=IDLE;
					end if;					
				when CFG_FINISH =>
					program_r<='1';
					csn_r<='1';
					rdwr_r<='0';
					cclk_r<='0';
					byte_size<=(others=>'0');
					data_out_r<=(others=>'0');
					cnt<=0;
					flash_start_r<='0';
					state<=IDLE;
					if(cfg_err_cnt=X"03")then
						cfg_err_cnt<=(others=>'0');
					else
						cfg_err_cnt<=cfg_err_cnt;
					end if;
				when others =>
					state<=IDLE;
			end case;
		end if;
	end process;
	
	process (CLKIN,RST_n)
	begin
		if(RST_n='0')then
			cfg_cnt<=(others=>'0');
		elsif(rising_edge(CLKIN))then
			if(CFG_DONE='1' and cfg_done_t='0')then
				cfg_cnt<=cfg_cnt+'1';
			else
				cfg_cnt<=cfg_cnt;
			end if;
		end if;
	end process;
	
	process (CLKIN,RST_n)
	begin
		if(RST_n='0')then
			cnt_div<=0;
			cnt_init<=0;
		elsif(rising_edge(CLKIN))then
		--	if (pre_state=REFRESH or pre_state=CSN_PRE or pre_state=RD_OEDER_STATE or pre_state=WAIT_DATAIN or pre_state=RD_FARDATA or pre_state=RD_STATDATA or pre_state=WAIT_OUT or pre_state=HEAD_DATA or pre_state=WAIT_INIT)then
			if(pre_state=IDLE or pre_state=WAIT_RD or pre_state=LOAD_STREAM)then	
				cnt_init<=0;
			else
				if(cnt_div=7)then
					cnt_div<=0;
					cnt_init<=cnt_init+1;
				else
					cnt_div<=cnt_div+1;
				end if;
			end if;
		end if;
	end process;
	
	process (CLKIN,RST_n)
	begin
		if(RST_n='0')then
			cclk_t<='0';
		elsif(rising_edge(CLKIN))then
			if(pre_state=WAIT_RD or pre_state=IDLE or pre_state=LOAD_STREAM)then
				cclk_t<='0';
			else
				if(cnt_div=4 or cnt_div=7)then
					cclk_t<= not cclk_t;
				else
					cclk_t<=cclk_t;
				end if;
			end if;
		end if;
	end process;
	
	process (CLKIN,RST_n)
	begin
		if(RST_n='0')then
			index<=0;
		elsif(rising_edge(CLKIN))then
			if(pre_state=RD_OEDER_STATE or pre_state=HEAD_DATA)then
				if(cclk_t='0' and cclk_r='1')then
					index<=index+1;
				else
					index<=index;
				end if;
			else
				index<=0;
			end if;
		end if;
	end process;
	process (CLKIN,RST_n)
	begin
		if(RST_n='0')then
			far_data_reg<=(others=>'0');
			far_data    <=(others=>'0');
		elsif(rising_edge(CLKIN))then
			if(pre_state=RD_FARDATA)then
				if(cclk_t='0' and  cclk_r='1')then
					far_data_reg<=far_data_reg(47 downto 0)&DATA_OUT;
				else
					far_data_reg<=far_data_reg;
				end if;
			else
				far_data<=far_data_reg;
			end if;
		end if;
	end process;
	
	process (CLKIN,RST_n)
	begin
		if(RST_n='0')then
			stat_data_reg<=(others=>'0');
			stat_data    <=(others=>'0');
		elsif(rising_edge(CLKIN))then
			if(pre_state=RD_STATDATA)then
				if(cclk_t='0' and  cclk_r='1')then
					stat_data_reg<=stat_data_reg(47 downto 0)&DATA_OUT;
				else
					stat_data_reg<=stat_data_reg;
				end if;
			else
				stat_data<=stat_data_reg;
			end if;
		end if;
	end process;
	
	process (CLKIN,RST_n)
	begin
		if(RST_n='0')then
			TM_FRESH_ERR<='0';
		elsif(rising_edge(CLKIN))then
			if(state=HEAD_DATA)then
				if(far_data(39 downto 0)=X"0037C10000" and stat_data(39 downto 0)=X"52007EFC00")then
					TM_FRESH_ERR<='0';
				else
					TM_FRESH_ERR<='1';
				end if;
			else
				TM_FRESH_ERR<=TM_FRESH_ERR;
			end if;
		end if;
	end process;
	
	process (CLKIN,RST_n)
	begin
		if(RST_n='0')then	
			cfg_done_t<='0';
		elsif(rising_edge(CLKIN))then
			cfg_done_t<=CFG_DONE;
		end if;
	end process;
					
			
	TM_CFG_CNT	  		<=cfg_cnt;
	DATA_OUT	  		<=data_out_r    when rdwr_r='0' else  (others => 'Z');
	FLASH_START_RD_CG	<=flash_start_r when load_area="11" else '0';
	FLASH_START_RD_BF1  <=flash_start_r when load_area="00" else '0';
	PROG		  		<=program_r;
	CSn			  		<=csn_r;
	RDWR 		  		<=rdwr_r;
	CCLK		  		<=cclk_r;
	
   -- architecture body
end architecture_CFG_SELECTMAP;

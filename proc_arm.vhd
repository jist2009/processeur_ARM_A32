library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity top is 
	port(
		clk: in std_logic;
		rst: in std_logic
	);
end entity top;

architecture proc_arm of top is

	-- Signaux du Program Counter (32 bits)
	signal PC : unsigned(31 downto 0) := (others => '0');
	
	-- Memoire d'instructions simulee 
	type mem_type is array (0 to 15) of std_logic_vector(31 downto 0);
	signal instr_mem : mem_type := (
		0 => x"E3A00001", -- MOV R0
		1 => x"E3A01002", -- MOV R1
		others => x"E1A00000" -- NOP
	);
	
	-- Fil combinatoire de l'instruction lue
	signal instr_fetched : std_logic_vector(31 downto 0);
	
	-- Registre tampon IF/ID (vers étage Decode)
	signal IF_ID_instr : std_logic_vector(31 downto 0) := (others => '0');
	signal IF_ID_pc    : unsigned(31 downto 0) := (others => '0');
	
	
	-- Partie Decode 
	-- Signaux de décodage combinatoires 
	signal dec_cond 	: std_logic_vector(3 downto 0);
	signal dec_op 		: std_logic_vector(1 downto 0);
	signal dec_funct	: std_logic_vector(5 downto 0);
	signal dec_rn 		: std_logic_vector(3 downto 0);
	signal dec_rd		: std_logic_vector(3 downto 0);
	signal dec_rm		: std_logic_vector(3 downto 0);
	signal dec_imm12 	: std_logic_vector(11 downto 0);
	signal dec_imm24	: std_logic_vector(23 downto 0);
	
	-- Signaux de contrôle 
	signal ctrl_reg_write 	: std_logic;
	signal ctrl_mem_write 	: std_logic;
	signal ctrl_mem_read  	: std_logic;
	signal ctrl_branch		: std_logic;
	signal ctrl_alu_op 		: std_logic_vector(3 downto 0);
	signal ctrl_alu_src		: std_logic;
	
    -- Registre tampon ID/EX (vers étage Execute)
    signal ID_EX_cond      	: std_logic_vector(3 downto 0)  := (others => '0');
    signal ID_EX_rn        	: std_logic_vector(3 downto 0)  := (others => '0');
    signal ID_EX_rd        	: std_logic_vector(3 downto 0)  := (others => '0');
    signal ID_EX_rm       	: std_logic_vector(3 downto 0)  := (others => '0');
    signal ID_EX_imm12     	: std_logic_vector(11 downto 0) := (others => '0');
    signal ID_EX_imm24     	: std_logic_vector(23 downto 0) := (others => '0');
    signal ID_EX_reg_write 	: std_logic := '0';
    signal ID_EX_mem_write 	: std_logic := '0';
    signal ID_EX_mem_read  	: std_logic := '0';
    signal ID_EX_branch    	: std_logic := '0';
    signal ID_EX_alu_op    	: std_logic_vector(3 downto 0)  := (others => '0');
	signal ID_EX_alu_src	: std_logic := '0';
	
	-- Partie Execute
	-- Signaux de resultat
	type reg_array is array (0 tp 15) of std_logic_vector(31 downto 0);
	signal reg_file : reg_array := (others => others => '0'));
	
	signal op1_val 			: std_logic_vector(31 downto 0);
	signal op2_val 			: std_logic_vector(31 downto 0);
	signal flag_c 			: std_logic := '0'; 			-- Carry input 
	signal alu_c			: std_logic;					-- Carry output
		
	begin 
	
	instr_fetched <= instr_mem(to_integer(PC(5 downto 2)));
	
	-- étage Ftech synchrone 
	process(clk, rst)
	begin 
		if rst = '1' then 
			PC			<= (others => '0');
			IF_ID_instr <= (others => '0');
			IF_ID_pc  	<= (others => '0');
		elsif rising_edge(clk) then
			IF_ID_instr <= instr_fetched;
			IF_ID_pc 	<= PC;
			
			PC <= PC + 4;
		end if;
	end process;
		
-- Partie Decode 

	-- 1. Extraction combinatoire des champs 
	dec_cond	<= IF_ID_instr(31 downto 28);
	dec_op		<= IF_ID_instr(27 downto 26);
	dec_funct	<= IF_ID_instr(25 downto 20);
	dec_rn 		<= IF_ID_instr(19 downto 16); -- registre source 1
	dec_rd 		<= IF_ID_instr(15 downto 12); -- registre destinataire
	dec_rm 		<= IF_ID_instr(3 downto 0);   -- registre source 2
	dec_imm12 	<= IF_ID_instr(11 downto 0);  -- Immédiat (Data/Mémoire)
	dec_imm24   <= IF_ID_instr(23 downto 0);  -- Offset branchement
	
	-- 2. Unité de contrôle combinatoire 
	process(dec_op, dec_funct)
	begin
		-- Valeurs par défaut (évite les latches)
		ctrl_reg_write <= '0';
		ctrl_mem_write <= '0';
		ctrl_mem_read  <= '0';
		ctrl_branch    <= '0';
		ctrl_alu_op    <= "0000";
		ctrl_alu_src   <= dec_funct(5); -- Bit 25 (I) : 0 = Registre Rm, 1 = Immédiat
		    
		case dec_op is 
		        when "00" => -- Calcul
		            ctrl_alu_op <= dec_funct(4 downto 1); 
		            -- On écrit dans Rd sauf pour les instructions de test (TST, TEQ, CMP, CMN)
		            -- Cette condition est optionnelle car les instructions cités ne sont pas ajoutés. Mais le code dans le if doit être effectué
		            if dec_funct(4 downto 3) /= "10" then 
		                ctrl_reg_write <= '1';
		            end if;
		            
		        when "01" => -- Mémoire
		            ctrl_alu_op <= "0100"; -- Addition pour calculer l'adresse Rn + Offset
		            if dec_funct(0) = '1' then -- Bit 20 (L) = 1 -> Load (LDR)
		                ctrl_mem_read  <= '1';
		                ctrl_reg_write <= '1';
		            else                       -- Bit 20 (L) = 0 -> Store (STR)
		                ctrl_mem_write <= '1';
		            end if; 
		            
		        when "10" => -- Branchement 
		            if dec_funct(5) = '1' then -- Bit 25 = 1 confirme que c'est un branchement
		                ctrl_branch <= '1';
		            end if;
		            
		        when others => 
		            null; -- NOP ou non supporté
		end case;
	end process;
    
    
	-- 3. Registre tampon ID/EX synchrone (transmission vers Execute)
    process(clk, rst)
    begin
        if rst = '1' then
            ID_EX_cond      <= (others => '0');
            ID_EX_rn        <= (others => '0');
            ID_EX_rd        <= (others => '0');
            ID_EX_rm        <= (others => '0');
            ID_EX_imm12     <= (others => '0');
            ID_EX_imm24     <= (others => '0');
            ID_EX_reg_write <= '0';
            ID_EX_mem_write <= '0';
            ID_EX_mem_read  <= '0';
            ID_EX_branch    <= '0';
            ID_EX_alu_op    <= (others => '0');
        elsif rising_edge(clk) then
            ID_EX_cond      <= dec_cond;
            ID_EX_rn        <= dec_rn;
            ID_EX_rd        <= dec_rd;
            ID_EX_rm        <= dec_rm;
            ID_EX_imm12     <= dec_imm12;
            ID_EX_imm24     <= dec_imm24;
            ID_EX_reg_write <= ctrl_reg_write;
            ID_EX_mem_write <= ctrl_mem_write;
            ID_EX_mem_read  <= ctrl_mem_read;
            ID_EX_branch    <= ctrl_branch;
            ID_EX_alu_op    <= ctrl_alu_op;
        end if;
    end process;
		
-- Partie Execute

	
	op1_val <= reg_file(to_integer(unsigned(ID_EX_rn));
	op2_val <= (x"00000" & ID_EX_imm12) when ID_EX_alu_src = '1' 
				else reg_file(to_integer(unsigned(ID_EX_rm)));
	
	-- Famille Operation
	process(ID_EX_alu_op, ID_EX_alu_src, op1_val, op2_val, flag_c) 
	variable tmp 	: unsigned(32 downto 0);
	variable c_in 	: unsigned(0 downto 0); 
	begin 
		alu_res <= (others => '0');
		alu_c 	<= flag_c; 
		c_in(0) := flag_c;
		
		case ID_EX_alu_op is 
			when "0000" => -- AND 
				alu_res <= op1_val and op2_val;
			when "0001" => -- EOR (XOR)
			    alu_res <= op1_val xor op2_val;
			when "0010" => -- SUB
			    alu_res <= std_logic_vector(unsigned(op1_val) - unsigned(op2_val));
			when "0011" => -- RSB
			    alu_res <= std_logic_vector(unsigned(op2_val) - unsigned(op1_val));
			when "0100" => -- ADD
			    tmp := ('0' & unsigned(op1_val)) + ('0' & unsigned(op2_val));
			    alu_res <= std_logic_vector(unsigned(op1_val) + unsigned(op2_val));
			    alu_c 	<= tmp(32);
			when "0101" => -- ADC 
				tmp := ('0' & unsigned(op1_val)) + ('0' & unsigned(op2_val)) + c_in;
				alu_res <= std_logic_vector(tmp(31 downto 0));
				alu_c  	<= tmp(32);
				
			when "0010" => -- SUB
		        tmp := ('0' & unsigned(op1_val)) - ('0' & unsigned(op2_val));
		        alu_res <= std_logic_vector(tmp(31 downto 0));
		        alu_c   <= not tmp(32); -- en ARM, C=1 s'il n'y a pas d'emprunt

		    when "0110" => -- SBC : Rn - Op2 - NOT(Carry)
		        tmp := ('0' & unsigned(op1_val)) - ('0' & unsigned(op2_val)) - (not c_in);
		        alu_res <= std_logic_vector(tmp(31 downto 0));
		        alu_c   <= not tmp(32);
			when "1100" => -- OR
				alu_res <= op1_val or op2_val;
			when "1101" => -- MOV
			    alu_res <= op2_val;
			when "1110" => -- BIC 
				alu_res <= op1_val and not(op2_val);
			when "1111" => -- MVN
				alu_res <= not(op2_val);
			when others =>
			    null;
				

		
		
		
		
		
		
		
		
		
		

end proc_arm;

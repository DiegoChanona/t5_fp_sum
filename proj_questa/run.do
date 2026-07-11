# run.do - simular fp_add (FP16 adder) en QuestaSim
# Uso (desde t5_fp_sum/proj_questa):
#   vsim -c -do run.do
#
# Requiere que tb_fp_adder.sv ya instancie 'fp_add' (no 'fp_adder') y sin puerto .op

vlib work
vmap work work

# Compilar en orden de dependencias: primero submodulos, luego top y tb
vlog -sv \
  ../src/ppa.sv \
  ../src/lzc.sv \
  ../src/sign_logic.sv \
  ../src/round_logic.sv \
  ../src/fp_adder.sv \
  ../src/tb/tb_fp_adder.sv

# El archivo de vectores esta en ../src/tb; se pasa por override del parametro
vsim -c -gVECTOR_FILE="../src/tb/f16_vectors_add.txt" work.tb_fp_adder \
  -do "run -all; quit -f"

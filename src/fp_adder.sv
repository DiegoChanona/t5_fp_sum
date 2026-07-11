module fp_adder(
  input  logic [15:0]      srca,
  input  logic [15:0]      srcb,
  input  logic             op,      // 0 = suma, 1 = resta  (a - b = a + (-b))
  input  logic [2:0]       rm,      // modo de redondeo   RNE=0, RTZ=1, RDN=2, RUP=3, RMM=4
  output logic [15:0]      result,
  output logic [4:0]       fflags   // {NV, DZ, OF, UF, NX}
);


logic sign_a, sign_b;
logic [4:0] exp_a, exp_b;
logic [10:0] frac_a, frac_b;

assign sign_a = srca[15];
assign sign_b = srcb[15];

// Signo efectivo de b: en resta (op=1) se voltea -> a - b = a + (-b).
// Solo el signo cambia; magnitud/alineacion/ADD-SUB usan la misma logica.
logic sign_b_eff;
assign sign_b_eff = sign_b ^ op;
assign exp_a  = srca[14:10];
assign exp_b  = srcb[14:10];

assign frac_a = {1'b1, srca[9:0]};  // Agregar bit implícito
assign frac_b = {1'b1, srcb[9:0]};  // Agregar bit implícito


// SUB de exponentes con el PPA:  exp_a - exp_b = exp_a + (~exp_b) + 1
// En 5 bits: el cout indica el signo (cout=1 <=> exp_a >= exp_b).
logic [4:0] exp_diff;
logic       a_bigger;              // = cout del ppa  (1 <=> exp_a >= exp_b)
ppa #(.WIDTH(5)) u_exp_sub (
  .srca      (exp_a),
  .srcb      (~exp_b),
  .cin       (1'b1),
  .is_signed (1'b0),
  .result    (exp_diff),          // exp_a - exp_b (mod 32)
  .cout      (a_bigger),          // 1  <=>  exp_a >= exp_b
  .zero_f    (),
  .ov_f      ()
);

// ABS: si a es mayor, exp_diff ya es la magnitud; si no, -exp_diff = exp_b - exp_a.
logic [4:0] abs_exp_diff;
assign abs_exp_diff = a_bigger ? exp_diff : -exp_diff;

//Mantizas (big pasa directo, small se desplaza)
//exponente mayor se mantiene como base para el resultado
logic [10:0] mant_big, mant_small;
logic [4:0]  exp_big;
assign mant_big   = a_bigger ? frac_a : frac_b;
assign mant_small = a_bigger ? frac_b : frac_a;
assign exp_big    = a_bigger ? exp_a  : exp_b;

localparam int EW = 14;  // 11 bits de mantiza + 3 bits de guardia (G, R, S)
logic [EW-1:0] mant_big_ext, mant_small_ext;
assign mant_big_ext   = {mant_big, 3'b000};  // Agregar bits de guardia
assign mant_small_ext = {mant_small, 3'b000};

logic [EW-1:0] mant_small_shifted;
// Desplazamiento de la mantiza menor según la diferencia de exponentes
assign mant_small_shifted = mant_small_ext >> abs_exp_diff;


//bit sticky
logic sticky;
assign sticky = |(mant_small_ext & ((14'b1 << abs_exp_diff) - 14'b1));

logic [EW-1:0] small_aligned;
assign small_aligned = {mant_small_shifted[EW-1 :1], (mant_small_shifted[0] | sticky)};  //se agrega el bit de sticky

// Nota: guard/round/sticky se extraen dentro de round_logic (desde mant_norm),
// no aqui, porque en la resta el borrow del ADD/SUB los modifica.

// Señales que produce el modulo sign_logic (instanciado tras el ADD/SUB)
logic eff_sub;      // 1 <=> resta, 0 <=> suma
logic result_neg;   // la resta salio negativa -> complementar la mantisa
logic sign_result;  // signo del resultado (S_R)

//Suma o resta de mantizas

logic [EW-1:0] operand_b;
assign operand_b = eff_sub ? ~small_aligned : small_aligned;  // si es resta, se niega la mantiza menor 

logic [EW-1:0] sum_mant;
logic cout_mant;
ppa #(.WIDTH(EW)) u_mant_add (
  .srca      (mant_big_ext),
  .srcb      (operand_b),
  .cin       (eff_sub),  // si es resta, agregar 1 al complemento a 2
  .is_signed (1'b0),
  .result    (sum_mant),
  .cout      (cout_mant),
  .zero_f    (),
  .ov_f      ()
);


// SIGN LOGIC 
sign_logic u_sign_logic (
  .sign_a      (sign_a),
  .sign_b      (sign_b_eff),   // signo de b ya con op aplicado
  .a_bigger    (a_bigger),
  .cout_mant   (cout_mant),
  .eff_sub     (eff_sub),
  .result_neg  (result_neg),
  .sign_result (sign_result)
);


// Magnitud positiva a normalizar:
//   - resta negativa (result_neg): sum_mant esta en complemento envuelto -> se complementa
//   - resto de casos: sum_mant ya es la magnitud
logic [EW-1:0] mag_mant;
assign mag_mant = result_neg ? (~sum_mant + 1'b1) : sum_mant;

// Valor de 15 bits que entra a la normalizacion (LZC):
//   - suma: el bit entero extra es cout_mant  -> {cout_mant, sum_mant}
//   - resta: |big - small| < 2, el bit extra es 0 -> {1'b0, mag_mant}
logic [EW:0] norm_in;
assign norm_in = eff_sub ? {1'b0, mag_mant} : {cout_mant, sum_mant};

logic [$clog2(EW+1):0] lzc_count;
logic all_zero;

lzc #(.WIDTH(EW+1)) u_lzc (
  .src        (norm_in),
  .lzc_count  (lzc_count),
  .all_zero   (all_zero)
);

// Shift de normalizacion: deja el 1 lider en el bit 13.
//   lzc_count == 0 -> desborde de suma  -> derecha 1 (preservando el sticky)
//   lzc_count >= 1 -> cancelacion/normal -> izquierda por (lzc_count - 1)
logic [EW:0] mant_norm;   // 15 bits
always_comb begin
  if (lzc_count == '0) begin
    mant_norm    = norm_in >> 1;
    mant_norm[0] = norm_in[1] | norm_in[0];   // el bit que cae se acumula en el sticky
  end else begin
    mant_norm = norm_in << (lzc_count - 1'b1);
  end
end

// INC/DEC del exponente:  exp_res = exp_big - lzc_count + 1
// Se calcula con guarda de signo (7 bits) para poder detectar OF/UF en FLAGS.
logic signed [6:0] exp_adj;
assign exp_adj = $signed({2'b00, exp_big}) - $signed({2'b00, lzc_count}) + 7'sd1;


// Redondeo (round_logic): fraccion final + carry de redondeo + inexacto
logic [9:0] result_frac;
logic       round_carry, inexact;

round_logic u_round (
  .mant_norm    (mant_norm),
  .rm           (rm),
  .sign_result  (sign_result),
  .frac_rounded (result_frac),
  .round_carry  (round_carry),
  .inexact      (inexact)
);

//Ajuste final del exponente: exp_final = exp_adj + round_carry
logic signed [6:0] exp_final;
assign exp_final = exp_adj + round_carry;   // INC/DEC final del exponente

//Banderas del datapath normal: {NV, DZ, OF, UF, NX}
logic [4:0] fflags_norm;
assign fflags_norm[4] = 1'b0;  // NV = 0 (no hay invalidos en suma/resta)
assign fflags_norm[3] = 1'b0;  // DZ = 0 (no hay division en este bloque)
assign fflags_norm[2] = (exp_final > 7'sd30);  // OF = overflow
assign fflags_norm[1] = (exp_final <= 7'sd0) & ~all_zero;  // UF = underflow
assign fflags_norm[0] = inexact | fflags_norm[2] | fflags_norm[1];  // NX


// Resultado del datapath normal: {sign, exp, frac}
logic [15:0] result_norm;
always_comb begin : resultado_normal
  if (all_zero)
    result_norm = {(rm == 3'd2), 5'b00000, 10'b0};   // cancelacion exacta -> +0 (RDN -> -0)
  else if (fflags_norm[2])
    result_norm = {sign_result, 5'b11111, 10'b0};    // OF -> Inf
  else if (fflags_norm[1])
    result_norm = {sign_result, 5'b00000, 10'b0};    // UF -> flush a 0
  else
    result_norm = {sign_result, exp_final[4:0], result_frac};
end

// ===== Clasificacion de operandos especiales =====
logic a_is_zero, b_is_zero;
assign a_is_zero = (srca[14:0] == 15'b0);   // exp=0 y frac=0 (ignora signo)
assign b_is_zero = (srcb[14:0] == 15'b0);

logic a_is_nan, b_is_nan, a_is_inf, b_is_inf;
assign a_is_nan = (srca[14:10] == 5'h1f) & (srca[9:0] != 10'b0);
assign b_is_nan = (srcb[14:10] == 5'h1f) & (srcb[9:0] != 10'b0);
assign a_is_inf = (srca[14:10] == 5'h1f) & (srca[9:0] == 10'b0);
assign b_is_inf = (srcb[14:10] == 5'h1f) & (srcb[9:0] == 10'b0);

logic [15:0] srcb_eff;                       // b con el signo ya afectado por op
assign srcb_eff = {sign_b_eff, srcb[14:0]};

logic zero_sign;                             // signo de 0+0: mismo signo, o RDN -> -0
assign zero_sign = (sign_a == sign_b_eff) ? sign_a : (rm == 3'd2);

// NaN a propagar: se preserva el payload y se fuerza qNaN (frac[9]=1).
// El signo del NaN NO se ve afectado por op.
logic any_nan, snan_in;
assign any_nan  = a_is_nan | b_is_nan;
assign snan_in  = (a_is_nan & ~srca[9]) | (b_is_nan & ~srcb[9]);  // NaN con frac[9]=0 => sNaN
logic [15:0] nan_out;
assign nan_out  = a_is_nan ? {srca[15], 5'h1f, 1'b1, srca[8:0]}
                           : {srcb[15], 5'h1f, 1'b1, srcb[8:0]};

// Inf: signo del resultado y deteccion de Inf-Inf invalido (signos efectivos opuestos)
logic inf_sign, inf_invalid;
assign inf_sign    = a_is_inf ? sign_a : sign_b_eff;
assign inf_invalid = a_is_inf & b_is_inf & (sign_a != sign_b_eff);

// ===== Override de casos especiales (prioridad: NaN > Inf > cero > normal) =====
always_comb begin : override_especiales
  if (any_nan) begin
    result = nan_out;                        // NaN -> qNaN (payload preservado)
    fflags = snan_in ? 5'b10000 : 5'b0;      // NV solo si hubo sNaN
  end else if (inf_invalid) begin
    result = 16'h7e00;                       // Inf - Inf = qNaN canonico
    fflags = 5'b10000;                       // NV
  end else if (a_is_inf | b_is_inf) begin
    result = {inf_sign, 5'h1f, 10'b0};       // Inf + finito = Inf
    fflags = 5'b0;
  end else if (a_is_zero & b_is_zero) begin
    result = {zero_sign, 15'b0};             // 0 + 0 = +/- 0
    fflags = 5'b0;
  end else if (a_is_zero) begin
    result = srcb_eff;                       // 0 + b = b
    fflags = 5'b0;
  end else if (b_is_zero) begin
    result = srca;                           // a + 0 = a
    fflags = 5'b0;
  end else begin
    result = result_norm;
    fflags = fflags_norm;
  end
end


endmodule


/*
ROUND_LOGIC del sumador FP (hp16).
Redondea la mantisa normalizada segun el modo rm usando guard/round/sticky,
y avisa si el redondeo desbordo la mantisa (1.11..1 -> 10.00..0) para que el
exponente se incremente afuera.

Entradas:
  mant_norm    : mantisa normalizada de 15 bits, con el 1 lider en el bit 13.
                 [13]=implicito, [12:3]=fraccion(10), [2]=G, [1]=R, [0]=S
  rm           : modo de redondeo (RNE=0, RTZ=1, RDN=2, RUP=3, RMM=4)
  sign_result  : signo del resultado (para RDN/RUP)

Salidas:
  frac_rounded : fraccion final de 10 bits (sin el implicito)
  round_carry  : 1 si el redondeo desbordo -> exp+1
  inexact      : 1 si se perdieron bits (G|R|S) -> flag NX
*/

module round_logic(
  input  logic [14:0] mant_norm,
  input  logic [2:0]  rm,
  input  logic        sign_result,

  output logic [9:0]  frac_rounded,
  output logic        round_carry,
  output logic        inexact
);

  // Significando de 11 bits (1.frac) y bits de redondeo
  logic [10:0] sig_norm;
  logic        g, r, s, lsb;
  assign sig_norm = mant_norm[13:3];   // implicito en sig_norm[10]
  assign g   = mant_norm[2];
  assign r   = mant_norm[1];
  assign s   = mant_norm[0];
  assign lsb = sig_norm[0];            // LSB de la fraccion (para empates RNE)

  assign inexact = g | r | s;

  // Decision de incremento segun el modo de redondeo
  logic round_up;
  always_comb begin
    case (rm)
      3'd0: round_up = g & (r | s | lsb);          // RNE  (al mas cercano, empates al par)
      3'd1: round_up = 1'b0;                         // RTZ  (trunca hacia cero)
      3'd2: round_up = sign_result  & (g | r | s);   // RDN  (hacia -inf)
      3'd3: round_up = ~sign_result & (g | r | s);   // RUP  (hacia +inf)
      3'd4: round_up = g;                            // RMM  (al mas cercano, empates lejos del cero)
      default: round_up = g & (r | s | lsb);
    endcase
  end

  // Incremento de la mantisa con el PPA; cout = desborde de mantisa
  logic [10:0] sig_rounded;
  ppa #(.WIDTH(11)) u_round_add (
    .srca      (sig_norm),
    .srcb      (11'b0),
    .cin       (round_up),      // suma 1 en el LSB si round_up
    .is_signed (1'b0),
    .result    (sig_rounded),
    .cout      (round_carry),   // 1.11..1 -> 10.00..0
    .zero_f    (),
    .ov_f      ()
  );

  // En desborde, sig_rounded queda en 0 -> fraccion 0 (1.000 con exp+1). Correcto en ambos casos.
  assign frac_rounded = sig_rounded[9:0];

endmodule

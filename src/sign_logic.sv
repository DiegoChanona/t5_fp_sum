/*
SIGN LOGIC del sumador FP (bloque del diagrama).
Decide la operacion efectiva (suma/resta), detecta la resta negativa
(exponentes iguales con mantisa menor mayor) y calcula el signo del resultado.

Entradas:
  sign_a, sign_b : signos de los operandos originales
  a_bigger       : 1 si exp_a >= exp_b  (del SUB de exponentes, = cout del ppa)
  cout_mant      : C_out del ADD/SUB de mantisas

Salidas:
  eff_sub        : 1 = resta efectiva, 0 = suma  (controla el ADD/SUB)
  result_neg     : 1 = la resta salio negativa -> hay que complementar la mantisa
  sign_result    : signo del resultado (S_R)
*/

module sign_logic(
  input  logic sign_a,
  input  logic sign_b,
  input  logic a_bigger,
  input  logic cout_mant,

  output logic eff_sub,
  output logic result_neg,
  output logic sign_result
);

  // Signos ordenados segun quien es el operando de mayor exponente
  logic sign_big, sign_small;
  assign sign_big   = a_bigger ? sign_a : sign_b;
  assign sign_small = a_bigger ? sign_b : sign_a;

  // Operacion efectiva: signos distintos -> resta
  assign eff_sub = sign_a ^ sign_b;

  // Resta que salio negativa: fue resta y no hubo carry-out (borrow)
  assign result_neg = eff_sub & ~cout_mant;

  // Signo del resultado: si la resta salio negativa, el operando realmente
  // mayor era el "small"; en cualquier otro caso manda el "big".
  assign sign_result = result_neg ? sign_small : sign_big;

endmodule

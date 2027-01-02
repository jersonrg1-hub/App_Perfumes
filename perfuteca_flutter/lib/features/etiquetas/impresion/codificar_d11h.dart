/// Pasa la etiqueta (bits fila por fila, [ancho]×[alto]) a la orientación del
/// cabezal de la D11_H (dirección "left", como niimbluelib): una fila por cada
/// x de la etiqueta y una columna por cada y, invertida.
///
/// Si en la prueba real la etiqueta sale espejada o al revés, cambiar SOLO
/// esta función (p. ej. `y = col` en vez de `alto - 1 - col`).
List<List<int>> rotarParaD11H(List<int> bits, {required int ancho, required int alto}) => [
      for (var row = 0; row < ancho; row++)
        [
          for (var col = 0; col < alto; col++) bits[(alto - 1 - col) * ancho + row],
        ],
    ];

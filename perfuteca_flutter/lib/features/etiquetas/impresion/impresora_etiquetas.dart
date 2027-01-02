/// Una etiqueta lista para imprimir: bits fila por fila (1 = negro).
class EtiquetaBits {
  const EtiquetaBits({
    required this.indice,
    required this.bits,
    required this.ancho,
    required this.alto,
  });

  /// Posición en el lote (0-based): para reintentar desde la que falló.
  final int indice;
  final List<int> bits;
  final int ancho;
  final int alto;
}

/// Error con mensaje para mostrar tal cual a la usuaria.
class ImpresoraException implements Exception {
  const ImpresoraException(this.mensaje);
  final String mensaje;
  @override
  String toString() => mensaje;
}

/// La app no depende de la librería Niimbot: solo de esto.
abstract class ImpresoraEtiquetas {
  Future<void> conectar();
  Future<void> imprimirUna(EtiquetaBits etiqueta);
  Future<void> desconectar();

  /// Desconecta tras un rato sin uso: imprimir otro pedido enseguida no
  /// vuelve a conectar desde cero. Un [conectar] lo cancela.
  void soltar();
}

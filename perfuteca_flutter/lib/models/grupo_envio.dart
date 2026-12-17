/// Grupo de envío para separar pendientes. [otros] cubre órdenes sin tipo de
/// envío o con un valor distinto a Shalom/Motorizado, así ninguna se pierde.
enum GrupoEnvio {
  motorizado('Motorizado'),
  shalom('Shalom'),
  otros('Otros');

  const GrupoEnvio(this.label);
  final String label;

  static GrupoEnvio de(String? tipoEnvio) {
    final t = (tipoEnvio ?? '').trim().toLowerCase();
    if (t.contains('shalom')) return GrupoEnvio.shalom;
    if (t.contains('motor')) return GrupoEnvio.motorizado;
    return GrupoEnvio.otros;
  }
}

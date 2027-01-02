/// Una línea del nombre en una etiqueta generada.
class LineaEtiqueta {
  const LineaEtiqueta(this.texto, {this.chica = false});
  final String texto;

  /// Línea secundaria ("EDP", "BLOOMING BOUQUET"): 0,6× el tamaño base.
  final bool chica;

  Map<String, dynamic> toJson() => {'texto': texto, 'chica': chica};
  factory LineaEtiqueta.fromJson(Map<String, dynamic> j) =>
      LineaEtiqueta(j['texto'] as String, chica: j['chica'] as bool? ?? false);
}

/// Ajuste hecho en el celular para la etiqueta de un perfume.
class EtiquetaAjuste {
  const EtiquetaAjuste({this.lineas = const [], this.imagenPropiaPath});

  /// Vacío = cortes automáticos.
  final List<LineaEtiqueta> lineas;

  /// PNG cargado por la usuaria; gana sobre la Canva y la generada.
  final String? imagenPropiaPath;

  Map<String, dynamic> toJson() => {
        'lineas': [for (final l in lineas) l.toJson()],
        if (imagenPropiaPath != null) 'imagenPropiaPath': imagenPropiaPath,
      };
  factory EtiquetaAjuste.fromJson(Map<String, dynamic> j) => EtiquetaAjuste(
        lineas: [
          for (final l in (j['lineas'] as List? ?? const []))
            LineaEtiqueta.fromJson(l as Map<String, dynamic>),
        ],
        imagenPropiaPath: j['imagenPropiaPath'] as String?,
      );
}

/// Ajuste hecho en el celular para una marca.
class MarcaAjuste {
  const MarcaAjuste({this.marcaArriba, this.logoPropioPath});

  /// null = usar el valor de assets/etiquetas/marcas.json.
  final bool? marcaArriba;
  final String? logoPropioPath;

  Map<String, dynamic> toJson() => {
        if (marcaArriba != null) 'marcaArriba': marcaArriba,
        if (logoPropioPath != null) 'logoPropioPath': logoPropioPath,
      };
  factory MarcaAjuste.fromJson(Map<String, dynamic> j) => MarcaAjuste(
        marcaArriba: j['marcaArriba'] as bool?,
        logoPropioPath: j['logoPropioPath'] as String?,
      );
}

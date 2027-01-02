import 'package:perfuteca/features/catalogo/providers/catalogo_provider.dart'
    show normalizeId;
import 'package:perfuteca/features/etiquetas/etiqueta_ids.dart';
import 'package:perfuteca/models/etiqueta_ajuste.dart';
import 'package:perfuteca/models/perfume.dart';

sealed class LogoFuente {
  const LogoFuente();
}

class LogoAsset extends LogoFuente {
  const LogoAsset(this.asset);
  final String asset;
  @override
  bool operator ==(Object other) => other is LogoAsset && other.asset == asset;
  @override
  int get hashCode => asset.hashCode;
}

class LogoArchivo extends LogoFuente {
  const LogoArchivo(this.path);
  final String path;
  @override
  bool operator ==(Object other) => other is LogoArchivo && other.path == path;
  @override
  int get hashCode => path.hashCode;
}

class LogoTexto extends LogoFuente {
  const LogoTexto(this.texto);
  final String texto;
  @override
  bool operator ==(Object other) => other is LogoTexto && other.texto == texto;
  @override
  int get hashCode => texto.hashCode;
}

/// De dónde sale la etiqueta de un perfume.
sealed class FuenteEtiqueta {
  const FuenteEtiqueta();
}

/// PNG cargado por la usuaria en el celular.
class FuenteArchivo extends FuenteEtiqueta {
  const FuenteArchivo(this.path);
  final String path;
}

/// Etiqueta Canva incluida en la app.
class FuenteAsset extends FuenteEtiqueta {
  const FuenteAsset(this.asset);
  final String asset;
}

/// Plantilla: logo + nombre + "Perfuteca".
class FuenteGenerada extends FuenteEtiqueta {
  const FuenteGenerada({
    required this.logo,
    required this.nombre,
    required this.marca,
    required this.marcaArriba,
    this.lineas,
  });
  final LogoFuente logo;
  final String nombre;
  final String marca;
  final bool marcaArriba;

  /// null = cortes automáticos (se calculan al dibujar, con el medidor real).
  final List<LineaEtiqueta>? lineas;
}

String assetCanva(String idNorm) => 'assets/etiquetas/canva/$idNorm.png';
String assetLogo(String slug) => 'assets/etiquetas/logos/$slug.png';

/// Orden: imagen propia > Canva > generada (ver spec §3).
FuenteEtiqueta resolverFuente({
  required Perfume perfume,
  required EtiquetaAjuste? ajuste,
  required MarcaAjuste? marcaAjuste,
  required Set<String> canvaDisponibles,
  required Set<String> logosDisponibles,
  required Map<String, bool> marcaArribaPorDefecto,
}) {
  final id = normalizeId(perfume.idPerfume);
  if (ajuste?.imagenPropiaPath != null) {
    return FuenteArchivo(ajuste!.imagenPropiaPath!);
  }
  final tieneLineas = ajuste != null && ajuste.lineas.isNotEmpty;
  if (canvaDisponibles.contains(id) && !tieneLineas) {
    return FuenteAsset(assetCanva(id));
  }
  final slug = slugMarca(perfume.marca);
  final LogoFuente logo = marcaAjuste?.logoPropioPath != null
      ? LogoArchivo(marcaAjuste!.logoPropioPath!)
      : logosDisponibles.contains(slug)
          ? LogoAsset(assetLogo(slug))
          : LogoTexto(perfume.marca.toUpperCase());
  return FuenteGenerada(
    logo: logo,
    nombre: perfume.nombre,
    marca: perfume.marca,
    marcaArriba:
        marcaAjuste?.marcaArriba ?? marcaArribaPorDefecto[slug] ?? false,
    lineas: tieneLineas ? ajuste.lineas : null,
  );
}

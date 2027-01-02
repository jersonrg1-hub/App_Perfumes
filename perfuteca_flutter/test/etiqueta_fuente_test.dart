import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/features/etiquetas/etiqueta_fuente.dart';
import 'package:perfuteca/models/etiqueta_ajuste.dart';
import 'package:perfuteca/models/perfume.dart';

const yara = Perfume(idPerfume: '12.0', marca: 'Lattafa', nombre: 'Yara');

FuenteEtiqueta resolver({
  EtiquetaAjuste? ajuste,
  MarcaAjuste? marca,
  Set<String> canva = const {},
  Set<String> logos = const {},
  Map<String, bool> arribaPorDefecto = const {},
}) =>
    resolverFuente(
      perfume: yara,
      ajuste: ajuste,
      marcaAjuste: marca,
      canvaDisponibles: canva,
      logosDisponibles: logos,
      marcaArribaPorDefecto: arribaPorDefecto,
    );

void main() {
  test('imagen propia gana sobre Canva', () {
    final f = resolver(
        ajuste: const EtiquetaAjuste(imagenPropiaPath: '/p.png'), canva: {'12'});
    expect(f, isA<FuenteArchivo>());
    expect((f as FuenteArchivo).path, '/p.png');
  });

  test('Canva por id normalizado', () {
    final f = resolver(canva: {'12'});
    expect((f as FuenteAsset).asset, 'assets/etiquetas/canva/12.png');
  });

  test('sin Canva: generada con logo del asset y líneas del ajuste', () {
    final f = resolver(
      logos: {'lattafa'},
      ajuste: const EtiquetaAjuste(lineas: [LineaEtiqueta('YARA')]),
    ) as FuenteGenerada;
    expect(f.logo, const LogoAsset('assets/etiquetas/logos/lattafa.png'));
    expect(f.lineas!.single.texto, 'YARA');
    expect(f.marcaArriba, isFalse);
  });

  test('logo propio gana sobre el asset; sin ninguno, logo en texto', () {
    final propio = resolver(
      logos: {'lattafa'},
      marca: const MarcaAjuste(logoPropioPath: '/l.png'),
    ) as FuenteGenerada;
    expect(propio.logo, const LogoArchivo('/l.png'));
    final texto = resolver() as FuenteGenerada;
    expect(texto.logo, const LogoTexto('LATTAFA'));
    expect(texto.lineas, isNull); // automáticas
  });

  test('marca arriba: ajuste local > marcas.json > false', () {
    expect((resolver(arribaPorDefecto: {'lattafa': true}) as FuenteGenerada).marcaArriba, isTrue);
    expect(
        (resolver(
          arribaPorDefecto: {'lattafa': true},
          marca: const MarcaAjuste(marcaArriba: false),
        ) as FuenteGenerada)
            .marcaArriba,
        isFalse);
  });

  test('Canva + líneas guardadas → generada (reemplazo desde el editor)', () {
    final f = resolver(
        canva: {'12'}, ajuste: const EtiquetaAjuste(lineas: [LineaEtiqueta('YARA')]));
    expect(f, isA<FuenteGenerada>());
  });
}

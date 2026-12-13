import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/features/catalogo/providers/catalogo_provider.dart';
import 'package:perfuteca/models/paginated.dart';
import 'package:perfuteca/models/perfume.dart';
import 'package:perfuteca/repositories/catalogo_repository.dart';

/// Repo falso: sirve [perfumes] paginado y cuenta las llamadas de red.
class _FakeRepo implements CatalogoRepository {
  _FakeRepo(this.perfumes);
  List<Perfume> perfumes;
  int llamadas = 0;
  bool fallar = false;
  // Simula latencia de red con un Timer: si algo gira en microtasks sin
  // ceder, el Timer nunca dispara y el test se cuelga (timeout).
  Duration latencia = Duration.zero;

  @override
  Future<Paginated<Perfume>> getCatalogo({
    int limit = 100,
    int offset = 0,
    bool bypassCache = false,
  }) async {
    llamadas++;
    if (latencia > Duration.zero) await Future.delayed(latencia);
    if (fallar) throw DioException(requestOptions: RequestOptions());
    final items = perfumes.skip(offset).take(limit).toList();
    return Paginated(
      items: items,
      total: perfumes.length,
      limit: limit,
      offset: offset,
      hasMore: offset + items.length < perfumes.length,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Perfume _p(String id) => Perfume(idPerfume: id, marca: 'M', nombre: 'P$id');

void main() {
  late _FakeRepo repo;
  late ProviderContainer container;

  setUp(() {
    repo = _FakeRepo([for (var i = 1; i <= 60; i++) _p('$i.0')]);
    container = ProviderContainer(overrides: [
      catalogoRepositoryProvider.overrideWithValue(repo),
    ]);
  });

  tearDown(() => container.dispose());

  test('reusa el catálogo ya cargado: sin fetch propio', () async {
    container.read(catalogoProvider);
    await container.read(catalogoProvider.notifier).loadAll();
    final antes = repo.llamadas;

    final mapa = await container.read(perfumesMapProvider.future);

    expect(repo.llamadas, antes);
    expect(mapa.length, 60);
    expect(mapa['60']?.nombre, 'P60.0'); // id normalizado "60.0" → "60"
  });

  test('primer build completa las páginas que faltan', () async {
    final mapa = await container.read(perfumesMapProvider.future);
    expect(mapa.length, 60);
    expect(container.read(catalogoProvider).hasMore, isFalse);
  });

  test('invalidate recarga desde la red y trae perfumes nuevos', () async {
    await container.read(perfumesMapProvider.future);
    repo.perfumes = [...repo.perfumes, _p('61')];
    final antes = repo.llamadas;

    container.invalidate(perfumesMapProvider);
    final mapa = await container.read(perfumesMapProvider.future);

    expect(repo.llamadas, greaterThan(antes));
    expect(mapa.containsKey('61'), isTrue);
  });

  test('loadAll no se congela si un load() arranca mientras pagina', () async {
    repo
      ..perfumes = [for (var i = 1; i <= 160; i++) _p('$i')]
      ..latencia = const Duration(milliseconds: 20);
    final notifier = container.read(catalogoProvider.notifier);
    await notifier.load();

    final todo = notifier.loadAll();
    // Deja que loadAll pida la página 2 y, mientras espera, arranca un
    // refresh completo (como el ↻ de Ventas).
    await Future.delayed(const Duration(milliseconds: 5));
    final recarga = notifier.load();

    await Future.wait([todo, recarga]).timeout(const Duration(seconds: 5));
    await notifier.loadAll().timeout(const Duration(seconds: 5));
    expect(container.read(catalogoProvider).hasMore, isFalse);
  });

  test('error del catálogo se propaga y reintentar lo recupera', () async {
    repo.fallar = true;
    await expectLater(
      container.read(perfumesMapProvider.future),
      throwsA(anything),
    );

    repo.fallar = false;
    container.invalidate(perfumesMapProvider);
    final mapa = await container.read(perfumesMapProvider.future);
    expect(mapa.length, 60);
  });
}

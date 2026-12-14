import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:perfuteca/core/constants/api_constants.dart';
import 'package:perfuteca/core/errors/app_exception.dart';
import 'package:perfuteca/core/network/cache_config.dart';
import 'package:perfuteca/core/network/dio_client.dart';
import 'package:perfuteca/models/paginated.dart';
import 'package:perfuteca/models/venta.dart';

final ventasRepositoryProvider = Provider<VentasRepository>((ref) {
  return VentasRepository(
    ref.watch(dioProvider),
    ref.watch(cacheHelperProvider),
  );
});

class VentasRepository {
  VentasRepository(this._dio, this._cache);
  final Dio         _dio;
  final CacheHelper _cache;

  // bypassCache=true para vistas que deben reflejar cambios de estado de
  // inmediato (ej: tab historial). Paginado — no cambiar a fetch único grande.
  Future<Paginated<VentaResponse>> getVentas({
    int limit = 50,
    int offset = 0,
    String? estado,
    DateTime? fecha,
    bool bypassCache = false,
  }) async {
    try {
      final res = await _dio.get<Map<String, dynamic>>(
        ApiConstants.ventas,
        queryParameters: {
          'limit': limit,
          'offset': offset,
          if (estado != null) 'estado': estado,
          // Solo el día (YYYY-MM-DD) — el backend filtra por fecha de calendario.
          if (fecha != null)
            'fecha': '${fecha.year.toString().padLeft(4, '0')}-'
                '${fecha.month.toString().padLeft(2, '0')}-'
                '${fecha.day.toString().padLeft(2, '0')}',
        },
        options: bypassCache
            ? _cache.noCache
            : _cache.cacheFor(const Duration(minutes: 5)),
      );
      return Paginated.fromJson(
        res.data!,
        (e) => VentaResponse.fromJson(e as Map<String, dynamic>),
      );
    } on DioException catch (e) {
      throw mapDioError(e);
    } catch (_) {
      throw const ParseException();
    }
  }

  // Pendientes: siempre frescos — sin caché
  Future<List<VentaResponse>> getPendientes() async {
    try {
      final res = await _dio.get<List<dynamic>>(
        ApiConstants.ventasPendientes,
        options: _cache.noCache,
      );
      return res.data!
          .map((e) => VentaResponse.fromJson(e as Map<String, dynamic>))
          .toList();
    } on DioException catch (e) {
      throw mapDioError(e);
    } catch (_) {
      throw const ParseException();
    }
  }

  // Por agradecer: siempre frescos — sin caché (igual que pendientes)
  Future<List<VentaResponse>> getPorAgradecer() async {
    try {
      final res = await _dio.get<List<dynamic>>(
        ApiConstants.ventasPorAgradecer,
        options: _cache.noCache,
      );
      return res.data!
          .map((e) => VentaResponse.fromJson(e as Map<String, dynamic>))
          .toList();
    } on DioException catch (e) {
      throw mapDioError(e);
    } catch (_) {
      throw const ParseException();
    }
  }

  Future<ClientePrevio?> getClientePrevio(String celular) async {
    try {
      final res = await _dio.get<Map<String, dynamic>>(
        ApiConstants.ventasCliente(celular),
      );
      final data = res.data!;
      if (data['resumen'] == null) return null;
      return ClientePrevio.fromJson(data['resumen'] as Map<String, dynamic>);
    } on DioException catch (e) {
      throw mapDioError(e);
    } catch (_) {
      throw const ParseException();
    }
  }

  Future<VentaRegistrada> registrarVenta({
    required String comprador,
    required String celular,
    required String direccion,
    required String tipoEnvio,
    required String fecha,
    required List<Map<String, dynamic>> items,
    String distrito = '',
    String? alias,
    String? idCotizacion,
  }) async {
    try {
      final res = await _dio.post<Map<String, dynamic>>(
        ApiConstants.ventas,
        data: {
          'comprador':  comprador,
          'celular':    celular,
          'direccion':  direccion,
          if (distrito.isNotEmpty) 'distrito': distrito,
          'tipo_envio': tipoEnvio,
          'fecha':      fecha,
          'items':      items,
          if (alias != null && alias.trim().isNotEmpty) 'alias': alias.trim(),
          if (idCotizacion != null) 'id_cotizacion': idCotizacion,
        },
        // Escritura en Google Sheets (gspread) puede tardar más que el
        // receiveTimeout global — evita que el cliente marque error mientras
        // el servidor aún está registrando la venta.
        options: Options(receiveTimeout: const Duration(seconds: 45)),
      );
      return VentaRegistrada.fromJson(res.data!);
    } on DioException catch (e) {
      throw mapDioError(e);
    } catch (_) {
      throw const ParseException();
    }
  }

  Future<List<VentaResponse>> getVentasCliente(String celular) async {
    try {
      final res = await _dio.get<Map<String, dynamic>>(
        ApiConstants.ventasCliente(celular),
        options: _cache.cacheFor(const Duration(minutes: 5)),
      );
      final compras = res.data!['compras'] as List? ?? [];
      return compras
          .map((e) => VentaResponse.fromJson(e as Map<String, dynamic>))
          .toList();
    } on DioException catch (e) {
      throw mapDioError(e);
    } catch (_) {
      throw const ParseException();
    }
  }

  /// Devuelve el `warning` del backend (ej. anulada pero sin reponer stock),
  /// o null si todo quedó bien.
  Future<String?> actualizarEstadoOrden({
    required String idVenta,
    required String nuevoEstado,
    required List<int> filasSheet,
  }) async {
    try {
      final res = await _dio.put<dynamic>(
        ApiConstants.ventaEstado(idVenta),
        data: {'nuevo_estado': nuevoEstado, 'filas_sheet': filasSheet},
      );
      final data = res.data;
      return data is Map ? data['warning'] as String? : null;
    } on DioException catch (e) {
      throw mapDioError(e);
    }
  }

  /// Corrige nombre y/o dirección de la orden (al menos uno). El backend
  /// los guarda en Title Case en todas sus filas.
  Future<void> editarDatosVenta({
    required String idVenta,
    required List<int> filasSheet,
    String? comprador,
    String? direccion,
  }) async {
    try {
      await _dio.put<dynamic>(
        ApiConstants.ventaDatos(idVenta),
        data: {
          'filas_sheet': filasSheet,
          if (comprador != null) 'comprador': comprador,
          if (direccion != null) 'direccion': direccion,
        },
      );
    } on DioException catch (e) {
      throw mapDioError(e);
    }
  }

  /// Guarda Nro. de orden, código y clave del envío Shalom en todas las
  /// filas de la orden.
  Future<void> guardarEnvioShalom({
    required String idVenta,
    required List<int> filasSheet,
    required String orden,
    required String codigo,
    required String clave,
    bool permitirRepetida = false,
  }) async {
    try {
      await _dio.put<dynamic>(
        ApiConstants.ventaShalom(idVenta),
        data: {
          'filas_sheet': filasSheet,
          'orden': orden,
          'codigo': codigo,
          'clave': clave,
          'permitir_repetida': permitirRepetida,
        },
      );
    } on DioException catch (e) {
      final data = e.response?.data;
      final detail = data is Map ? data['detail'] : null;
      if (e.response?.statusCode == 409 &&
          detail is Map &&
          detail['codigo'] == 'orden_repetida') {
        throw OrdenShalomRepetidaException(
          idVenta: '${detail['id_venta'] ?? ''}',
          comprador: '${detail['comprador'] ?? ''}',
        );
      }
      throw mapDioError(e);
    }
  }

  /// valor: 'Enviado' | 'Omitido' | 'Pendiente' (deshacer).
  Future<void> marcarAgradecimiento({
    required String idVenta,
    required String valor,
    required List<int> filasSheet,
  }) async {
    try {
      await _dio.put<dynamic>(
        ApiConstants.ventaAgradecimiento(idVenta),
        data: {'valor': valor, 'filas_sheet': filasSheet},
      );
    } on DioException catch (e) {
      throw mapDioError(e);
    }
  }
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:perfuteca/features/ventas/providers/ventas_provider.dart';
import 'package:perfuteca/models/orden_agrupada.dart';
import 'package:perfuteca/theme/app_colors.dart';

/// Marca entregadas varias ventas con **un** snackbar "N entregadas ·
/// Deshacer" (la tanda de Shalom Pro). Deshacer las devuelve todas; al
/// cerrarse sin deshacer se confirman todas.
void entregarVariasConDeshacer({
  required ProviderContainer container,
  required ScaffoldMessengerState messenger,
  required List<OrdenAgrupada> ordenes,
}) {
  final notifier = container.read(cambioEstadoDiferidoProvider.notifier);
  final programadas = [
    for (final o in ordenes)
      if (notifier.programar(o, 'Entregado')) o,
  ];
  if (programadas.isEmpty) return;
  HapticFeedback.lightImpact();
  final n = programadas.length;
  messenger.hideCurrentSnackBar();
  messenger
      .showSnackBar(SnackBar(
        duration: const Duration(seconds: 6),
        persist: false,
        content: Text(n == 1
            ? 'Entregada · #${programadas.first.idCompra} '
                '${programadas.first.comprador ?? ''}'
                .trim()
            : '$n ventas entregadas'),
        action: SnackBarAction(label: 'Deshacer', onPressed: () {}),
      ))
      .closed
      .then((reason) async {
    if (reason == SnackBarClosedReason.action) {
      for (final o in programadas) {
        notifier.deshacer(o.idCompra);
      }
      return;
    }
    final fallidas = <String>[];
    for (final o in programadas) {
      final r = await notifier.confirmar(o.idCompra);
      if (!r.ok) fallidas.add('#${o.idCompra}');
    }
    if (fallidas.isNotEmpty) {
      messenger.showSnackBar(SnackBar(
        content: Text('No se pudo marcar entregada: ${fallidas.join(', ')}'),
        backgroundColor: AppColors.error,
      ));
    }
  });
}

/// Oculta la orden de Pendientes y ofrece "Deshacer"; el API se llama recién
/// cuando el snackbar se cierra sin deshacer (timeout, swipe, u otra acción
/// que lo reemplaza). Recibe [container] y [messenger] ya capturados: quien
/// llama (la tarjeta) se desmonta en el mismo frame y su context deja de
/// servir. [texto] reemplaza el mensaje por defecto ("Entregada · #V001 …").
void cambiarEstadoConDeshacer({
  required ProviderContainer container,
  required ScaffoldMessengerState messenger,
  required OrdenAgrupada orden,
  required String nuevoEstado,
  String? texto,
}) {
  final notifier = container.read(cambioEstadoDiferidoProvider.notifier);
  if (!notifier.programar(orden, nuevoEstado)) return;
  HapticFeedback.lightImpact();

  final entregado = nuevoEstado == 'Entregado';
  // Cierra el snackbar anterior (si lo hay) → esa orden se confirma ya, así
  // marcar varias seguidas no encola snackbars de 6 s uno tras otro.
  messenger.hideCurrentSnackBar();
  messenger
      .showSnackBar(SnackBar(
        duration: const Duration(seconds: 6),
        // Flutter ≥3.29: con action, persist es true por defecto y el
        // snackbar nunca se cierra solo → .closed no llega y el API no se llama.
        persist: false,
        content: Text(texto ??
            '${entregado ? 'Entregada' : 'Anulada'} · '
                    '#${orden.idCompra} ${orden.comprador ?? ''}'
                .trim()),
        // La lógica vive en .closed para tener un solo punto de decisión.
        action: SnackBarAction(label: 'Deshacer', onPressed: () {}),
      ))
      .closed
      .then((reason) async {
    if (reason == SnackBarClosedReason.action) {
      notifier.deshacer(orden.idCompra);
      return;
    }
    final resultado = await notifier.confirmar(orden.idCompra);
    if (!resultado.ok) {
      messenger.showSnackBar(SnackBar(
        content: Text('No se pudo actualizar #${orden.idCompra}'),
        backgroundColor: AppColors.error,
      ));
    } else if (resultado.warning != null) {
      // Ej. anulada pero el stock no se repuso: la usuaria debe corregirlo.
      messenger.showSnackBar(SnackBar(
        duration: const Duration(seconds: 8),
        content: Text('#${orden.idCompra}: ${resultado.warning}'),
        backgroundColor: AppColors.warning,
      ));
    }
  });
}

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'app_colors.dart';

abstract class AppTextStyles {
  // ── Serif elegante para títulos y nombres de perfumes ─────────────────────
  static final heading1 = GoogleFonts.cormorantGaramond(
    fontSize:   24,
    fontWeight: FontWeight.w700,
    color:      AppColors.textPrimary,
    height:     1.2,
  );

  static final heading2 = GoogleFonts.cormorantGaramond(
    fontSize:   20,
    fontWeight: FontWeight.w700,
    color:      AppColors.textPrimary,
    height:     1.3,
  );

  static final perfumeName = GoogleFonts.cormorantGaramond(
    fontSize:   16,
    fontWeight: FontWeight.w600,
    color:      AppColors.textPrimary,
    height:     1.3,
  );

  // ── Sans-serif del sistema para legibilidad en texto pequeño ──────────────
  static const marca = TextStyle(
    fontSize:      11,
    fontWeight:    FontWeight.w700,
    color:         AppColors.primary,
    letterSpacing: 0.8,
  );

  static const price = TextStyle(
    fontSize:   18,
    fontWeight: FontWeight.w700,
    color:      AppColors.textPrimary,
  );

  /// Monto en un banner/resumen compacto.
  static const priceSm = TextStyle(
    fontSize:   16,
    fontWeight: FontWeight.w700,
    color:      AppColors.textPrimary,
  );

  /// Monto protagonista de una card (total de una orden).
  static const priceLg = TextStyle(
    fontSize:   20,
    fontWeight: FontWeight.w700,
    color:      AppColors.textPrimary,
  );

  /// Texto de chips/badges pequeños (envío, pago, antigüedad).
  static const chipLabel = TextStyle(
    fontSize:      11,
    fontWeight:    FontWeight.w700,
    color:         AppColors.textMuted,
    letterSpacing: 0.5,
  );

  static const priceLabel = TextStyle(
    fontSize:      10,
    fontWeight:    FontWeight.w600,
    color:         AppColors.textMuted,
    letterSpacing: 0.5,
  );

  static const body = TextStyle(
    fontSize: 14,
    color:    AppColors.textSecondary,
    height:   1.5,
  );

  static const bodySmall = TextStyle(
    fontSize: 12,
    color:    AppColors.textMuted,
    height:   1.4,
  );

  static const notasLabel = TextStyle(
    fontSize:      10,
    fontWeight:    FontWeight.w700,
    color:         AppColors.primary,
    letterSpacing: 0.5,
  );

  static const perfilLabel = TextStyle(
    fontSize:      10,
    fontWeight:    FontWeight.w700,
    color:         AppColors.gold,
    letterSpacing: 0.5,
  );

  /// Número destacado de una tarjeta de métrica (contadores).
  static const metricValue = TextStyle(
    fontSize:   20,
    fontWeight: FontWeight.w800,
    color:      AppColors.textPrimary,
  );

  /// Número principal de un resumen (monto del día).
  static const metricValueLg = TextStyle(
    fontSize:   26,
    fontWeight: FontWeight.w800,
    color:      AppColors.primaryDark,
  );

  /// Número protagonista de una hero card (total del mes).
  static const metricHero = TextStyle(
    fontSize:      30,
    fontWeight:    FontWeight.w800,
    color:         AppColors.textPrimary,
    letterSpacing: -0.8,
    height:        1.0,
  );

  /// Número secundario en filas de métricas (ventas, ticket).
  static const metricValueSm = TextStyle(
    fontSize:   17,
    fontWeight: FontWeight.w800,
    color:      AppColors.textPrimary,
    height:     1.1,
  );

  /// Etiqueta en mayúsculas sobre una card (ej. "DICIEMBRE 2026").
  static const eyebrow = TextStyle(
    fontSize:      11,
    fontWeight:    FontWeight.w700,
    color:         AppColors.primary,
    letterSpacing: 1.4,
  );

  /// Título de sección dentro de un tab.
  static const sectionLabel = TextStyle(
    fontSize:      12,
    fontWeight:    FontWeight.w700,
    color:         AppColors.textMuted,
    letterSpacing: 0.8,
    height:        1.4,
  );

  /// Texto auxiliar pequeño (pistas, sub-métricas).
  static const caption = TextStyle(
    fontSize: 11,
    color:    AppColors.textMuted,
    height:   1.4,
  );

  /// Texto mínimo (etiquetas de ejes, porcentajes).
  static const micro = TextStyle(
    fontSize: 10,
    color:    AppColors.textMuted,
    height:   1.3,
  );

  static const button = TextStyle(
    fontSize:      14,
    fontWeight:    FontWeight.w600,
    letterSpacing: 0.3,
  );
}

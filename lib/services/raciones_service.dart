/// Categoría de ración equivalente calculada.
enum TipoRacion {
  platoPrincipal,
  meriendaDesayuno,
}

/// Servicio para calcular y estimar raciones equivalentes (platos principales y meriendas/desayunos)
/// en base al gramaje/volumen estándar, tipo de insumo y selector de comida / horario.
/// Arquitectura Privacy-by-Design sin registro nominal (Ley N° 25.326).
class RacionesService {
  /// Retorna el tipo de comida sugerido por defecto según la hora actual o la fecha provista:
  /// 05:00 - 10:59 -> Desayuno
  /// 11:00 - 14:59 -> Almuerzo
  /// 15:00 - 18:59 -> Merienda
  /// 19:00 - 04:59 -> Cena
  static String obtenerTipoComidaPorHora([DateTime? dateTime]) {
    final dt = dateTime ?? DateTime.now();
    final hour = dt.hour;
    if (hour >= 5 && hour < 11) return 'Desayuno';
    if (hour >= 11 && hour < 15) return 'Almuerzo';
    if (hour >= 15 && hour < 19) return 'Merienda';
    return 'Cena';
  }

  /// Calcula las raciones estimadas para un egreso dado.
  static Map<String, int> calcularRacionesEgreso(
    String producto,
    double cantidad,
    String unidadMedida,
    String? fechaIso, {
    String? motivoEgreso,
    String? tipoComida,
  }) {
    if (motivoEgreso == 'donacion_externa') {
      return {
        'platosPrincipales': 0,
        'meriendasDesayunos': 0,
        'total': 0,
      };
    }

    final prodLower = producto.toLowerCase();
    final unidadLower = unidadMedida.toLowerCase();

    // 1. Normalizar la unidad mediante .contains(...)
    double cantidadBase = cantidad;
    bool esLitros = false;
    bool esKilos = false;
    bool esUnidades = false;

    if (unidadLower.contains('ml') || unidadLower.contains('mililitro')) {
      cantidadBase = cantidad / 1000.0;
      esLitros = true;
    } else if (unidadLower.contains('litro') || unidadLower == 'l' || unidadLower == 'lt' || unidadLower.contains(' (l)')) {
      cantidadBase = cantidad;
      esLitros = true;
    } else if (unidadLower.contains('kilo') || unidadLower.contains('kg')) {
      cantidadBase = cantidad;
      esKilos = true;
    } else if (unidadLower.contains('gramo') || unidadLower == 'g' || unidadLower == 'gr') {
      cantidadBase = cantidad / 1000.0;
      esKilos = true;
    } else if (unidadLower.contains('unidad') || unidadLower.contains('un') || unidadLower.contains('par')) {
      esUnidades = true;
    }

    // 2. Determinar el servicio de comida y clasificar TipoRacion
    final effectiveTipoComida = (tipoComida != null && tipoComida.isNotEmpty)
        ? tipoComida
        : obtenerTipoComidaPorHora(fechaIso != null ? DateTime.tryParse(fechaIso) : null);

    final isMeriendaDesayuno = (effectiveTipoComida == 'Desayuno' || effectiveTipoComida == 'Merienda');
    final tipoRacion = isMeriendaDesayuno ? TipoRacion.meriendaDesayuno : TipoRacion.platoPrincipal;

    // Tipos de insumos
    final isLiquidDairyOrJuice = prodLower.contains('leche') || prodLower.contains('yogur') || prodLower.contains('jugo');
    final isDrySnack = prodLower.contains('harina') || prodLower.contains('azucar') || prodLower.contains('cacao') || prodLower.contains('galletita') || prodLower.contains('pan') || prodLower.contains('yerba') || prodLower.contains('te') || prodLower.contains('cafe') || prodLower.contains('avena') || prodLower.contains('mermelada') || prodLower.contains('dulce') || prodLower.contains('factura');
    final isHighYieldDry = prodLower.contains('fideos') || prodLower.contains('arroz') || prodLower.contains('polenta') || prodLower.contains('lenteja') || prodLower.contains('poroto') || prodLower.contains('garbanzo') || prodLower.contains('pasta');

    int platosPrincipales = 0;
    int meriendasDesayunos = 0;

    if (tipoRacion == TipoRacion.meriendaDesayuno) {
      if (isLiquidDairyOrJuice && esLitros) {
        // Leche/yogur/jugo líquido en Desayuno / Merienda: 0.25 L por ración (vaso/taza)
        meriendasDesayunos = (cantidadBase / 0.25).floor();
      } else if (isDrySnack && esKilos) {
        // Insumos secos de merienda en Desayuno / Merienda: 0.065 kg por porción
        meriendasDesayunos = (cantidadBase / 0.065).floor();
      } else if (esUnidades) {
        meriendasDesayunos = (cantidadBase * 3.0).floor();
      } else {
        meriendasDesayunos = (cantidadBase * 15.0).floor();
      }
    } else {
      // TipoRacion.platoPrincipal (Almuerzo / Cena)
      if (isLiquidDairyOrJuice && esLitros) {
        // Leche como ingrediente de cocina (plato principal): 0.40 L por plato
        platosPrincipales = (cantidadBase / 0.40).floor();
      } else if (isHighYieldDry && esKilos) {
        // Secos de alto rendimiento en plato principal: 0.09 kg por plato
        platosPrincipales = (cantidadBase / 0.09).floor();
      } else if (esUnidades) {
        platosPrincipales = (cantidadBase * 2.0).floor();
      } else {
        // Coeficiente estándar plato principal: 1 kg ≈ 10 raciones (100g por ración)
        platosPrincipales = (cantidadBase * 10.0).floor();
      }
    }

    return {
      'platosPrincipales': platosPrincipales,
      'meriendasDesayunos': meriendasDesayunos,
      'total': platosPrincipales + meriendasDesayunos,
    };
  }

  /// Calcula los totales de raciones equivalentes para una lista de movimientos de historial.
  static Map<String, int> calcularTotalesPeriodo(Iterable<dynamic> historialItems) {
    int totalPlatos = 0;
    int totalMeriendas = 0;

    for (var item in historialItems) {
      if (item is Map) {
        final tipo = item['tipo']?.toString() ?? '';
        if (tipo == 'EGRESO') {
          final motivoEgreso = item['motivoEgreso']?.toString() ?? 'consumo_comedor';
          if (motivoEgreso == 'donacion_externa') {
            continue;
          }

          // Si ya tiene raciones guardadas y son > 0 (o cantidad es 0), usarlas; de lo contrario, calcularlas
          final p = (item['racionesPlatosPrincipales'] as num?)?.toInt();
          final m = (item['racionesMeriendasDesayunos'] as num?)?.toInt();
          final cantidad = (item['cantidad'] as num?)?.toDouble() ?? 0.0;

          if (p != null && m != null && (p > 0 || m > 0 || cantidad == 0)) {
            totalPlatos += p;
            totalMeriendas += m;
          } else {
            final producto = item['producto']?.toString() ?? '';
            final unidad = item['unidad_medida']?.toString() ?? 'Unidades';
            final fecha = item['fecha']?.toString();
            final tipoComida = item['tipoComida']?.toString();

            final res = calcularRacionesEgreso(producto, cantidad, unidad, fecha, motivoEgreso: motivoEgreso, tipoComida: tipoComida);
            totalPlatos += res['platosPrincipales'] ?? 0;
            totalMeriendas += res['meriendasDesayunos'] ?? 0;
          }
        }
      }
    }

    return {
      'platosPrincipales': totalPlatos,
      'meriendasDesayunos': totalMeriendas,
      'totalRaciones': totalPlatos + totalMeriendas,
    };
  }

  /// Calcula el volumen total de donaciones externas/derivaciones en el período agrupado por producto y unidad.
  static String calcularTotalDonacionExterna(Iterable<dynamic> historialItems) {
    Map<String, Map<String, dynamic>> totalesPorProductoUnidad = {};

    for (var item in historialItems) {
      if (item is Map) {
        final tipo = item['tipo']?.toString() ?? '';
        if (tipo == 'EGRESO') {
          final motivoEgreso = item['motivoEgreso']?.toString() ?? 'consumo_comedor';
          if (motivoEgreso == 'donacion_externa') {
            final cant = (item['cantidad'] as num?)?.toDouble() ?? 0.0;
            final prod = item['producto']?.toString().trim() ?? '';
            final rawUnidad = item['unidad_medida']?.toString() ?? 'Unidades';
            final suffix = switch (rawUnidad) {
              'Kilogramos (kg)' => 'kg',
              'Litros (L)' => 'L',
              'Pares' => 'pares',
              _ => rawUnidad.toLowerCase().contains('kg') ? 'kg' : rawUnidad.toLowerCase().contains('litr') ? 'L' : rawUnidad.toLowerCase().contains('par') ? 'pares' : 'un.',
            };

            final key = '$prod|$suffix';
            if (!totalesPorProductoUnidad.containsKey(key)) {
              totalesPorProductoUnidad[key] = {
                'producto': prod,
                'unidad': suffix,
                'total': 0.0,
              };
            }
            totalesPorProductoUnidad[key]!['total'] = (totalesPorProductoUnidad[key]!['total'] as double) + cant;
          }
        }
      }
    }

    if (totalesPorProductoUnidad.isEmpty) return '';

    List<String> parts = [];
    totalesPorProductoUnidad.forEach((key, data) {
      final total = (data['total'] as double).toStringAsFixed(1);
      final unidad = data['unidad'] as String;
      final producto = data['producto'] as String;
      if (producto.isNotEmpty) {
        parts.add('$total $unidad de $producto');
      } else {
        parts.add('$total $unidad');
      }
    });

    return parts.join(' / ');
  }
}

import 'package:flutter_test/flutter_test.dart';
import 'package:abasto/services/raciones_service.dart';

void main() {
  group('RacionesService Tests', () {
    test('obtenerTipoComidaPorHora calculates default meal based on hour correctly', () {
      expect(RacionesService.obtenerTipoComidaPorHora(DateTime(2026, 12, 18, 7, 30)), 'Desayuno');
      expect(RacionesService.obtenerTipoComidaPorHora(DateTime(2026, 12, 18, 12, 0)), 'Almuerzo');
      expect(RacionesService.obtenerTipoComidaPorHora(DateTime(2026, 12, 18, 16, 15)), 'Merienda');
      expect(RacionesService.obtenerTipoComidaPorHora(DateTime(2026, 12, 18, 20, 0)), 'Cena');
      expect(RacionesService.obtenerTipoComidaPorHora(DateTime(2026, 12, 18, 3, 0)), 'Cena');
    });

    test('20.0 L of milk with tipoComida Almuerzo is classified as platoPrincipal (0.40 L)', () {
      final res = RacionesService.calcularRacionesEgreso(
        'Leche',
        20.0,
        'Litros (L)',
        '2026-12-17T11:28:00',
        tipoComida: 'Almuerzo',
      );
      expect(res['platosPrincipales'], 50);
      expect(res['meriendasDesayunos'], 0);
      expect(res['total'], 50);
    });

    test('Milk with tipoComida Desayuno uses 0.25 L per ration', () {
      final res = RacionesService.calcularRacionesEgreso(
        'Leche',
        1.0,
        'Litros (L)',
        null,
        tipoComida: 'Desayuno',
      );
      expect(res['meriendasDesayunos'], 4); // 1.0 / 0.25 = 4
      expect(res['platosPrincipales'], 0);
    });

    test('Dry snack item (harina) with tipoComida Merienda uses 0.065 kg per ration', () {
      final res = RacionesService.calcularRacionesEgreso(
        'Harina',
        0.65,
        'Kilogramos (kg)',
        null,
        tipoComida: 'Merienda',
      );
      expect(res['meriendasDesayunos'], 10); // 0.65 / 0.065 = 10
      expect(res['platosPrincipales'], 0);
    });

    test('High-yield dry goods (arroz) with tipoComida Cena use 0.09 kg per dish', () {
      final res = RacionesService.calcularRacionesEgreso(
        'Arroz',
        0.9,
        'Kilogramos (kg)',
        null,
        tipoComida: 'Cena',
      );
      expect(res['platosPrincipales'], 10); // 0.9 / 0.09 = 10
      expect(res['meriendasDesayunos'], 0);
    });

    test('donacion_externa returns 0 rations regardless of meal selection', () {
      final res = RacionesService.calcularRacionesEgreso(
        'Arroz',
        10.0,
        'Kilogramos (kg)',
        '2026-12-17T12:30:00',
        motivoEgreso: 'donacion_externa',
        tipoComida: 'Almuerzo',
      );
      expect(res['platosPrincipales'], 0);
      expect(res['meriendasDesayunos'], 0);
      expect(res['total'], 0);
    });

    test('calcularTotalesPeriodo handles older outflows without tipoComida correctly via fallback', () {
      final items = [
        {
          'tipo': 'EGRESO',
          'producto': 'Fideos',
          'cantidad': 1.0,
          'unidad_medida': 'Kilogramos (kg)',
          'motivoEgreso': 'consumo_comedor',
          'fecha': '2026-12-18T12:00:00', // Almuerzo (plato principal)
          'racionesPlatosPrincipales': 0,
          'racionesMeriendasDesayunos': 0,
        },
      ];

      final totales = RacionesService.calcularTotalesPeriodo(items);
      expect(totales['platosPrincipales'], 11); // 1.0 kg of fideos / 0.09 = 11
      expect(totales['totalRaciones'], 11);
    });

    test('calcularTotalesPeriodo and calcularTotalDonacionExterna handle donacion_externa correctly', () {
      final items = [
        {
          'tipo': 'EGRESO',
          'producto': 'Arroz',
          'cantidad': 10.0,
          'unidad_medida': 'Kilogramos (kg)',
          'motivoEgreso': 'consumo_comedor',
          'tipoComida': 'Almuerzo',
          'racionesPlatosPrincipales': 100,
          'racionesMeriendasDesayunos': 0,
        },
        {
          'tipo': 'EGRESO',
          'producto': 'Leche',
          'cantidad': 20.0,
          'unidad_medida': 'Litros (L)',
          'motivoEgreso': 'donacion_externa',
        },
      ];

      final totales = RacionesService.calcularTotalesPeriodo(items);
      expect(totales['platosPrincipales'], 100);
      expect(totales['totalRaciones'], 100);

      final donacionVol = RacionesService.calcularTotalDonacionExterna(items);
      expect(donacionVol, '20.0 L de Leche');
    });
  });
}

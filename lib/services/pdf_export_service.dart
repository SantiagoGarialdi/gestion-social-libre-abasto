import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'storage_service.dart';
import 'raciones_service.dart';

class PdfExportService {
  static String formatearFechaHumana(String? rawFecha) {
    if (rawFecha == null || rawFecha.isEmpty) return 'Sin fecha';
    final parsedDate = DateTime.tryParse(rawFecha);
    if (parsedDate != null) {
      final day = parsedDate.day.toString().padLeft(2, '0');
      final month = parsedDate.month.toString().padLeft(2, '0');
      final year = parsedDate.year;
      final hour = parsedDate.hour.toString().padLeft(2, '0');
      final minute = parsedDate.minute.toString().padLeft(2, '0');
      return '$day/$month/$year - $hour:$minute hs';
    }
    return rawFecha.length >= 19 ? rawFecha.replaceAll('T', ' ').substring(0, 19) : rawFecha;
  }

  static String limpiarDetalleMovimiento(Map h) {
    final raw = h['detalle']?.toString() ?? '';
    if (raw.isEmpty) return '';

    if (raw.contains('->') || raw.contains('Cant:') || raw.contains('Cat:')) {
      return raw
          .replaceAll('Se editó el producto', 'Se actualizó la ficha de')
          .replaceAll('Cant:', 'stock')
          .replaceAll('Cat:', 'categoría')
          .replaceAll('->', 'a');
    }

    if (raw.contains(' ingresó ')) {
      final parts = raw.split(' ingresó ');
      if (parts.length > 1) {
        return 'Ingreso de ${parts[1]}';
      }
    }

    return raw;
  }

  static Future<Uint8List> exportarReporteGeneral([String? fechaFormateada, bool isDarkMode = true]) async {
    final now = DateTime.now();
    final fecha = fechaFormateada ?? '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final pdf = pw.Document(
      title: 'GSL_Abasto_Reporte_$fecha',
      author: 'Gestión Social Libre (GSL)',
    );

    final bgPageColor = isDarkMode ? PdfColor.fromHex('#181A20') : PdfColors.white;
    final cardSurfaceColor = isDarkMode ? PdfColor.fromHex('#242731') : PdfColors.white;
    final summaryBoxBgColor = isDarkMode ? PdfColor.fromHex('#242731') : PdfColor.fromHex('#FFF8F0');
    final borderColor = isDarkMode ? PdfColor.fromHex('#353945') : PdfColors.grey300;
    final accentBorderColor = isDarkMode ? PdfColors.orangeAccent : PdfColors.orange800;
    final textColor = isDarkMode ? PdfColors.grey100 : PdfColors.grey900;
    final secondaryTextColor = isDarkMode ? PdfColor.fromHex('#A0A3BD') : PdfColors.grey700;
    final primaryAccentColor = isDarkMode ? PdfColors.orangeAccent : PdfColors.orange800;
    final tableHeaderBg = isDarkMode ? PdfColor.fromHex('#2F333D') : PdfColors.grey200;

    final pageTheme = pw.PageTheme(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(28),
      buildBackground: (pw.Context context) {
        return pw.FullPage(
          ignoreMargins: true,
          child: pw.Container(
            color: bgPageColor,
          ),
        );
      },
    );

    final semaforosBox = Hive.box('abasto_semaforos_storage');
    final resourcesBox = Hive.box('abasto_local_storage');
    final historialBox = Hive.box('abasto_historial_storage');
    final donantesBox = Hive.box('abasto_donantes_storage');
    final usuariosBox = Hive.box('abasto_usuarios_storage');

    final timestamp = formatearFechaHumana(DateTime.now().toIso8601String());

    pdf.addPage(
      pw.MultiPage(
        pageTheme: pageTheme,
        build: (pw.Context context) {
          return [
            pw.Header(
              level: 0,
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text('Gestión Social Libre: Abasto', style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold, color: textColor)),
                  pw.SizedBox(height: 4),
                  pw.Text('Informe Oficial de Gestión y Auditoría', style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold, color: primaryAccentColor)),
                  pw.SizedBox(height: 8),
                  pw.Text('Fecha de Generación: $timestamp', style: pw.TextStyle(fontSize: 10, color: secondaryTextColor)),
                  pw.Text('Firma de Auditoría / Administrador: admin', style: pw.TextStyle(fontSize: 10, color: secondaryTextColor)),
                ],
              ),
            ),
            pw.Header(
              level: 1,
              margin: const pw.EdgeInsets.only(top: 18, bottom: 8),
              child: pw.Text('Sección 1: Inventario Actual por Depósito', style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold, color: textColor)),
            ),
            ...semaforosBox.keys.map((semKey) {
              final sem = semaforosBox.get(semKey);
              if (sem == null || sem is! Map) return pw.SizedBox.shrink();
              final semName = sem['nombre']?.toString() ?? 'Depósito';
              final region = sem['regionNombre']?.toString() ?? 'Sin Región';
              final zona = sem['zonaNombre']?.toString() ?? 'Sin Zona';

              final items = resourcesBox.values.where((item) => item is Map && item['semaforoId']?.toString() == semKey.toString()).toList();

              return pw.Container(
                margin: const pw.EdgeInsets.only(bottom: 12),
                padding: const pw.EdgeInsets.all(12),
                decoration: pw.BoxDecoration(
                  color: cardSurfaceColor,
                  border: pw.Border.all(color: borderColor),
                  borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
                ),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text('Depósito: $semName (Región: $region | Zona: $zona)', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 11, color: textColor)),
                    pw.SizedBox(height: 6),
                    if (items.isEmpty)
                      pw.Text('Sin productos en inventario.', style: pw.TextStyle(fontSize: 10, color: secondaryTextColor))
                    else
                      pw.TableHelper.fromTextArray(
                        headerCount: 1,
                        headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9, color: textColor),
                        cellStyle: pw.TextStyle(fontSize: 9, color: textColor),
                        headerDecoration: pw.BoxDecoration(color: tableHeaderBg),
                        headers: ['Producto', 'Cantidad', 'Unidad', 'Categoría', 'Donante', 'Estado'],
                        data: items.map((item) {
                          final cant = (item['cantidad'] as num?)?.toDouble() ?? 0.0;
                          final unidad = item['unidad_medida']?.toString() ?? 'Unidades';
                          final status = cant <= 5.0 ? 'Crítico' : (cant <= 15.0 ? 'Atención' : 'Óptimo');
                          return [
                            item['nombre']?.toString() ?? '',
                            StorageService.formatCantidad(cant, unidad),
                            unidad,
                            item['categoria']?.toString() ?? '',
                            item['donanteNombre']?.toString() ?? '',
                            status,
                          ];
                        }).toList(),
                      ),
                  ],
                ),
              );
            }),
            pw.Header(
              level: 1,
              margin: const pw.EdgeInsets.only(top: 18, bottom: 8),
              child: pw.Text('Sección 2: Historial Cronológico de Movimientos', style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold, color: textColor)),
            ),
            (() {
              final histKeys = historialBox.keys.toList();
              final histList = histKeys.map((k) => historialBox.get(k)).where((h) => h is Map).cast<Map>().toList();
              histList.sort((a, b) => (b['fecha']?.toString() ?? '').compareTo(a['fecha']?.toString() ?? ''));

              if (histList.isEmpty) {
                return pw.Text('No hay movimientos registrados.', style: pw.TextStyle(fontSize: 10, color: secondaryTextColor));
              }

              return pw.TableHelper.fromTextArray(
                headerCount: 1,
                headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9, color: textColor),
                cellStyle: pw.TextStyle(fontSize: 8, color: textColor),
                headerDecoration: pw.BoxDecoration(color: tableHeaderBg),
                headers: ['Fecha y Hora', 'Tipo', 'Depósito / Ámbito', 'Producto', 'Cantidad', 'Operador', 'Detalle'],
                columnWidths: {
                  0: const pw.FixedColumnWidth(75),
                  1: const pw.FixedColumnWidth(70),
                  2: const pw.FixedColumnWidth(80),
                  3: const pw.FixedColumnWidth(75),
                  4: const pw.FixedColumnWidth(55),
                  5: const pw.FixedColumnWidth(70),
                  6: const pw.FlexColumnWidth(1),
                },
                data: histList.take(100).map((h) {
                  final fechaRaw = h['fecha']?.toString() ?? '';
                  final fechaStr = formatearFechaHumana(fechaRaw);

                  final rawTipo = h['tipo']?.toString() ?? '';
                  final tipoStr = switch (rawTipo) {
                    'APERTURA_PERIODO' => 'Apertura de Período',
                    'EDITAR_DEPOSITO' => 'Edición de Depósito',
                    'CREAR_DEPOSITO' => 'Creación de Depósito',
                    'ELIMINAR_DEPOSITO' => 'Eliminación de Depósito',
                    'INGRESO' => 'Ingreso',
                    'EGRESO' => 'Egreso',
                    'EDITAR_PRODUCTO' => 'Edición de Producto',
                    'CREAR_DONANTE' => 'Creación de Donante',
                    'EDITAR_DONANTE' => 'Edición de Donante',
                    'REGISTRAR_GESTOR' => 'Registro de Gestor',
                    'REVOCAR_GESTOR' => 'Revocación de Gestor',
                    'CREAR_REGION' => 'Creación de Región',
                    'EDITAR_REGION' => 'Edición de Región',
                    'ELIMINAR_REGION' => 'Eliminación de Región',
                    'CREAR_ZONA' => 'Creación de Zona',
                    'EDITAR_ZONA' => 'Edición de Zona',
                    'ELIMINAR_ZONA' => 'Eliminación de Zona',
                    _ => rawTipo.replaceAll('_', ' ').toLowerCase().split(' ').map((w) => w.isNotEmpty ? '${w[0].toUpperCase()}${w.substring(1)}' : '').join(' '),
                  };

                  final semId = h['semaforoId']?.toString().trim();
                  String depositoStr = 'Sistema / General';
                  if (semId != null && semId.isNotEmpty && semId.toLowerCase() != 'global') {
                    final semData = semaforosBox.get(semId);
                    if (semData != null && semData is Map) {
                      depositoStr = semData['nombre']?.toString() ?? 'Depósito';
                    } else {
                      depositoStr = 'Depósito Eliminado';
                    }
                  }

                  final rawUnidadPdf = h['unidad_medida']?.toString() ?? 'Unidades';
                  final suffixPdf = StorageService.obtenerAbreviaturaUnidad(rawUnidadPdf);
                  final cantidadNum = (h['cantidad'] as num?)?.toDouble() ?? 0.0;
                  final cantidadStrPdf = '${StorageService.formatCantidad(cantidadNum, rawUnidadPdf)} $suffixPdf';
                  
                  String rawDetalle = limpiarDetalleMovimiento(h);
                  final op = h['operador']?.toString() ?? h['operador_nombre']?.toString() ?? '';
                  final donante = h['donanteNombre']?.toString() ?? h['donante']?.toString() ?? h['donante_nombre']?.toString() ?? '';

                  String detalleStrPdf = rawDetalle;

                  if (rawTipo == 'EGRESO') {
                    final motivoEgreso = h['motivoEgreso']?.toString() ?? 'consumo_comedor';
                    final tipoComida = h['tipoComida']?.toString();
                    final causePrefix = motivoEgreso == 'donacion_externa'
                        ? 'Donación / Derivación directa'
                        : (tipoComida != null && tipoComida.isNotEmpty
                            ? 'Consumo en comedor ($tipoComida)'
                            : 'Consumo en comedor');
                    final opPrefix = (op.isNotEmpty && op != 'Sistema') ? 'Op: $op' : '';

                    if (opPrefix.isNotEmpty && detalleStrPdf.isNotEmpty) {
                      detalleStrPdf = '$causePrefix · $opPrefix - $detalleStrPdf';
                    } else if (opPrefix.isNotEmpty) {
                      detalleStrPdf = '$causePrefix · $opPrefix';
                    } else if (detalleStrPdf.isNotEmpty) {
                      detalleStrPdf = '$causePrefix · $detalleStrPdf';
                    } else {
                      detalleStrPdf = causePrefix;
                    }
                  } else if (rawTipo == 'INGRESO') {
                    if (donante.isNotEmpty && donante != 'Donante Anónimo' && !detalleStrPdf.contains('Donante:')) {
                      if (detalleStrPdf.isNotEmpty) {
                        detalleStrPdf = '$detalleStrPdf (Donante: $donante)';
                      } else {
                        detalleStrPdf = 'Donante: $donante';
                      }
                    }
                  }

                  return [
                    fechaStr,
                    tipoStr,
                    depositoStr,
                    h['producto']?.toString() ?? '',
                    cantidadStrPdf,
                    h['operador']?.toString() ?? h['operador_nombre']?.toString() ?? '',
                    detalleStrPdf,
                  ];
                }).toList(),
              );
            })(),
            pw.Header(
              level: 1,
              margin: const pw.EdgeInsets.only(top: 18, bottom: 8),
              child: pw.Text('Sección 3: Registro de Donantes', style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold, color: textColor)),
            ),
            (() {
              final donantesKeys = donantesBox.keys.toList();
              final donantesList = donantesKeys.map((k) => donantesBox.get(k)).where((d) => d is Map).cast<Map>().toList();

              if (donantesList.isEmpty) {
                return pw.Text('No hay donantes registrados.', style: pw.TextStyle(fontSize: 10, color: secondaryTextColor));
              }

              return pw.TableHelper.fromTextArray(
                headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9, color: textColor),
                cellStyle: pw.TextStyle(fontSize: 9, color: textColor),
                headerDecoration: pw.BoxDecoration(color: tableHeaderBg),
                headers: ['Nombre / Entidad', 'Tipo de Donante', 'Fecha de Registro'],
                columnWidths: {
                  0: const pw.FlexColumnWidth(2),
                  1: const pw.FlexColumnWidth(1.5),
                  2: const pw.FlexColumnWidth(1.5),
                },
                data: donantesList.map((d) {
                  final nombre = d['nombre']?.toString() ?? 'Sin nombre';
                  final tipo = d['tipo']?.toString() ?? 'Particular';
                  final fechaRaw = d['fechaCreacion']?.toString() ?? '';
                  final fechaStr = fechaRaw.isNotEmpty ? formatearFechaHumana(fechaRaw) : 'N/A';
                  return [nombre, tipo, fechaStr];
                }).toList(),
              );
            })(),
            pw.Header(
              level: 1,
              margin: const pw.EdgeInsets.only(top: 18, bottom: 8),
              child: pw.Text('Sección 4: Registro de Gestores', style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold, color: textColor)),
            ),
            (() {
              final usuariosKeys = usuariosBox.keys.toList();
              final usuariosList = usuariosKeys.map((k) => usuariosBox.get(k)).where((u) => u is Map).cast<Map>().toList();

              if (usuariosList.isEmpty) {
                return pw.Text('No hay gestores dados de alta.', style: pw.TextStyle(fontSize: 10, color: secondaryTextColor));
              }

              return pw.TableHelper.fromTextArray(
                headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9, color: textColor),
                cellStyle: pw.TextStyle(fontSize: 9, color: textColor),
                headerDecoration: pw.BoxDecoration(color: tableHeaderBg),
                headers: ['Identificador de Gestor', 'Estado', 'Fecha de Alta'],
                columnWidths: {
                  0: const pw.FlexColumnWidth(2),
                  1: const pw.FlexColumnWidth(1),
                  2: const pw.FlexColumnWidth(1.5),
                },
                data: usuariosList.map((u) {
                  final username = u['username']?.toString() ?? 'Gestor';
                  final bool activo = (u['estadoActivo'] as bool?) ?? true;
                  final estadoStr = activo ? 'Activo' : 'Revocado';
                  final fechaRaw = u['fechaAlta']?.toString() ?? '';
                  final fechaStr = fechaRaw.isNotEmpty ? formatearFechaHumana(fechaRaw) : 'N/A';
                  return [username, estadoStr, fechaStr];
                }).toList(),
              );
            })(),
            pw.Wrap(
              crossAxisAlignment: pw.WrapCrossAlignment.start,
              children: [
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Header(
                      level: 1,
                      margin: const pw.EdgeInsets.only(top: 18, bottom: 8),
                      child: pw.Text('Sección 5: Resumen Ejecutivo de Raciones Equivalentes', style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold, color: textColor)),
                    ),
                    (() {
                      final histList = historialBox.values.where((h) => h is Map).cast<Map>().toList();
                      final racionesTotales = RacionesService.calcularTotalesPeriodo(histList);
                      final totalPlatos = racionesTotales['platosPrincipales'] ?? 0;
                      final totalMeriendas = racionesTotales['meriendasDesayunos'] ?? 0;
                      final totalRaciones = racionesTotales['totalRaciones'] ?? 0;
                      final donacionExternaVolumen = RacionesService.calcularTotalDonacionExterna(histList);

                      return pw.Container(
                        padding: const pw.EdgeInsets.all(12),
                        decoration: pw.BoxDecoration(
                          border: pw.Border.all(color: accentBorderColor, width: 1.5),
                          borderRadius: const pw.BorderRadius.all(pw.Radius.circular(8)),
                          color: summaryBoxBgColor,
                        ),
                        child: pw.Column(
                          crossAxisAlignment: pw.CrossAxisAlignment.start,
                          children: [
                            pw.Row(
                              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                              children: [
                                pw.Text('Total Raciones Equivalentes:', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 12, color: textColor)),
                                pw.Text('$totalRaciones raciones', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 12, color: primaryAccentColor)),
                              ],
                            ),
                            pw.SizedBox(height: 6),
                            pw.Divider(color: borderColor),
                            pw.SizedBox(height: 6),
                            pw.Row(
                              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                              children: [
                                pw.Row(
                                  children: [
                                    pw.Container(
                                      width: 5,
                                      height: 5,
                                      decoration: pw.BoxDecoration(
                                        shape: pw.BoxShape.circle,
                                        color: primaryAccentColor,
                                      ),
                                    ),
                                    pw.SizedBox(width: 6),
                                    pw.Text('Platos principales estimados:', style: pw.TextStyle(fontSize: 10, color: textColor)),
                                  ],
                                ),
                                pw.Text('$totalPlatos raciones', style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: textColor)),
                              ],
                            ),
                            pw.SizedBox(height: 4),
                            pw.Row(
                              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                              children: [
                                pw.Row(
                                  children: [
                                    pw.Container(
                                      width: 5,
                                      height: 5,
                                      decoration: pw.BoxDecoration(
                                        shape: pw.BoxShape.circle,
                                        color: primaryAccentColor,
                                      ),
                                    ),
                                    pw.SizedBox(width: 6),
                                    pw.Text('Meriendas / desayunos estimados:', style: pw.TextStyle(fontSize: 10, color: textColor)),
                                  ],
                                ),
                                pw.Text('$totalMeriendas raciones', style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: textColor)),
                              ],
                            ),
                            if (donacionExternaVolumen.isNotEmpty) ...[
                              pw.SizedBox(height: 8),
                              pw.Divider(color: borderColor),
                              pw.SizedBox(height: 8),
                              pw.Row(
                                crossAxisAlignment: pw.CrossAxisAlignment.start,
                                children: [
                                  pw.Text(
                                    'Mercadería derivada / donación directa: ',
                                    style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: textColor),
                                  ),
                                  pw.Expanded(
                                    child: pw.Text(
                                      donacionExternaVolumen,
                                      style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: primaryAccentColor),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                            pw.SizedBox(height: 8),
                            pw.Text(
                              'Nota metodológica y de privacidad: Estimación automática por gramaje estándar según servicio de comida e insumo. Arquitectura Privacy-by-Design sin registro nominal (Ley N° 25.326).',
                              style: pw.TextStyle(fontSize: 8, color: secondaryTextColor),
                            ),
                          ],
                        ),
                      );
                    })(),
                  ],
                ),
              ],
            ),
          ];
        },
      ),
    );

    return pdf.save();
  }

  static Future<void> exportarInformePDF(BuildContext context) async {
    final isDarkTheme = Theme.of(context).brightness == Brightness.dark;
    bool localIsDarkMode = true;

    final result = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return StatefulBuilder(
          builder: (BuildContext context, StateSetter setDialogState) {
            return AlertDialog(
              backgroundColor: isDarkTheme ? const Color(0xFF1E1E1E) : Colors.white,
              title: Row(
                children: [
                  Icon(localIsDarkMode ? Icons.dark_mode : Icons.print, color: Colors.orange),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Generar Reporte PDF',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                        color: isDarkTheme ? Colors.white : Colors.black87,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: 400,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Seleccione el modo visual para el informe PDF:',
                      style: TextStyle(color: isDarkTheme ? Colors.white70 : Colors.black87),
                    ),
                    const SizedBox(height: 16),
                    SwitchListTile(
                      title: Text(
                        localIsDarkMode
                            ? 'Modo Oscuro (Lectura en pantalla)'
                            : 'Modo Claro (Ahorro de tinta)',
                      ),
                      subtitle: Text(
                        localIsDarkMode
                            ? 'Ideal para celular y WhatsApp'
                            : 'Optimizado para imprimir en papel',
                      ),
                      secondary: Icon(
                        localIsDarkMode ? Icons.dark_mode : Icons.print,
                        color: Colors.orange,
                      ),
                      value: localIsDarkMode,
                      onChanged: (val) {
                        setDialogState(() {
                          localIsDarkMode = val;
                        });
                      },
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext, null),
                  child: const Text('Cancelar'),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.orange,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () => Navigator.pop(dialogContext, localIsDarkMode),
                  child: const Text('Descargar PDF'),
                ),
              ],
            );
          },
        );
      },
    );

    if (result == null) return;
    final isDarkMode = result;

    final now = DateTime.now();
    final fechaFormateada = '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final pdfBytes = await exportarReporteGeneral(fechaFormateada, isDarkMode);
    await Printing.sharePdf(
      bytes: pdfBytes,
      filename: 'GSL_Abasto_Reporte_$fechaFormateada.pdf',
    );
  }

  static Future<Uint8List> exportarReporteComedor([String? fechaFormateada, bool isDarkMode = true]) async {
    return exportarReporteGeneral(fechaFormateada, isDarkMode);
  }

  static Future<Uint8List> exportarHistorial([String? fechaFormateada, bool isDarkMode = true]) async {
    return exportarReporteGeneral(fechaFormateada, isDarkMode);
  }

  static Future<Uint8List> generarPdfBytes([String? fechaFormateada, bool isDarkMode = true]) async {
    return exportarReporteGeneral(fechaFormateada, isDarkMode);
  }

  static Future<void> generarInformePDF(BuildContext context) async {
    return exportarInformePDF(context);
  }
}

import 'package:excel/excel.dart';
import 'package:flutter/services.dart';

import '../models/monitor_record.dart';
import '../utils/beijing_time.dart';

class ExcelExportService {
  static const _shareChannel = MethodChannel('com.photosensitive/share');

  Future<void> exportAndShareToQQ({
    required List<MonitorRecord> records,
    required List<ScreenOffMarker> markers,
    required DateTime? okStartTime,
    required DateTime? okEndTime,
    required String result,
    bool isCollectionMode = false,
  }) async {
    final bytes = _buildExcelBytes(
      records: records,
      markers: markers,
      okStartTime: okStartTime,
      okEndTime: okEndTime,
      result: result,
      isCollectionMode: isCollectionMode,
    );

    final fileName =
        '光敏测试监控_${formatBeijingTime(DateTime.now()).replaceAll(':', '-').replaceAll(' ', '_')}.xlsx';

    try {
      await _shareChannel.invokeMethod('shareToQQ', {
        'fileName': fileName,
        'bytes': bytes,
      });
    } on PlatformException catch (e) {
      if (e.code == 'QQ_NOT_FOUND') {
        throw Exception('未安装QQ，请先安装后再转发');
      }
      throw Exception(e.message ?? '转发到QQ失败');
    }
  }

  Uint8List _buildExcelBytes({
    required List<MonitorRecord> records,
    required List<ScreenOffMarker> markers,
    required DateTime? okStartTime,
    required DateTime? okEndTime,
    required String result,
    required bool isCollectionMode,
  }) {
    final excel = Excel.createExcel();
    final defaultSheet = excel.getDefaultSheet();
    if (defaultSheet != null) {
      excel.delete(defaultSheet);
    }
    final sheet = excel['监控数据'];

    final headers = ['时间(北京时间)', 'X轴(m/s²)', 'Y轴(m/s²)', 'Z轴(m/s²)', '光敏(lux)', '监控消息'];
    for (var i = 0; i < headers.length; i++) {
      sheet.cell(CellIndex.indexByColumnRow(columnIndex: i, rowIndex: 0)).value =
          TextCellValue(headers[i]);
    }

    var rowIndex = 1;

    if (okStartTime != null) {
      final modeLabel = isCollectionMode ? '采集模式' : '验证模式';
      _writeRow(
        sheet,
        rowIndex++,
        okStartTime,
        '',
        '',
        '',
        '',
        '【开始】${formatBeijingTime(okStartTime)} | $modeLabel',
      );
    }

    for (final record in records) {
      _writeRow(
        sheet,
        rowIndex++,
        record.beijingTime,
        record.x.toStringAsFixed(2),
        record.y.toStringAsFixed(2),
        record.z.toStringAsFixed(2),
        record.lux >= 0 ? record.lux.toStringAsFixed(1) : 'N/A',
        record.message,
      );
    }

    if (okEndTime != null) {
      _writeRow(
        sheet,
        rowIndex++,
        okEndTime,
        '',
        '',
        '',
        '',
        '【结束】${formatBeijingTime(okEndTime)}  判定结果: $result',
      );
    }

    if (markers.isNotEmpty) {
      rowIndex++;
      sheet.cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: rowIndex)).value =
          TextCellValue('【系统熄屏标记汇总】');
      rowIndex++;
      sheet.cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: rowIndex)).value =
          TextCellValue('时间');
      sheet.cell(CellIndex.indexByColumnRow(columnIndex: 1, rowIndex: rowIndex)).value =
          TextCellValue('姿态');
      sheet.cell(CellIndex.indexByColumnRow(columnIndex: 2, rowIndex: rowIndex)).value =
          TextCellValue('X(m/s²)');
      sheet.cell(CellIndex.indexByColumnRow(columnIndex: 3, rowIndex: rowIndex)).value =
          TextCellValue('Y(m/s²)');
      sheet.cell(CellIndex.indexByColumnRow(columnIndex: 4, rowIndex: rowIndex)).value =
          TextCellValue('Z(m/s²)');
      sheet.cell(CellIndex.indexByColumnRow(columnIndex: 5, rowIndex: rowIndex)).value =
          TextCellValue('光敏(lux)');
      for (final marker in markers) {
        rowIndex++;
        _writeRow(
          sheet,
          rowIndex,
          marker.beijingTime,
          marker.x.toStringAsFixed(2),
          marker.y.toStringAsFixed(2),
          marker.z.toStringAsFixed(2),
          marker.lux >= 0 ? marker.lux.toStringAsFixed(1) : 'N/A',
          marker.postureLabel,
        );
      }
    }

    rowIndex = _writeAxisStats(sheet, rowIndex, records);

    final encoded = excel.encode();
    if (encoded == null) {
      throw Exception('Excel 编码失败');
    }
    return Uint8List.fromList(encoded);
  }

  int _writeAxisStats(Sheet sheet, int rowIndex, List<MonitorRecord> records) {
    final luxValues = records.map((r) => r.lux).where((v) => v >= 0).toList();
    if (luxValues.isNotEmpty) {
      luxValues.sort();
      rowIndex++;
      sheet.cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: rowIndex)).value =
          TextCellValue('光敏统计');
      sheet.cell(CellIndex.indexByColumnRow(columnIndex: 1, rowIndex: rowIndex)).value =
          TextCellValue('最小: ${luxValues.first.toStringAsFixed(1)} lux');
      sheet.cell(CellIndex.indexByColumnRow(columnIndex: 2, rowIndex: rowIndex)).value =
          TextCellValue('最大: ${luxValues.last.toStringAsFixed(1)} lux');
      sheet.cell(CellIndex.indexByColumnRow(columnIndex: 3, rowIndex: rowIndex)).value =
          TextCellValue(
            '平均: ${(luxValues.reduce((a, b) => a + b) / luxValues.length).toStringAsFixed(1)} lux',
          );
    }

    rowIndex = _writeSingleAxisStats(
      sheet,
      rowIndex,
      'X轴统计',
      records.map((r) => r.x).where((v) => v != -1).toList(),
    );
    rowIndex = _writeSingleAxisStats(
      sheet,
      rowIndex,
      'Y轴统计',
      records.map((r) => r.y).where((v) => v != -1).toList(),
    );
    rowIndex = _writeSingleAxisStats(
      sheet,
      rowIndex,
      'Z轴统计',
      records.map((r) => r.z).where((v) => v != -1).toList(),
    );
    return rowIndex;
  }

  int _writeSingleAxisStats(Sheet sheet, int rowIndex, String title, List<double> values) {
    if (values.isEmpty) return rowIndex;
    values.sort();
    rowIndex++;
    sheet.cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: rowIndex)).value =
        TextCellValue(title);
    sheet.cell(CellIndex.indexByColumnRow(columnIndex: 1, rowIndex: rowIndex)).value =
        TextCellValue('最小: ${values.first.toStringAsFixed(2)} m/s²');
    sheet.cell(CellIndex.indexByColumnRow(columnIndex: 2, rowIndex: rowIndex)).value =
        TextCellValue('最大: ${values.last.toStringAsFixed(2)} m/s²');
    sheet.cell(CellIndex.indexByColumnRow(columnIndex: 3, rowIndex: rowIndex)).value =
        TextCellValue(
          '平均: ${(values.reduce((a, b) => a + b) / values.length).toStringAsFixed(2)} m/s²',
        );
    return rowIndex;
  }

  void _writeRow(
    Sheet sheet,
    int rowIndex,
    DateTime time,
    String x,
    String y,
    String z,
    String luxText,
    String message,
  ) {
    sheet.cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: rowIndex)).value =
        TextCellValue(formatBeijingTime(time));
    sheet.cell(CellIndex.indexByColumnRow(columnIndex: 1, rowIndex: rowIndex)).value =
        TextCellValue(x);
    sheet.cell(CellIndex.indexByColumnRow(columnIndex: 2, rowIndex: rowIndex)).value =
        TextCellValue(y);
    sheet.cell(CellIndex.indexByColumnRow(columnIndex: 3, rowIndex: rowIndex)).value =
        TextCellValue(z);
    sheet.cell(CellIndex.indexByColumnRow(columnIndex: 4, rowIndex: rowIndex)).value =
        TextCellValue(luxText);
    sheet.cell(CellIndex.indexByColumnRow(columnIndex: 5, rowIndex: rowIndex)).value =
        TextCellValue(message);
  }
}

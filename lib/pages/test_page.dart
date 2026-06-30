import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/monitor_record.dart';
import '../services/accelerometer_sensor_service.dart';
import '../services/brightness_service.dart';
import '../services/excel_export_service.dart';
import '../services/light_sensor_service.dart';
import '../utils/beijing_time.dart';
import '../utils/condition_evaluator.dart';

class TestPage extends StatefulWidget {
  const TestPage({super.key});

  @override
  State<TestPage> createState() => _TestPageState();
}

class _TestPageState extends State<TestPage> {
  final _xCondController = TextEditingController();
  final _yCondController = TextEditingController();
  final _zCondController = TextEditingController();
  final _lightCondController = TextEditingController();
  final _restoreXCondController = TextEditingController();
  final _restoreYCondController = TextEditingController();
  final _restoreZCondController = TextEditingController();
  final _restoreLightCondController = TextEditingController();
  final _durationController = TextEditingController(text: '5');

  final _excelService = ExcelExportService();
  final _lightSensor = LightSensorService();
  final _accelerometerSensor = AccelerometerSensorService();
  final _brightnessService = BrightnessService();

  TestSession? _session;
  Timer? _monitorTimer;
  Timer? _restoreMonitorTimer;
  bool _isRunning = false;
  bool _isExporting = false;
  bool _useAutoRestoreConditions = false;
  bool _brightnessReduced = false;
  bool _isRestoringBrightness = false;
  double? _savedBrightness;
  String _testCompleteBaseStatus = '';
  String _statusText = '等待开始测试';
  String _resultText = '';
  double _currentLux = 0;
  double _currentAccelX = 0;
  double _currentAccelY = 0;
  double _currentAccelZ = 0;
  bool _conditionsMatched = false;
  bool _durationWindowClosed = false;
  bool _isTriggeringBrightness = false;
  bool _awaitingNextSegment = false;
  int _segmentIndex = 1;
  int _segmentElapsedMs = 0;
  Timer? _segmentTransitionTimer;
  String _judgmentNote = '';
  bool _isCollectionMode = true;

  static const _postureLabels = ['屏幕朝下', '扣桌面', '口袋', '贴脸', '其他'];
  static const _segmentNgDisplayMs = 800;

  ConditionStatus _evaluateTestConditions({
    required TestSession? session,
    double? x,
    double? y,
    double? z,
    double? lux,
  }) {
    final activeSession = session ?? _session;
    return evaluateAllConditionsDetailed(
      xCondition: activeSession?.xCondition ?? _xCondController.text.trim(),
      yCondition: activeSession?.yCondition ?? _yCondController.text.trim(),
      zCondition: activeSession?.zCondition ?? _zCondController.text.trim(),
      lightCondition: activeSession?.lightCondition ?? _lightCondController.text.trim(),
      x: x ?? _currentAccelX,
      y: y ?? _currentAccelY,
      z: z ?? _currentAccelZ,
      lux: lux ?? _currentLux,
      accelerometerAvailable: _accelerometerSensor.isAvailable,
    );
  }

  String _conditionStatusLabel(bool? passed) {
    if (passed == null) return '';
    return passed ? '满足' : '未满足';
  }

  Color _conditionStatusColor(bool? passed) {
    if (passed == null) return Colors.transparent;
    return passed ? Colors.green : Colors.red;
  }

  Widget _buildConditionBadge(bool? passed, String conditionText, {bool invalid = false}) {
    if (passed == null || conditionText.isEmpty) return const SizedBox.shrink();
    final displayCondition = formatConditionForDisplay(conditionText);
    final statusText = invalid ? '格式无效' : _conditionStatusLabel(passed);
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Text(
        '条件$displayCondition: $statusText',
        style: TextStyle(
          fontSize: 12,
          color: invalid ? Colors.orange : _conditionStatusColor(passed),
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    for (final controller in [
      _xCondController,
      _yCondController,
      _zCondController,
      _lightCondController,
    ]) {
      controller.addListener(_onConditionInputChanged);
    }
    _lightSensor.start(onData: (lux) {
      if (mounted) {
        setState(() {
          _currentLux = lux;
          if (!_isRunning) {
            _conditionsMatched = _evaluateTestConditions(session: null, lux: lux).passed;
          } else {
            _conditionsMatched = _evaluateTestConditions(session: _session, lux: lux).passed;
          }
        });
      }
    });
    _accelerometerSensor.start(
      onData: (x, y, z) {
        if (mounted) {
          setState(() {
            _currentAccelX = x;
            _currentAccelY = y;
            _currentAccelZ = z;
            if (!_isRunning) {
              _conditionsMatched =
                  _evaluateTestConditions(session: null, x: x, y: y, z: z).passed;
            } else {
              _conditionsMatched =
                  _evaluateTestConditions(session: _session, x: x, y: y, z: z).passed;
            }
          });
        }
      },
      onError: () {
        if (mounted) setState(() {});
      },
    );
  }

  void _onConditionInputChanged() {
    if (!mounted || _isRunning) return;
    setState(() {
      _conditionsMatched = _evaluateTestConditions(session: null).passed;
    });
  }

  @override
  void dispose() {
    for (final controller in [
      _xCondController,
      _yCondController,
      _zCondController,
      _lightCondController,
    ]) {
      controller.removeListener(_onConditionInputChanged);
    }
    _monitorTimer?.cancel();
    _segmentTransitionTimer?.cancel();
    _restoreMonitorTimer?.cancel();
    _lightSensor.dispose();
    _accelerometerSensor.dispose();
    _xCondController.dispose();
    _yCondController.dispose();
    _zCondController.dispose();
    _lightCondController.dispose();
    _restoreXCondController.dispose();
    _restoreYCondController.dispose();
    _restoreZCondController.dispose();
    _restoreLightCondController.dispose();
    _durationController.dispose();
    super.dispose();
  }

  int _parseDurationMs() {
    final text = _durationController.text.trim();
    if (text.isEmpty) return 5000;
    final value = double.tryParse(text);
    if (value == null || value <= 0) return 5000;
    return (value * 1000).round();
  }

  String _buildConditionSummary() {
    final parts = <String>[];
    if (_xCondController.text.trim().isNotEmpty) {
      parts.add('X${_xCondController.text.trim()}');
    }
    if (_yCondController.text.trim().isNotEmpty) {
      parts.add('Y${_yCondController.text.trim()}');
    }
    if (_zCondController.text.trim().isNotEmpty) {
      parts.add('Z${_zCondController.text.trim()}');
    }
    if (_lightCondController.text.trim().isNotEmpty) {
      parts.add('光敏${_lightCondController.text.trim()}');
    }
    return parts.isEmpty ? '无判定条件' : parts.join(', ');
  }

  String _formatAccel(double value) => '${value.toStringAsFixed(2)} m/s²';

  String _formatLux(double lux) => '${lux.toStringAsFixed(1)} lux';

  double _gravityMagnitude(double x, double y, double z) {
    if (x == -1 && y == -1 && z == -1) return 0;
    return math.sqrt(x * x + y * y + z * z);
  }

  String _luxDisplayText(double lux) {
    if (lux < 0) return '传感器不可用';
    return _formatLux(lux);
  }

  Future<void> _startTest() async {
    if (_isRunning) return;

    _monitorTimer?.cancel();
    _segmentTransitionTimer?.cancel();
    final durationMs = _parseDurationMs();

    final session = TestSession(
      xCondition: _xCondController.text.trim(),
      yCondition: _yCondController.text.trim(),
      zCondition: _zCondController.text.trim(),
      lightCondition: _lightCondController.text.trim(),
      durationMs: durationMs,
      isCollectionMode: _isCollectionMode,
    );

    session.okStartTime = DateTime.now();

    setState(() {
      _session = session;
      _isRunning = true;
      _resultText = '';
      _durationWindowClosed = false;
      _isTriggeringBrightness = false;
      _awaitingNextSegment = false;
      _segmentIndex = 1;
      _segmentElapsedMs = 0;
      _judgmentNote = '';
      _brightnessReduced = false;
      _savedBrightness = null;
      _testCompleteBaseStatus = '';
      _stopRestoreMonitor();
      _statusText = _isCollectionMode
          ? '采集模式中... 持续记录传感器数据，观察到系统熄屏时请点「标记」'
          : '测试运行中... 判定条件: ${_buildConditionSummary()} | '
              '每段运行时长 ${(durationMs / 1000).toStringAsFixed(1)}s，未满足则自动进入下一段，满足即降亮度';
    });

    var totalElapsed = 0;
    _monitorTimer = Timer.periodic(const Duration(milliseconds: 100), (timer) {
      totalElapsed += 100;
      if (!_awaitingNextSegment) {
        _segmentElapsedMs += 100;
      }
      final now = DateTime.now();
      final lux = _lightSensor.currentLux;
      final accelX = _accelerometerSensor.currentX;
      final accelY = _accelerometerSensor.currentY;
      final accelZ = _accelerometerSensor.currentZ;
      final conditionStatus = _evaluateTestConditions(
        session: session,
        x: accelX,
        y: accelY,
        z: accelZ,
        lux: lux,
      );
      _conditionsMatched = conditionStatus.passed;

      session.records.add(
        MonitorRecord(
          beijingTime: toBeijingTime(now),
          x: accelX,
          y: accelY,
          z: accelZ,
          lux: lux,
          message: '监控 X=${_formatAccel(accelX)} Y=${_formatAccel(accelY)} Z=${_formatAccel(accelZ)} '
              '光敏=${_formatLux(lux)}',
        ),
      );

      if (!session.isCollectionMode) {
        if (!_awaitingNextSegment &&
            _segmentElapsedMs <= durationMs &&
            !_brightnessReduced &&
            !_isTriggeringBrightness &&
            conditionStatus.hasConfiguredConditions &&
            conditionStatus.passed) {
          _triggerBrightnessReduction(session);
        }

        if (!_awaitingNextSegment &&
            _segmentElapsedMs >= durationMs &&
            !_durationWindowClosed &&
            !_isTriggeringBrightness &&
            !_brightnessReduced) {
          _onSegmentTimeout(session, conditionStatus);
        }
      }

      if (mounted) {
        setState(() {
          _statusText = _buildRunningStatusText(
            elapsedMs: totalElapsed,
            durationMs: durationMs,
            recordCount: session.records.length,
            lux: lux,
            conditionStatus: conditionStatus,
          );
        });
      }
    });
  }

  String _buildRunningStatusText({
    required int elapsedMs,
    required int durationMs,
    required int recordCount,
    required double lux,
    required ConditionStatus conditionStatus,
  }) {
    final elapsedSec = (elapsedMs / 1000).toStringAsFixed(1);
    final judgeText = conditionStatus.hasConfiguredConditions
        ? ' | 当前瞬时: ${conditionStatus.passed ? "满足" : "未满足"}'
        : '';

    if (_session?.isCollectionMode == true) {
      final markerCount = _session!.markers.length;
      return '采集模式 ${elapsedSec}s ($recordCount 条) | 已标记 $markerCount 次 | '
          '光敏=${_formatLux(lux)} | 重力模长=${_gravityMagnitude(_currentAccelX, _currentAccelY, _currentAccelZ).toStringAsFixed(2)} m/s²';
    }

    if (_awaitingNextSegment) {
      return '测试运行中 ${elapsedSec}s | 第$_segmentIndex段 NG，即将开始下一段... '
          '($recordCount 条) 光敏=${_formatLux(lux)}$judgeText | 请手动点击结束测试';
    }

    if (!_brightnessReduced) {
      final remainSec =
          ((_segmentElapsedMs < durationMs ? durationMs - _segmentElapsedMs : 0) / 1000)
              .toStringAsFixed(1);
      return '测试运行中 ${elapsedSec}s | 第$_segmentIndex段 判定窗口剩余 ${remainSec}s '
          '($recordCount 条) 光敏=${_formatLux(lux)}$judgeText | 请手动点击结束测试';
    }

    return '测试运行中 ${elapsedSec}s | 已触发降亮度(${_resultText.toUpperCase()})$_judgmentNote '
        '($recordCount 条) 光敏=${_formatLux(lux)}$judgeText | 请手动点击结束测试';
  }

  Future<void> _triggerBrightnessReduction(TestSession session) async {
    if (_brightnessReduced || _isTriggeringBrightness) return;

    _isTriggeringBrightness = true;
    session.result = 'ok';

    try {
      final result = await _brightnessService.reduceByHalf();
      _savedBrightness = result['previous'];
      final previous = (result['previous']! * 100).toStringAsFixed(0);
      final current = (result['current']! * 100).toStringAsFixed(0);
      _judgmentNote = ' | 运行时长内条件满足，屏幕亮度已降低50%（$previous% → $current%）';
      _brightnessReduced = true;
      if (_useAutoRestoreConditions) {
        _startRestoreMonitor();
        _judgmentNote += ' | 等待恢复条件满足，或点击屏幕恢复';
      } else {
        _judgmentNote += ' | 点击屏幕可恢复亮度';
      }
    } catch (_) {
      _judgmentNote = ' | 条件满足，但屏幕亮度调整失败';
      session.result = 'ng';
    } finally {
      _isTriggeringBrightness = false;
    }

    if (mounted) setState(() => _resultText = session.result);
  }

  void _onSegmentTimeout(TestSession session, ConditionStatus conditionStatus) {
    if (_brightnessReduced || _awaitingNextSegment) return;

    _durationWindowClosed = true;
    _awaitingNextSegment = true;

    if (mounted) {
      setState(() {
        _resultText = 'ng';
        _judgmentNote = !conditionStatus.hasConfiguredConditions
            ? ' | 第$_segmentIndex段: 未设置判定条件'
            : ' | 第$_segmentIndex段运行时长内未满足条件';
      });
    }

    _segmentTransitionTimer?.cancel();
    _segmentTransitionTimer = Timer(const Duration(milliseconds: _segmentNgDisplayMs), () {
      if (!mounted || !_isRunning || _brightnessReduced) return;

      setState(() {
        _segmentIndex++;
        _segmentElapsedMs = 0;
        _durationWindowClosed = false;
        _awaitingNextSegment = false;
        _resultText = '';
        _judgmentNote = '';
      });
    });
  }

  void _stopTest() {
    if (!_isRunning || _session == null) return;

    _monitorTimer?.cancel();
    _segmentTransitionTimer?.cancel();
    final session = _session!;
    session.okEndTime = DateTime.now();

    if (!_brightnessReduced) {
      if (session.isCollectionMode) {
        session.result = 'collect';
      } else {
        session.result = 'ng';
        if (_judgmentNote.isEmpty) {
          final hadCompletedSegment =
              _segmentIndex > 1 || _awaitingNextSegment || _durationWindowClosed;
          _judgmentNote = hadCompletedSegment
              ? ' | 全部运行段内未满足条件，未降低屏幕亮度'
              : ' | 测试提前结束，未触发降亮度';
        }
      }
    }

    _awaitingNextSegment = false;

    final resultLabel = session.result.toUpperCase();
    final baseStatus =
        '测试结束($resultLabel) | 开始: ${formatBeijingTime(session.okStartTime!)} | '
        '结束: ${formatBeijingTime(session.okEndTime!)} | '
        '共 ${session.records.length} 条监控记录$_judgmentNote';

    setState(() {
      _isRunning = false;
      _resultText = session.result;
      _testCompleteBaseStatus = baseStatus;
      _statusText = baseStatus;
    });
  }

  void _startRestoreMonitor() {
    _restoreMonitorTimer?.cancel();
    _restoreMonitorTimer = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (!_brightnessReduced || !_useAutoRestoreConditions) return;

      final matched = evaluateAllConditions(
        xCondition: _restoreXCondController.text.trim(),
        yCondition: _restoreYCondController.text.trim(),
        zCondition: _restoreZCondController.text.trim(),
        lightCondition: _restoreLightCondController.text.trim(),
        x: _accelerometerSensor.currentX,
        y: _accelerometerSensor.currentY,
        z: _accelerometerSensor.currentZ,
        lux: _lightSensor.currentLux,
        accelerometerAvailable: _accelerometerSensor.isAvailable,
      );

      if (matched) {
        _restoreBrightness(auto: true);
      }
    });
  }

  void _stopRestoreMonitor() {
    _restoreMonitorTimer?.cancel();
    _restoreMonitorTimer = null;
  }

  Future<void> _restoreBrightness({bool auto = false}) async {
    if (!_brightnessReduced || _isRestoringBrightness) return;

    final saved = _savedBrightness;
    if (saved == null) {
      _showSnackBar('没有可恢复的亮度记录');
      return;
    }

    setState(() => _isRestoringBrightness = true);
    try {
      final restored = await _brightnessService.restore(saved);
      _stopRestoreMonitor();
      if (!mounted) return;
      setState(() {
        _brightnessReduced = false;
        _savedBrightness = null;
        _isRestoringBrightness = false;
        final restoreNote =
            '屏幕亮度已恢复至 ${(restored * 100).toStringAsFixed(0)}%${auto ? '（条件已满足）' : ''}';
        if (_isRunning) {
          _judgmentNote = ' | $restoreNote';
        } else if (_testCompleteBaseStatus.isNotEmpty) {
          _statusText = '$_testCompleteBaseStatus | $restoreNote';
        } else {
          _statusText = restoreNote;
        }
      });
      _showSnackBar(auto ? '恢复条件已满足，屏幕亮度已恢复' : '屏幕亮度已恢复');
    } catch (_) {
      if (mounted) {
        setState(() => _isRestoringBrightness = false);
        _showSnackBar('屏幕亮度恢复失败');
      }
    }
  }

  Future<void> _exportExcel() async {
    final session = _session;
    if (session == null || session.records.isEmpty || session.okEndTime == null) {
      _showSnackBar('请先点击结束测试后再导出并转发');
      return;
    }

    setState(() => _isExporting = true);
    try {
      await _excelService.exportAndShareToQQ(
        records: session.records,
        markers: session.markers,
        okStartTime: session.okStartTime,
        okEndTime: session.okEndTime,
        result: session.result,
        isCollectionMode: session.isCollectionMode,
      );
      _showSnackBar('已打开QQ，请选择好友或群聊发送');
    } catch (e) {
      _showSnackBar('导出或转发失败: $e');
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  Future<String?> _pickPostureLabel() {
    return showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                '选择当前姿态',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            ..._postureLabels.map(
              (label) => ListTile(
                title: Text(label),
                onTap: () => Navigator.pop(context, label),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _markScreenOff() async {
    if (!_isRunning || _session == null) return;

    final label = await _pickPostureLabel();
    if (label == null || !mounted) return;

    final now = DateTime.now();
    final session = _session!;
    final x = _currentAccelX;
    final y = _currentAccelY;
    final z = _currentAccelZ;
    final lux = _currentLux;
    final gravity = _gravityMagnitude(x, y, z);

    session.markers.add(
      ScreenOffMarker(
        beijingTime: toBeijingTime(now),
        x: x,
        y: y,
        z: z,
        lux: lux,
        postureLabel: label,
      ),
    );
    session.records.add(
      MonitorRecord(
        beijingTime: toBeijingTime(now),
        x: x,
        y: y,
        z: z,
        lux: lux,
        message: '【系统熄屏标记】姿态: $label | X=${_formatAccel(x)} Y=${_formatAccel(y)} '
            'Z=${_formatAccel(z)} 光敏=${_formatLux(lux)} 重力模长=${gravity.toStringAsFixed(2)} m/s²',
      ),
    );

    setState(() {});
    _showSnackBar('已标记「$label」（共 ${session.markers.length} 条）');
  }

  void _showSnackBar(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: _brightnessReduced && !_isRestoringBrightness ? () => _restoreBrightness() : null,
      behavior: HitTestBehavior.translucent,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('光敏测试'),
          backgroundColor: Theme.of(context).colorScheme.inversePrimary,
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildSectionTitle('三轴含（g）的加速度'),
              _buildAccelerometerCard(),
              const SizedBox(height: 16),
              _buildSectionTitle('光敏传感器（实时）'),
              _buildLightSensorCard(),
              const SizedBox(height: 16),
              _buildModeSection(),
              const SizedBox(height: 16),
              if (!_isCollectionMode) ...[
                _buildSectionTitle('判定条件（不填则不判断该项）'),
                _buildConditionHint(),
                _buildConditionRow(),
                const SizedBox(height: 16),
                _buildSectionTitle('运行时长（秒）'),
                _buildTextField(
                  _durationController,
                  '到达此时长前，任一时刻瞬时值满足全部条件即降亮度，测试需手动结束',
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*')),
                  ],
                ),
                const SizedBox(height: 16),
                _buildRestoreBrightnessSection(),
                const SizedBox(height: 24),
              ],
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _isRunning ? null : _startTest,
                      icon: const Icon(Icons.play_arrow),
                      label: const Text('开始测试'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _isRunning ? _stopTest : null,
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.red.shade700,
                        foregroundColor: Colors.white,
                      ),
                      icon: const Icon(Icons.stop),
                      label: const Text('结束测试'),
                    ),
                  ),
                ],
              ),
              if (_isRunning) ...[
                const SizedBox(height: 12),
                FilledButton.tonalIcon(
                  onPressed: _markScreenOff,
                  icon: const Icon(Icons.bookmark_add_outlined),
                  label: Text('标记：系统已熄屏 (${_session?.markers.length ?? 0})'),
                ),
              ],
              const SizedBox(height: 12),
              _buildStatusCard(),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: (_isExporting ||
                        _session == null ||
                        _session!.records.isEmpty ||
                        _session!.okEndTime == null)
                    ? null
                    : _exportExcel,
                icon: _isExporting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.table_chart_outlined),
                label: const Text('导出excel并转发到QQ'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAccelerometerCard() {
    final conditionStatus = _evaluateTestConditions(
      session: _isRunning ? _session : null,
      x: _currentAccelX,
      y: _currentAccelY,
      z: _currentAccelZ,
      lux: _currentLux,
    );
    final hasAxisCondition = conditionStatus.xPassed != null ||
        conditionStatus.yPassed != null ||
        conditionStatus.zPassed != null;
    final axisPassed = (conditionStatus.xPassed ?? true) &&
        (conditionStatus.yPassed ?? true) &&
        (conditionStatus.zPassed ?? true);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: BoxDecoration(
        border: Border.all(color: Colors.grey.shade400),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Row(
        children: [
          Expanded(
            child: _accelerometerSensor.isAvailable
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'X: ${_formatAccel(_currentAccelX)}',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      _buildConditionBadge(
                        conditionStatus.xPassed,
                        _xCondController.text.trim(),
                        invalid: conditionStatus.xInvalid,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Y: ${_formatAccel(_currentAccelY)}',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      _buildConditionBadge(
                        conditionStatus.yPassed,
                        _yCondController.text.trim(),
                        invalid: conditionStatus.yInvalid,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Z: ${_formatAccel(_currentAccelZ)}',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      _buildConditionBadge(
                        conditionStatus.zPassed,
                        _zCondController.text.trim(),
                        invalid: conditionStatus.zInvalid,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '重力模长: ${_gravityMagnitude(_currentAccelX, _currentAccelY, _currentAccelZ).toStringAsFixed(2)} m/s²',
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: Colors.grey.shade700,
                            ),
                      ),
                      if (hasAxisCondition) ...[
                        const SizedBox(height: 6),
                        Text(
                          '三轴综合: ${axisPassed ? "满足" : "未满足"}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: axisPassed ? Colors.green : Colors.red,
                          ),
                        ),
                      ],
                    ],
                  )
                : Text(
                    '传感器不可用',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
          ),
          if (_isRunning)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.red,
                borderRadius: BorderRadius.circular(4),
              ),
              child: const Text(
                '采集中',
                style: TextStyle(color: Colors.white, fontSize: 12),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildLightSensorCard() {
    final conditionStatus = _evaluateTestConditions(
      session: _isRunning ? _session : null,
      lux: _currentLux,
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: BoxDecoration(
        border: Border.all(color: Colors.grey.shade400),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _luxDisplayText(_currentLux),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                _buildConditionBadge(
                  conditionStatus.lightPassed,
                  _lightCondController.text.trim(),
                  invalid: conditionStatus.lightInvalid,
                ),
              ],
            ),
          ),
          if (_isRunning)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.red,
                borderRadius: BorderRadius.circular(4),
              ),
              child: const Text(
                '采集中',
                style: TextStyle(color: Colors.white, fontSize: 12),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildModeSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildSectionTitle('测试模式'),
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(
              value: true,
              label: Text('采集模式'),
              icon: Icon(Icons.sensors),
            ),
            ButtonSegment(
              value: false,
              label: Text('验证模式'),
              icon: Icon(Icons.rule),
            ),
          ],
          selected: {_isCollectionMode},
          onSelectionChanged: _isRunning
              ? null
              : (selected) => setState(() => _isCollectionMode = selected.first),
        ),
        const SizedBox(height: 4),
        Text(
          _isCollectionMode
              ? '仅记录三轴与光敏数据；观察到系统熄屏时手动标记，不触发降亮度'
              : '设置判定条件，满足时降低屏幕亮度以验证阈值',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Colors.grey[600]),
        ),
      ],
    );
  }

  Widget _buildRestoreBrightnessSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildSectionTitle('恢复屏幕亮度'),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: const Text('按条件自动恢复亮度'),
          subtitle: const Text('勾选后满足下方恢复条件时也会自动恢复；降亮度后也可点击屏幕恢复'),
          value: _useAutoRestoreConditions,
          onChanged: _brightnessReduced
              ? null
              : (value) {
                  setState(() => _useAutoRestoreConditions = value ?? false);
                },
        ),
        if (_useAutoRestoreConditions) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              '恢复条件（不填则不判断该项）',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Colors.grey[600]),
            ),
          ),
          Row(
            children: [
              Expanded(child: _buildLabeledField('X', _restoreXCondController, hint: '>9 / 正值>8')),
              const SizedBox(width: 8),
              Expanded(child: _buildLabeledField('Y', _restoreYCondController, hint: '<-0.5 / 负值<-8')),
              const SizedBox(width: 8),
              Expanded(child: _buildLabeledField('Z', _restoreZCondController, hint: '绝对值<0.5')),
            ],
          ),
          const SizedBox(height: 8),
          _buildLabeledField('光敏', _restoreLightCondController, hint: '>50 表示高于50lux时恢复'),
        ],
      ],
    );
  }

  Widget _buildSectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        title,
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.bold,
            ),
      ),
    );
  }

  Widget _buildConditionRow() {
    return Column(
      children: [
        Row(
          children: [
            Expanded(child: _buildLabeledField('X', _xCondController, hint: '>9 / 正值>8 / 负值<-8')),
            const SizedBox(width: 8),
            Expanded(child: _buildLabeledField('Y', _yCondController, hint: '<-0.5 / +>9 / abs<10')),
            const SizedBox(width: 8),
            Expanded(child: _buildLabeledField('Z', _zCondController, hint: '绝对值<0.5 / |<10')),
          ],
        ),
        const SizedBox(height: 8),
        _buildLabeledField('光敏', _lightCondController, hint: '<10 表示低于10lux时适合熄屏'),
      ],
    );
  }

  Widget _buildConditionHint() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        '示例: X/Y/Z 支持三种写法——原始值（>9、<-0.5）、正值（正值>8 或 +>8）、'
        '负值（负值<-8）、绝对值（绝对值<0.5、abs<10、|<10）。'
        '光敏示例: <10 表示低于10lux。支持 >、>=、<、<=、=。'
        '每段运行时长内，任一时刻三轴与光敏瞬时值全部满足已填条件，即降低屏幕亮度；'
        '某段未满足则短暂显示 NG 并自动开始下一段，直到降亮度为止。',
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Colors.grey[600],
            ),
      ),
    );
  }

  Widget _buildLabeledField(String label, TextEditingController controller, {String? hint}) {
    return TextField(
      controller: controller,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        border: const OutlineInputBorder(),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      ),
    );
  }

  Widget _buildTextField(
    TextEditingController controller,
    String hint, {
    TextInputType? keyboardType,
    List<TextInputFormatter>? inputFormatters,
  }) {
    return TextField(
      controller: controller,
      keyboardType: keyboardType,
      inputFormatters: inputFormatters,
      decoration: InputDecoration(
        hintText: hint,
        border: const OutlineInputBorder(),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      ),
    );
  }

  Widget _buildStatusCard() {
    final isOk = _resultText == 'ok';
    final isNg = _resultText == 'ng';
    final isCollect = _resultText == 'collect';
    return Card(
      color: isOk
          ? Colors.green.shade50
          : isNg
              ? Colors.red.shade50
              : isCollect
                  ? Colors.blue.shade50
                  : Colors.grey.shade100,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  '判定结果: ',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                if (_resultText.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    decoration: BoxDecoration(
                      color: isOk
                          ? Colors.green
                          : isNg
                              ? Colors.red
                              : isCollect
                                  ? Colors.blue
                                  : Colors.grey,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      isCollect ? '采集完成' : _resultText.toUpperCase(),
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                  )
                else if (!_isRunning && _evaluateTestConditions(session: null).hasConfiguredConditions)
                  Text(
                    '当前瞬时: ${_conditionsMatched ? "满足" : "未满足"}',
                    style: TextStyle(
                      color: _conditionsMatched ? Colors.green : Colors.red,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(_statusText),
            if (_brightnessReduced) ...[
              const SizedBox(height: 8),
              Text(
                _isRestoringBrightness ? '正在恢复亮度...' : '点击屏幕空白处恢复亮度',
                style: TextStyle(
                  color: Colors.amber.shade900,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            if (_session?.okStartTime != null) ...[
              const SizedBox(height: 4),
              Text('OK开始时间(北京时间): ${formatBeijingTime(_session!.okStartTime!)}'),
            ],
            if (_session?.okEndTime != null) ...[
              Text('OK结束时间(北京时间): ${formatBeijingTime(_session!.okEndTime!)}'),
            ],
            if (_session != null && _session!.markers.isNotEmpty) ...[
              const Divider(),
              Text(
                '熄屏标记 (${_session!.markers.length})',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 4),
              for (final marker in _session!.markers)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    '${formatBeijingTime(marker.beijingTime)} | ${marker.postureLabel} | '
                    'X=${marker.x.toStringAsFixed(2)} Y=${marker.y.toStringAsFixed(2)} '
                    'Z=${marker.z.toStringAsFixed(2)} | ${_formatLux(marker.lux)}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
            ],
            if (_session != null && _session!.records.isNotEmpty) ...[
              const SizedBox(height: 8),
              _buildLuxSummary(),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildLuxSummary() {
    final records = _session!.records;
    final luxValues = records.map((r) => r.lux).where((v) => v >= 0).toList();
    final xValues = records.map((r) => r.x).where((v) => v != -1).toList();
    final yValues = records.map((r) => r.y).where((v) => v != -1).toList();
    final zValues = records.map((r) => r.z).where((v) => v != -1).toList();

    if (luxValues.isEmpty && xValues.isEmpty && yValues.isEmpty && zValues.isEmpty) {
      return const SizedBox.shrink();
    }

    final children = <Widget>[const Divider()];

    void addAxisStats(String title, List<double> values) {
      if (values.isEmpty) return;
      values.sort();
      final min = values.first;
      final max = values.last;
      final avg = values.reduce((a, b) => a + b) / values.length;
      children.addAll([
        const SizedBox(height: 8),
        Text(
          title,
          style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 4),
        Text('最小值: ${_formatAccel(min)}'),
        Text('最大值: ${_formatAccel(max)}'),
        Text('平均值: ${_formatAccel(avg)}'),
      ]);
    }

    if (luxValues.isNotEmpty) {
      luxValues.sort();
      final min = luxValues.first;
      final max = luxValues.last;
      final avg = luxValues.reduce((a, b) => a + b) / luxValues.length;
      children.addAll([
        Text(
          '光敏数据统计',
          style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 4),
        Text('最小值: ${_formatLux(min)}'),
        Text('最大值: ${_formatLux(max)}'),
        Text('平均值: ${_formatLux(avg)}'),
      ]);
    }

    addAxisStats('X轴加速度统计', xValues);
    addAxisStats('Y轴加速度统计', yValues);
    addAxisStats('Z轴加速度统计', zValues);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    );
  }
}

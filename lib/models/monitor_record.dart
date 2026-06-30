class MonitorRecord {
  const MonitorRecord({
    required this.beijingTime,
    required this.x,
    required this.y,
    required this.z,
    required this.lux,
    required this.message,
  });

  final DateTime beijingTime;
  final double x;
  final double y;
  final double z;
  final double lux;
  final String message;
}

/// 用户观察到系统实际熄屏时手动标记的快照。
class ScreenOffMarker {
  const ScreenOffMarker({
    required this.beijingTime,
    required this.x,
    required this.y,
    required this.z,
    required this.lux,
    required this.postureLabel,
  });

  final DateTime beijingTime;
  final double x;
  final double y;
  final double z;
  final double lux;
  final String postureLabel;
}

class TestSession {
  TestSession({
    required this.xCondition,
    required this.yCondition,
    required this.zCondition,
    required this.lightCondition,
    required this.durationMs,
    this.isCollectionMode = false,
  });

  final String xCondition;
  final String yCondition;
  final String zCondition;
  final String lightCondition;
  final int durationMs;
  final bool isCollectionMode;

  DateTime? okStartTime;
  DateTime? okEndTime;
  final List<MonitorRecord> records = [];
  final List<ScreenOffMarker> markers = [];
  String result = 'ok';
}

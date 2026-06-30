import 'dart:async';

import 'package:flutter/services.dart';

class AccelerometerSensorService {
  static const _channel = EventChannel('com.photosensitive/accelerometer_sensor');

  Stream<Map<String, double>>? _stream;
  double _currentX = 0;
  double _currentY = 0;
  double _currentZ = 0;
  bool _isAvailable = true;
  StreamSubscription<Map<String, double>>? _subscription;

  double get currentX => _currentX;
  double get currentY => _currentY;
  double get currentZ => _currentZ;
  bool get isAvailable => _isAvailable;

  Stream<Map<String, double>> get accelerometerStream {
    _stream ??= _channel.receiveBroadcastStream().map((event) {
      final map = Map<String, dynamic>.from(event as Map);
      return {
        'x': (map['x'] as num).toDouble(),
        'y': (map['y'] as num).toDouble(),
        'z': (map['z'] as num).toDouble(),
      };
    });
    return _stream!;
  }

  void start({
    void Function(double x, double y, double z)? onData,
    void Function()? onError,
  }) {
    _subscription?.cancel();
    _subscription = accelerometerStream.listen(
      (data) {
        _isAvailable = true;
        _currentX = data['x']!;
        _currentY = data['y']!;
        _currentZ = data['z']!;
        onData?.call(_currentX, _currentY, _currentZ);
      },
      onError: (error) {
        _isAvailable = false;
        _currentX = -1;
        _currentY = -1;
        _currentZ = -1;
        onError?.call();
      },
    );
  }

  void stop() {
    _subscription?.cancel();
    _subscription = null;
  }

  void dispose() {
    stop();
  }
}

import 'dart:async';

import 'package:flutter/services.dart';

class LightSensorService {
  static const _channel = EventChannel('com.photosensitive/light_sensor');

  Stream<double>? _stream;
  double _currentLux = 0;
  StreamSubscription<double>? _subscription;

  double get currentLux => _currentLux;

  Stream<double> get luxStream {
    _stream ??= _channel.receiveBroadcastStream().map((event) => (event as num).toDouble());
    return _stream!;
  }

  void start({void Function(double lux)? onData}) {
    _subscription?.cancel();
    _subscription = luxStream.listen(
      (lux) {
        _currentLux = lux;
        onData?.call(lux);
      },
      onError: (error) {
        _currentLux = -1;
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

import 'package:flutter/services.dart';

class BrightnessService {
  static const _channel = MethodChannel('com.photosensitive/brightness');

  /// 将当前屏幕亮度降低 50%，返回调整前后的亮度（0.0~1.0）。
  Future<Map<String, double>> reduceByHalf() async {
    final result = await _channel.invokeMethod<Map>('reduceByHalf');
    if (result == null) {
      throw PlatformException(code: 'BRIGHTNESS_ERROR', message: '亮度调整失败');
    }
    return {
      'previous': (result['previous'] as num).toDouble(),
      'current': (result['current'] as num).toDouble(),
    };
  }

  /// 恢复到指定亮度（0.0~1.0）。
  Future<double> restore(double brightness) async {
    final result = await _channel.invokeMethod<Map>('restore', {'brightness': brightness});
    if (result == null) {
      throw PlatformException(code: 'BRIGHTNESS_ERROR', message: '亮度恢复失败');
    }
    return (result['current'] as num).toDouble();
  }
}

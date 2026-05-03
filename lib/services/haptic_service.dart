import 'package:flutter/services.dart';
import 'package:vibration/vibration.dart';

class HapticService {
  static final HapticService _instance = HapticService._internal();
  factory HapticService() => _instance;

  static const _channel = MethodChannel('com.si8/llama'); // Reusing existing channel

  bool? _hasVibrator;

  HapticService._internal() {
    _checkVibrator();
  }

  Future<void> _checkVibrator() async {
    _hasVibrator = await Vibration.hasVibrator();
  }

  Future<void> _rumbleGamepad(int duration, int amplitude) async {
    try {
      await _channel.invokeMethod('rumbleGamepad', {
        'duration': duration,
        'amplitude': amplitude,
      });
    } catch (e) {
      // Ignored if platform doesn't support or gamepad not connected
    }
  }

  Future<void> shortVibrate() async {
    _rumbleGamepad(100, 150);
    // Single short vibration - indicates "thinking" (Handoff Step 2)
    if (_hasVibrator == true) {
      await Vibration.vibrate(duration: 100);
    } else {
      await HapticFeedback.mediumImpact();
    }
  }

  Future<void> doubleVibrate() async {
    _rumbleGamepad(300, 255); // A longer/stronger rumble
    // Double vibration - indicates completion (Handoff Step 5)
    if (_hasVibrator == true) {
      await Vibration.vibrate(pattern: [0, 100, 100, 100]);
    } else {
      await HapticFeedback.heavyImpact();
      await Future.delayed(const Duration(milliseconds: 150));
      await HapticFeedback.heavyImpact();
    }
  }

  Future<void> successVibrate() async {
    _rumbleGamepad(50, 100);
    // For successful detection
    if (_hasVibrator == true) {
      await Vibration.vibrate(duration: 50);
    } else {
      await HapticFeedback.lightImpact();
    }
  }
}
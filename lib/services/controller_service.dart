import 'dart:async';
import 'package:gamepads/gamepads.dart';
import 'package:flutter/foundation.dart';

enum AppState { navigation, inspection, inspectionForce, view, readCurrent, toggleYolo, switchCamera }

class ControllerService {
  static final ControllerService _instance = ControllerService._internal();
  factory ControllerService() => _instance;

  StreamSubscription<GamepadEvent>? _subscription;
  AppState currentState = AppState.navigation;

  final StreamController<AppState> _stateController = StreamController<AppState>.broadcast();
  Stream<AppState> get stateStream => _stateController.stream;

  ControllerService._internal();

  Future<void> init() async {
    _subscription = Gamepads.events.listen((event) {
      _handleEvent(event);
    });
  }

  Timer? _aButtonTimer;
  bool _aButtonHandled = false;
  bool _ltPressed = false;

  void _handleEvent(GamepadEvent event) {
    debugPrint("GamepadEvent: type=${event.type}, key=${event.key}, value=${event.value}");
    if (event.type == KeyType.button) {
      if (event.key == 'button-0' || event.key == 'KEYCODE_BUTTON_A' || event.key == 'a') {
        if (event.value == 1.0) {
          _aButtonHandled = false;
          _aButtonTimer?.cancel();
          _aButtonTimer = Timer(const Duration(milliseconds: 500), () {
            _aButtonHandled = true;
            _stateController.add(AppState.inspectionForce);
          });
        } else if (event.value == 0.0) {
          _aButtonTimer?.cancel();
          if (!_aButtonHandled) {
            _stateController.add(AppState.inspection);
          }
        }
      } else if (event.value == 1.0) {
        if (event.key == 'button-3' || event.key == 'KEYCODE_BUTTON_Y' || event.key == 'y') {
          _stateController.add(AppState.view);
        } else if (event.key == 'button-2' || event.key == 'KEYCODE_BUTTON_X' || event.key == 'x') {
          _transitionTo(AppState.readCurrent);
        } else if (event.key == 'button-1' || event.key == 'KEYCODE_BUTTON_B' || event.key == 'b') {
          _stateController.add(AppState.toggleYolo);
        } else if (event.key == 'button-6' || event.key == 'KEYCODE_BUTTON_L2' || event.key == 'l2') {
          _stateController.add(AppState.switchCamera);
        }
      }
    } else if (event.type == KeyType.analog) {
      if (event.key == 'axis-0' || event.key == 'axis-1' || event.key == 'AXIS_X' || event.key == 'AXIS_Y') {
        if (event.value > 0.5 || event.value < -0.5) {
          _transitionTo(AppState.navigation);
        }
      } else if (event.key == 'axis-17' || event.key == 'axis-23' || event.key == 'AXIS_LTRIGGER' || event.key == 'AXIS_BRAKE' || event.key == 'axis-4') {
        if (event.value > 0.5 && !_ltPressed) {
          _ltPressed = true;
          _stateController.add(AppState.switchCamera);
        } else if (event.value < 0.2) {
          _ltPressed = false;
        }
      }
    }
  }

  void _transitionTo(AppState newState) {
    currentState = newState;
    _stateController.add(currentState);
    debugPrint("State changed to: $currentState");
  }

  void dispose() {
    _subscription?.cancel();
    _stateController.close();
  }
}
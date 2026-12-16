import 'dart:async';

import 'package:flutter/services.dart';

import '../../domain/models.dart';

class LauncherIconBridge {
  const LauncherIconBridge._();

  static const MethodChannel _iconChannel = MethodChannel(
    'app.aperturegrafik.mobile/launcher_icon',
  );
  static const MethodChannel _quickActionsChannel = MethodChannel(
    'app.aperturegrafik.mobile/quick_actions',
  );

  static final StreamController<String> _quickActionsController =
      StreamController<String>.broadcast(onListen: _ensureQuickActionHandler);
  static bool _quickActionHandlerRegistered = false;

  static String keyForStyle(LauncherIconStyle style) => switch (style) {
    LauncherIconStyle.swiss => 'swiss',
    LauncherIconStyle.swissPaper => 'swiss_paper',
    LauncherIconStyle.liquidGlass => 'liquid_glass',
    LauncherIconStyle.braun => 'braun',
    LauncherIconStyle.neobrutal => 'neobrutal',
    LauncherIconStyle.clay => 'clay',
  };

  static LauncherIconStyle? styleFromKey(String? key) => switch (key) {
    'swiss' => LauncherIconStyle.swiss,
    'swiss_paper' => LauncherIconStyle.swissPaper,
    'liquid_glass' => LauncherIconStyle.liquidGlass,
    'braun' => LauncherIconStyle.braun,
    'neobrutal' => LauncherIconStyle.neobrutal,
    'clay' => LauncherIconStyle.clay,
    _ => null,
  };

  static Future<LauncherIconStyle?> getActiveIcon() async {
    try {
      final raw = await _iconChannel.invokeMethod<String>('getIcon');
      return styleFromKey(raw);
    } catch (_) {
      return null;
    }
  }

  static Future<bool> setActiveIcon(LauncherIconStyle style) async {
    try {
      final result = await _iconChannel.invokeMethod<bool>('setIcon', {
        'iconKey': keyForStyle(style),
      });
      return result ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<String?> getInitialQuickAction() async {
    try {
      final action = await _quickActionsChannel.invokeMethod<String>(
        'getInitialQuickAction',
      );
      if (action == null || action.trim().isEmpty) return null;
      return action.trim();
    } catch (_) {
      return null;
    }
  }

  static Stream<String> get onQuickAction {
    _ensureQuickActionHandler();
    return _quickActionsController.stream;
  }

  static void _ensureQuickActionHandler() {
    if (_quickActionHandlerRegistered) return;
    _quickActionHandlerRegistered = true;
    try {
      _quickActionsChannel.setMethodCallHandler((call) async {
        if (call.method == 'onQuickAction') {
          final action = call.arguments;
          if (action is String && action.trim().isNotEmpty) {
            _quickActionsController.add(action.trim());
          }
        }
      });
    } catch (_) {
      // Safe no-op on tests / unsupported platforms
    }
  }
}

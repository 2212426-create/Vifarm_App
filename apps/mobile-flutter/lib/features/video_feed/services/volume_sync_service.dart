import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../providers/video_provider.dart';

/// Service đồng bộ trạng thái loa/âm lượng của thiết bị với UI ViFarm
class VolumeSyncService with WidgetsBindingObserver {
  static const MethodChannel _channel = MethodChannel('vifarm/volume_channel');
  static const EventChannel _eventChannel = EventChannel(
    'vifarm/volume_events',
  );

  final Ref _ref;
  StreamSubscription? _subscription;
  bool _initialized = false;
  bool _disposed = false;

  VolumeSyncService(this._ref);

  static const String _prefMutedKey = 'vifarm_video_muted';

  void init() {
    if (_initialized || _disposed) return;
    _initialized = true;

    WidgetsBinding.instance.addObserver(this);

    _loadPersistentMuteState();

    if (kIsWeb) return;

    // 1. Kiểm tra âm lượng hiện tại khi khởi động
    checkVolume();

    // 2. Lắng nghe sự kiện thay đổi âm lượng phần cứng từ máy
    try {
      _subscription = _eventChannel.receiveBroadcastStream().listen(
        (dynamic event) {
          if (_disposed) return;
          if (event is Map) {
            final isMuted = event['isMuted'] as bool? ?? false;
            final volume = (event['volume'] as num?)?.toInt() ?? 0;
            final muted = isMuted || volume == 0;
            _ref.read(videoMuteProvider.notifier).state = muted;
          }
        },
        onError: (err) {
          debugPrint('[VolumeSyncService] EventChannel error: $err');
        },
      );
    } catch (e) {
      debugPrint('[VolumeSyncService] Could not listen to volume events: $e');
    }
  }

  Future<void> _loadPersistentMuteState() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_disposed) return;
      if (prefs.containsKey(_prefMutedKey)) {
        final savedMute = prefs.getBool(_prefMutedKey) ?? false;
        // A stored unmute preference is not a browser user gesture. The user
        // can restore sound through the existing sound button after loading.
        if (!kIsWeb || savedMute) {
          _ref.read(videoMuteProvider.notifier).state = savedMute;
        }
      }
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        checkVolume();
      });
    }
  }

  Future<void> checkVolume() async {
    if (kIsWeb || _disposed) return;
    try {
      final res = await _channel.invokeMethod<Map>('getVolume');
      if (_disposed) return;
      if (res != null) {
        final isMuted = res['isMuted'] as bool? ?? false;
        final volume = (res['volume'] as num?)?.toInt() ?? 0;
        final muted = isMuted || volume == 0;
        _ref.read(videoMuteProvider.notifier).state = muted;
      }
    } catch (e) {
      debugPrint('[VolumeSyncService] getVolume error: $e');
    }
  }

  Future<void> setMute(bool mute) async {
    if (_disposed) return;
    _ref.read(videoMuteProvider.notifier).state = mute;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefMutedKey, mute);
    } catch (_) {}

    if (kIsWeb || _disposed) return;
    try {
      await _channel.invokeMethod('setMute', {'mute': mute});
      await checkVolume();
    } catch (e) {
      debugPrint('[VolumeSyncService] setMute error: $e');
    }
  }

  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _subscription?.cancel();
    _subscription = null;
    _initialized = false;
  }
}

final volumeSyncServiceProvider = Provider<VolumeSyncService>((ref) {
  final service = VolumeSyncService(ref);
  service.init();
  ref.onDispose(() => service.dispose());
  return service;
});

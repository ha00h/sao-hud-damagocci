import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// `tool/gen_sounds.py`로 만든 효과음.
enum SaoSound {
  hover('hover'),
  click('click'),
  debuff('debuff'),
  hpWarning('hp_warning');

  const SaoSound(this.file);

  final String file;
}

/// 효과음 재생. 소리 캐시와 음소거 설정은 네이티브(`SoundChannel.swift`)에 있어 모든 창이 공유한다.
abstract final class SaoSounds {
  static const _channel = MethodChannel('saohud/sound');
  static final _loading = <SaoSound, Future<void>>{};

  static void play(SaoSound sound) => unawaited(_play(sound));

  /// 누를 때 클릭음을 내는 [onTap].
  static VoidCallback? withClick(VoidCallback? onTap) {
    if (onTap == null) return null;
    return () {
      play(SaoSound.click);
      onTap();
    };
  }

  static Future<void> _play(SaoSound sound) async {
    try {
      await (_loading[sound] ??= _load(sound));
      await _channel.invokeMethod('play', {'name': sound.file});
    } on MissingPluginException {
      // 테스트 등 네이티브 채널이 없는 환경.
    } catch (e) {
      _loading.remove(sound);
      debugPrint('Sound ${sound.file} failed: $e');
    }
  }

  static Future<void> _load(SaoSound sound) async {
    if (await _channel.invokeMethod<bool>('isLoaded', {'name': sound.file}) ?? false) return;
    final data = await rootBundle.load('assets/sounds/${sound.file}.wav');
    await _channel.invokeMethod('load', {'name': sound.file, 'data': data.buffer.asUint8List()});
  }

  static Future<bool> isMuted() async {
    try {
      return await _channel.invokeMethod<bool>('isMuted') ?? false;
    } on MissingPluginException {
      return false;
    }
  }

  static Future<void> setMuted(bool muted) async {
    try {
      await _channel.invokeMethod('setMuted', {'muted': muted});
    } on MissingPluginException {
      // 테스트 등 네이티브 채널이 없는 환경.
    }
  }
}

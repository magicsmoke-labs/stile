import 'package:audioplayers/audioplayers.dart';

/// Zero-latency audio feedback using audioplayers with lowLatency mode.
class AudioService {
  AudioService._();
  static final AudioService instance = AudioService._();

  AudioPlayer? _successPlayer;
  AudioPlayer? _errorPlayer;
  AudioPlayer? _pairingPlayer;

  bool _initialized = false;
  bool get isInitialized => _initialized;

  Future<void> initialize() async {
    if (_initialized) return;
    try {
      _successPlayer = AudioPlayer();
      _errorPlayer = AudioPlayer();
      _pairingPlayer = AudioPlayer();

      await Future.wait([
        _successPlayer!.setPlayerMode(PlayerMode.lowLatency),
        _errorPlayer!.setPlayerMode(PlayerMode.lowLatency),
        _pairingPlayer!.setPlayerMode(PlayerMode.lowLatency),
      ]);

      await Future.wait([
        _successPlayer!.setReleaseMode(ReleaseMode.stop),
        _errorPlayer!.setReleaseMode(ReleaseMode.stop),
        _pairingPlayer!.setReleaseMode(ReleaseMode.stop),
      ]);

      _initialized = true;
    } catch (_) {
      _initialized = false;
    }
  }

  Future<void> playSuccess() async {
    try {
      if (_successPlayer != null) {
        await _successPlayer!.stop();
        await _successPlayer!.play(
          AssetSource('sounds/success.mp3'),
          mode: PlayerMode.lowLatency,
        );
      }
    } catch (_) {}
  }

  Future<void> playError() async {
    try {
      if (_errorPlayer != null) {
        await _errorPlayer!.stop();
        await _errorPlayer!.play(
          AssetSource('sounds/error.mp3'),
          mode: PlayerMode.lowLatency,
        );
      }
    } catch (_) {}
  }

  Future<void> playPairing() async {
    try {
      if (_pairingPlayer != null) {
        await _pairingPlayer!.stop();
        await _pairingPlayer!.play(
          AssetSource('sounds/pairing.mp3'),
          mode: PlayerMode.lowLatency,
        );
      }
    } catch (_) {}
  }

  void dispose() {
    _successPlayer?.dispose();
    _errorPlayer?.dispose();
    _pairingPlayer?.dispose();
    _initialized = false;
  }
}

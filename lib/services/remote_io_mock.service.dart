import 'dart:async';

import 'package:plc_core/plc_core.dart';

import '../interfaces/remote_io.interface.dart';
import '../models/remote_io_state.model.dart';

/// Simulated ESP32 for tests and classes without hardware: DI follow a deterministic walking
/// pattern, AI0 follows a slow ramp and AI1 a triangle, and the outputs are looped back to
/// [lastOutputs]. Both channels can be overridden with [digitalPattern] / [setAnalog].
class RemoteIoMockService implements IRemoteIoService {
  RemoteIoMockService({RemoteIoImage? image, this.period = const Duration(milliseconds: 20)})
      : image = image ?? RemoteIoImage();

  static const portName = 'SIMULADO';

  @override
  final RemoteIoImage image;
  final Duration period;

  /// Digital inputs reported on cycle `n`; defaults to a bit walking through the 8 inputs
  /// every 20 cycles.
  int Function(int cycle) digitalPattern = (c) => 1 << ((c ~/ 20) % 8);

  /// When set, replaces the ramp for the channel.
  final List<int?> _fixedAnalog = [null, null];

  /// Outputs received on the last cycle: digital bits, AO0, AO1.
  ({int digital, int ao0, int ao1}) lastOutputs = (digital: 0, ao0: 0, ao1: 0);

  final _links = StreamController<RemoteIoLink>.broadcast();
  RemoteIoLink _link = const RemoteIoLink();
  Timer? _timer;
  int _cycle = 0;
  int _frames = 0;
  final _clock = Stopwatch();
  int _lastSecondMark = 0;

  @override
  RemoteIoLink get current => _link;

  @override
  Stream<RemoteIoLink> get links => _links.stream;

  /// Pins analog input [channel] to [counts]; null goes back to the automatic ramp.
  void setAnalog(int channel, int? counts) => _fixedAnalog[channel] = counts?.clamp(0, remoteAnalogMax);

  @override
  Future<List<String>> listPorts() async => const [portName];

  @override
  Future<void> connect(String port) async {
    _timer?.cancel();
    _cycle = 0;
    _frames = 0;
    _lastSecondMark = 0;
    _clock
      ..reset()
      ..start();
    image.fault = false;
    _emit(RemoteIoLink(status: RemoteIoStatus.connected, crcErrors: _link.crcErrors));
    _timer = Timer.periodic(period, (_) => _tick());
  }

  @override
  Future<void> disconnect() async {
    _timer?.cancel();
    _clock.stop();
    _zeroInputs();
    image.fault = false;
    _emit(RemoteIoLink(crcErrors: _link.crcErrors));
  }

  void _tick() {
    lastOutputs = (digital: image.digitalOutputs & 0xFF, ao0: image.analogOutputs[0], ao1: image.analogOutputs[1]);
    image.digitalInputs = digitalPattern(_cycle) & 0xFF;
    image.analogInputs[0] = _fixedAnalog[0] ?? (_cycle * 64) % (remoteAnalogMax + 1);
    final tri = (_cycle * 128) % (2 * remoteAnalogMax);
    image.analogInputs[1] = _fixedAnalog[1] ?? (tri <= remoteAnalogMax ? tri : 2 * remoteAnalogMax - tri);
    image.fault = false;
    _cycle++;
    _frames++;
    final ms = _clock.elapsedMilliseconds;
    if (ms - _lastSecondMark >= 1000) {
      final fps = (_frames * 1000 / (ms - _lastSecondMark)).round();
      _frames = 0;
      _lastSecondMark = ms;
      _emit(RemoteIoLink(status: RemoteIoStatus.connected, framesPerSecond: fps, crcErrors: _link.crcErrors));
    }
  }

  void _zeroInputs() {
    image.digitalInputs = 0;
    image.analogInputs.fillRange(0, 2, 0);
  }

  void _emit(RemoteIoLink link) {
    _link = link;
    if (!_links.isClosed) _links.add(link);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _links.close();
  }
}

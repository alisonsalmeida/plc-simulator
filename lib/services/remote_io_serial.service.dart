import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_libserialport/flutter_libserialport.dart';
import 'package:plc_core/plc_core.dart';

import '../interfaces/remote_io.interface.dart';
import '../models/remote_io_state.model.dart';

/// One open byte pipe to the adapter. Every call is non-blocking and may throw when the port
/// is gone.
abstract class RemoteIoTransport {
  /// Queues [data] for sending.
  void write(Uint8List data);

  /// Bytes received so far (empty when none); never waits.
  Uint8List readAvailable();

  void close();
}

/// Lists and opens serial ports; the seam that lets the exchange logic be tested without hardware.
abstract class RemoteIoPortProvider {
  List<String> listPorts();

  /// Opens [port] (115200 8N1); throws with a readable message on failure.
  RemoteIoTransport open(String port);
}

/// The real thing: `flutter_libserialport` (Linux and Windows).
class LibSerialPortProvider implements RemoteIoPortProvider {
  const LibSerialPortProvider();

  @override
  List<String> listPorts() {
    try {
      return SerialPort.availablePorts;
    } catch (_) {
      return const []; // native libserialport missing: no ports instead of a crash
    }
  }

  @override
  RemoteIoTransport open(String port) {
    final p = SerialPort(port);
    if (!p.openReadWrite()) {
      final error = SerialPort.lastError?.message ?? 'não foi possível abrir $port';
      p.dispose();
      throw StateError(error);
    }
    final cfg = SerialPortConfig()
      ..baudRate = 115200
      ..bits = 8
      ..parity = SerialPortParity.none
      ..stopBits = 1
      ..setFlowControl(SerialPortFlowControl.none)
      // DTR/RTS low: the DevKit auto-reset circuit must not reboot the ESP32 on open.
      ..dtr = SerialPortDtr.off
      ..rts = SerialPortRts.off;
    p.config = cfg;
    return _LibSerialTransport(p);
  }
}

class _LibSerialTransport implements RemoteIoTransport {
  _LibSerialTransport(this._port);

  final SerialPort _port;

  @override
  void write(Uint8List data) {
    // Non-blocking (timeout -1): 8 bytes always fit the driver buffer.
    if (_port.write(data) < 0) throw StateError('falha ao escrever na porta');
  }

  @override
  Uint8List readAvailable() {
    final n = _port.bytesAvailable;
    if (n < 0) throw StateError('porta indisponível');
    return n == 0 ? Uint8List(0) : _port.read(n);
  }

  @override
  void close() {
    if (_port.isOpen) _port.close();
    _port.dispose();
  }
}

/// Talks to the ESP32 over USB serial.
///
/// Why no isolate: every port call is non-blocking (`bytesAvailable` + a non-blocking read),
/// costs microseconds and the reply (17 bytes at 115200 baud is about 1.5 ms) is awaited with a
/// 1 ms `Future.delayed` poll, so the UI isolate is never blocked and the 10 ms scan timer keeps
/// its rhythm. An isolate would only add message passing between the loop and the image.
class RemoteIoSerialService implements IRemoteIoService {
  RemoteIoSerialService({
    RemoteIoImage? image,
    this.ports = const LibSerialPortProvider(),
    this.period = const Duration(milliseconds: 20),
    this.replyTimeout = const Duration(milliseconds: 60),
    this.pollInterval = const Duration(milliseconds: 1),
    this.reconnectInterval = const Duration(seconds: 1),
    this.maxMisses = 3,
    this.bootGrace = const Duration(milliseconds: 1500),
  }) : image = image ?? RemoteIoImage();

  @override
  final RemoteIoImage image;
  final RemoteIoPortProvider ports;
  final Duration period;
  final Duration replyTimeout;
  final Duration pollInterval;
  final Duration reconnectInterval;

  /// Consecutive missed replies that turn the link into a fault.
  final int maxMisses;

  /// After (re)opening the port the ESP32 may still be booting (ROM banner, no replies):
  /// misses during this window do not count toward the fault. The parser resyncs on the
  /// banner garbage.
  final Duration bootGrace;
  Duration _graceUntil = Duration.zero;

  final _links = StreamController<RemoteIoLink>.broadcast();
  RemoteIoLink _link = const RemoteIoLink();
  final _parser = RemoteInputParser();
  final _clock = Stopwatch();
  RemoteIoTransport? _transport;
  String? _port;
  int _generation = 0;
  int _seq = 0;
  int _misses = 0;
  int _windowFrames = 0;
  Duration _windowStart = Duration.zero;

  @override
  RemoteIoLink get current => _link;

  @override
  Stream<RemoteIoLink> get links => _links.stream;

  @override
  Future<List<String>> listPorts() async => ports.listPorts();

  @override
  Future<void> connect(String port) async {
    await disconnect();
    _port = port;
    _misses = 0;
    _windowFrames = 0;
    _parser.crcErrors = 0;
    _clock
      ..reset()
      ..start();
    _windowStart = Duration.zero;
    _emit(const RemoteIoLink(status: RemoteIoStatus.connecting));
    unawaited(_run(++_generation));
  }

  @override
  Future<void> disconnect() async {
    _generation++;
    _closeTransport();
    _port = null;
    _clock.stop();
    _zeroInputs();
    image.fault = false;
    _emit(RemoteIoLink(crcErrors: _link.crcErrors));
  }

  Future<void> _run(int generation) async {
    while (generation == _generation) {
      final started = _clock.elapsed;
      if (_transport == null && !_tryOpen()) {
        await Future<void>.delayed(reconnectInterval);
        continue;
      }
      await _exchange(generation);
      if (generation != _generation) return;
      final remaining = period - (_clock.elapsed - started);
      if (remaining > Duration.zero) await Future<void>.delayed(remaining);
    }
  }

  bool _tryOpen() {
    try {
      _transport = ports.open(_port!);
      _parser.reset();
      _misses = 0;
      _graceUntil = _clock.elapsed + bootGrace;
      return true;
    } catch (e) {
      // Never connected yet: keep "connecting"; was connected before: keep the fault.
      _update(lastError: _message(e));
      return false;
    }
  }

  /// One request/reply cycle. A reply is accepted only with the same seq as the request.
  Future<void> _exchange(int generation) async {
    final transport = _transport!;
    final seq = _seq = (_seq + 1) & 0xFF;
    try {
      transport.write(encodeOutputFrame(seq, image.digitalOutputs, image.analogOutputs[0], image.analogOutputs[1]));
      final deadline = _clock.elapsed + replyTimeout;
      while (_clock.elapsed < deadline) {
        for (final frame in _parser.feed(transport.readAvailable())) {
          if (frame.seq == seq) return _onReply(frame);
        }
        await Future<void>.delayed(pollInterval);
        if (generation != _generation) return;
      }
    } catch (e) {
      if (generation != _generation) return;
      _closeTransport();
      _onMiss(forceFault: true, error: _message(e));
      return;
    }
    if (generation != _generation) return;
    _onMiss();
  }

  void _onReply(RemoteInputFrame frame) {
    _misses = 0;
    // Garbage from the boot banner is not a link error.
    if (_graceUntil != Duration.zero) _parser.crcErrors = 0;
    _graceUntil = Duration.zero;
    image
      ..digitalInputs = frame.digitalInputs
      ..fault = false;
    image.analogInputs[0] = frame.ai0.clamp(0, remoteAnalogMax);
    image.analogInputs[1] = frame.ai1.clamp(0, remoteAnalogMax);
    _windowFrames++;
    _update(status: RemoteIoStatus.connected, clearError: true);
  }

  void _onMiss({bool forceFault = false, String? error}) {
    if (!forceFault && _clock.elapsed < _graceUntil) return; // still booting
    _misses++;
    if (!forceFault && _misses >= maxMisses && !ports.listPorts().contains(_port)) {
      // The cable was pulled: drop the handle so the loop reopens the port when it comes back.
      _closeTransport();
      error ??= 'porta desconectada';
      forceFault = true;
    }
    if (forceFault || _misses >= maxMisses) {
      _zeroInputs();
      image.fault = true;
      _update(status: RemoteIoStatus.fault, lastError: error);
    } else {
      _update();
    }
  }

  /// Refreshes the link, recomputing frames/s once per second.
  void _update({RemoteIoStatus? status, String? lastError, bool clearError = false}) {
    var fps = _link.framesPerSecond;
    final now = _clock.elapsed;
    if (now - _windowStart >= const Duration(seconds: 1)) {
      fps = (_windowFrames * 1000000 / (now - _windowStart).inMicroseconds).round();
      _windowFrames = 0;
      _windowStart = now;
    }
    final newStatus = status ?? _link.status;
    _emit(RemoteIoLink(
      status: newStatus,
      framesPerSecond: newStatus == RemoteIoStatus.fault ? 0 : fps,
      crcErrors: _parser.crcErrors,
      lastError: clearError ? null : (lastError ?? _link.lastError),
    ));
  }

  void _closeTransport() {
    final t = _transport;
    _transport = null;
    if (t == null) return;
    try {
      t.close();
    } catch (_) {}
  }

  void _zeroInputs() {
    image.digitalInputs = 0;
    image.analogInputs.fillRange(0, 2, 0);
  }

  String _message(Object e) => e is StateError ? e.message : '$e';

  void _emit(RemoteIoLink link) {
    if (link == _link) return;
    _link = link;
    if (!_links.isClosed) _links.add(link);
  }

  @override
  void dispose() {
    _generation++;
    _closeTransport();
    _links.close();
  }
}

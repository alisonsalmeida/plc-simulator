import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:plc_core/plc_core.dart';
import 'package:plc_simulator/models/remote_io_state.model.dart';
import 'package:plc_simulator/services/remote_io_serial.service.dart';

/// A fake ESP32 on the other end of the "port".
class FakeTransport implements RemoteIoTransport {
  FakeTransport(this.board);

  final FakeBoard board;
  final rx = <int>[];
  bool closed = false;

  @override
  void write(Uint8List data) {
    if (board.gone) throw StateError('porta indisponível');
    final reply = board.onRequest(data);
    if (reply != null) rx.addAll(reply);
  }

  @override
  Uint8List readAvailable() {
    if (board.gone) throw StateError('porta indisponível');
    final out = Uint8List.fromList(rx);
    rx.clear();
    return out;
  }

  @override
  void close() => closed = true;
}

class FakeBoard implements RemoteIoPortProvider {
  bool gone = false;
  bool silent = false;

  /// Added to the echoed seq (1 = a stale/mismatched reply).
  int seqOffset = 0;
  bool corrupt = false;

  /// Bytes the board spits out when the port opens (ROM boot banner).
  List<int> bootBanner = const [];
  int di = 0xA5;
  int ai0 = 1000;
  int ai1 = 2000;
  final requests = <Uint8List>[];
  int opens = 0;

  List<int>? onRequest(Uint8List req) {
    requests.add(req);
    if (silent) return null;
    final f = [0x5A, (req[1] + seqOffset) & 0xFF, di, ai0 & 0xFF, ai0 >> 8, ai1 & 0xFF, ai1 >> 8, 0, 0];
    f[8] = remoteCrc8(f, 1, 8) ^ (corrupt ? 0xFF : 0);
    return f;
  }

  @override
  List<String> listPorts() => gone ? const [] : const ['/dev/ttyUSB0'];

  @override
  RemoteIoTransport open(String port) {
    opens++;
    if (gone) throw StateError('sem porta');
    return FakeTransport(this)..rx.addAll(bootBanner);
  }
}

RemoteIoSerialService make(FakeBoard board, RemoteIoImage image, {Duration bootGrace = Duration.zero}) =>
    RemoteIoSerialService(
      image: image,
      ports: board,
      period: const Duration(milliseconds: 5),
      replyTimeout: const Duration(milliseconds: 15),
      pollInterval: const Duration(milliseconds: 1),
      reconnectInterval: const Duration(milliseconds: 20),
      bootGrace: bootGrace,
    );

Future<void> until(bool Function() cond, {int ms = 1500}) async {
  final sw = Stopwatch()..start();
  while (!cond()) {
    if (sw.elapsedMilliseconds > ms) fail('condition not met in ${ms}ms');
    await Future<void>.delayed(const Duration(milliseconds: 2));
  }
}

void main() {
  test('sends the image outputs and publishes the reply into the image', () async {
    final board = FakeBoard();
    final image = RemoteIoImage()
      ..digitalOutputs = 0x81
      ..analogOutputs[0] = 40000 // clamped
      ..analogOutputs[1] = 7;
    final s = make(board, image);
    addTearDown(s.dispose);
    await s.connect('/dev/ttyUSB0');
    await until(() => s.current.status == RemoteIoStatus.connected);
    expect(image.digitalInputs, 0xA5);
    expect(image.analogInputs, [1000, 2000]);
    expect(image.fault, isFalse);
    expect(board.requests.first, encodeOutputFrame(1, 0x81, 32767, 7));
    await until(() => board.requests.length >= 3);
    expect(board.requests[1][1], 2);
    expect(board.requests[2][1], 3);
    await s.disconnect();
    expect(s.current.status, RemoteIoStatus.disconnected);
    expect(image.digitalInputs, 0);
  });

  test('3 consecutive timeouts raise the fault, zero the inputs, and a reply recovers', () async {
    final board = FakeBoard();
    final image = RemoteIoImage();
    final s = make(board, image);
    addTearDown(s.dispose);
    await s.connect('/dev/ttyUSB0');
    await until(() => s.current.status == RemoteIoStatus.connected);
    board.silent = true;
    await until(() => s.current.status == RemoteIoStatus.fault);
    expect(image.fault, isTrue);
    expect(image.digitalInputs, 0);
    expect(image.analogInputs, [0, 0]);
    board.silent = false;
    await until(() => s.current.status == RemoteIoStatus.connected);
    expect(image.fault, isFalse);
    expect(image.digitalInputs, 0xA5);
  });

  test('a reply with the wrong seq is ignored (counts as a miss)', () async {
    final board = FakeBoard()..seqOffset = 1;
    final image = RemoteIoImage();
    final s = make(board, image);
    addTearDown(s.dispose);
    await s.connect('/dev/ttyUSB0');
    await until(() => s.current.status == RemoteIoStatus.fault);
    expect(image.digitalInputs, 0);
    expect(image.fault, isTrue);
    board.seqOffset = 0;
    await until(() => s.current.status == RemoteIoStatus.connected);
  });

  test('bad CRC replies are counted and never published', () async {
    final board = FakeBoard()..corrupt = true;
    final image = RemoteIoImage();
    final s = make(board, image);
    addTearDown(s.dispose);
    await s.connect('/dev/ttyUSB0');
    await until(() => s.current.crcErrors >= 3);
    expect(image.digitalInputs, 0);
    expect(s.current.status, RemoteIoStatus.fault);
  });

  test('port removed: fault, then it reconnects when the port reappears', () async {
    final board = FakeBoard();
    final image = RemoteIoImage();
    final s = make(board, image);
    addTearDown(s.dispose);
    await s.connect('/dev/ttyUSB0');
    await until(() => s.current.status == RemoteIoStatus.connected);
    board.gone = true;
    await until(() => s.current.status == RemoteIoStatus.fault);
    expect(image.fault, isTrue);
    expect(s.current.lastError, isNotNull);
    board.gone = false;
    await until(() => s.current.status == RemoteIoStatus.connected);
    expect(image.fault, isFalse);
    expect(board.opens, 2);
  });

  test('opening a missing port stays in connecting with the error, and disconnect stops retries', () async {
    final board = FakeBoard()..gone = true;
    final s = make(board, RemoteIoImage());
    addTearDown(s.dispose);
    await s.connect('/dev/ttyUSB0');
    await until(() => board.opens >= 2);
    expect(s.current.status, RemoteIoStatus.connecting);
    expect(s.current.lastError, 'sem porta');
    await s.disconnect();
    final opens = board.opens;
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(board.opens, opens);
  });

  test('boot grace: silence after opening does not fault and banner garbage is skipped', () async {
    final board = FakeBoard()
      ..silent = true
      ..bootBanner = 'ets Jun  8 2016 ZZ\x5a\x5a rst:0x1 (POWERON_RESET)\n'.codeUnits;
    final image = RemoteIoImage();
    final s = make(board, image, bootGrace: const Duration(milliseconds: 400));
    addTearDown(s.dispose);
    await s.connect('/dev/ttyUSB0');
    await Future<void>.delayed(const Duration(milliseconds: 250));
    expect(s.current.status, RemoteIoStatus.connecting);
    expect(image.fault, isFalse);
    board.silent = false; // the firmware is up
    await until(() => s.current.status == RemoteIoStatus.connected);
    expect(image.digitalInputs, 0xA5);
    expect(s.current.crcErrors, 0);
  });

  test('boot grace ends: a board that never answers faults after the window', () async {
    final board = FakeBoard()..silent = true;
    final s = make(board, RemoteIoImage(), bootGrace: const Duration(milliseconds: 200));
    addTearDown(s.dispose);
    await s.connect('/dev/ttyUSB0');
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(s.current.status, RemoteIoStatus.connecting);
    await until(() => s.current.status == RemoteIoStatus.fault);
  });
}

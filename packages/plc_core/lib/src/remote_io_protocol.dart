import 'dart:typed_data';

/// Remote I/O wire protocol v1 (host <-> ESP32 over USB serial); see `docs/remote-io-spec.md`.

/// Sync byte of a host -> ESP32 (outputs) frame.
const remoteOutputSync = 0xA5;

/// Sync byte of an ESP32 -> host (inputs) frame.
const remoteInputSync = 0x5A;

/// Length of an outputs frame.
const remoteOutputFrameLength = 8;

/// Length of an inputs frame.
const remoteInputFrameLength = 9;

/// Highest analog count on the wire (same scale as the 0-10 V analog modules).
const remoteAnalogMax = 32767;

/// CRC-8/SMBUS (poly 0x07, init 0x00, no reflection, xorout 0x00) of `data[start, end)`.
int remoteCrc8(List<int> data, [int start = 0, int? end]) {
  var crc = 0;
  for (var i = start; i < (end ?? data.length); i++) {
    crc ^= data[i] & 0xFF;
    for (var bit = 0; bit < 8; bit++) {
      crc = (crc & 0x80) != 0 ? ((crc << 1) ^ 0x07) & 0xFF : (crc << 1) & 0xFF;
    }
  }
  return crc;
}

/// Builds the 8-byte outputs frame. Analog counts below 0 become 0 and above 32767 are clamped;
/// [seq] and [digitalOutputs] keep their low 8 bits.
Uint8List encodeOutputFrame(int seq, int digitalOutputs, int ao0, int ao1) {
  final a0 = ao0.clamp(0, remoteAnalogMax);
  final a1 = ao1.clamp(0, remoteAnalogMax);
  final frame = Uint8List(remoteOutputFrameLength)
    ..[0] = remoteOutputSync
    ..[1] = seq & 0xFF
    ..[2] = digitalOutputs & 0xFF
    ..[3] = a0 & 0xFF
    ..[4] = a0 >> 8
    ..[5] = a1 & 0xFF
    ..[6] = a1 >> 8;
  frame[7] = remoteCrc8(frame, 1, 7);
  return frame;
}

/// A validated reply of the adapter.
class RemoteInputFrame {
  const RemoteInputFrame({
    required this.seq,
    required this.digitalInputs,
    required this.ai0,
    required this.ai1,
    required this.status,
  });

  /// Echo of the request sequence number.
  final int seq;

  /// Digital input bits (bit n = point n).
  final int digitalInputs;

  /// Analog input counts, 0..32767.
  final int ai0;
  final int ai1;

  /// Raw status byte.
  final int status;

  /// The adapter's comm watchdog tripped since its last reply.
  bool get watchdogTripped => status & 0x01 != 0;

  /// The adapter saw a CRC error on a request.
  bool get crcErrorSeen => status & 0x02 != 0;

  @override
  bool operator ==(Object other) =>
      other is RemoteInputFrame &&
      other.seq == seq &&
      other.digitalInputs == digitalInputs &&
      other.ai0 == ai0 &&
      other.ai1 == ai1 &&
      other.status == status;

  @override
  int get hashCode => Object.hash(seq, digitalInputs, ai0, ai1, status);

  @override
  String toString() => 'RemoteInputFrame(seq: $seq, di: $digitalInputs, ai0: $ai0, ai1: $ai1, status: $status)';
}

/// Incremental parser of the adapter's byte stream: feed whatever arrives, get the validated
/// frames. Garbage before a sync byte and frames with a bad CRC are dropped and the parser
/// resyncs on the next `0x5A`. The internal buffer never holds more than one partial frame.
class RemoteInputParser {
  final _buffer = <int>[];

  /// Frames dropped because their CRC did not match.
  int crcErrors = 0;

  /// Bytes discarded while looking for a sync byte or resyncing after a bad frame.
  int droppedBytes = 0;

  /// Bytes currently held waiting for the rest of a frame (always < 9).
  int get pending => _buffer.length;

  /// Forgets the partial frame (call when the port is reopened).
  void reset() => _buffer.clear();

  /// Adds [bytes] and returns the frames completed by them, in order.
  List<RemoteInputFrame> feed(List<int> bytes) {
    final frames = <RemoteInputFrame>[];
    _buffer.addAll(bytes);
    while (true) {
      final sync = _buffer.indexOf(remoteInputSync);
      if (sync < 0) {
        droppedBytes += _buffer.length;
        _buffer.clear();
        break;
      }
      if (sync > 0) {
        droppedBytes += sync;
        _buffer.removeRange(0, sync);
      }
      if (_buffer.length < remoteInputFrameLength) break;
      if (remoteCrc8(_buffer, 1, 8) != _buffer[8]) {
        crcErrors++;
        droppedBytes++;
        _buffer.removeAt(0); // resync on the next 0x5A
        continue;
      }
      frames.add(RemoteInputFrame(
        seq: _buffer[1],
        digitalInputs: _buffer[2],
        ai0: _buffer[3] | (_buffer[4] << 8),
        ai1: _buffer[5] | (_buffer[6] << 8),
        status: _buffer[7],
      ));
      _buffer.removeRange(0, remoteInputFrameLength);
    }
    return frames;
  }
}

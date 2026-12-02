import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:plc_core/plc_core.dart';
import 'package:test/test.dart';

String hex(List<int> b) => b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();

List<int> fromHex(String s) => [for (var i = 0; i < s.length; i += 2) int.parse(s.substring(i, i + 2), radix: 16)];

/// Builds a valid inputs frame.
List<int> reply(int seq, int di, int ai0, int ai1, [int status = 0]) {
  final f = [0x5A, seq, di, ai0 & 0xFF, ai0 >> 8, ai1 & 0xFF, ai1 >> 8, status, 0];
  f[8] = remoteCrc8(f, 1, 8);
  return f;
}

void main() {
  test('CRC-8/SMBUS check value', () {
    expect(remoteCrc8('123456789'.codeUnits), 0xF4);
  });

  group('encodeOutputFrame', () {
    test('lays out the bytes and CRC', () {
      final f = encodeOutputFrame(1, 0xFF, 0, 0);
      expect(hex(f), 'a501ff0000000010');
      expect(f.length, 8);
    });

    test('negative analog becomes 0 and large is clamped to 32767', () {
      expect(encodeOutputFrame(0, 0, -5, 40000), encodeOutputFrame(0, 0, 0, 32767));
    });

    test('seq and digital outputs wrap to 8 bits', () {
      expect(encodeOutputFrame(256 + 3, 0x1FF, 0, 0), encodeOutputFrame(3, 0xFF, 0, 0));
    });
  });

  group('RemoteInputParser', () {
    test('decodes one frame', () {
      final p = RemoteInputParser();
      final frames = p.feed(reply(9, 0xA5, 100, 32767, 3));
      expect(frames, [const RemoteInputFrame(seq: 9, digitalInputs: 0xA5, ai0: 100, ai1: 32767, status: 3)]);
      expect(frames.single.watchdogTripped, isTrue);
      expect(frames.single.crcErrorSeen, isTrue);
      expect(p.pending, 0);
    });

    test('split delivery byte by byte', () {
      final p = RemoteInputParser();
      final out = <RemoteInputFrame>[];
      for (final b in reply(4, 1, 2, 3)) {
        out.addAll(p.feed([b]));
      }
      expect(out.single.seq, 4);
      expect(out.single.ai1, 3);
    });

    test('two frames in one chunk', () {
      final frames = RemoteInputParser().feed([...reply(1, 1, 0, 0), ...reply(2, 2, 0, 0)]);
      expect(frames.map((f) => f.seq), [1, 2]);
    });

    test('garbage before and between frames is skipped', () {
      final p = RemoteInputParser();
      final frames = p.feed([0x00, 0xFF, 0x12, ...reply(1, 1, 0, 0), 0xA5, 0x01, ...reply(2, 2, 0, 0)]);
      expect(frames.map((f) => f.seq), [1, 2]);
      expect(p.droppedBytes, 5);
    });

    test('bad CRC is dropped, counted, and the next frame is found', () {
      final p = RemoteInputParser();
      final bad = reply(1, 1, 0, 0)..[8] ^= 0xFF;
      final frames = p.feed([...bad, ...reply(2, 2, 0, 0)]);
      expect(frames.map((f) => f.seq), [2]);
      expect(p.crcErrors, 1);
    });

    test('resyncs inside a corrupted frame that contains 0x5A in its payload', () {
      final p = RemoteInputParser();
      // A truncated frame (lost bytes) followed by a good one that starts inside its span.
      final good = reply(7, 0x5A, 0x5A5A & 0x7FFF, 1);
      final frames = p.feed([0x5A, 0x01, 0x02, ...good]);
      expect(frames.map((f) => f.seq), [7]);
      expect(frames.single.digitalInputs, 0x5A);
    });

    test('buffer stays bounded under a flood of sync bytes', () {
      final p = RemoteInputParser();
      p.feed(List.filled(100000, 0x5A));
      expect(p.pending, lessThan(remoteInputFrameLength));
      expect(p.feed(reply(3, 0, 0, 0)).length, 1);
    });

    test('reset forgets a partial frame', () {
      final p = RemoteInputParser();
      p.feed(reply(1, 0, 0, 0).sublist(0, 5));
      expect(p.pending, 5);
      p.reset();
      expect(p.feed(reply(2, 0, 0, 0)).single.seq, 2);
    });
  });

  group('shared vectors (docs/remote-io-vectors.json)', () {
    final file = File('../../docs/remote-io-vectors.json');
    if (!file.existsSync()) {
      test('vectors', () {}, skip: 'docs/remote-io-vectors.json does not exist yet (written by the firmware task)');
      return;
    }
    // Assumed shape: {"vectors": [{name, direction, fields, bytes(hex)}]} (a bare list is also
    // accepted). direction host_to_esp32: fields seq, do_bits, ao0, ao1; esp32_to_host: seq,
    // di_bits, ai0, ai1, status.
    final json = jsonDecode(file.readAsStringSync());
    final vectors = (json is List ? json : json['vectors'] as List).cast<Map<String, dynamic>>();
    test('the file has vectors of both directions', () {
      expect(vectors.where((v) => v['direction'] == 'host_to_esp32'), isNotEmpty);
      expect(vectors.where((v) => v['direction'] == 'esp32_to_host'), isNotEmpty);
    });
    for (final v in vectors) {
      final name = v['name'] as String;
      final fields = (v['fields'] as Map).cast<String, int>();
      final bytes = fromHex(v['bytes'] as String);
      switch (v['direction']) {
        case 'host_to_esp32':
          test('encode $name', () {
            final encoded = encodeOutputFrame(fields['seq']!, fields['do_bits']!, fields['ao0']!, fields['ao1']!);
            if (fields['ao0']! >= 0 && fields['ao1']! >= 0) {
              expect(hex(encoded), hex(bytes));
            } else {
              // The vector keeps the raw i16 on the wire; the host encoder clamps negatives to 0
              // (spec: "negative -> 0"), so compare the frame with the negatives zeroed.
              final clamped = encodeOutputFrame(fields['seq']!, fields['do_bits']!, fields['ao0']!.clamp(0, 32767), fields['ao1']!.clamp(0, 32767));
              expect(hex(encoded), hex(clamped));
              final view = ByteData.sublistView(Uint8List.fromList(bytes));
              expect(view.getInt16(3, Endian.little), fields['ao0']);
              expect(view.getInt16(5, Endian.little), fields['ao1']);
              expect(remoteCrc8(bytes, 1, 7), bytes[7]);
            }
          });
        case 'esp32_to_host':
          test('decode $name', () {
            final frames = RemoteInputParser().feed(bytes);
            expect(frames, [
              RemoteInputFrame(
                seq: fields['seq']!,
                digitalInputs: fields['di_bits']!,
                ai0: fields['ai0']!,
                ai1: fields['ai1']!,
                status: fields['status']!,
              ),
            ]);
          });
        default:
          test('unknown direction in $name', () => fail('unknown direction ${v['direction']}'));
      }
    }
  });
}

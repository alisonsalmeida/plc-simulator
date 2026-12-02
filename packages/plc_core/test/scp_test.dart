import 'dart:convert';

import 'package:plc_core/plc_core.dart';
import 'package:test/test.dart';

ScanEngine engineFor(List<Rung> rungs) => ScanEngine(Program(rungs))..prescan();

int word(ScanEngine e, String a) => e.memory.readWord(WordAddress.parse(a));

void setWord(ScanEngine e, String a, int v) => e.memory.writeWord(WordAddress.parse(a), v);

double real(ScanEngine e, String a) => e.memory.readFloat(WordAddress.parse(a));

bool bit(ScanEngine e, String a) => e.memory.readBit(BitAddress.parse(a));

/// Runs one scan of [scp] (always true) with the N7 words of [init] set first.
ScanEngine run(Instruction scp, {Map<String, int> init = const {}}) {
  final e = engineFor([
    Rung([scp]),
  ]);
  init.forEach((a, v) => setWord(e, a, v));
  e.scan();
  return e;
}

Scp scp(String input, String dest, {String inMin = '0', String inMax = '100', String sMin = '0', String sMax = '1000'}) =>
    Instruction.create('SCP', dest, source: input, mask: inMin, offset: inMax, extra: sMin, extra2: sMax) as Scp;

void main() {
  group('Instruction.create', () {
    test('builds SCP with its six operands', () {
      final i = scp('N7:0', 'N7:1', inMin: 'N7:2', inMax: '32767', sMin: '-5', sMax: '2.5');
      expect(i.input, WordAddress.parse('N7:0'));
      expect(i.inMin, WordAddress.parse('N7:2'));
      expect(i.inMax, const Constant(32767));
      expect(i.scaledMin, const Constant(-5));
      expect(i.scaledMax, isA<FloatConstant>());
      expect(i.target, 'N7:1');
      expect(i.isOutput, isTrue);
      expect(i.mnemonic, 'SCP');
    });

    test('rejects a missing operand or a non-word output', () {
      expect(() => Instruction.create('SCP', 'N7:0', source: '1', mask: '0', offset: '10', extra: '0'), throwsFormatException);
      expect(() => Instruction.create('SCP', '5', source: '1', mask: '0', offset: '10', extra: '0', extra2: '1'), throwsFormatException);
    });
  });

  group('INT math', () {
    test('scales linearly', () {
      expect(word(run(scp('N7:0', 'N7:1'), init: {'N7:0': 50}), 'N7:1'), 500);
      expect(word(run(scp('N7:0', 'N7:1'), init: {'N7:0': 0}), 'N7:1'), 0);
      expect(word(run(scp('N7:0', 'N7:1'), init: {'N7:0': 100}), 'N7:1'), 1000);
    });

    test('analog counts 0..32767 to 0..100 percent from I:1.0', () {
      final e = engineFor([
        Rung([scp('I:1.0', 'N7:0', inMax: '32767', sMax: '100')]),
      ]);
      e.analogInputImage[0] = 16384;
      e.scan();
      expect(word(e, 'N7:0'), 50);
    });

    test('inverted and offset ranges', () {
      final i = scp('N7:0', 'N7:1', inMin: '4', inMax: '20', sMin: '100', sMax: '0');
      expect(word(run(i, init: {'N7:0': 4}), 'N7:1'), 100);
      expect(word(run(i, init: {'N7:0': 12}), 'N7:1'), 50);
      expect(word(run(i, init: {'N7:0': 20}), 'N7:1'), 0);
    });

    test('does not clamp: an input outside the range extrapolates', () {
      expect(word(run(scp('N7:0', 'N7:1'), init: {'N7:0': 150}), 'N7:1'), 1500);
      expect(word(run(scp('N7:0', 'N7:1'), init: {'N7:0': -20}), 'N7:1'), -200);
    });

    test('rounds the result to the nearest integer, halves away from zero', () {
      // 1 * 5 / 10 = 0.5 -> 1; -1 -> -0.5 -> -1; 3 * 5 / 10 = 1.5 -> 2.
      final i = scp('N7:0', 'N7:1', inMax: '10', sMax: '5');
      expect(word(run(i, init: {'N7:0': 1}), 'N7:1'), 1);
      expect(word(run(i, init: {'N7:0': -1}), 'N7:1'), -1);
      expect(word(run(i, init: {'N7:0': 3}), 'N7:1'), 2);
      expect(word(run(i, init: {'N7:0': 7}), 'N7:1'), 4); // 3.5
      // Rounded once, after the scaled minimum is added: 5 * (5 - 10) / 10 + 10 = 7.5 -> 8.
      final j = scp('N7:0', 'N7:1', inMax: '10', sMin: '10', sMax: '5');
      expect(word(run(j, init: {'N7:0': 5}), 'N7:1'), 8);
    });

    test('overflow saturates, sets S:0/1 and the trap bit S:5/0', () {
      final e = run(scp('N7:0', 'N7:1', sMax: '30000'), init: {'N7:0': 100});
      expect(word(e, 'N7:1'), 30000);
      expect(bit(e, 'S:0/1'), isFalse);
      final hi = run(scp('N7:0', 'N7:1', sMax: '30000'), init: {'N7:0': 200});
      expect(word(hi, 'N7:1'), 32767);
      expect(bit(hi, 'S:0/1'), isTrue);
      expect(bit(hi, 'S:5/0'), isTrue);
      final lo = run(scp('N7:0', 'N7:1', sMax: '30000'), init: {'N7:0': -200});
      expect(word(lo, 'N7:1'), -32768);
      expect(bit(lo, 'S:0/1'), isTrue);
    });

    test('Input Max == Input Min behaves like DIV by zero: 32767 and overflow', () {
      final e = run(scp('N7:0', 'N7:1', inMin: '5', inMax: '5'), init: {'N7:0': 9});
      expect(word(e, 'N7:1'), 32767);
      expect(bit(e, 'S:0/1'), isTrue);
      expect(bit(e, 'S:5/0'), isTrue);
    });

    test('rung false keeps the output', () {
      final e = engineFor([
        Rung([Xic('B3:0/0'), scp('N7:0', 'N7:1')]),
      ]);
      setWord(e, 'N7:0', 50);
      setWord(e, 'N7:1', 77);
      e.scan();
      expect(word(e, 'N7:1'), 77);
      e.memory.writeBit(BitAddress.parse('B3:0/0'), true);
      e.scan();
      expect(word(e, 'N7:1'), 500);
      e.memory.writeBit(BitAddress.parse('B3:0/0'), false);
      setWord(e, 'N7:0', 10);
      e.scan();
      expect(word(e, 'N7:1'), 500);
    });
  });

  group('REAL math', () {
    test('a REAL destination keeps the fraction', () {
      final e = run(scp('N7:0', 'F8:0', inMax: '32767', sMax: '100.0'), init: {'N7:0': 8192});
      expect(real(e, 'F8:0'), closeTo(25.0008, 1e-3));
    });

    test('a REAL source or constant computes in double and rounds an INT output', () {
      final e = engineFor([
        Rung([scp('F8:0', 'N7:1', inMax: '1.0', sMax: '10')]),
      ]);
      e.memory.writeFloat(WordAddress.parse('F8:0'), 0.25);
      e.scan();
      expect(word(e, 'N7:1'), 3); // 2.5 rounds away from zero
      e.memory.writeFloat(WordAddress.parse('F8:0'), -0.25);
      e.scan();
      expect(word(e, 'N7:1'), -3);
    });

    test('does not clamp a REAL result and extrapolates', () {
      final e = run(scp('N7:0', 'F8:0', sMax: '100.0'), init: {'N7:0': 250});
      expect(real(e, 'F8:0'), closeTo(250, 1e-4));
    });

    test('an INT output saturates and flags overflow', () {
      final e = run(scp('N7:0', 'N7:1', sMax: '1000.0'), init: {'N7:0': 10000});
      expect(word(e, 'N7:1'), 32767);
      expect(bit(e, 'S:0/1'), isTrue);
      expect(bit(e, 'S:5/0'), isTrue);
    });

    test('Input Max == Input Min flags overflow', () {
      final e = run(scp('N7:0', 'N7:1', inMin: '1.5', inMax: '1.5'), init: {'N7:0': 9});
      expect(word(e, 'N7:1'), 32767);
      expect(bit(e, 'S:0/1'), isTrue);
    });
  });

  group('JSON and incomplete', () {
    test('round-trips with the six operands', () {
      final program = Program([
        Rung([scp('I:1.0', 'N7:0', inMin: '0', inMax: 'N7:5', sMin: '-1.5', sMax: '100')]),
      ]);
      final json = jsonDecode(jsonEncode(programToJson(program))) as Map<String, Object?>;
      final back = programFromJson(json);
      final i = back.rungs.single.elements.single as Scp;
      expect(i.input, WordAddress.parse('I:1.0'));
      expect(i.inMax, WordAddress.parse('N7:5'));
      expect(i.scaledMin, isA<FloatConstant>());
      expect(i.scaledMax, const Constant(100));
      expect(i.dest, WordAddress.parse('N7:0'));
      expect(jsonEncode(programToJson(back)), jsonEncode(programToJson(program)));
    });

    test('operandSlots lists the six operands', () {
      expect([for (final s in operandSlots('SCP')) s.label], ['Input', 'Input Min', 'Input Max', 'Scaled Min', 'Scaled Max', 'Output']);
    });

    test('missing operands give an incomplete instruction with ?', () {
      final i = createPartial('SCP', '', source: 'N7:0', extra2: '100') as IncompleteInstruction;
      expect([for (final s in i.slots) '${s.label}=${i.textOf(s)}'],
          ['Input=N7:0', 'Input Min=?', 'Input Max=?', 'Scaled Min=?', 'Scaled Max=100', 'Output=?']);
      expect(i.isOutput, isTrue);
    });

    test('an incomplete SCP round-trips through JSON', () {
      final program = Program([Rung([createPartial('SCP', 'N7:1', source: 'N7:0', extra: '0')])]);
      final json = jsonDecode(jsonEncode(programToJson(program))) as Map<String, Object?>;
      final i = programFromJson(json).rungs.single.elements.single as IncompleteInstruction;
      expect(i.mnemonic, 'SCP');
      expect([for (final s in i.unassigned) s.label], ['Input Min', 'Input Max', 'Scaled Max']);
      expect(i.operands[OperandField.extra], '0');
      expect(i.operands[OperandField.address], 'N7:1');
    });

    test('every operand given gives the real instruction', () {
      expect(createPartial('SCP', 'N7:1', source: 'N7:0', mask: '0', offset: '100', extra: '0', extra2: '10'), isA<Scp>());
    });
  });
}

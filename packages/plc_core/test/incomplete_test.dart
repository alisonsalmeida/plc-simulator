import 'dart:convert';

import 'package:plc_core/plc_core.dart';
import 'package:test/test.dart';

Program programOf(List<Rung> rungs, {Map<int, List<Rung>> subroutines = const {}}) =>
    Program(rungs, subroutines: subroutines);

Program roundTrip(Program p) =>
    programFromJson(jsonDecode(jsonEncode(programToJson(p))) as Map<String, Object?>);

void main() {
  group('createPartial', () {
    test('a bit instruction without address is incomplete and shows ?', () {
      final i = createPartial('XIC', '');
      expect(i, isA<IncompleteInstruction>());
      expect(i.mnemonic, 'XIC');
      expect(i.target, '?');
      expect(i.isOutput, isFalse);
      expect(createPartial('OTE', '').isOutput, isTrue);
    });

    test('keeps the operands that were filled and marks the others', () {
      final i = createPartial('ADD', '', source: 'N7:0') as IncompleteInstruction;
      expect([for (final s in i.slots) '${s.label}=${i.textOf(s)}'], ['Source A=N7:0', 'Source B=?', 'Dest=?']);
      expect([for (final s in i.unassigned) s.label], ['Source B', 'Dest']);
    });

    test('every operand given gives the real instruction', () {
      expect(createPartial('XIC', 'I:0/0'), isA<Xic>());
      expect(createPartial('MOV', 'N7:1', source: '5'), isA<Mov>());
      expect(createPartial('TON', 'T4:0', preset: 5, timeBase: TimeBase.centisecond), isA<Ton>());
      expect(createPartial('MCR', ''), isA<Mcr>());
    });

    test('an invalid operand throws, or is left unassigned with dropInvalid', () {
      expect(() => createPartial('MOV', '', source: 'zzz'), throwsFormatException);
      final i = createPartial('MOV', '', source: 'zzz', dropInvalid: true) as IncompleteInstruction;
      expect(i.unassigned.length, 2);
    });

    test('a word address given to a bit instruction means bit 0', () {
      final i = createPartial('OTE', 'N7:3');
      expect(i, isA<Ote>());
      expect(i.target, 'N7:3/0');
    });
  });

  group('incompleteInstructions', () {
    final main = [
      Rung([Xic('I:0/0'), Ote('O:0/0')]),
      Rung([createPartial('XIC', ''), Ote('O:0/1')]),
      Rung([
        Branch([
          [Xic('I:0/1')],
          [createPartial('MOV', '', source: '3')],
        ]),
        createPartial('OTE', ''),
      ]),
    ];

    test('lists file, rung and instruction, branches included', () {
      final refs = programOf(main, subroutines: {
        3: [Rung([createPartial('JSR', '')])],
      }).incompleteInstructions;
      expect([for (final r in refs) (r.file, r.rung, r.instruction.mnemonic)],
          [(2, 1, 'XIC'), (2, 2, 'MOV'), (2, 2, 'OTE'), (3, 0, 'JSR')]);
    });

    test('a complete program has none', () {
      final p = programOf([Rung([Xic('I:0/0'), Ote('O:0/0')])]);
      expect(p.incompleteInstructions, isEmpty);
      expect(p.isRungIncomplete(2, 0), isFalse);
      expect(runRefusal(p), isNull);
    });

    test('isRungIncomplete tells which rungs are affected', () {
      final p = programOf(main);
      expect([for (var i = 0; i < 3; i++) p.isRungIncomplete(2, i)], [false, true, true]);
    });
  });

  group('JSON', () {
    test('round trips incomplete instructions', () {
      final p = programOf([
        Rung([createPartial('MOV', '', source: 'N7:0'), createPartial('TON', '', preset: 4, timeBase: TimeBase.centisecond)]),
        Rung([createPartial('SQO', 'B3:0', source: '', mask: '00FFh', offset: '', preset: 3)]),
      ]);
      final back = roundTrip(p);
      final refs = back.incompleteInstructions;
      expect(refs.length, 3);
      final mov = refs[0].instruction;
      expect(mov.operands, {OperandField.source: 'N7:0'});
      final ton = refs[1].instruction;
      expect((ton.timeBase, ton.preset), (TimeBase.centisecond, 4));
      final sqo = refs[2].instruction;
      expect([for (final s in sqo.slots) sqo.textOf(s)], ['B3:0', '00FFh', '?', '?']);
      expect(sqo.preset, 3);
    });

    test('is saved as ? in the unassigned keys', () {
      final json = programToJson(programOf([Rung([createPartial('MOV', '', source: 'N7:0')])]));
      final element = ((json['rungs']! as List).first as Map)['elements'] as List;
      expect(element.first, {'op': 'MOV', 'address': '?', 'source': 'N7:0'});
    });

    test('files without ? load as before, and a bad address in a partial one is an error', () {
      final p = programOf([Rung([Xic('I:0/0'), Ote('O:0/0')])]);
      expect(roundTrip(p).incompleteInstructions, isEmpty);
      final bad = {
        'format': programJsonFormat,
        'version': programJsonVersion,
        'rungs': [
          {
            'elements': [
              {'op': 'MOV', 'address': '?', 'source': 'nonsense'},
            ],
          },
        ],
      };
      expect(() => programFromJson(bad), throwsFormatException);
    });

    test('a complete instruction is not turned incomplete by a round trip', () {
      final back = roundTrip(programOf([Rung([Instruction.create('ADD', 'N7:2', source: 'N7:0', mask: '4')])]));
      expect(back.rungs.first.elements.first, isA<Add>());
    });
  });

  group('RUN', () {
    final p = programOf([
      Rung([Xic('I:0/0'), Ote('O:0/0')]),
      Rung([createPartial('XIC', ''), Ote('O:0/1')]),
      Rung([Xic('I:0/0'), Ote('O:0/2')]),
      Rung([createPartial('MOV', '', source: '1'), createPartial('OTE', '')]),
    ]);

    test('is refused with the rung list', () {
      expect(runRefusal(p),
          'Não é possível entrar em RUN: 3 instruções sem endereço (?) — linhas 1, 3.');
    });

    test('one instruction in a subroutine', () {
      final sub = programOf([Rung([Xic('I:0/0')])], subroutines: {
        4: [Rung([Xic('I:0/0')]), Rung([createPartial('OTU', '')])],
      });
      expect(runRefusal(sub), 'Não é possível entrar em RUN: 1 instrução sem endereço (?) — U:4 linha 1.');
    });

    test('the engine refuses prescan and scan', () {
      final engine = ScanEngine(p);
      expect(engine.prescan, throwsA(isA<StateError>().having((e) => e.message, 'message', contains('linhas 1, 3'))));
      expect(engine.scan, throwsStateError);
    });
  });
}

import 'address.dart';
import 'program.dart';

/// Text shown on screen and written to the JSON file for an operand that has no address yet
/// (RSLogix prints `?`).
const unassignedOperand = '?';

/// The [Instruction.create] argument an operand travels in.
enum OperandField { address, source, mask, offset, extra, extra2 }

/// What an operand must parse as to count as assigned.
enum OperandKind { bit, element, timer, counter, control, word, operand, mask, label, subroutine }

/// One operand an instruction needs: its on-screen [label] (as RSLogix names it), the
/// [Instruction.create] argument it is passed in and what it must parse as.
class OperandSlot {
  const OperandSlot(this.label, this.field, this.kind);

  final String label;
  final OperandField field;
  final OperandKind kind;

  /// Canonical text of [text] for this slot; null when [text] is blank (unassigned).
  /// A bit instruction given a word address (`N7:0`) means bit 0, like the dialog does.
  /// Throws [FormatException] when [text] is not blank and not valid for the slot.
  String? normalize(String text) {
    final t = text.trim();
    if (t.isEmpty || t == unassignedOperand) return null;
    return switch (kind) {
      OperandKind.bit => BitAddress.parse(t.contains('/') ? t : '$t/0').toString(),
      OperandKind.element => ElementAddress.parse(t).toString(),
      OperandKind.timer => ElementAddress.parse(t, only: BitFile.timer).toString(),
      OperandKind.counter => ElementAddress.parse(t, only: BitFile.counter).toString(),
      OperandKind.control => ElementAddress.parse(t, only: BitFile.control).toString(),
      OperandKind.word => WordAddress.parse(t).format(),
      OperandKind.operand => Operand.parse(t).format(),
      OperandKind.mask => Operand.parse(t, mask: true).format(hex: true),
      OperandKind.label => 'Q2:${parseLabel(t)}',
      OperandKind.subroutine => 'U:${parseSubroutine(t)}',
    };
  }
}

const _addr = OperandField.address;
const _src = OperandField.source;
const _mask = OperandField.mask;
const _off = OperandField.offset;
const _ex = OperandField.extra;
const _ex2 = OperandField.extra2;

/// The operands of the instruction [mnemonic], in the order RSLogix shows them; empty for
/// instructions without operands (MCR, TND, SBR, RET) and for unknown mnemonics.
List<OperandSlot> operandSlots(String mnemonic) {
  const sourceAB = [
    OperandSlot('Source A', _src, OperandKind.operand),
    OperandSlot('Source B', _mask, OperandKind.operand),
    OperandSlot('Dest', _addr, OperandKind.word),
  ];
  const sourceDest = [
    OperandSlot('Source', _src, OperandKind.operand),
    OperandSlot('Dest', _addr, OperandKind.word),
  ];
  const compare = [
    OperandSlot('Source A', _addr, OperandKind.word),
    OperandSlot('Source B', _src, OperandKind.operand),
  ];
  String stack(String m) => m.startsWith('F') ? 'FIFO' : 'LIFO';
  return switch (canonicalMnemonic(mnemonic)) {
    'XIC' || 'XIO' || 'OTE' || 'OTL' || 'OTU' || 'ONS' => const [OperandSlot('Address', _addr, OperandKind.bit)],
    'TON' || 'TOF' || 'RTO' => const [OperandSlot('Timer', _addr, OperandKind.timer)],
    'CTU' || 'CTD' => const [OperandSlot('Counter', _addr, OperandKind.counter)],
    'RES' => const [OperandSlot('Address', _addr, OperandKind.element)],
    'MOV' => sourceDest,
    'MVM' => const [
        OperandSlot('Source', _src, OperandKind.operand),
        OperandSlot('Mask', _mask, OperandKind.mask),
        OperandSlot('Dest', _addr, OperandKind.word),
      ],
    'CLR' => const [OperandSlot('Dest', _addr, OperandKind.word)],
    'EQU' || 'NEQ' || 'LES' || 'LEQ' || 'GRT' || 'GEQ' => compare,
    'LIM' => const [
        OperandSlot('Low Lim', _src, OperandKind.operand),
        OperandSlot('Test', _addr, OperandKind.operand),
        OperandSlot('High Lim', _mask, OperandKind.operand),
      ],
    'ADD' || 'SUB' || 'MUL' || 'DIV' || 'AND' || 'OR' || 'XOR' || 'MOD' || 'XPY' => sourceAB,
    'NEG' || 'SQR' || 'NOT' || 'SWP' || 'TOD' || 'FRD' => sourceDest,
    'SCL' => const [
        OperandSlot('Source', _src, OperandKind.operand),
        OperandSlot('Rate [/10000]', _mask, OperandKind.operand),
        OperandSlot('Offset', _off, OperandKind.operand),
        OperandSlot('Dest', _addr, OperandKind.word),
      ],
    'SCP' => const [
        OperandSlot('Input', _src, OperandKind.operand),
        OperandSlot('Input Min', _mask, OperandKind.operand),
        OperandSlot('Input Max', _off, OperandKind.operand),
        OperandSlot('Scaled Min', _ex, OperandKind.operand),
        OperandSlot('Scaled Max', _ex2, OperandKind.operand),
        OperandSlot('Output', _addr, OperandKind.word),
      ],
    'BSL' || 'BSR' => const [
        OperandSlot('File', _addr, OperandKind.word),
        OperandSlot('Control', _mask, OperandKind.control),
        OperandSlot('Bit Addr', _src, OperandKind.bit),
      ],
    final m && ('FFL' || 'LFL') => [
        const OperandSlot('Source', _src, OperandKind.operand),
        OperandSlot(stack(m), _addr, OperandKind.word),
        const OperandSlot('Control', _mask, OperandKind.control),
      ],
    final m && ('FFU' || 'LFU') => [
        OperandSlot(stack(m), _addr, OperandKind.word),
        const OperandSlot('Dest', _src, OperandKind.word),
        const OperandSlot('Control', _mask, OperandKind.control),
      ],
    'SQO' => const [
        OperandSlot('File', _addr, OperandKind.word),
        OperandSlot('Mask', _mask, OperandKind.mask),
        OperandSlot('Dest', _src, OperandKind.word),
        OperandSlot('Control', _off, OperandKind.control),
      ],
    'SQC' => const [
        OperandSlot('File', _addr, OperandKind.word),
        OperandSlot('Mask', _mask, OperandKind.mask),
        OperandSlot('Source', _src, OperandKind.operand),
        OperandSlot('Control', _off, OperandKind.control),
      ],
    'SQL' => const [
        OperandSlot('File', _addr, OperandKind.word),
        OperandSlot('Source', _src, OperandKind.operand),
        OperandSlot('Control', _off, OperandKind.control),
      ],
    'COP' => const [
        OperandSlot('Source', _src, OperandKind.word),
        OperandSlot('Dest', _addr, OperandKind.word),
      ],
    'FLL' => const [
        OperandSlot('Source', _src, OperandKind.operand),
        OperandSlot('Dest', _addr, OperandKind.word),
      ],
    'AVE' => const [
        OperandSlot('File', _addr, OperandKind.word),
        OperandSlot('Dest', _src, OperandKind.word),
        OperandSlot('Control', _off, OperandKind.control),
      ],
    'SRT' => const [
        OperandSlot('File', _addr, OperandKind.word),
        OperandSlot('Control', _off, OperandKind.control),
      ],
    'JMP' || 'LBL' => const [OperandSlot('Label', _addr, OperandKind.label)],
    'JSR' => const [OperandSlot('Subroutine', _addr, OperandKind.subroutine)],
    _ => const [],
  };
}

/// Mnemonic without its alias: `EXPT` is `XPY`, `SWAP` is `SWP`; upper case.
String canonicalMnemonic(String mnemonic) => switch (mnemonic.toUpperCase()) {
      'EXPT' => 'XPY',
      'SWAP' => 'SWP',
      final m => m,
    };

/// Like [Instruction.create], but an operand that is blank (or `?`) is left unassigned and
/// gives an [IncompleteInstruction]. When every operand is given the result is the real
/// instruction, built (and validated) by [Instruction.create].
///
/// An operand that is given but invalid throws [FormatException]; with [dropInvalid] it is
/// left unassigned instead.
Instruction createPartial(
  String mnemonic,
  String address, {
  TimeBase timeBase = TimeBase.second,
  int preset = 0,
  String source = '',
  String mask = '',
  String offset = '',
  String extra = '',
  String extra2 = '',
  bool dropInvalid = false,
}) {
  final texts = {
    OperandField.address: address,
    OperandField.source: source,
    OperandField.mask: mask,
    OperandField.offset: offset,
    OperandField.extra: extra,
    OperandField.extra2: extra2,
  };
  final values = <OperandField, String>{};
  var blank = false;
  for (final slot in operandSlots(mnemonic)) {
    String? value;
    try {
      value = slot.normalize(texts[slot.field]!);
    } on FormatException {
      if (!dropInvalid) rethrow;
    }
    if (value == null) {
      blank = true;
    } else {
      values[slot.field] = value;
    }
  }
  if (!blank) {
    return Instruction.create(
      mnemonic,
      values[OperandField.address] ?? address,
      timeBase: timeBase,
      preset: preset,
      source: values[OperandField.source] ?? source,
      mask: values[OperandField.mask] ?? mask,
      offset: values[OperandField.offset] ?? offset,
      extra: values[OperandField.extra] ?? extra,
      extra2: values[OperandField.extra2] ?? extra2,
    );
  }
  return IncompleteInstruction(canonicalMnemonic(mnemonic), values, timeBase, preset);
}

/// Where an [IncompleteInstruction] sits: program [file] (2 = main, 3 and up = subroutines),
/// 0-based [rung] index in that file (the number shown next to the rung) and the instruction.
class IncompleteRef {
  const IncompleteRef(this.file, this.rung, this.instruction);

  final int file;
  final int rung;
  final IncompleteInstruction instruction;
}

/// Program-level completeness checks.
extension ProgramCompleteness on Program {
  /// Every [IncompleteInstruction] in the main program and the subroutines, in file, rung
  /// and traversal order.
  List<IncompleteRef> get incompleteInstructions => [
        for (final file in [2, ...(subroutines.keys.toList()..sort())])
          for (final (i, rung) in rungsFor(file).indexed)
            for (final ins in _incomplete(rung.elements)) IncompleteRef(file, i, ins),
      ];

  /// Whether rung [rung] of program file [file] holds an incomplete instruction.
  bool isRungIncomplete(int file, int rung) {
    final rungs = rungsFor(file);
    return rung >= 0 && rung < rungs.length && rungs[rung].isIncomplete;
  }
}

extension RungCompleteness on Rung {
  /// Whether the rung holds an [IncompleteInstruction] (branches included).
  bool get isIncomplete => _incomplete(elements).isNotEmpty;
}

Iterable<IncompleteInstruction> _incomplete(List<RungElement> elements) sync* {
  for (final e in elements) {
    switch (e) {
      case IncompleteInstruction():
        yield e;
      case Branch(:final paths):
        for (final path in paths) {
          yield* _incomplete(path);
        }
      case Instruction():
        break;
    }
  }
}

/// pt-BR reason why [program] cannot go to RUN or STEP, or null when it can: RSLogix refuses
/// to verify or download rungs with unassigned operands.
String? runRefusal(Program program) {
  final refs = program.incompleteInstructions;
  if (refs.isEmpty) return null;
  final byFile = <int, Set<int>>{};
  for (final r in refs) {
    byFile.putIfAbsent(r.file, () => {}).add(r.rung);
  }
  String lines(Set<int> rungs) => '${rungs.length == 1 ? 'linha' : 'linhas'} ${rungs.join(', ')}';
  final where = [
    for (final e in byFile.entries) e.key == 2 ? lines(e.value) : 'U:${e.key} ${lines(e.value)}',
  ].join('; ');
  final count = refs.length;
  return 'Não é possível entrar em RUN: $count ${count == 1 ? 'instrução sem endereço' : 'instruções sem endereço'} (?) — $where.';
}

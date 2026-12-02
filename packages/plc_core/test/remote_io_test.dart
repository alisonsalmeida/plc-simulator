import 'package:plc_core/plc_core.dart';
import 'package:test/test.dart';

/// Chassis with the four remote modules in slots 3..6.
ChassisConfig remoteChassis() => ChassisConfig.defaultConfig()
    .setSlot(3, ModuleCatalog.remIb8)
    .setSlot(4, ModuleCatalog.remNi2)
    .setSlot(5, ModuleCatalog.remOb8)
    .setSlot(6, ModuleCatalog.remNo2);

ScanEngine engineFor(List<Rung> rungs, ChassisConfig chassis) =>
    ScanEngine(Program(rungs, chassis: chassis))..prescan();

void main() {
  group('catalog', () {
    test('remote modules are found and flagged', () {
      for (final (n, m) in [
        ('REM-IB8', ModuleCatalog.remIb8),
        ('REM-OB8', ModuleCatalog.remOb8),
        ('REM-NI2', ModuleCatalog.remNi2),
        ('REM-NO2', ModuleCatalog.remNo2),
      ]) {
        expect(ModuleCatalog.find(n), m);
        expect(ModuleCatalog.all, contains(m));
        expect(m.remote, isTrue);
        expect(m.description, contains('remota'));
      }
      expect(ModuleCatalog.ib8.remote, isFalse);
      expect(ModuleCatalog.remIb8.category, ModuleCategory.digitalInput);
      expect(ModuleCatalog.remNi2.analogInputChannels, 2);
    });
  });

  group('one per type', () {
    test('setSlot rejects a second copy, allows replacing the same slot', () {
      final c = ChassisConfig.defaultConfig().setSlot(3, ModuleCatalog.remIb8);
      expect(() => c.setSlot(4, ModuleCatalog.remIb8), throwsArgumentError);
      expect(c.setSlot(3, ModuleCatalog.remIb8).moduleAt(3), ModuleCatalog.remIb8);
      expect(c.setSlot(4, ModuleCatalog.remOb8).moduleAt(4), ModuleCatalog.remOb8);
      expect(c.setSlot(4, ModuleCatalog.ib8).moduleAt(4), ModuleCatalog.ib8);
    });

    test('fromJson rejects duplicates', () {
      final json = ChassisConfig.defaultConfig().toJson();
      final slots = [...(json['slots'] as List)]..[3] = 'REM-NI2'..[4] = 'REM-NI2';
      expect(() => ChassisConfig.fromJson({...json, 'slots': slots}), throwsFormatException);
    });

    test('JSON round trip keeps remote modules', () {
      final c = remoteChassis();
      final back = ChassisConfig.fromJson(c.toJson());
      expect(back.slots, c.slots);
      expect(back.moduleAt(6), ModuleCatalog.remNo2);
    });
  });

  group('addresses', () {
    test('resolve against the mounted remote modules', () {
      final c = remoteChassis();
      expect(BitAddress.parse('I:3/5', chassis: c), BitAddress(BitFile.input, ioElement(BitFile.input, 3, null)!, 5));
      expect(WordAddress.parse('I:4.1', chassis: c).index, ioElement(BitFile.input, 4, 1));
      expect(BitAddress.parse('O:5/7', chassis: c).word, ioElement(BitFile.output, 5, null));
      expect(WordAddress.parse('O:6.0', chassis: c).index, ioElement(BitFile.output, 6, 0));
      expect(c.validateAddressString('I:3/8'), isNotNull);
      expect(c.validateAddressString('I:4.2'), isNotNull);
      expect(c.validateAddressString('O:6.2'), isNotNull);
      expect(c.validateAddressString('O:5/8'), isNotNull);
    });
  });

  group('scan', () {
    test('remote DI bit drives a remote DO', () {
      final e = engineFor([Rung([Xic('I:3/5'), Ote('O:5/7')])], remoteChassis());
      e.scan();
      expect(e.remoteIo.digitalOutputs, 0);
      e.remoteIo.digitalInputs = 0x1FF; // bit 8 is masked out
      e.scan();
      expect(e.remoteIo.digitalOutputs, 0x80);
      e.remoteIo.digitalInputs = 0;
      e.scan();
      expect(e.remoteIo.digitalOutputs, 0);
    });

    test('remote AI moved to remote AO', () {
      final e = engineFor([
        Rung([Mov('I:4.1', 'O:6.0')]),
        Rung([Mov('I:4.0', 'O:6.1')]),
      ], remoteChassis());
      e.remoteIo.analogInputs[0] = 1234;
      e.remoteIo.analogInputs[1] = 32767;
      e.scan();
      expect(e.remoteIo.analogOutputs, [32767, 1234]);
    });

    test('fault zeroes the remote inputs', () {
      final e = engineFor([
        Rung([Xic('I:3/0'), Ote('O:5/0')]),
        Rung([Mov('I:4.0', 'O:6.0')]),
      ], remoteChassis());
      e.remoteIo.digitalInputs = 1;
      e.remoteIo.analogInputs[0] = 500;
      e.scan();
      expect(e.remoteIo.digitalOutputs, 1);
      expect(e.remoteIo.analogOutputs[0], 500);
      e.remoteIo.fault = true;
      e.scan();
      expect(e.remoteIo.digitalOutputs, 0);
      expect(e.remoteIo.analogOutputs[0], 0);
    });

    test('stop clears the remote outputs', () {
      final e = engineFor([Rung([Xic('I:3/0'), Ote('O:5/0')])], remoteChassis());
      e.remoteIo.digitalInputs = 1;
      e.scan();
      expect(e.remoteIo.digitalOutputs, 1);
      e.stop();
      expect(e.remoteIo.digitalOutputs, 0);
    });

    test('modules in other slots, including the legacy analog slots', () {
      final c = ChassisConfig.defaultConfig()
          .setSlot(1, ModuleCatalog.remNi2)
          .setSlot(2, ModuleCatalog.remNo2)
          .setSlot(9, ModuleCatalog.remIb8)
          .setSlot(8, ModuleCatalog.remOb8);
      final e = engineFor([
        Rung([Xic('I:9/2'), Ote('O:8/3')]),
        Rung([Mov('I:1.1', 'O:2.1')]),
      ], c);
      e.remoteIo.digitalInputs = 4;
      e.remoteIo.analogInputs[1] = 777;
      e.scan();
      expect(e.remoteIo.digitalOutputs, 8);
      expect(e.remoteIo.analogOutputs, [0, 777]);
    });

    test('unmounted remote modules are ignored', () {
      final e = engineFor([Rung([Xic('I:0/0'), Ote('O:0/0')])], ChassisConfig.defaultConfig());
      e.remoteIo.digitalInputs = 0xFF;
      e.remoteIo.analogInputs[0] = 5;
      e.scan();
      expect(e.remoteIo.digitalOutputs, 0);
      expect(e.remoteIo.analogOutputs, [0, 0]);
    });
  });
}

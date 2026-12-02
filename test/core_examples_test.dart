import 'package:flutter_test/flutter_test.dart';
import 'package:plc_core/plc_core.dart';
import 'package:plc_simulator/core/examples.dart';

void main() {
  test('remote I/O example scans against a RemoteIoImage', () {
    final example = ladderExamples.firstWhere((e) => e.name.startsWith('E/S remota ESP32'));
    final chassis = example.program.chassis;
    expect(chassis.moduleAt(3), ModuleCatalog.remIb8);
    expect(chassis.moduleAt(4), ModuleCatalog.remOb8);
    expect(chassis.moduleAt(5), ModuleCatalog.remNi2);
    expect(chassis.moduleAt(6), ModuleCatalog.remNo2);

    final engine = ScanEngine(example.program)..prescan();
    final image = engine.remoteIo;
    image.digitalInputs = 0x05; // B1 and B3
    image.analogInputs[0] = 20000;
    engine.scan();
    expect(image.digitalOutputs, 0x05 | 0x10 | 0x20); // LED1, LED3, relay (seal), alarm LED
    expect(image.analogOutputs[0], 20000);

    image.digitalInputs = 0; // seal holds the relay
    image.analogInputs[0] = 1000;
    engine.scan();
    expect(image.digitalOutputs, 0x10);
    expect(image.analogOutputs[0], 1000);

    image.digitalInputs = 0x08; // B4 releases the seal
    engine.scan();
    expect(image.digitalOutputs, 0x08);
  });
}

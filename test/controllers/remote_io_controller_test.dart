import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plc_core/plc_core.dart';
import 'package:plc_simulator/controllers/program.controller.dart';
import 'package:plc_simulator/controllers/remote_io.controller.dart';
import 'package:plc_simulator/controllers/runtime.controller.dart';
import 'package:plc_simulator/models/remote_io_state.model.dart';
import 'package:plc_simulator/services/remote_io_mock.service.dart';

ProviderContainer makeContainer(RemoteIoMockService Function(RemoteIoImage) make) {
  final c = ProviderContainer(
    overrides: [
      remoteIoServiceProvider.overrideWith((ref) {
        final s = make(ref.watch(remoteIoImageProvider));
        ref.onDispose(s.dispose);
        return s;
      }),
    ],
  );
  addTearDown(c.dispose);
  return c;
}

void main() {
  test('lists the simulated port, connects, reports frames and disconnects', () async {
    final c = makeContainer((img) => RemoteIoMockService(image: img, period: const Duration(milliseconds: 5)));
    final ctl = c.read(remoteIoProvider.notifier);
    expect(c.read(remoteIoProvider).status, RemoteIoStatus.disconnected);
    await ctl.refreshPorts();
    expect(c.read(remoteIoProvider).ports, ['SIMULADO']);
    expect(c.read(remoteIoProvider).selectedPort, 'SIMULADO');
    await ctl.connect();
    expect(c.read(remoteIoProvider).status, RemoteIoStatus.connected);
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    expect(c.read(remoteIoProvider).framesPerSecond, greaterThan(0));
    await ctl.disconnect();
    expect(c.read(remoteIoProvider).status, RemoteIoStatus.disconnected);
    expect(c.read(remoteIoImageProvider).digitalInputs, 0);
  });

  test('connect without a selected port does nothing', () async {
    final c = makeContainer((img) => RemoteIoMockService(image: img));
    await c.read(remoteIoProvider.notifier).connect();
    expect(c.read(remoteIoProvider).status, RemoteIoStatus.disconnected);
  });

  test('the runtime scan sees the mock inputs and the mock sees the program outputs', () async {
    late RemoteIoMockService mock;
    final c = makeContainer((img) => mock = RemoteIoMockService(image: img, period: const Duration(milliseconds: 5)));
    c.read(remoteIoServiceProvider); // builds the mock
    mock.digitalPattern = (_) => 0x05;
    mock.setAnalog(0, 1234);
    final notifier = c.read(programProvider.notifier);
    notifier.setChassisSlot(1, ModuleCatalog.remIb8);
    notifier.setChassisSlot(2, ModuleCatalog.remOb8);
    notifier.setChassisSlot(3, ModuleCatalog.remNi2);
    final runtime = c.read(runtimeProvider.notifier);
    c.read(remoteIoProvider.notifier);
    await mock.connect('SIMULADO');
    await Future<void>.delayed(const Duration(milliseconds: 30));
    runtime.step();
    await Future<void>.delayed(Duration.zero);
    final data = c.read(runtimeProvider).data;
    expect(data[BitFile.input]![ioElement(BitFile.input, 1, null)!], 0x05);
    expect(data[BitFile.input]![ioElement(BitFile.input, 3, 0)!], 1234);

    // Reloading the program recreates the ScanEngine; the same image must be re-attached.
    notifier.setChassisSlot(4, ModuleCatalog.remNo2);
    await Future<void>.delayed(Duration.zero);
    c.read(runtimeProvider.notifier).step();
    await Future<void>.delayed(Duration.zero);
    expect(c.read(runtimeProvider).data[BitFile.input]![ioElement(BitFile.input, 1, null)!], 0x05);
    await mock.disconnect();
  });
}

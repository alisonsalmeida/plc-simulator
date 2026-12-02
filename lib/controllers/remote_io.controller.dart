import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:plc_core/plc_core.dart';

import '../interfaces/remote_io.interface.dart';
import '../models/remote_io_state.model.dart';
import '../services/remote_io_mock.service.dart';
import '../services/remote_io_serial.service.dart';

/// Set to true to use the simulated adapter (classes without hardware); the only switch
/// between serial and mock.
const useMockRemoteIo = false;

/// The exchange image shared by the runtime (`ScanEngine.remoteIo`) and the remote I/O service.
final remoteIoImageProvider = Provider<RemoteIoImage>((ref) => RemoteIoImage());

final remoteIoServiceProvider = Provider<IRemoteIoService>((ref) {
  final image = ref.watch(remoteIoImageProvider);
  final IRemoteIoService service = useMockRemoteIo ? RemoteIoMockService(image: image) : RemoteIoSerialService(image: image);
  ref.onDispose(service.dispose);
  return service;
});

class RemoteIoController extends Notifier<RemoteIoState> {
  late IRemoteIoService _service;

  @override
  RemoteIoState build() {
    _service = ref.watch(remoteIoServiceProvider);
    final sub = _service.links.listen((link) => state = state.copyWith(link: link));
    ref.onDispose(sub.cancel);
    return RemoteIoState(link: _service.current);
  }

  /// Re-reads the available ports; keeps the selection when it is still there, otherwise picks
  /// the first port.
  Future<void> refreshPorts() async {
    final ports = await _service.listPorts();
    final keep = state.selectedPort != null && ports.contains(state.selectedPort);
    state = RemoteIoState(
      link: state.link,
      ports: ports,
      selectedPort: keep ? state.selectedPort : (ports.isEmpty ? null : ports.first),
    );
  }

  void selectPort(String port) => state = state.copyWith(selectedPort: port);

  Future<void> connect() async {
    final port = state.selectedPort;
    if (port == null || state.active) return;
    await _service.connect(port);
  }

  Future<void> disconnect() => _service.disconnect();
}

final remoteIoProvider = NotifierProvider<RemoteIoController, RemoteIoState>(RemoteIoController.new);

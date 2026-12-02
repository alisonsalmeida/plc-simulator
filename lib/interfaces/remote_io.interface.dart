import 'package:plc_core/plc_core.dart';

import '../models/remote_io_state.model.dart';

/// Link with the remote I/O adapter (ESP32). The service owns a 20 ms loop: each cycle it
/// sends the latest [image] outputs and publishes the reply into the same [image] inputs and
/// `fault`. The runtime points `ScanEngine.remoteIo` at that very object, so the scan always
/// uses the latest values received (like a remote rack's RPI).
abstract class IRemoteIoService {
  /// The shared exchange image; never replaced during the service's life.
  RemoteIoImage get image;

  RemoteIoLink get current;
  Stream<RemoteIoLink> get links;

  /// Names of the serial ports available now.
  Future<List<String>> listPorts();

  /// Starts talking to [port]; keeps retrying (reconnect) until [disconnect].
  Future<void> connect(String port);

  /// Stops the loop and closes the port; remote inputs go back to 0.
  Future<void> disconnect();

  void dispose();
}

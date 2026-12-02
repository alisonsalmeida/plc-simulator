/// Latest values exchanged with the remote I/O adapter (ESP32), shared between the
/// communication service and the scan engine.
class RemoteIoImage {
  /// Digital inputs received from the adapter (bit n = point n, 8 bits used).
  int digitalInputs = 0;

  /// Analog input counts received from the adapter (0..32767), 2 channels.
  final List<int> analogInputs = List.filled(2, 0);

  /// Digital outputs to send to the adapter (bit n = point n, 8 bits used).
  int digitalOutputs = 0;

  /// Analog output counts to send to the adapter, 2 channels.
  final List<int> analogOutputs = List.filled(2, 0);

  /// True when the adapter is not answering: the engine then reads all remote inputs as 0.
  bool fault = false;
}

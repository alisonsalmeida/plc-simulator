/// Link state with the remote I/O adapter.
enum RemoteIoStatus { disconnected, connecting, connected, fault }

/// What the communication service reports about the link.
class RemoteIoLink {
  const RemoteIoLink({
    this.status = RemoteIoStatus.disconnected,
    this.framesPerSecond = 0,
    this.crcErrors = 0,
    this.lastError,
  });

  final RemoteIoStatus status;
  final int framesPerSecond;
  final int crcErrors;
  final String? lastError;

  @override
  bool operator ==(Object other) =>
      other is RemoteIoLink &&
      other.status == status &&
      other.framesPerSecond == framesPerSecond &&
      other.crcErrors == crcErrors &&
      other.lastError == lastError;

  @override
  int get hashCode => Object.hash(status, framesPerSecond, crcErrors, lastError);
}

/// Everything the chassis row shows: the link plus the port list and selection.
class RemoteIoState {
  const RemoteIoState({
    this.link = const RemoteIoLink(),
    this.ports = const [],
    this.selectedPort,
  });

  final RemoteIoLink link;
  final List<String> ports;
  final String? selectedPort;

  RemoteIoStatus get status => link.status;
  int get framesPerSecond => link.framesPerSecond;
  int get crcErrors => link.crcErrors;
  String? get lastError => link.lastError;

  /// True while a connection is wanted (connecting, connected or in fault).
  bool get active => status != RemoteIoStatus.disconnected;

  RemoteIoState copyWith({RemoteIoLink? link, List<String>? ports, String? selectedPort}) => RemoteIoState(
        link: link ?? this.link,
        ports: ports ?? this.ports,
        selectedPort: selectedPort ?? this.selectedPort,
      );
}

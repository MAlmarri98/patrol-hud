import '../../core/interfaces.dart';

/// Plain text for an adapter error on the Consult screens.
String transportErrorText(TransportError error) => switch (error.kind) {
      TransportErrorKind.notConnected => 'not connected',
      TransportErrorKind.unavailable =>
        'Bluetooth unavailable (${error.unavailable?.name ?? 'unknown'})',
      TransportErrorKind.noSerialCharacteristic => 'no serial characteristic',
      TransportErrorKind.writeFailed => 'write failed: ${error.message ?? ''}',
      TransportErrorKind.openFailed => error.message ?? 'open failed',
      TransportErrorKind.cancelled => 'cancelled',
    };

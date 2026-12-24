// elm_result.dart. Swift's Result<Value, ELMError> for the calls that must not throw.

import '../interfaces.dart';

sealed class ELMResult<T extends Object> {
  const ELMResult();
}

class ELMSuccess<T extends Object> extends ELMResult<T> {
  const ELMSuccess(this.value);

  final T value;
}

class ELMFailure<T extends Object> extends ELMResult<T> {
  const ELMFailure(this.error);

  final ELMError error;
}

extension TransportErrorDetail on TransportError {
  /// Short readable text for failure messages.
  String get detail => switch (kind) {
        TransportErrorKind.notConnected => 'not connected',
        TransportErrorKind.unavailable =>
          'Bluetooth unavailable (${unavailable?.name ?? 'unknown'})',
        TransportErrorKind.noSerialCharacteristic => 'no serial characteristic',
        TransportErrorKind.writeFailed => 'write failed: ${message ?? ''}',
        TransportErrorKind.openFailed => message ?? 'open failed',
        TransportErrorKind.cancelled => 'cancelled',
      };
}

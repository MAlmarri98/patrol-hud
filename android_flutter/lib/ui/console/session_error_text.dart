import '../../core/interfaces.dart';
import '../trips/trip_format.dart';

/// Plain words for a failed request to the car.
String sessionErrorText(Object error) {
  if (error is RawRejection) return rawRejectionText(error);
  if (error is ELMError) return 'Adapter error: ${elmErrorText(error)}';
  if (error is! SessionError) return errorText(error);
  switch (error.kind) {
    case SessionErrorKind.notReady:
      return 'Not connected. Start a session or Demo first.';
    case SessionErrorKind.noData:
      return 'NO DATA';
    case SessionErrorKind.elm:
      final ELMError? elm = error.elm;
      return elm == null
          ? 'Adapter error'
          : 'Adapter error: ${elmErrorText(elm)}';
    case SessionErrorKind.rejected:
      return rawRejectionText(error.rejection ?? const RawMalformed());
  }
}

String elmErrorText(ELMError error) => switch (error.kind) {
      ELMErrorKind.timeout => 'no answer in time',
      ELMErrorKind.disconnected => 'disconnected',
      ELMErrorKind.transport => 'connection problem',
      ELMErrorKind.stoppedTwice => 'the adapter stopped twice',
    };

String rawRejectionText(RawRejection rejection) => switch (rejection) {
      RawWriteService(service: final int service) =>
        'Blocked: service ${service.toRadixString(16).toUpperCase().padLeft(2, '0')} '
            'can write to the car.',
      RawForbiddenAT(command: final String command) =>
        'Blocked: $command is not allowed here.',
      RawClearUseDedicatedFlow() => 'Blocked: use Fault Codes to clear codes.',
      RawMalformed() => 'Rejected: not a valid command.',
    };

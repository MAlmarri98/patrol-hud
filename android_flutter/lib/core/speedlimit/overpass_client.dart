import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import '../interfaces.dart';
import 'speed_limit.dart';

extension OverpassOutcomeText on OverpassOutcome {
  /// Text for the Diagnostics lines.
  String get text => switch (kind) {
        OverpassOutcomeKind.ok => 'OK, ${number ?? 0} roads',
        OverpassOutcomeKind.http => 'HTTP ${number ?? 0}',
        OverpassOutcomeKind.timeout => 'timeout',
        OverpassOutcomeKind.offline => 'offline',
        OverpassOutcomeKind.failed => 'failed (${message ?? 'error'})',
        OverpassOutcomeKind.invalidResponse => 'invalid response',
      };
}

/// Why one server gave no usable answer.
class OverpassFetchError implements Exception {
  const OverpassFetchError(this.outcome, {this.detail});

  OverpassFetchError.http(int status)
      : this(OverpassOutcome(OverpassOutcomeKind.http, number: status));

  const OverpassFetchError.timeout()
      : this(const OverpassOutcome(OverpassOutcomeKind.timeout));

  const OverpassFetchError.offline()
      : this(const OverpassOutcome(OverpassOutcomeKind.offline));

  const OverpassFetchError.invalidResponse(String why)
      : this(
          const OverpassOutcome(OverpassOutcomeKind.invalidResponse),
          detail: why,
        );

  OverpassFetchError.failed(String message)
      : this(OverpassOutcome(OverpassOutcomeKind.failed, message: message));

  final OverpassOutcome outcome;

  /// Reason of an invalid response.
  final String? detail;

  String get text {
    final String? why = detail;
    return why == null ? outcome.text : '${outcome.text} ($why)';
  }

  @override
  String toString() => text;
}

sealed class OverpassResultKind {
  const OverpassResultKind();
}

class OverpassData extends OverpassResultKind {
  const OverpassData(this.data, this.serverHost);

  final Uint8List data;
  final String serverHost;
}

class OverpassFailed extends OverpassResultKind {
  const OverpassFailed(this.outcome);

  final OverpassOutcome outcome;
}

class OverpassThrottled extends OverpassResultKind {
  const OverpassThrottled();
}

class OverpassClientResult {
  const OverpassClientResult(this.kind, {required this.errors, this.nextRetry});

  final OverpassResultKind kind;

  /// Last error of each server that is failing, in server order.
  final List<OverpassServerError> errors;
  final DateTime? nextRetry;
}

/// Asks the Overpass servers one after the other until one gives a valid
/// answer. The server that worked last is asked first the next time; a
/// failing server is left alone for its own waiting time.
class OverpassClient {
  OverpassClient({
    required this.fetch,
    required this.clock,
    List<Uri>? servers,
    double minInterval = 10,
  })  : servers = servers ?? defaultServers,
        _global = RequestThrottle(minInterval: minInterval),
        _throttles = <RequestThrottle>[
          for (int i = 0; i < (servers ?? defaultServers).length; i++)
            RequestThrottle(minInterval: minInterval),
        ];

  static final List<Uri> defaultServers = <Uri>[
    Uri.parse('https://overpass-api.de/api/interpreter'),
    Uri.parse('https://overpass.private.coffee/api/interpreter'),
    Uri.parse('https://overpass.kumi.systems/api/interpreter'),
    Uri.parse('https://maps.mail.ru/osm/tools/overpass/api/interpreter'),
  ];

  final HttpPost fetch;
  final DateTime Function() clock;
  final List<Uri> servers;

  final RequestThrottle _global;
  final List<RequestThrottle> _throttles;
  final Map<int, OverpassFetchError> _lastErrors = <int, OverpassFetchError>{};
  int _preferred = 0;

  String? get preferredHost =>
      servers.isEmpty ? null : servers[_preferred].host;

  List<OverpassServerError> get _errorList => <OverpassServerError>[
        for (int i = 0; i < servers.length; i++)
          if (_lastErrors[i] case final OverpassFetchError error)
            OverpassServerError(servers[i].host, error.text),
      ];

  Future<OverpassClientResult> request(
    String body, {
    CancelToken? cancel,
  }) async {
    if (servers.isEmpty) {
      return const OverpassClientResult(
        OverpassFailed(
          OverpassOutcome(OverpassOutcomeKind.failed, message: 'no servers'),
        ),
        errors: <OverpassServerError>[],
      );
    }
    if (!_global.canRequest(clock())) {
      return OverpassClientResult(
        const OverpassThrottled(),
        errors: _errorList,
        nextRetry: _global.nextAllowed,
      );
    }
    final List<int> order = <int>[
      _preferred,
      for (int i = 0; i < servers.length; i++)
        if (i != _preferred) i,
    ];
    OverpassOutcome? lastOutcome;
    for (final int index in order) {
      if (!_throttles[index].canRequest(clock())) {
        continue;
      }
      OverpassFetchError error;
      try {
        final Uint8List data = await _fetchValid(servers[index], body);
        if (cancel?.isCancelled ?? false) {
          return _cancelled();
        }
        final DateTime now = clock();
        _throttles[index].recordSuccess(now);
        _global.recordSuccess(now);
        _lastErrors.remove(index);
        _preferred = index;
        return OverpassClientResult(
          OverpassData(data, servers[index].host),
          errors: _errorList,
          nextRetry: _global.nextAllowed,
        );
      } on OverpassFetchError catch (failure) {
        error = failure;
      }
      if (cancel?.isCancelled ?? false) {
        return _cancelled();
      }
      lastOutcome = error.outcome;
      _lastErrors[index] = error;
      _throttles[index].recordFailure(clock());
      if (error.outcome.kind == OverpassOutcomeKind.offline) {
        break;
      }
    }
    final OverpassOutcome? outcome = lastOutcome;
    return OverpassClientResult(
      outcome == null ? const OverpassThrottled() : OverpassFailed(outcome),
      errors: _errorList,
      nextRetry: _earliestRetry(),
    );
  }

  OverpassClientResult _cancelled() => OverpassClientResult(
        const OverpassFailed(
          OverpassOutcome(OverpassOutcomeKind.failed, message: 'cancelled'),
        ),
        errors: _errorList,
      );

  DateTime? _earliestRetry() {
    DateTime? earliest;
    for (final RequestThrottle throttle in _throttles) {
      final DateTime? next = throttle.nextAllowed;
      final DateTime? before = earliest;
      if (next != null && (before == null || next.isBefore(before))) {
        earliest = next;
      }
    }
    return earliest;
  }

  Future<Uint8List> _fetchValid(Uri server, String body) async {
    final ({int status, Uint8List body}) reply;
    try {
      reply = await fetch(server, body);
    } on OverpassFetchError {
      rethrow;
    } on TimeoutException {
      throw const OverpassFetchError.timeout();
    } on SocketException {
      throw const OverpassFetchError.offline();
    } on Object {
      throw OverpassFetchError.failed('error');
    }
    if (reply.status < 200 || reply.status > 299) {
      throw OverpassFetchError.http(reply.status);
    }
    final String? why = OverpassCodec.validationFailure(reply.body);
    if (why != null) {
      throw OverpassFetchError.invalidResponse(why);
    }
    return reply.body;
  }
}

// interfaces.dart. The shared contract of the Android port. Pure Dart: never import Flutter here.
//
// Owner: architect. Developers import this file and do not edit it; ask for a change instead.
// It holds plain data types and abstract interfaces only. Behaviour (parsers, reducers, JSON,
// defaults, fuel maths) lives in the module files listed in docs/ANDROID_PLAN.md.
// Names follow the Swift sources so both apps can be searched with the same words.
//
// Conventions
// - Data types are immutable. Change them with copyWith or a function that returns a new value.
// - Dates are DateTime; a UUID is an upper-case String.
// - Streams marked "single" are single-subscription and buffered: created once, one listener.
//   Streams marked "broadcast" may have many listeners and do not replay old events.

import 'dart:typed_data';

// ---------------------------------------------------------------------------
// Basics
// ---------------------------------------------------------------------------

/// Value equality for data types (lists, sets and maps are compared by content).
abstract class Value {
  const Value();

  List<Object?> get props;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Value &&
          other.runtimeType == runtimeType &&
          deepEquals(props, other.props));

  @override
  int get hashCode => Object.hash(runtimeType, deepHash(props));

  @override
  String toString() => '$runtimeType$props';
}

bool deepEquals(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!deepEquals(a[i], b[i])) return false;
    }
    return true;
  }
  if (a is Set && b is Set) return a.length == b.length && a.containsAll(b);
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final key in a.keys) {
      if (!b.containsKey(key) || !deepEquals(a[key], b[key])) return false;
    }
    return true;
  }
  return a == b;
}

int deepHash(Object? value) {
  if (value is List) return Object.hashAll(value.map(deepHash));
  if (value is Set) return Object.hashAllUnordered(value.map(deepHash));
  if (value is Map) {
    return Object.hashAllUnordered(
      value.entries.map((e) => Object.hash(deepHash(e.key), deepHash(e.value))),
    );
  }
  return value.hashCode;
}

/// Same methods as Flutter's Listenable, so a ChangeNotifier can implement it without this file
/// importing Flutter.
abstract interface class Observable {
  void addListener(void Function() listener);
  void removeListener(void Function() listener);
}

/// Injectable clock. SystemTimeSource and ManualTimeSource are in core/pid/core_types.dart.
/// Core code never calls DateTime.now(), Future.delayed or Timer directly.
abstract interface class TimeSource {
  DateTime now();

  /// Completes after [duration]. Throws [CancelledException] when [cancel] is cancelled first.
  Future<void> sleep(Duration duration, {CancelToken? cancel});
}

/// Replaces Swift task cancellation.
class CancelToken {
  bool _cancelled = false;
  final List<void Function()> _callbacks = [];

  bool get isCancelled => _cancelled;

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    final callbacks = List<void Function()>.of(_callbacks);
    _callbacks.clear();
    for (final callback in callbacks) {
      callback();
    }
  }

  /// Runs [callback] on cancel (at once when already cancelled). Returns a function that removes it.
  void Function() onCancel(void Function() callback) {
    if (_cancelled) {
      callback();
      return () {};
    }
    _callbacks.add(callback);
    return () {
      _callbacks.remove(callback);
    };
  }

  void throwIfCancelled() {
    if (_cancelled) throw const CancelledException();
  }
}

class CancelledException implements Exception {
  const CancelledException();
}

enum LogLevel { debug, info, warning, error }

enum LogCategory { transport, elm, session, alert, trip }

class LogEntry extends Value {
  const LogEntry(this.date, this.level, this.category, this.message);

  final DateTime date;
  final LogLevel level;
  final LogCategory category;
  final String message;

  @override
  List<Object?> get props => [date, level, category, message];
}

abstract interface class LogSink {
  void log(LogEntry entry);
}

/// Swift ClosedRange<Double>.
class NumRange extends Value {
  const NumRange(this.min, this.max);

  final double min;
  final double max;

  bool contains(double v) => v >= min && v <= max;
  double clamp(double v) => v < min ? min : (v > max ? max : v);

  @override
  List<Object?> get props => [min, max];
}

// ---------------------------------------------------------------------------
// Metrics and readings
// ---------------------------------------------------------------------------

class PID extends Value {
  const PID(this.mode, this.code);

  final int mode;
  final int code;

  /// "010C" style, upper case.
  String get command => (mode.toRadixString(16).padLeft(2, '0') +
          code.toRadixString(16).padLeft(2, '0'))
      .toUpperCase();

  @override
  List<Object?> get props => [mode, code];
}

enum MetricID {
  rpm,
  coolant,
  speed,
  voltage,
  load,
  intakeTemp,
  throttle,
  maf,
  timing,
  stft1,
  ltft1,
  oilTemp,
  boost,
  baro,
}

sealed class MetricKey extends Value {
  const MetricKey();
}

class StandardMetric extends MetricKey {
  const StandardMetric(this.id);

  final MetricID id;

  @override
  List<Object?> get props => [id];
}

class CustomMetric extends MetricKey {
  const CustomMetric(this.uuid);

  /// Upper-case UUID string.
  final String uuid;

  @override
  List<Object?> get props => [uuid];
}

enum PollClass { fast, medium, slow, verySlow }

class Sample extends Value {
  const Sample(this.key, this.value, this.date);

  final MetricKey key;
  final double value;
  final DateTime date;

  @override
  List<Object?> get props => [key, value, date];
}

enum ReadingStatus { fresh, stale, unsupported, missing }

class Reading extends Value {
  const Reading({this.value, this.date, required this.status});

  static const Reading missing = Reading(status: ReadingStatus.missing);

  final double? value;
  final DateTime? date;
  final ReadingStatus status;

  @override
  List<Object?> get props => [value, date, status];
}

enum EngineStatus { running, off, unknown }

enum Scenario { coldStart, idle, driving, overheating, lowVoltage, disconnection }

enum ConnectionStatus { demo, disconnected, connecting, connected, polling }

enum AlertLevel { none, warning, critical }

enum RPMBand { idle, cruise, high }

enum DTCKind { stored, pending }

class DTC extends Value {
  const DTC(this.code, this.kind);

  final String code;
  final DTCKind kind;

  @override
  List<Object?> get props => [code, kind];
}

/// The formula is kept as text; core/pid/formula_expression.dart parses it.
class CustomPID extends Value {
  const CustomPID({
    required this.id,
    required this.name,
    required this.unit,
    this.header,
    required this.command,
    this.dataOffset = 0,
    required this.formula,
    required this.range,
    this.pollClass = PollClass.slow,
    this.enabled = true,
  });

  final String id;
  final String name;
  final String unit;
  final String? header;
  final String command;
  final int dataOffset;
  final String formula;
  final NumRange range;
  final PollClass pollClass;
  final bool enabled;

  @override
  List<Object?> get props => [
        id,
        name,
        unit,
        header,
        command,
        dataOffset,
        formula,
        range,
        pollClass,
        enabled,
      ];
}

// ---------------------------------------------------------------------------
// Transport
// ---------------------------------------------------------------------------

enum TransportUnavailable { bluetoothOff, unauthorized, unsupported, noAdapterSelected }

sealed class TransportState extends Value {
  const TransportState();

  @override
  List<Object?> get props => const [];
}

class TransportIdle extends TransportState {
  const TransportIdle();
}

class TransportConnecting extends TransportState {
  const TransportConnecting();
}

class TransportConnected extends TransportState {
  const TransportConnected(this.name);

  final String name;

  @override
  List<Object?> get props => [name];
}

class TransportDisconnected extends TransportState {
  const TransportDisconnected([this.reason]);

  final String? reason;

  @override
  List<Object?> get props => [reason];
}

class TransportIsUnavailable extends TransportState {
  const TransportIsUnavailable(this.why);

  final TransportUnavailable why;

  @override
  List<Object?> get props => [why];
}

enum TransportErrorKind {
  notConnected,
  unavailable,
  noSerialCharacteristic,
  writeFailed,
  openFailed,
  cancelled,
}

class TransportError extends Value implements Exception {
  const TransportError(this.kind, {this.message, this.unavailable});

  final TransportErrorKind kind;

  /// For writeFailed and openFailed.
  final String? message;

  /// For kind unavailable.
  final TransportUnavailable? unavailable;

  @override
  List<Object?> get props => [kind, message, unavailable];
}

/// Byte pipe to an ELM327: BLE, Bluetooth Classic, simulator or test mock.
abstract interface class OBDTransport {
  /// Single. Created once and kept across reconnects.
  Stream<TransportState> get states;

  /// Single. Raw bytes in arrival order, never merged or dropped.
  Stream<Uint8List> get inbound;

  /// Completes when the serial link is ready. May wait for ever for an absent adapter; close()
  /// makes it throw TransportErrorKind.cancelled.
  Future<void> open();

  Future<void> close();

  /// Splits into link-size chunks itself. Writes keep their call order.
  Future<void> send(List<int> bytes);
}

enum AdapterKind { ble, classic }

/// The chosen adapter. UUIDs are the last working BLE link (null for Classic).
class AdapterRecord extends Value {
  const AdapterRecord({
    required this.id,
    required this.name,
    required this.kind,
    this.serviceUUID,
    this.writeUUID,
    this.notifyUUID,
  });

  /// Android device address.
  final String id;
  final String name;
  final AdapterKind kind;
  final String? serviceUUID;
  final String? writeUUID;
  final String? notifyUUID;

  @override
  List<Object?> get props =>
      [id, name, kind, serviceUUID, writeUUID, notifyUUID];
}

class DiscoveredAdapter extends Value {
  const DiscoveredAdapter({
    required this.id,
    this.name,
    required this.kind,
    this.rssi,
    this.isPaired = false,
    this.looksLikeOBD = false,
  });

  final String id;
  final String? name;
  final AdapterKind kind;
  final int? rssi;
  final bool isPaired;
  final bool looksLikeOBD;

  @override
  List<Object?> get props => [id, name, kind, rssi, isPaired, looksLikeOBD];
}

/// Adapter list of the Settings and Diagnostics pickers: paired Classic devices plus BLE scan hits.
abstract interface class AdapterScanner implements Observable {
  /// OBD-looking first, then by signal.
  List<DiscoveredAdapter> get adapters;
  bool get isScanning;

  /// Set when Bluetooth is off or not allowed.
  TransportUnavailable? get problem;

  /// Android 11 and older: a scan needs the location permission and the Location switch.
  bool get scanNeedsLocation;

  /// Asks for the Bluetooth permission when needed.
  Future<void> start();
  Future<void> stop();
}

abstract interface class TransportFactory {
  /// A null [adapter] gives a transport whose open() reports noAdapterSelected.
  /// [onResolved] delivers the record with the UUIDs that worked; save it without a restart.
  OBDTransport create(
    AdapterRecord? adapter, {
    required void Function(AdapterRecord resolved) onResolved,
  });
}

// ---------------------------------------------------------------------------
// OBD session
// ---------------------------------------------------------------------------

/// Order gives the ELM number: auto = 0 ... can29_250 = 9.
enum OBDProtocol {
  auto,
  j1850pwm,
  j1850vpw,
  iso9141,
  kwpSlow,
  kwpFast,
  can11x500,
  can29x500,
  can11x250,
  can29x250,
}

class SessionSettings extends Value {
  const SessionSettings({
    this.rememberedProtocol,
    this.customPIDs = const [],
    this.disabledMetrics = const {},
    this.preferredProtocol,
  });

  final OBDProtocol? rememberedProtocol;
  final List<CustomPID> customPIDs;
  final Set<MetricKey> disabledMetrics;

  /// From the vehicle profile; never saved.
  final OBDProtocol? preferredProtocol;

  SessionSettings copyWith({
    OBDProtocol? rememberedProtocol,
    bool forgetProtocol = false,
    List<CustomPID>? customPIDs,
    Set<MetricKey>? disabledMetrics,
    OBDProtocol? preferredProtocol,
    bool clearPreferred = false,
  }) =>
      SessionSettings(
        rememberedProtocol: forgetProtocol
            ? null
            : (rememberedProtocol ?? this.rememberedProtocol),
        customPIDs: customPIDs ?? this.customPIDs,
        disabledMetrics: disabledMetrics ?? this.disabledMetrics,
        preferredProtocol: clearPreferred
            ? null
            : (preferredProtocol ?? this.preferredProtocol),
      );

  @override
  List<Object?> get props =>
      [rememberedProtocol, customPIDs, disabledMetrics, preferredProtocol];
}

sealed class SessionState extends Value {
  const SessionState();

  @override
  List<Object?> get props => const [];
}

class SessionIdle extends SessionState {
  const SessionIdle();
}

class SessionConnecting extends SessionState {
  const SessionConnecting();
}

class SessionInitializing extends SessionState {
  const SessionInitializing(this.step);

  final String step;

  @override
  List<Object?> get props => [step];
}

class SessionNegotiating extends SessionState {
  const SessionNegotiating([this.trying]);

  final OBDProtocol? trying;

  @override
  List<Object?> get props => [trying];
}

class SessionDiscovering extends SessionState {
  const SessionDiscovering();
}

class SessionPolling extends SessionState {
  const SessionPolling();
}

class SessionWaitingForECU extends SessionState {
  const SessionWaitingForECU(this.retryIn);

  final Duration retryIn;

  @override
  List<Object?> get props => [retryIn];
}

class SessionReconnecting extends SessionState {
  const SessionReconnecting(this.attempt, this.retryIn);

  final int attempt;
  final Duration retryIn;

  @override
  List<Object?> get props => [attempt, retryIn];
}

class SessionUnavailable extends SessionState {
  const SessionUnavailable(this.why);

  final TransportUnavailable why;

  @override
  List<Object?> get props => [why];
}

enum VoltageSource { pid0142, atrv, none }

class Diagnostics extends Value {
  const Diagnostics({
    this.adapterName,
    this.elmVersion,
    this.protocolDescription,
    this.voltageSource = VoltageSource.none,
    this.totalRateHz = 0,
    this.rateHz = const {},
    this.supported = const {},
    this.timeouts = 0,
    this.noData = 0,
    this.lastError,
  });

  final String? adapterName;
  final String? elmVersion;
  final String? protocolDescription;
  final VoltageSource voltageSource;
  final double totalRateHz;
  final Map<MetricKey, double> rateHz;
  final Set<PID> supported;
  final int timeouts;
  final int noData;
  final String? lastError;

  @override
  List<Object?> get props => [
        adapterName,
        elmVersion,
        protocolDescription,
        voltageSource,
        totalRateHz,
        rateHz,
        supported,
        timeouts,
        noData,
        lastError,
      ];
}

sealed class SessionEvent extends Value {
  const SessionEvent();
}

class StateEvent extends SessionEvent {
  const StateEvent(this.state);

  final SessionState state;

  @override
  List<Object?> get props => [state];
}

class SampleEvent extends SessionEvent {
  const SampleEvent(this.sample);

  final Sample sample;

  @override
  List<Object?> get props => [sample];
}

class UnsupportedEvent extends SessionEvent {
  const UnsupportedEvent(this.key);

  final MetricKey key;

  @override
  List<Object?> get props => [key];
}

class DiagnosticsEvent extends SessionEvent {
  const DiagnosticsEvent(this.diagnostics);

  final Diagnostics diagnostics;

  @override
  List<Object?> get props => [diagnostics];
}

class ProtocolLearnedEvent extends SessionEvent {
  const ProtocolLearnedEvent(this.protocol);

  final OBDProtocol protocol;

  @override
  List<Object?> get props => [protocol];
}

class LogEvent extends SessionEvent {
  const LogEvent(this.entry);

  final LogEntry entry;

  @override
  List<Object?> get props => [entry];
}

/// Why RawCommandPolicy refused a command.
sealed class RawRejection extends Value implements Exception {
  const RawRejection();

  @override
  List<Object?> get props => const [];
}

class RawWriteService extends RawRejection {
  const RawWriteService(this.service);

  final int service;

  @override
  List<Object?> get props => [service];
}

class RawForbiddenAT extends RawRejection {
  const RawForbiddenAT(this.command);

  final String command;

  @override
  List<Object?> get props => [command];
}

class RawClearUseDedicatedFlow extends RawRejection {
  const RawClearUseDedicatedFlow();
}

class RawMalformed extends RawRejection {
  const RawMalformed();
}

enum ELMErrorKind { timeout, disconnected, transport, stoppedTwice }

class ELMError extends Value implements Exception {
  const ELMError(this.kind, [this.transport]);

  final ELMErrorKind kind;
  final TransportError? transport;

  @override
  List<Object?> get props => [kind, transport];
}

enum SessionErrorKind { notReady, rejected, elm, noData }

class SessionError extends Value implements Exception {
  const SessionError(this.kind, {this.rejection, this.elm});

  final SessionErrorKind kind;
  final RawRejection? rejection;
  final ELMError? elm;

  @override
  List<Object?> get props => [kind, rejection, elm];
}

enum ClearDTCErrorKind { engineRunning, engineStateUnknown, notConfirmed, failed }

class ClearDTCError extends Value implements Exception {
  const ClearDTCError(this.kind, [this.message]);

  final ClearDTCErrorKind kind;
  final String? message;

  @override
  List<Object?> get props => [kind, message];
}

/// Standard OBD-II session. Implementation: LiveOBDSession in core/elm/obd_session.dart with
/// constructor LiveOBDSession({required OBDTransport transport, required SessionSettings settings,
/// required TimeSource time}).
abstract interface class OBDSession {
  /// Single.
  Stream<SessionEvent> get events;

  void start();
  Future<void> stop();
  void setPollFocus(MetricKey? key);
  void update(SessionSettings settings);

  /// These throw [SessionError].
  Future<List<DTC>> readDTCs();
  Future<String> sendRaw(String text);
  void setConsoleMode(bool on);

  /// Throws [ClearDTCError]. The only path to service 04.
  Future<void> clearDTCs({required bool confirmed});
}

// ---------------------------------------------------------------------------
// Nissan Consult II session (read-only)
// ---------------------------------------------------------------------------

enum ConsultIIConfidence { confirmed, verifyOnDrive, unconfirmed }

class ConsultIIRow extends Value {
  const ConsultIIRow({
    required this.id,
    this.rawHex = '',
    this.rawDecimal,
    this.label = '',
    this.candidateValue,
    this.unit = '',
    this.confidence = ConsultIIConfidence.unconfirmed,
    this.lastUpdate,
    this.sampleCount = 0,
    this.status = '',
  });

  /// 16-bit local ID, for example 0x1201.
  final int id;
  final String rawHex;
  final int? rawDecimal;
  final String label;
  final double? candidateValue;
  final String unit;
  final ConsultIIConfidence confidence;
  final DateTime? lastUpdate;
  final int sampleCount;
  final String status;

  @override
  List<Object?> get props => [
        id,
        rawHex,
        rawDecimal,
        label,
        candidateValue,
        unit,
        confidence,
        lastUpdate,
        sampleCount,
        status,
      ];
}

sealed class ConsultIIState extends Value {
  const ConsultIIState();

  @override
  List<Object?> get props => const [];
}

class ConsultIdle extends ConsultIIState {
  const ConsultIdle();
}

class ConsultConnecting extends ConsultIIState {
  const ConsultConnecting();
}

class ConsultRunning extends ConsultIIState {
  const ConsultRunning();
}

class ConsultFailed extends ConsultIIState {
  const ConsultFailed(this.why);

  final String why;

  @override
  List<Object?> get props => [why];
}

/// Implementation: ConsultIISession in core/elm/consult_ii_live.dart with constructor
/// ConsultIISession({required OBDTransport transport, required TimeSource time,
/// List<int>? fastIDs, List<int>? slowIDs, List<int>? onceIDs}).
abstract interface class ConsultSession {
  /// Single.
  Stream<List<ConsultIIRow>> get updates;

  /// Single.
  Stream<ConsultIIState> get stateStream;

  void start();
  Future<void> stop();
  void setPollIDs({
    required List<int> fast,
    required List<int> slow,
    List<int>? once,
    List<int> timed = const [],
    List<int> background = const [],
  });
  Set<int> refusedIDs();
  double? requestRate();
  ({List<int> fast, List<int> slow}) pollLists();
  List<ConsultIIRow> snapshot();
  String tableText();
}

// ---------------------------------------------------------------------------
// Vehicle state, alerts, trips, fuel, acceleration
// ---------------------------------------------------------------------------

class ThresholdRule extends Value {
  const ThresholdRule({
    required this.id,
    required this.metric,
    this.warnAbove,
    this.critAbove,
    this.warnBelow,
    this.critBelow,
    this.requiresEngineRunning = false,
    this.hysteresis = 0,
    this.isGenericDefault = false,
  });

  final String id;
  final MetricKey metric;
  final double? warnAbove;
  final double? critAbove;
  final double? warnBelow;
  final double? critBelow;
  final bool requiresEngineRunning;
  final double hysteresis;
  final bool isGenericDefault;

  @override
  List<Object?> get props => [
        id,
        metric,
        warnAbove,
        critAbove,
        warnBelow,
        critBelow,
        requiresEngineRunning,
        hysteresis,
        isGenericDefault,
      ];
}

class AlertSettings extends Value {
  const AlertSettings({
    required this.rules,
    this.consecutiveSamples = 3,
    this.renotifyAfter = const Duration(seconds: 300),
  });

  final List<ThresholdRule> rules;
  final int consecutiveSamples;
  final Duration renotifyAfter;

  @override
  List<Object?> get props => [rules, consecutiveSamples, renotifyAfter];
}

class ActiveAlert extends Value {
  const ActiveAlert({
    required this.id,
    required this.metric,
    required this.level,
    required this.value,
    required this.since,
  });

  final String id;
  final MetricKey metric;
  final AlertLevel level;
  final double value;
  final DateTime since;

  @override
  List<Object?> get props => [id, metric, level, value, since];
}

sealed class AlertTransition extends Value {
  const AlertTransition();
}

class AlertRaised extends AlertTransition {
  const AlertRaised(this.alert);

  final ActiveAlert alert;

  @override
  List<Object?> get props => [alert];
}

class AlertEscalated extends AlertTransition {
  const AlertEscalated(this.alert);

  final ActiveAlert alert;

  @override
  List<Object?> get props => [alert];
}

class AlertCleared extends AlertTransition {
  const AlertCleared(this.id);

  final String id;

  @override
  List<Object?> get props => [id];
}

class VehicleSnapshot extends Value {
  const VehicleSnapshot({
    this.readings = const {},
    this.engine = EngineStatus.unknown,
    this.connection = ConnectionStatus.disconnected,
    this.alerts = const [],
    this.maxAlert = AlertLevel.none,
    required this.updated,
  });

  final Map<MetricKey, Reading> readings;
  final EngineStatus engine;
  final ConnectionStatus connection;
  final List<ActiveAlert> alerts;
  final AlertLevel maxAlert;
  final DateTime updated;

  Reading reading(MetricKey key) => readings[key] ?? Reading.missing;
  Reading standard(MetricID id) => reading(StandardMetric(id));

  @override
  List<Object?> get props =>
      [readings, engine, connection, alerts, maxAlert, updated];
}

abstract interface class SnapshotSink {
  void publish(VehicleSnapshot snapshot, List<AlertTransition> transitions);
}

class TripRow extends Value {
  const TripRow(this.date, this.values);

  final DateTime date;
  final Map<MetricKey, double> values;

  @override
  List<Object?> get props => [date, values];
}

class TripSummary extends Value {
  const TripSummary({
    this.duration = Duration.zero,
    this.distanceKm,
    this.maxRPM,
    this.maxCoolant,
    this.minVoltage,
    this.fuelLiters,
    this.avgLitersPer100,
  });

  final Duration duration;
  final double? distanceKm;
  final double? maxRPM;
  final double? maxCoolant;
  final double? minVoltage;
  final double? fuelLiters;
  final double? avgLitersPer100;

  @override
  List<Object?> get props => [
        duration,
        distanceKm,
        maxRPM,
        maxCoolant,
        minVoltage,
        fuelLiters,
        avgLitersPer100,
      ];
}

class Trip extends Value {
  const Trip({
    required this.id,
    required this.start,
    this.end,
    this.rows = const [],
    this.summary = const TripSummary(),
  });

  final String id;
  final DateTime start;
  final DateTime? end;
  final List<TripRow> rows;
  final TripSummary summary;

  @override
  List<Object?> get props => [id, start, end, rows, summary];
}

class TripSummaryRef extends Value {
  const TripSummaryRef(this.id, this.start, this.summary);

  final String id;
  final DateTime start;
  final TripSummary summary;

  @override
  List<Object?> get props => [id, start, summary];
}

/// Implementation: FileTripStore in core/vehicle/trip_store.dart. Newest first in list().
abstract interface class TripStore {
  Future<void> save(Trip trip);
  Future<List<TripSummaryRef>> list();
  Future<Trip> load(String id);
  Future<void> delete(String id);
}

class RefuelRecord extends Value {
  const RefuelRecord({
    required this.id,
    required this.date,
    required this.liters,
    required this.isFull,
    this.odometerKm,
    required this.appKm,
  });

  final String id;
  final DateTime date;
  final double liters;
  final bool isFull;
  final double? odometerKm;
  final double appKm;

  @override
  List<Object?> get props => [id, date, liters, isFull, odometerKm, appKm];
}

class FillUpSample extends Value {
  const FillUpSample({
    required this.id,
    required this.date,
    required this.liters,
    required this.km,
  });

  final String id;
  final DateTime date;
  final double liters;
  final double km;

  double get litersPer100 => liters / km * 100;

  @override
  List<Object?> get props => [id, date, liters, km];
}

/// Tank level since the last refuel. advance/refuel/rangeKm: core/vehicle/fuel_tank.dart.
class FuelTank extends Value {
  const FuelTank({
    this.km = 0,
    this.litersAtRefuel,
    this.usedSinceRefuel = 0,
    this.lastRefuel,
    this.lastFull,
    this.partialLitersSinceFull = 0,
  });

  final double km;
  final double? litersAtRefuel;
  final double usedSinceRefuel;
  final RefuelRecord? lastRefuel;
  final RefuelRecord? lastFull;
  final double partialLitersSinceFull;

  double? get remainingLiters {
    final start = litersAtRefuel;
    if (start == null) return null;
    final left = start - usedSinceRefuel;
    return left < 0 ? 0 : left;
  }

  double? get kmSinceRefuel {
    final last = lastRefuel;
    if (last == null) return null;
    final driven = km - last.appKm;
    return driven < 0 ? 0 : driven;
  }

  @override
  List<Object?> get props => [
        km,
        litersAtRefuel,
        usedSinceRefuel,
        lastRefuel,
        lastFull,
        partialLitersSinceFull,
      ];
}

class FuelTotals extends Value {
  const FuelTotals({
    this.rawLiters = 0,
    this.km = 0,
    this.injectorMs = 0,
    this.injectorKm = 0,
    this.seedLiters = 0,
    this.seedMs = 0,
  });

  final double rawLiters;
  final double km;
  final double injectorMs;
  final double injectorKm;
  final double seedLiters;
  final double seedMs;

  @override
  List<Object?> get props =>
      [rawLiters, km, injectorMs, injectorKm, seedLiters, seedMs];
}

enum FuelMethod { injector, maf }

enum FuelDisplayUnit { litersPer100, litersPerHour }

class FuelDisplay extends Value {
  const FuelDisplay(this.unit, this.value);

  final FuelDisplayUnit unit;
  final double value;

  @override
  List<Object?> get props => [unit, value];
}

class FuelPoint extends Value {
  const FuelPoint(this.date, this.litersPer100);

  final DateTime date;
  final double litersPer100;

  @override
  List<Object?> get props => [date, litersPer100];
}

/// Read side of FuelTracker (core/vehicle/fuel_economy.dart), which implements it.
abstract interface class FuelView {
  FuelTotals get totals;
  double? get hp;
  double? get smoothedLitersPerHour;
  FuelMethod? get method;
  double? get speedKmh;
  List<FuelPoint> get history;
  double get usedLiters;
  double get tripLiters;
  double get tripKm;
  double? get tripAverage;
  double? get instantLitersPer100;
  FuelDisplay? display();
  double calibrationVsRaw(double? target);
}

enum AccelerationSource { car, gps }

enum AccelerationPhase { armed, ready, running, finished, cancelled }

enum AccelerationCancelReason { user, slowedDown, signalLost, timeout }

class AccelerationResults extends Value {
  const AccelerationResults({
    this.zeroTo100,
    this.hundredTo200,
    this.zeroTo200,
    this.quarterMile,
    this.trapSpeedKmh,
  });

  final double? zeroTo100;
  final double? hundredTo200;
  final double? zeroTo200;
  final double? quarterMile;
  final double? trapSpeedKmh;

  @override
  List<Object?> get props =>
      [zeroTo100, hundredTo200, zeroTo200, quarterMile, trapSpeedKmh];
}

class AccelerationRun extends Value {
  const AccelerationRun({
    required this.id,
    required this.date,
    required this.results,
    required this.source,
  });

  final String id;
  final DateTime date;
  final AccelerationResults results;
  final AccelerationSource source;

  @override
  List<Object?> get props => [id, date, results, source];
}

/// Read side of AccelerationTest (core/vehicle/acceleration_test.dart), which implements it.
abstract interface class AccelerationView {
  AccelerationPhase get phase;

  /// Only with phase cancelled.
  AccelerationCancelReason? get cancelReason;
  AccelerationSource get source;
  AccelerationResults get results;
  double? get speedKmh;
  DateTime? get startedAt;
  bool get isRolling;
}

abstract interface class AccelerationRunStore {
  Future<void> save(AccelerationRun run);
  Future<List<AccelerationRun>> list();
  Future<void> delete(String id);
}

// ---------------------------------------------------------------------------
// Settings
// ---------------------------------------------------------------------------

class GaugeLayout extends Value {
  const GaugeLayout({required this.left, required this.right, required this.strip});

  static const int maxStrip = 6;

  static const GaugeLayout standard = GaugeLayout(
    left: StandardMetric(MetricID.coolant),
    right: StandardMetric(MetricID.voltage),
    strip: [
      StandardMetric(MetricID.load),
      StandardMetric(MetricID.throttle),
      StandardMetric(MetricID.intakeTemp),
      StandardMetric(MetricID.maf),
      StandardMetric(MetricID.timing),
      StandardMetric(MetricID.stft1),
    ],
  );

  static const GaugeLayout e63Default = GaugeLayout(
    left: StandardMetric(MetricID.coolant),
    right: StandardMetric(MetricID.boost),
    strip: [
      StandardMetric(MetricID.oilTemp),
      StandardMetric(MetricID.load),
      StandardMetric(MetricID.throttle),
      StandardMetric(MetricID.intakeTemp),
      StandardMetric(MetricID.voltage),
      StandardMetric(MetricID.timing),
    ],
  );

  final MetricKey left;
  final MetricKey right;
  final List<MetricKey> strip;

  GaugeLayout copyWith({
    MetricKey? left,
    MetricKey? right,
    List<MetricKey>? strip,
  }) =>
      GaugeLayout(
        left: left ?? this.left,
        right: right ?? this.right,
        strip: strip ?? this.strip,
      );

  @override
  List<Object?> get props => [left, right, strip];
}

class EngineProfile extends Value {
  const EngineProfile({
    required this.name,
    required this.gaugeMaxRPM,
    required this.redlineRPM,
    required this.idleMaxRPM,
    required this.highMinRPM,
  });

  final String name;
  final double gaugeMaxRPM;
  final double redlineRPM;
  final double idleMaxRPM;
  final double highMinRPM;

  @override
  List<Object?> get props =>
      [name, gaugeMaxRPM, redlineRPM, idleMaxRPM, highMinRPM];
}

sealed class TransportChoice extends Value {
  const TransportChoice();
}

class DemoTransport extends TransportChoice {
  const DemoTransport(this.scenario);

  final Scenario scenario;

  @override
  List<Object?> get props => [scenario];
}

/// BLE or Classic; the AdapterRecord says which.
class BluetoothTransport extends TransportChoice {
  const BluetoothTransport();

  @override
  List<Object?> get props => const [];
}

enum NightMode { auto, on, off }

enum VehicleProtocol { standardOBD2, nissanConsultII, mercedesE63W213 }

enum ScreenSide { left, right }

/// A screen direction. [side] is null for portrait; otherwise the iOS interface-orientation name
/// (home-button side: "right" means the top of the phone points LEFT). Android mapping: ANDROID_PLAN.md 3.6.
class ScreenOrientation extends Value {
  const ScreenOrientation._(this.side);

  static const ScreenOrientation portrait = ScreenOrientation._(null);
  static const ScreenOrientation landscapeLeft =
      ScreenOrientation._(ScreenSide.left);
  static const ScreenOrientation landscapeRight =
      ScreenOrientation._(ScreenSide.right);

  final ScreenSide? side;

  bool get isLandscape => side != null;

  @override
  List<Object?> get props => [side];
}

enum DashboardOrientationMode { automatic, upright, sideways }

/// choosing() and turnedRound(): core/vehicle/dashboard_orientation.dart.
class DashboardOrientation extends Value {
  const DashboardOrientation({
    this.mode = DashboardOrientationMode.automatic,
    this.side = ScreenSide.right,
    this.sideFixed = false,
  });

  final DashboardOrientationMode mode;
  final ScreenSide side;
  final bool sideFixed;

  @override
  List<Object?> get props => [mode, side, sideFixed];
}

/// Defaults, computed values and the JSON codec: core/vehicle/app_settings.dart.
class AppSettings extends Value {
  const AppSettings({
    required this.session,
    required this.alerts,
    required this.layout,
    required this.engine,
    required this.transport,
    this.adapter,
    this.keepAwake = true,
    this.nightMode = NightMode.auto,
    this.vehicleProtocol = VehicleProtocol.standardOBD2,
    this.protocolLayouts = const {},
    this.speedLimitWarningEnabled = true,
    this.speedLimitToleranceKmh = 5,
    this.fuelCalibrationLiters = 125,
    this.fuelCalibrationKm = 620,
    this.fuelTotals = const FuelTotals(),
    this.hpMigrationDone = false,
    this.fuelTankCapacityLiters = 125,
    this.fuelTank = const FuelTank(),
    this.fillUps = const [],
    this.extraPages = const [],
    this.dashboardOrientation = const DashboardOrientation(),
  });

  static const int maxExtraPages = 1;
  static const List<int> speedLimitToleranceOptions = [5, 10, 15, 20, 25];

  final SessionSettings session;
  final AlertSettings alerts;
  final GaugeLayout layout;
  final EngineProfile engine;
  final TransportChoice transport;
  final AdapterRecord? adapter;
  final bool keepAwake;
  final NightMode nightMode;
  final VehicleProtocol vehicleProtocol;

  /// Saved layout per vehicle protocol.
  final Map<VehicleProtocol, GaugeLayout> protocolLayouts;
  final bool speedLimitWarningEnabled;
  final int speedLimitToleranceKmh;
  final double fuelCalibrationLiters;
  final double fuelCalibrationKm;
  final FuelTotals fuelTotals;
  final bool hpMigrationDone;
  final double fuelTankCapacityLiters;
  final FuelTank fuelTank;
  final List<FillUpSample> fillUps;
  final List<DashboardPage> extraPages;
  final DashboardOrientation dashboardOrientation;

  AppSettings copyWith({
    SessionSettings? session,
    AlertSettings? alerts,
    GaugeLayout? layout,
    EngineProfile? engine,
    TransportChoice? transport,
    AdapterRecord? adapter,
    bool forgetAdapter = false,
    bool? keepAwake,
    NightMode? nightMode,
    VehicleProtocol? vehicleProtocol,
    Map<VehicleProtocol, GaugeLayout>? protocolLayouts,
    bool? speedLimitWarningEnabled,
    int? speedLimitToleranceKmh,
    double? fuelCalibrationLiters,
    double? fuelCalibrationKm,
    FuelTotals? fuelTotals,
    bool? hpMigrationDone,
    double? fuelTankCapacityLiters,
    FuelTank? fuelTank,
    List<FillUpSample>? fillUps,
    List<DashboardPage>? extraPages,
    DashboardOrientation? dashboardOrientation,
  }) =>
      AppSettings(
        session: session ?? this.session,
        alerts: alerts ?? this.alerts,
        layout: layout ?? this.layout,
        engine: engine ?? this.engine,
        transport: transport ?? this.transport,
        adapter: forgetAdapter ? null : (adapter ?? this.adapter),
        keepAwake: keepAwake ?? this.keepAwake,
        nightMode: nightMode ?? this.nightMode,
        vehicleProtocol: vehicleProtocol ?? this.vehicleProtocol,
        protocolLayouts: protocolLayouts ?? this.protocolLayouts,
        speedLimitWarningEnabled:
            speedLimitWarningEnabled ?? this.speedLimitWarningEnabled,
        speedLimitToleranceKmh:
            speedLimitToleranceKmh ?? this.speedLimitToleranceKmh,
        fuelCalibrationLiters:
            fuelCalibrationLiters ?? this.fuelCalibrationLiters,
        fuelCalibrationKm: fuelCalibrationKm ?? this.fuelCalibrationKm,
        fuelTotals: fuelTotals ?? this.fuelTotals,
        hpMigrationDone: hpMigrationDone ?? this.hpMigrationDone,
        fuelTankCapacityLiters:
            fuelTankCapacityLiters ?? this.fuelTankCapacityLiters,
        fuelTank: fuelTank ?? this.fuelTank,
        fillUps: fillUps ?? this.fillUps,
        extraPages: extraPages ?? this.extraPages,
        dashboardOrientation: dashboardOrientation ?? this.dashboardOrientation,
      );

  @override
  List<Object?> get props => [
        session,
        alerts,
        layout,
        engine,
        transport,
        adapter,
        keepAwake,
        nightMode,
        vehicleProtocol,
        protocolLayouts,
        speedLimitWarningEnabled,
        speedLimitToleranceKmh,
        fuelCalibrationLiters,
        fuelCalibrationKm,
        fuelTotals,
        hpMigrationDone,
        fuelTankCapacityLiters,
        fuelTank,
        fillUps,
        extraPages,
        dashboardOrientation,
      ];
}

/// settings.json. Loaded once before runApp.
abstract interface class SettingsStorage {
  /// Defaults when the file is missing or unreadable. Never throws.
  Future<AppSettings> load();

  /// Atomic (temporary file, then rename); calls are written in order.
  Future<void> save(AppSettings settings);
}

/// Small values outside AppSettings (Swift @AppStorage and UserDefaults), kept in prefs.json and
/// loaded before runApp, so reads are immediate. Values: bool, num, String or JSON maps and lists.
abstract interface class PreferenceStorage {
  Object? read(String key);

  /// Null removes the key.
  void write(String key, Object? value);
}

abstract final class PreferenceKeys {
  static const String highContrast = 'hud.highContrast';
  static const String dim = 'hud.dim';
  static const String lastPage = 'dashboard.lastPage';
  static const String offRoadConfig = 'offRoad.config';
}

// ---------------------------------------------------------------------------
// Dashboard page 2 (widgets)
// ---------------------------------------------------------------------------

enum TripValue { distance, duration, fuelUsed, average }

enum PhoneValue { speed, altitude, heading, roll, pitch }

/// id and parsing ("std.rpm", "custom.UUID", "car.fuelRate", "trip.x", "phone.x"):
/// core/vehicle/dashboard_page.dart.
sealed class WidgetSource extends Value {
  const WidgetSource();
}

class MetricSource extends WidgetSource {
  const MetricSource(this.key);

  final MetricKey key;

  @override
  List<Object?> get props => [key];
}

class FuelRateSource extends WidgetSource {
  const FuelRateSource();

  @override
  List<Object?> get props => const [];
}

class TripSource extends WidgetSource {
  const TripSource(this.value);

  final TripValue value;

  @override
  List<Object?> get props => [value];
}

class PhoneSource extends WidgetSource {
  const PhoneSource(this.value);

  final PhoneValue value;

  @override
  List<Object?> get props => [value];
}

/// Written by a newer version; kept as it is.
class UnknownSource extends WidgetSource {
  const UnknownSource(this.raw);

  final String raw;

  @override
  List<Object?> get props => [raw];
}

enum WidgetStyle { number, bar, gauge, graph }

enum WidgetSize { half, full }

enum GraphSpan {
  one(1),
  five(5),
  fifteen(15);

  const GraphSpan(this.minutes);

  final int minutes;

  Duration get duration => Duration(minutes: minutes);
}

class DashboardWidget extends Value {
  const DashboardWidget({
    required this.id,
    required this.source,
    this.style = WidgetStyle.number,
    this.size = WidgetSize.half,
    this.span = GraphSpan.five,
  });

  final String id;
  final WidgetSource source;
  final WidgetStyle style;
  final WidgetSize size;
  final GraphSpan span;

  DashboardWidget copyWith({
    WidgetSource? source,
    WidgetStyle? style,
    WidgetSize? size,
    GraphSpan? span,
  }) =>
      DashboardWidget(
        id: id,
        source: source ?? this.source,
        style: style ?? this.style,
        size: size ?? this.size,
        span: span ?? this.span,
      );

  @override
  List<Object?> get props => [id, source, style, size, span];
}

class DashboardPage extends Value {
  const DashboardPage({required this.id, this.widgets = const []});

  static const int maxWidgets = 12;

  final String id;
  final List<DashboardWidget> widgets;

  DashboardPage copyWith({List<DashboardWidget>? widgets}) =>
      DashboardPage(id: id, widgets: widgets ?? this.widgets);

  @override
  List<Object?> get props => [id, widgets];
}

enum DashboardPageID { main, extra }

enum SourceAvailability { available, unknown, unavailable }

class HistoryPoint extends Value {
  const HistoryPoint(this.date, this.value, this.segment);

  final DateTime date;
  final double value;

  /// A new number means a gap before this point: do not join the line.
  final int segment;

  @override
  List<Object?> get props => [date, value, segment];
}

class WidgetReading extends Value {
  const WidgetReading(this.reading, [this.unit]);

  final Reading reading;

  /// Set when the unit depends on the moment (fuel rate).
  final String? unit;

  @override
  List<Object?> get props => [reading, unit];
}

// ---------------------------------------------------------------------------
// Phone sensors and location
// ---------------------------------------------------------------------------

class Vector3 extends Value {
  const Vector3(this.x, this.y, this.z);

  final double x;
  final double y;
  final double z;

  @override
  List<Object?> get props => [x, y, z];
}

/// Swift names. How Android rotations map to them is in docs/ANDROID_PLAN.md section 3.
enum MountOrientation { portrait, landscapeLeft, landscapeRight }

/// Roll + = right side low. Pitch + = nose up.
class Attitude extends Value {
  const Attitude(this.rollDegrees, this.pitchDegrees);

  final double rollDegrees;
  final double pitchDegrees;

  @override
  List<Object?> get props => [rollDegrees, pitchDegrees];
}

/// One GPS fix. Unknown speed, course or accuracy is negative, as in CoreLocation.
class PhoneLocation extends Value {
  const PhoneLocation({
    required this.date,
    this.lat = 0,
    this.lon = 0,
    this.horizontalAccuracy = -1,
    this.speedMps = -1,
    this.speedAccuracy = -1,
    this.courseDegrees = -1,
    this.courseAccuracy = -1,
    this.altitudeMeters = 0,
    this.verticalAccuracy = -1,
  });

  final DateTime date;
  final double lat;
  final double lon;
  final double horizontalAccuracy;
  final double speedMps;
  final double speedAccuracy;
  final double courseDegrees;
  final double courseAccuracy;
  final double altitudeMeters;
  final double verticalAccuracy;

  @override
  List<Object?> get props => [
        date,
        lat,
        lon,
        horizontalAccuracy,
        speedMps,
        speedAccuracy,
        courseDegrees,
        courseAccuracy,
        altitudeMeters,
        verticalAccuracy,
      ];
}

class PhoneCompass extends Value {
  const PhoneCompass({
    required this.date,
    required this.trueHeading,
    required this.accuracy,
  });

  final DateTime date;

  /// Of the top edge of the phone in its natural direction. Negative when unknown.
  final double trueHeading;

  /// Degrees; negative when invalid.
  final double accuracy;

  @override
  List<Object?> get props => [date, trueHeading, accuracy];
}

enum HeadingSource { gps, compass }

class HeadingResult extends Value {
  const HeadingResult(this.degrees, this.source, {this.isInaccurate = false});

  final double degrees;
  final HeadingSource source;
  final bool isInaccurate;

  @override
  List<Object?> get props => [degrees, source, isInaccurate];
}

class TiltWarning extends Value {
  const TiltWarning({this.enabled = false, this.roll = 25, this.pitch = 25});

  static const double minDegrees = 5;
  static const double maxDegrees = 45;
  static const double step = 5;

  final bool enabled;
  final double roll;
  final double pitch;

  @override
  List<Object?> get props => [enabled, roll, pitch];
}

class TiltMax extends Value {
  const TiltMax({this.left = 0, this.right = 0, this.up = 0, this.down = 0});

  final double left;
  final double right;
  final double up;
  final double down;

  @override
  List<Object?> get props => [left, right, up, down];
}

enum LevelStateKind { notSet, set, capturing, phoneMoved }

class LevelState extends Value {
  const LevelState(this.kind, [this.setAt]);

  final LevelStateKind kind;

  /// Only with kind set.
  final DateTime? setAt;

  @override
  List<Object?> get props => [kind, setAt];
}

enum LevelResult { saved, moving, notSteady }

class PhoneReadings extends Value {
  const PhoneReadings({
    this.attitude,
    this.heading,
    this.altitudeMeters,
    this.gpsSpeedKmh,
    this.level = const LevelState(LevelStateKind.notSet),
    this.max = const TiltMax(),
    this.rollWarning = false,
    this.pitchWarning = false,
    this.isSimulated = false,
  });

  final Attitude? attitude;
  final HeadingResult? heading;
  final double? altitudeMeters;
  final double? gpsSpeedKmh;
  final LevelState level;
  final TiltMax max;
  final bool rollWarning;
  final bool pitchWarning;
  final bool isSimulated;

  @override
  List<Object?> get props => [
        attitude,
        heading,
        altitudeMeters,
        gpsSpeedKmh,
        level,
        max,
        rollWarning,
        pitchWarning,
        isSimulated,
      ];
}

/// Raw motion sensor.
abstract interface class MotionSource {
  Future<bool> isAvailable();

  /// Broadcast, about 30 Hz while listened to. Gravity in g, pointing DOWN, in the axes of the
  /// phone held upright: standing upright gives (0, -1, 0). The Android sign change is made here.
  Stream<Vector3> get gravity;
}

enum LocationPermission { notAsked, denied, granted }

/// The one GPS stream, shared by speed limit, off-road, widgets and the acceleration test.
/// Callers do their own distance filtering.
abstract interface class LocationSource {
  Future<LocationPermission> permission();

  /// Shows the system question when it may. Call only from the feature that needs it.
  Future<LocationPermission> request();

  /// Broadcast, about 1 Hz. GPS runs only while there is a listener. Never asks for permission.
  Stream<PhoneLocation> get fixes;
}

abstract interface class CompassSource {
  /// Broadcast. True north needs a recent GPS fix; until then trueHeading is negative.
  Stream<PhoneCompass> get headings;

  /// Latest place, for the difference between magnetic and true north.
  void updateLocation(PhoneLocation location);
}

enum PhoneSensorConsumer { offRoad, widgets }

enum PhoneSensorNeed { motion, location, compass }

/// Implementation: PhoneSensors in app/services/phone_sensors.dart.
abstract interface class PhoneSensorsController implements Observable {
  /// Published at about 15 Hz while running.
  PhoneReadings get readings;
  bool get isMotionAvailable;
  bool get isLocationDenied;

  TiltWarning get warning;
  set warning(TiltWarning value);

  /// compass includes location.
  void start(PhoneSensorConsumer consumer, Set<PhoneSensorNeed> needs);
  void stop(PhoneSensorConsumer consumer);

  /// Averages one second.
  Future<LevelResult> setLevel({double? vehicleSpeedKmh});
  void resetLevel();

  /// Returns the old values for Undo.
  TiltMax resetMax();
  void restoreMax(TiltMax old);
}

// ---------------------------------------------------------------------------
// Speed limit
// ---------------------------------------------------------------------------

enum SpeedLimitInactiveReason {
  settingOff('setting off'),
  noSession('no session running'),
  notVisible('dashboard/diagnostics not visible'),
  locationDenied('location permission denied');

  const SpeedLimitInactiveReason(this.text);

  final String text;
}

enum OverpassOutcomeKind { ok, http, timeout, offline, failed, invalidResponse }

class OverpassOutcome extends Value {
  const OverpassOutcome(this.kind, {this.number, this.message});

  final OverpassOutcomeKind kind;

  /// Road count for ok, status code for http.
  final int? number;

  /// For failed.
  final String? message;

  @override
  List<Object?> get props => [kind, number, message];
}

class OverpassServerError extends Value {
  const OverpassServerError(this.host, this.message);

  final String host;
  final String message;

  @override
  List<Object?> get props => [host, message];
}

enum SpeedLimitDataKind { network, disk, bundled }

class SpeedLimitDataSource extends Value {
  const SpeedLimitDataSource(this.kind, {this.host, this.date});

  final SpeedLimitDataKind kind;

  /// For network.
  final String? host;

  /// Fetch date for disk, data date for bundled.
  final DateTime? date;

  @override
  List<Object?> get props => [kind, host, date];
}

class SpeedLimitNearestRoad extends Value {
  const SpeedLimitNearestRoad({
    this.name,
    this.highway,
    required this.distanceMeters,
    this.rawMaxspeed,
    required this.withinMatchDistance,
  });

  final String? name;
  final String? highway;
  final double distanceMeters;
  final String? rawMaxspeed;
  final bool withinMatchDistance;

  @override
  List<Object?> get props =>
      [name, highway, distanceMeters, rawMaxspeed, withinMatchDistance];
}

class SpeedLimitIgnoredRoad extends Value {
  const SpeedLimitIgnoredRoad({
    this.name,
    required this.limitKmh,
    required this.distanceMeters,
  });

  final String? name;
  final double limitKmh;
  final double distanceMeters;

  @override
  List<Object?> get props => [name, limitKmh, distanceMeters];
}

/// Text for Diagnostics: SpeedLimitStatusFormatter in core/vehicle/speed_limit/speed_limit_status.dart.
class SpeedLimitStatus extends Value {
  const SpeedLimitStatus({
    this.enabled = true,
    this.toleranceKmh = 5,
    this.lookupActive = false,
    this.inactiveReason,
    this.isDemo = false,
    this.permission = LocationPermission.notAsked,
    this.fixAccuracyMeters,
    this.fixDate,
    this.courseDegrees,
    this.requestDate,
    this.requestOutcome,
    this.requestInFlight = false,
    this.nextRetryDate,
    this.cachedAreaMeters,
    this.dataSource,
    this.serverErrors = const [],
    this.nearest,
    this.limitKmh,
    this.limitIsApproximate = false,
    this.limitWayName,
    this.limitDistanceMeters,
    this.ignoredRoad,
    this.speedKmh,
    this.speedSource,
    this.isOver = false,
  });

  final bool enabled;
  final int toleranceKmh;
  final bool lookupActive;
  final SpeedLimitInactiveReason? inactiveReason;
  final bool isDemo;
  final LocationPermission permission;
  final double? fixAccuracyMeters;
  final DateTime? fixDate;
  final double? courseDegrees;
  final DateTime? requestDate;
  final OverpassOutcome? requestOutcome;
  final bool requestInFlight;
  final DateTime? nextRetryDate;
  final double? cachedAreaMeters;
  final SpeedLimitDataSource? dataSource;
  final List<OverpassServerError> serverErrors;
  final SpeedLimitNearestRoad? nearest;
  final double? limitKmh;
  final bool limitIsApproximate;
  final String? limitWayName;
  final double? limitDistanceMeters;
  final SpeedLimitIgnoredRoad? ignoredRoad;
  final double? speedKmh;
  final String? speedSource;
  final bool isOver;

  @override
  List<Object?> get props => [
        enabled,
        toleranceKmh,
        lookupActive,
        inactiveReason,
        isDemo,
        permission,
        fixAccuracyMeters,
        fixDate,
        courseDegrees,
        requestDate,
        requestOutcome,
        requestInFlight,
        nextRetryDate,
        cachedAreaMeters,
        dataSource,
        serverErrors,
        nearest,
        limitKmh,
        limitIsApproximate,
        limitWayName,
        limitDistanceMeters,
        ignoredRoad,
        speedKmh,
        speedSource,
        isOver,
      ];
}

/// GPS speed for the fused speed readout.
class GPSSpeedFix extends Value {
  const GPSSpeedFix(this.kmh, this.speedAccuracy, this.date);

  final double kmh;
  final double speedAccuracy;
  final DateTime date;

  @override
  List<Object?> get props => [kmh, speedAccuracy, date];
}

/// Implementation: SpeedLimitService in app/speed_limit/speed_limit_service.dart.
/// Location is asked for only when the setting is on, a session runs and a screen shows the result.
abstract interface class SpeedLimitController implements Observable {
  double? get limitKmh;
  bool get limitIsApproximate;
  double? get gpsSpeedKmh;
  double? get courseDegrees;
  bool get isOver;
  GPSSpeedFix? get gpsFix;
  SpeedLimitStatus get status;

  void setContext({
    required bool sessionRunning,
    required bool dashboardVisible,
    required bool enabled,
    required int toleranceKmh,
    required bool isDemo,
  });

  void setDiagnosticsVisible(
    bool visible, {
    required bool sessionRunning,
    required bool enabled,
    required int toleranceKmh,
    required bool isDemo,
  });

  void updateVehicleSpeed(
    double? kmh, {
    required bool enabled,
    required int toleranceKmh,
  });
}

/// POST for the speed limit lookup. Throws TimeoutException after 8 s, or SocketException offline.
typedef HttpPost = Future<({int status, Uint8List body})> Function(
  Uri url,
  String body,
);

// ---------------------------------------------------------------------------
// Platform services
// ---------------------------------------------------------------------------

abstract interface class ShareService {
  /// Android share sheet with [text] as a UTF-8 file.
  Future<void> shareTextFile({
    required String fileName,
    required String text,
    String mimeType = 'text/plain',
  });
}

abstract interface class ScreenAwakeControl {
  Future<void> setAwake(bool on);
}

/// Keeps the Bluetooth session running with the app in the background (foreground service).
abstract interface class BackgroundSessionControl {
  /// Call while the app is in front. Never throws.
  Future<void> start();
  Future<void> stop();
}

/// Alert sound, vibration and notification.
abstract interface class AlertNotifications implements SnapshotSink {
  Future<void> requestPermission();
  void configure({required Duration cooldown});
}

/// Screen direction of the activity.
abstract interface class ScreenRotation {
  ScreenOrientation get actual;

  /// Broadcast.
  Stream<ScreenOrientation> get changes;
  Future<void> setAllowed(Set<ScreenOrientation> allowed);
}

abstract interface class SystemSettings {
  Future<void> openAppSettings();
}

/// Folders of the app, all inside its private storage.
class AppFolders {
  const AppFolders({required this.documents, required this.cache});

  /// settings.json, prefs.json, Trips/, AccelerationRuns/.
  final String documents;

  /// SpeedLimitRoads/ and files for sharing.
  final String cache;
}

/// Everything the app needs from outside. Built by app/platform/android_services.dart; tests and
/// widget tests use test/support/fake_services.dart.
class AppServices {
  const AppServices({
    required this.time,
    required this.folders,
    required this.settings,
    required this.preferences,
    required this.trips,
    required this.accelerationRuns,
    required this.transports,
    required this.scanner,
    required this.motion,
    required this.location,
    required this.compass,
    required this.httpPost,
    required this.share,
    required this.screenAwake,
    required this.background,
    required this.notifications,
    required this.rotation,
    required this.system,
    this.bundledSpeedLimits,
  });

  final TimeSource time;
  final AppFolders folders;
  final SettingsStorage settings;
  final PreferenceStorage preferences;
  final TripStore trips;
  final AccelerationRunStore accelerationRuns;
  final TransportFactory transports;
  final AdapterScanner scanner;
  final MotionSource motion;
  final LocationSource location;
  final CompassSource compass;
  final HttpPost httpPost;
  final ShareService share;
  final ScreenAwakeControl screenAwake;
  final BackgroundSessionControl background;
  final AlertNotifications notifications;
  final ScreenRotation rotation;
  final SystemSettings system;

  /// Loads the UAE speed limit file. Null in tests.
  final Future<Uint8List> Function()? bundledSpeedLimits;
}

// ---------------------------------------------------------------------------
// App
// ---------------------------------------------------------------------------

enum OrientationNotice { offerTurnRound, refused }

/// Implementation: OrientationController in app/services/orientation_controller.dart.
abstract interface class OrientationControl implements Observable {
  OrientationNotice? get notice;
  ScreenOrientation get actual;
  void choose(DashboardOrientationMode mode);
  void turnRound();
  void setDashboardActive(bool active);
  void dismissNotice();
}

/// The app model that every screen uses. Implementation: AppModel in app/app_model.dart.
///
/// Listeners are told at most 20 times a second; anything that animates per frame reads the
/// current values from its own Ticker.
abstract interface class AppController implements Observable {
  // State
  VehicleSnapshot get snapshot;
  FuelView get fuel;
  FuelTank get fuelTank;
  SessionState get sessionState;
  Diagnostics get diagnostics;

  /// Last 500 entries, oldest first.
  List<LogEntry> get log;
  DateTime? get tripStartedAt;
  bool get hasSession;
  bool get isConsultSession;
  bool get canStartNormalSession;

  // Parts
  SpeedLimitController get speedLimit;
  PhoneSensorsController get phone;
  OrientationControl get orientation;
  AdapterScanner get scanner;
  TripStore get trips;
  PreferenceStorage get preferences;

  /// For screens that open their own link (Consult II live and probe), share or open settings.
  AppServices get services;

  // Settings. The setter saves, repairs the layout and restarts the session when needed.
  AppSettings get settings;
  set settings(AppSettings value);

  // Session
  void startSession();
  void stopSession();
  Future<void> stopSessionAndWait();
  void setForeground(bool foreground);

  /// While Diagnostics tools own the adapter, the normal session stays stopped.
  bool get diagnosticsOwnsAdapter;
  void beginDiagnosticsOwnership();
  void endDiagnosticsOwnership();

  /// Throws [SessionError].
  Future<List<DTC>> readDTCs();

  /// Throws [ClearDTCError].
  Future<void> clearDTCs({required bool confirmed});

  /// Throws [SessionError].
  Future<String> sendRaw(String text);
  void setConsoleMode(bool on);

  // Fuel
  void resetFuelLearning();
  void refuel({required double liters, required bool full, double? odometerKm});

  // Acceleration test
  AccelerationView? get acceleration;
  List<AccelerationRun> get accelerationHistory;
  void startAccelerationTest();
  void stopAccelerationTest();
  Future<void> reloadAccelerationHistory();
  Future<void> deleteAccelerationRun(String id);

  // Dashboard page 2
  DashboardPage? get extraPage;
  void addExtraPage();
  void removeExtraPage();
  void editExtraPage(DashboardPage Function(DashboardPage page) change);
  void endEditingExtraPage();
  void dashboardVisible(DashboardPageID page, {required bool onScreen});
  double? get widgetRoundSeconds;
  WidgetReading widgetReading(WidgetSource source);
  SourceAvailability availability(WidgetSource source);
  List<HistoryPoint> history(WidgetSource source, GraphSpan span);
}

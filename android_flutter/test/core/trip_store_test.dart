// `trip_store_test.dart`. Port of TripTests.swift (trip files).
import 'dart:io';

import 'package:app/core/interfaces.dart';
import 'package:app/core/pid/core_types.dart';
import 'package:app/core/vehicle/trip_store.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/vehicle_support_b.dart';

Trip _makeTrip({required double start, String? id, double maxRPM = 3000}) => Trip(
      id: id ?? newUuid(),
      start: at(start),
      end: at(start + 60),
      rows: <TripRow>[
        TripRow(at(start), <MetricKey, double>{rpmKey: 800, coolantKey: 85.5}),
        TripRow(at(start + 1), <MetricKey, double>{rpmKey: 900}),
      ],
      summary: TripSummary(
        duration: const Duration(seconds: 60),
        distanceKm: 1.25,
        maxRPM: maxRPM,
        maxCoolant: 90,
        minVoltage: 13.9,
      ),
    );

List<String> _ids(List<TripSummaryRef> refs) => <String>[for (final TripSummaryRef r in refs) r.id];

void main() {
  late Directory root;
  late String dir;
  late FileTripStore store;

  setUp(() {
    root = Directory.systemTemp.createTempSync('trip-store-test-');
    dir = '${root.path}/trips'; // Does not exist yet.
    store = FileTripStore(directory: dir);
  });

  tearDown(() => root.deleteSync(recursive: true));

  test('listOnMissingDirectoryIsEmpty', () async {
    expect(await store.list(), isEmpty);
  });

  test('saveListLoadRoundTrip', () async {
    final Trip trip = _makeTrip(start: 100);
    await store.save(trip);
    final List<TripSummaryRef> refs = await store.list();
    expect(refs, <TripSummaryRef>[TripSummaryRef(trip.id, trip.start, trip.summary)]);
    expect(await store.load(trip.id), trip);
  });

  test('listIsNewestFirst', () async {
    final Trip a = _makeTrip(start: 100);
    final Trip b = _makeTrip(start: 300);
    final Trip c = _makeTrip(start: 200);
    for (final Trip t in <Trip>[a, b, c]) {
      await store.save(t);
    }
    expect(_ids(await store.list()), <String>[b.id, c.id, a.id]);
  });

  test('overwritingASaveUpdatesTheIndex', () async {
    final Trip trip = _makeTrip(start: 100);
    await store.save(trip);
    await store.save(_makeTrip(start: 100, id: trip.id, maxRPM: 4500));
    final List<TripSummaryRef> refs = await store.list();
    expect(refs, hasLength(1));
    expect(refs.first.summary.maxRPM, 4500.0);
    expect((await store.load(trip.id)).summary.maxRPM, 4500.0);
  });

  test('deleteRemovesTheTripAndIsIdempotent', () async {
    final Trip a = _makeTrip(start: 100);
    final Trip b = _makeTrip(start: 200);
    await store.save(a);
    await store.save(b);
    await store.delete(a.id);
    expect(_ids(await store.list()), <String>[b.id]);
    await expectLater(store.load(a.id), throwsA(TripStoreError.notFound(a.id)));
    await store.delete(a.id);
    await store.delete(newUuid());
    expect(await store.list(), hasLength(1));
  });

  test('deleteOnMissingDirectoryDoesNotThrow', () async {
    await expectLater(store.delete(newUuid()), completes);
  });

  test('loadUnknownIdThrowsNotFound', () async {
    final String id = newUuid();
    await expectLater(store.load(id), throwsA(TripStoreError.notFound(id)));
  });

  test('indexIsRebuiltWhenMissing', () async {
    final Trip a = _makeTrip(start: 100);
    final Trip b = _makeTrip(start: 200);
    await store.save(a);
    await store.save(b);
    final File index = File('$dir/index.json')..deleteSync();
    expect(_ids(await store.list()), <String>[b.id, a.id]);
    expect(index.existsSync(), isTrue);
  });

  test('indexIsRebuiltWhenCorruptAndBadTripFilesAreSkipped', () async {
    final Trip a = _makeTrip(start: 100);
    final Trip b = _makeTrip(start: 200);
    await store.save(a);
    await store.save(b);
    File('$dir/index.json').writeAsStringSync('not json');
    File('$dir/trip-${newUuid()}.json').writeAsStringSync('{ broken');
    expect(_ids(await store.list()), <String>[b.id, a.id]);
  });

  test('corruptTripFileThrowsCorrupted', () async {
    final Trip trip = _makeTrip(start: 100);
    await store.save(trip);
    File('$dir/trip-${trip.id}.json').writeAsStringSync('garbage');
    await expectLater(
      store.load(trip.id),
      throwsA(
        isA<TripStoreError>()
            .having((TripStoreError e) => e.kind, 'kind', TripStoreErrorKind.corrupted),
      ),
    );
  });

  test('customMetricKeysSurviveStorage', () async {
    final Trip trip = Trip(
      id: newUuid(),
      start: at(0),
      end: at(5),
      rows: <TripRow>[
        TripRow(at(0), <MetricKey, double>{CustomMetric(newUuid()): 12.5, rpmKey: 800}),
      ],
    );
    await store.save(trip);
    expect((await store.load(trip.id)).rows, trip.rows);
  });
}

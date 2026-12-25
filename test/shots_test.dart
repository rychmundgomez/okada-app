// ignore_for_file: depend_on_referenced_packages
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator_platform_interface/geolocator_platform_interface.dart';
import 'package:google_maps_flutter_platform_interface/google_maps_flutter_platform_interface.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:okada_app/core/config.dart';
import 'package:okada_app/core/places.dart';
import 'package:okada_app/core/prefs.dart';
import 'package:okada_app/core/ui.dart';
import 'package:okada_app/features/admin/admin_riders_screen.dart';
import 'package:okada_app/features/admin/rider_approvals_screen.dart';
import 'package:okada_app/features/auth/auth_screen.dart';
import 'package:okada_app/features/auth/splash_screen.dart';
import 'package:okada_app/features/customer/check_rider_screen.dart';
import 'package:okada_app/features/customer/pick_on_map_screen.dart';
import 'package:okada_app/features/customer/search_screen.dart';
import 'package:okada_app/features/history/receipt_screen.dart';
import 'package:okada_app/features/history/report_screen.dart';
import 'package:okada_app/features/home/app_gate.dart';
import 'package:okada_app/features/rider/capture_screen.dart';
import 'package:okada_app/features/rider/rider_registration_screen.dart';
import 'package:okada_app/features/safety/safety_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const me = '11111111-1111-4111-8111-111111111111';
const other = '22222222-2222-4222-8222-222222222222';
const rideId = '3f9a1c22-3333-4333-8333-333333333333';

class FakeMaps extends GoogleMapsFlutterPlatform {
  @override
  Future<void> init(int mapId) async {}
  @override
  Widget buildViewWithConfiguration(int creationId, PlatformViewCreatedCallback onPlatformViewCreated,
          {required MapWidgetConfiguration widgetConfiguration,
          MapConfiguration mapConfiguration = const MapConfiguration(),
          MapObjects mapObjects = const MapObjects()}) =>
      Image.file(File('test/fixture/map.png'), fit: BoxFit.cover, alignment: const Alignment(0, 0.4));
}

class FakeGeo extends GeolocatorPlatform {
  @override
  Future<LocationPermission> checkPermission() async => LocationPermission.whileInUse;
  @override
  Future<LocationPermission> requestPermission() async => LocationPermission.whileInUse;
  @override
  Future<bool> isLocationServiceEnabled() async => true;
  @override
  Future<Position> getCurrentPosition({LocationSettings? locationSettings}) async => Position(
      latitude: 6.6050, longitude: 0.4700, timestamp: DateTime.now(), accuracy: 5, altitude: 0, altitudeAccuracy: 0,
      heading: 0, headingAccuracy: 0, speed: 0, speedAccuracy: 0);
}

typedef Db = Map<String, Object Function(Uri)>;
Db db = {};
final unknown = <String>{};
Object? rpcOffer;

Future<http.Response> handler(http.Request r) async {
  final path = r.url.path;
  http.Response json(Object? o) =>
      http.Response.bytes(utf8.encode(jsonEncode(o)), 200, headers: {'content-type': 'application/json; charset=utf-8'}, request: r);
  if (path.contains('/rpc/')) {
    if (path.endsWith('dispatch_next_rider')) return json(rpcOffer);
    return json({'id': rideId});
  }
  if (path.contains('/storage/')) return json({'signedURL': '/object/sign/x'});
  if (path.contains('/rest/v1/')) {
    final table = path.split('/').last;
    if (r.method != 'GET') return json([]);
    final f = db[table];
    if (f == null) unknown.add(table);
    var rows = f == null ? [] : f(r.url);
    if ((r.headers['Accept'] ?? r.headers['accept'] ?? '').contains('pgrst.object')) {
      rows = (rows as List).first as Object;
    }
    return json(rows);
  }
  return json({});
}

String iso(DateTime d) => d.toUtc().toIso8601String();
DateTime now = DateTime.now();
String ago({int days = 0, int hours = 0, int minutes = 0, int seconds = 0}) =>
    iso(DateTime.now().subtract(Duration(days: days, hours: hours, minutes: minutes, seconds: seconds)));

Map<String, dynamic> ride(String status, {Map<String, dynamic> extra = const {}, String id = rideId}) => {
      'id': id, 'status': status, 'customer_id': me, 'rider_id': status == 'requested' || status == 'no_rider_found' ? null : other,
      'pickup_address': 'Ho Central Market', 'dropoff_address': 'Ho Teaching Hospital',
      'pickup_lat': 6.6008, 'pickup_lng': 0.4713, 'dropoff_lat': 6.6200, 'dropoff_lng': 0.4820,
      'distance_km': 3.2, 'duration_min': 7.7, 'fare_estimate': 14.6, 'fare_final': status == 'completed' ? 14.6 : null,
      'commission_rate': 0.15, 'commission_amount': status == 'completed' ? 2.19 : null, 'rider_amount': status == 'completed' ? 12.41 : null,
      'created_at': ago(minutes: 12), 'updated_at': ago(seconds: 5), 'started_at': ago(minutes: 10), 'completed_at': status == 'completed' ? ago(minutes: 1) : null,
      'cancel_reason': null, 'payments': [], ...extra,
    };

final esi = {'id': me, 'role': 'customer', 'full_name': 'Esi Agbeko', 'phone': '233245550142', 'is_suspended': false};
final kwame = {'id': other, 'role': 'rider', 'full_name': 'Kwame Mensah', 'phone': '233245550188', 'is_suspended': false};
final riderRow = {
  'id': other, 'status': 'approved', 'is_online': true, 'vehicle_make': 'Honda', 'vehicle_color': 'Green', 'plate_number': 'M-26-VR 4361',
  'rating_avg': 4.8, 'rating_count': 104, 'created_at': '2026-10-01T08:00:00Z', 'approved_at': '2026-10-02T08:00:00Z',
  'profiles': kwame,
};
final fares = {'id': 1, 'base_fare': 5.0, 'per_km': 3.0, 'per_min': 0.0, 'min_fare': 8.0, 'commission_rate': 0.15};

List<Map<String, dynamic>> history() => [
      ride('completed', extra: {'payments': [{'status': 'paid'}], 'created_at': ago(hours: 1)}),
      ride('completed', id: 'a1000000-3333-4333-8333-333333333333', extra: {'dropoff_address': 'Ho Central Market', 'pickup_address': 'Ho Technical University', 'fare_final': 9.2, 'payments': [], 'created_at': ago(days: 1)}),
      ride('cancelled', id: 'a2000000-3333-4333-8333-333333333333', extra: {'dropoff_address': 'Bankoe', 'pickup_address': 'Main Station', 'cancel_reason': 'Cancelled by customer', 'created_at': ago(days: 5)}),
      ride('completed', id: 'a3000000-3333-4333-8333-333333333333', extra: {'dropoff_address': 'Main Station', 'pickup_address': 'Bankoe', 'fare_final': 10.1, 'payments': [{'status': 'refunded'}], 'created_at': ago(days: 9)}),
    ];

List<Map<String, dynamic>> docs(Map<String, String> s) => [
      for (final e in s.entries)
        {'id': 'd-${e.key}', 'rider_id': me, 'type': e.key, 'status': e.value, 'file_path': 'x', 'created_at': ago(hours: 2), 'reviewed_at': e.value == 'verified' ? ago(days: 3) : null,
          'notes': e.value == 'rejected' ? 'We cannot read the expiry date. Take the photo in daylight, without a shadow on the page.' : null},
    ];

Db customerDb(List<Map<String, dynamic>> Function() rides, {List<Map<String, dynamic>> payments = const []}) => {
      'profiles': (u) => [u.query.contains(other) ? kwame : esi],
      'rides': (u) => u.query.contains('limit=1&') || u.query.endsWith('limit=1') ? rides() : [...rides(), ...history()],
      'riders': (_) => [riderRow],
      'rider_locations': (_) => [{'rider_id': other, 'lat': 6.6090, 'lng': 0.4760, 'updated_at': ago()}],
      'payments': (_) => payments,
      'fare_settings': (_) => [fares],
      'ratings': (_) => [],
    };

Map<String, dynamic> asRider(Map<String, dynamic> r) => {...r, 'customer_id': other, 'rider_id': me};

Db riderDb({String status = 'approved', bool online = false, List<Map<String, dynamic>> rides = const [], List<Map<String, dynamic>> offers = const [], Map<String, String> d = const {}, List<Map<String, dynamic>> payments = const []}) => {
      'profiles': (u) => [u.query.contains(other) ? {...esi, 'id': other} : {...kwame, 'id': me}],
      'riders': (_) => [{...riderRow, 'id': me, 'status': status, 'is_online': online}],
      'rider_documents': (_) => docs(d),
      'rides': (u) {
        final q = u.query;
        if (q.contains('id=eq.$rideId')) return [ride('requested')];
        if (q.contains('limit=1&') || q.endsWith('limit=1')) return rides;
        return [for (final r in history()) asRider(r)];
      },
      'ride_offers': (u) => u.query.contains('select=status') ? [for (var i = 0; i < 25; i++) {'status': i < 23 ? 'accepted' : 'declined'}] : offers,
      'payments': (_) => payments,
      'ratings': (_) => [],
      'rider_locations': (_) => [],
      'fare_settings': (_) => [fares],
    };

Db adminDb() => {
      'profiles': (_) => [{...esi, 'role': 'admin', 'full_name': 'Selorm Dzokoto'}],
      'riders': (u) => u.query.contains('status=eq.pending')
          ? [{...riderRow, 'status': 'pending', 'created_at': ago(hours: 26), 'rider_documents': docs({'national_id': 'verified', 'drivers_license': 'pending', 'vehicle_registration': 'pending', 'insurance': 'pending'}), 'profiles': {...kwame, 'full_name': 'Bright Kpodo'}},
             {...riderRow, 'id': 'r9', 'status': 'pending', 'created_at': ago(hours: 3), 'rider_documents': docs({'national_id': 'pending'}), 'profiles': {...kwame, 'full_name': 'Eyram Sosu'}}]
          : [riderRow, {...riderRow, 'id': 'r3', 'is_online': false, 'rating_count': 0, 'profiles': {...kwame, 'full_name': 'Prosper Adzo'}},
             {...riderRow, 'id': 'r4', 'profiles': {...kwame, 'full_name': 'Korku Avi', 'is_suspended': true}},
             {...riderRow, 'id': 'r5', 'status': 'pending', 'created_at': ago(hours: 26), 'profiles': {...kwame, 'full_name': 'Bright Kpodo'}}],
      'rides': (u) => history(),
      'rider_locations': (_) => [{'rider_id': other, 'lat': 6.6, 'lng': 0.47, 'updated_at': ago()}],
      'admin_daily_stats': (_) => [{'day': '2026-12-24', 'completed_rides': 41, 'gross_fares': 1148, 'commission': 172.2}],
      'complaints': (_) => [
            {'id': 'c1', 'ride_id': rideId, 'category': 'Unsafe riding', 'description': 'He passed through a red light near Main Station.', 'status': 'open', 'against_id': other, 'created_at': ago(hours: 25), 'reporter': esi, 'against': kwame},
            {'id': 'c2', 'ride_id': rideId, 'category': 'Lost item', 'description': 'Lost item', 'status': 'open', 'against_id': other, 'created_at': ago(hours: 3), 'reporter': esi, 'against': kwame},
          ],
      'rider_documents': (_) => docs({'national_id': 'verified', 'drivers_license': 'pending', 'vehicle_registration': 'rejected', 'insurance': 'pending'}),
    };

List<Map<String, dynamic>> offer() => [
      {'id': 'o1', 'ride_id': rideId, 'rider_id': me, 'status': 'pending', 'created_at': ago(seconds: 6), 'expires_at': iso(DateTime.now().add(const Duration(seconds: 14)))},
    ];

class Shot {
  Shot(this.name, this.build, {this.data, this.steps, this.offer, this.approvalSeen = true});
  final String name;
  final Widget Function() build;
  final Db Function()? data;
  final Future<void> Function(WidgetTester)? steps;
  final Object? Function()? offer;
  final bool approvalSeen;
}

Future<void> settle(WidgetTester t, [int n = 10]) async {
  for (var i = 0; i < n; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 60));
    await t.pump(const Duration(milliseconds: 60));
  }
}

Future<void> Function(WidgetTester) tapText(List<String> texts) => (t) async {
      for (final x in texts) {
        for (var i = 0; i < 12 && find.text(x).evaluate().isEmpty; i++) {
          await t.drag(find.byType(Scrollable).first, const Offset(0, -200), warnIfMissed: false);
          await t.pump();
        }
        if (find.text(x).hitTestable().evaluate().isEmpty) {
          await t.ensureVisible(find.text(x).first);
          await t.pump();
        }
        final f = find.text(x).hitTestable();
        await t.tap(f.evaluate().isEmpty ? find.text(x).first : f.first, warnIfMissed: true);
        await settle(t);
      }
    };

const pick = Place(LatLng(6.6008, 0.4713), 'Ho Central Market');
final recents = [
  Place(const LatLng(6.62, 0.482), 'Ho Teaching Hospital', lastTrip: DateTime.now().subtract(const Duration(days: 2))),
  Place(const LatLng(6.605, 0.4650), 'Main Station', lastTrip: DateTime.now().subtract(const Duration(days: 12))),
];
final riderInfo = {...kwame, ...riderRow};

final shots = <Shot>[
  Shot('C01', () => const SplashScreen()),
  Shot('C02', () => const AuthScreen()),
  Shot('C03', () => const AuthScreen(), steps: (t) async {
    await tapText(['Create account'])(t);
    await t.enterText(find.byType(TextField), '0245550142');
    await settle(t, 3);
  }),
  Shot('C04', () => const AuthScreen(), steps: (t) async {
    await tapText(['Create account'])(t);
    await t.enterText(find.byType(TextField), '0245550142');
    await tapText(['Send code'])(t);
    await t.enterText(find.byType(TextField), '4071');
    await settle(t, 3);
  }),
  Shot('C05', () => NameScreen(onDone: () {})),
  Shot('C06', () => const AppGate(), data: () => customerDb(() => [])),
  Shot('C07', () => SearchScreen(pickup: pick, recent: recents, fares: fares)),
  Shot('C07b', () => const PickOnMapScreen(start: LatLng(6.6, 0.47), forPickup: false)),
  Shot('C08', () => const AppGate(), data: () => customerDb(() => []), steps: tapText(['Ho Teaching Hospital'])),
  Shot('C09', () => const AppGate(), data: () => customerDb(() => [ride('requested')]), offer: () => {...offer().first, 'expires_at': iso(DateTime.now().add(const Duration(seconds: 27)))}, steps: (t) => settle(t, 125)),
  Shot('C10', () => const AppGate(), data: () => customerDb(() => [ride('no_rider_found')])),
  Shot('C10b', () => const AppGate(), data: () => customerDb(() => [ride('cancelled')])),
  Shot('C11', () => const AppGate(), data: () => customerDb(() => [ride('arriving')])),
  Shot('C12', () => CheckRiderScreen(ride: ride('arriving'), rider: riderInfo, onSafety: () {})),
  Shot('C13', () => const AppGate(), data: () => customerDb(() => [ride('in_progress')])),
  Shot('C14', () => const AppGate(), data: () => customerDb(() => [ride('completed')])),
  Shot('C16', () => const AppGate(), data: () => customerDb(() => [ride('completed')], payments: [{'id': 'p', 'ride_id': rideId, 'status': 'paid', 'amount': 14.6, 'paid_at': ago(minutes: 1)}]), steps: (t) async {
    await t.tap(find.bySemanticsLabel('4 stars'));
    await tapText(['Rode safely', 'Clean helmet'])(t);
  }),
  Shot('C17', () => const AppGate(), data: () => customerDb(() => []), steps: tapText(['Trips'])),
  Shot('C18', () => ReceiptScreen(ride: history().first, asRider: false), data: () => customerDb(() => [])),
  Shot('C19', () => ReportScreen(ride: ride('completed'), asRider: false)),
  Shot('C20', () => SafetyScreen(ride: ride('in_progress'), otherPerson: 'Kwame Mensah', bike: riderInfo)),
  Shot('C21', () => const AppGate(), data: () => customerDb(() => []), steps: tapText(['Account'])),
  Shot('C22', () => const AppGate(), data: () => customerDb(() => [], payments: [{'ride_id': rideId, 'amount': 14.6, 'status': 'paid', 'paid_at': ago(hours: 1)}, {'ride_id': 'a2000000', 'amount': 17, 'status': 'refunded', 'paid_at': ago(days: 7)}]), steps: tapText(['Payment'])),
  Shot('R01', () => const SplashScreen(rider: true)),
  Shot('R03', () => const RiderRegistrationScreen(), data: () => {...customerDb(() => []), 'riders': (_) => []}),
  Shot('R04', () => const RiderRegistrationScreen(), data: () => {...customerDb(() => []), 'riders': (_) => []}, steps: tapText(['Start registration'])),
  Shot('R05', () => const AppGate(), data: () => riderDb(status: 'pending', d: {'national_id': 'pending', 'drivers_license': 'pending'})),
  Shot('R06', () => const CaptureScreen(type: 'insurance')),
  Shot('R07', () => const AppGate(), data: () => riderDb(status: 'pending', d: {'national_id': 'pending', 'drivers_license': 'pending', 'vehicle_registration': 'pending', 'insurance': 'pending'})),
  Shot('R08', () => const AppGate(), data: () => riderDb(status: 'pending', d: {'national_id': 'verified', 'drivers_license': 'verified', 'vehicle_registration': 'verified', 'insurance': 'rejected'})),
  Shot('R09', () => const AppGate(), data: () => riderDb(), approvalSeen: false),
  Shot('R10', () => const AppGate(), data: () => riderDb()),
  Shot('R11', () => const AppGate(), data: () => riderDb(online: true)),
  Shot('R12', () => const AppGate(), data: () => riderDb(online: true, offers: offer())),
  Shot('R13', () => const AppGate(), data: () => riderDb(online: true, rides: [asRider(ride('arriving'))])),
  Shot('R14', () => const AppGate(), data: () => riderDb(online: true, rides: [asRider(ride('arriving'))]), steps: tapText(['I have arrived'])),
  Shot('R15', () => const AppGate(), data: () => riderDb(online: true, rides: [asRider(ride('in_progress'))])),
  Shot('R16a', () => const AppGate(), data: () => riderDb(online: true, rides: [asRider(ride('completed'))])),
  Shot('R16', () => const AppGate(), data: () => riderDb(online: true, rides: [asRider(ride('completed'))], payments: [{'id': 'p', 'ride_id': rideId, 'status': 'paid'}])),
  Shot('R17', () => const AppGate(), data: () => riderDb(), steps: tapText(['Earnings'])),
  Shot('R18', () => const AppGate(), data: () => riderDb(), steps: tapText(['Trips'])),
  Shot('R18b', () => ReceiptScreen(ride: asRider(history().first), asRider: true), data: () => riderDb()),
  Shot('R19', () => const AppGate(), data: () => riderDb(d: {'national_id': 'verified', 'drivers_license': 'verified', 'vehicle_registration': 'verified', 'insurance': 'verified'}), steps: tapText(['Account'])),
  Shot('A02', () => const AppGate(), data: adminDb),
  Shot('A04', () => const AppGate(), data: adminDb, steps: tapText(['Riders'])),
  Shot('A05', () => RiderProfileScreen(rider: riderRow), data: adminDb),
  Shot('A06', () => const AppGate(), data: adminDb, steps: tapText(['Documents'])),
  Shot('A06b', () => RiderReviewScreen(rider: {...riderRow, 'status': 'pending'}), data: adminDb),
  Shot('A09', () => const AppGate(), data: adminDb, steps: tapText(['Complaints'])),
];

void main() {
  final problems = <String>[];
  debugDisableShadows = false;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final font = FontLoader('Archivo')..addFont(Future.value(ByteData.sublistView(File('assets/fonts/Archivo.ttf').readAsBytesSync())));
    await font.load();
    SharedPreferences.setMockInitialValues({});
    await Prefs.load();
    GoogleMapsFlutterPlatform.instance = FakeMaps();
    GeolocatorPlatform.instance = FakeGeo();
    await Supabase.initialize(
      url: 'http://localhost',
      anonKey: 'x',
      httpClient: MockClient(handler),
      authOptions: const FlutterAuthClientOptions(localStorage: EmptyLocalStorage(), detectSessionInUri: false, autoRefreshToken: false),
    );
    String b(Object o) => base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
    final exp = DateTime.now().add(const Duration(days: 5)).millisecondsSinceEpoch ~/ 1000;
    final jwt = '${b({'alg': 'HS256', 'typ': 'JWT'})}.${b({'sub': me, 'exp': exp, 'role': 'authenticated'})}.x';
    await supabase.auth.recoverSession(jsonEncode({
      'access_token': jwt, 'token_type': 'bearer', 'expires_in': 432000, 'expires_at': exp, 'refresh_token': 'r',
      'user': {'id': me, 'aud': 'authenticated', 'role': 'authenticated', 'app_metadata': {}, 'user_metadata': {}, 'created_at': ago(days: 30), 'phone': '233245550142'},
    }));
  });

  tearDownAll(() {
    File('shots/problems.txt')
      ..createSync(recursive: true)
      ..writeAsStringSync('unknown tables: $unknown\n${problems.join('\n')}');
  });

  // ignore: prefer_const_declarations
  const sizes = [('design', Size(390, 844), 1.0), ('small', Size(360, 640), 1.0), ('large', Size(360, 640), 1.8)];
  final only = Platform.environment['ONLY'] ?? '';

  for (final (label, size, scale) in sizes) {
    for (final s in shots) {
      if (only.isNotEmpty && !only.split(',').contains(s.name)) continue;
      testWidgets('$label ${s.name}', (t) async {
        final old = FlutterError.onError;
        FlutterError.onError = (d) => problems.add('$label ${s.name}: ${d.exceptionAsString().split('\n').first} ${d.toString().split('\n').where((l) => l.contains('.dart:')).take(2).join(' ')}');
        t.view.physicalSize = size * 2;
        t.view.devicePixelRatio = 2;
        t.view.padding = FakeViewPadding(top: (label == 'design' ? 47 : 28) * 2, bottom: 0);
        t.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(t.view.reset);
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        final key = GlobalKey();
        debugDisableShadows = false;
        await t.runAsync(() async {
          await runZonedGuarded(() async {
            try {
              db = s.data?.call() ?? {};
              rpcOffer = s.offer?.call();
              SharedPreferences.setMockInitialValues({'approval_seen_$me': s.approvalSeen});
              await Prefs.load();
              await t.pumpWidget(RepaintBoundary(key: key, child: MaterialApp(debugShowCheckedModeBanner: false, theme: buildOkadaTheme(), builder: okadaTextScale, home: s.build())));
              await settle(t, 14);
              await s.steps?.call(t);
              await settle(t, 4);
              final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
              final img = await boundary.toImage(pixelRatio: label == 'design' ? 2 : 1.4);
              final png = await img.toByteData(format: ui.ImageByteFormat.png);
              File('shots/$label/${s.name}.png')
                ..createSync(recursive: true)
                ..writeAsBytesSync(png!.buffer.asUint8List());
            } catch (e, st) {
              problems.add('$label ${s.name}: THREW $e ${st.toString().split('\n').take(4).join(' ')}');
            }
            await t.pumpWidget(const SizedBox());
            await t.pump();
          }, (e, st) => problems.add('$label ${s.name}: async $e'));
        });
        FlutterError.onError = old;
        debugDisableShadows = true;
        t.takeException();
      });
    }
  }
}

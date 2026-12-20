import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

void main() => runApp(const HelyxApp());
const navy = Color(0xFF07111F), panel = Color(0xFF111F32), cyan = Color(0xFF38D9F5), muted = Color(0xFF91A4BA);
final serviceId = Guid('12345678-1234-1234-1234-123456789000');
final characteristicId = Guid('12345678-1234-1234-1234-123456789001');

class HelyxApp extends StatelessWidget {
  const HelyxApp({super.key});
  @override Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false, title: 'HELYX',
    theme: ThemeData(useMaterial3: true, brightness: Brightness.dark, scaffoldBackgroundColor: navy, colorScheme: ColorScheme.fromSeed(seedColor: cyan, brightness: Brightness.dark)),
    home: const HelyxShell());
}

class HelyxShell extends StatefulWidget {
  const HelyxShell({super.key});
  @override State<HelyxShell> createState() => _HelyxShellState();
}

class _HelyxShellState extends State<HelyxShell> {
  int tab = 0;
  bool scanning = false, connecting = false, locating = false;
  String status = 'Kask bağlantısı bekleniyor';
  BluetoothDevice? device;
  final List<ScanResult> discoveredDevices = [];
  BluetoothCharacteristic? characteristic;
  StreamSubscription<List<ScanResult>>? scanSub;
  StreamSubscription<List<int>>? dataSub;
  StreamSubscription<Position>? positionSub;
  Position? position;
  Map<String, dynamic> sensor = {};
  final List<String> events = [];

  @override void initState() { super.initState(); _locate(silent: true); }

  Future<void> _locate({bool silent = false}) async {
    if (mounted) setState(() => locating = true);
    try {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
        if (!silent) _message('Konum izni verilmedi. Ayarlardan HELYX için konum iznini açın.');
      } else if (!await Geolocator.isLocationServiceEnabled()) {
        if (!silent) _message('Telefonun konum/GPS hizmetini açın.');
      } else {
        final p = await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 20)));
        if (mounted) setState(() => position = p);
        positionSub ??= Geolocator.getPositionStream(locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: 5)).listen((p) { if (mounted) setState(() => position = p); });
      }
    } catch (e) { if (!silent) _message('Konum alınamadı: $e'); }
    if (mounted) setState(() => locating = false);
  }

  Future<void> _scan() async {
    if (scanning || connecting) return;
    try {
      if (!await FlutterBluePlus.isSupported) { _message('Bu telefonda Bluetooth LE desteklenmiyor.'); return; }
      final state = await FlutterBluePlus.adapterState.first;
      if (state != BluetoothAdapterState.on) {
        if (Theme.of(context).platform == TargetPlatform.android) { await FlutterBluePlus.turnOn(); }
        else { _message('Bluetooth’u Ayarlar bölümünden açın.'); return; }
      }
      await scanSub?.cancel();
      setState(() {
        scanning = true;
        discoveredDevices.clear();
        status = 'Yakındaki Bluetooth cihazları aranıyor…';
      });
      scanSub = FlutterBluePlus.onScanResults.listen((results) {
        if (!mounted) return;
        setState(() {
          for (final r in results) {
            final index = discoveredDevices.indexWhere((x) => x.device.remoteId == r.device.remoteId);
            if (index == -1) {
              discoveredDevices.add(r);
            } else {
              discoveredDevices[index] = r;
            }
          }
          discoveredDevices.sort((a, b) => b.rssi.compareTo(a.rssi));
        });
      }, onError: (e) {
        if (mounted) setState(() { status = 'Tarama hatası: $e'; scanning = false; });
      });
      FlutterBluePlus.cancelWhenScanComplete(scanSub!);
      await FlutterBluePlus.startScan(timeout: const Duration(seconds: 12));
      if (mounted) setState(() {
        scanning = false;
        status = discoveredDevices.isEmpty
          ? 'Cihaz bulunamadı. Kaskın açık ve Bluetooth yayınının aktif olduğundan emin olun.'
          : '${discoveredDevices.length} cihaz bulundu. Bağlanmak için listeden seç.';
      });
    } catch (e) {
      if (mounted) setState(() { scanning = false; status = 'Bluetooth hatası: $e'; });
    }
  }

  Future<void> _connect(BluetoothDevice d) async {
    try {
      setState(() { scanning = false; connecting = true; status = 'Kaska bağlanılıyor…'; });
      await FlutterBluePlus.stopScan();
      await d.connect(timeout: const Duration(seconds: 15), license: License.free);
      final services = await d.discoverServices();
      BluetoothCharacteristic? found;
      for (final s in services) {
        if (s.serviceUuid == serviceId) {
          for (final c in s.characteristics) { if (c.characteristicUuid == characteristicId) found = c; }
        }
      }
      if (found == null) throw Exception('HELYX veri karakteristiği bulunamadı.');
      device = d; characteristic = found;
      await found.setNotifyValue(true);
      await dataSub?.cancel();
      dataSub = found.onValueReceived.listen(_handleData);
      final first = await found.read();
      if (first.isNotEmpty) _handleData(first);
      if (mounted) setState(() { connecting = false; status = 'HELYX kaskına bağlandı'; });
      d.connectionState.listen((s) {
        if (s == BluetoothConnectionState.disconnected && mounted) setState(() { device = null; characteristic = null; status = 'Bağlantı kesildi'; });
      });
    } catch (e) {
      try { await d.disconnect(); } catch (_) {}
      if (mounted) setState(() { connecting = false; device = null; status = 'Bağlantı kurulamadı: $e'; });
    }
  }

  void _handleData(List<int> bytes) {
    try {
      final value = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        sensor = value;
        if (value['smoke'] == true) events.insert(0, 'Duman uyarısı algılandı');
        if (value['crash'] == true) events.insert(0, 'Darbe / düşme algılandı');
        if (value['sos'] == true) events.insert(0, 'SOS acil durum sinyali');
        if (events.length > 50) events.removeLast();
      });
    } catch (_) { if (mounted) setState(() => status = 'Kask verisi okunamadı (JSON)'); }
  }

  void _message(String s) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s))); }

  @override void dispose() {
    scanSub?.cancel(); dataSub?.cancel(); positionSub?.cancel(); device?.disconnect(); super.dispose();
  }

  @override Widget build(BuildContext context) => Scaffold(
    body: SafeArea(child: Column(children: [
      Padding(padding: const EdgeInsets.fromLTRB(20, 16, 20, 12), child: Row(children: [
        Container(width: 42, height: 42, decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), gradient: const LinearGradient(colors: [cyan, Color(0xFF397BFF)])), child: const Icon(Icons.shield_moon, color: navy)),
        const SizedBox(width: 11),
        const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('HELYX', style: TextStyle(fontSize: 21, fontWeight: FontWeight.w900, letterSpacing: 2.5)), Text('SMART HELMET SYSTEM', style: TextStyle(color: muted, fontSize: 9, letterSpacing: 1.4))]),
        const Spacer(), Icon(device == null ? Icons.bluetooth_disabled : Icons.bluetooth_connected, color: device == null ? muted : cyan), const SizedBox(width: 5), Text(device == null ? 'BAĞLI DEĞİL' : 'BAĞLI', style: const TextStyle(color: muted, fontSize: 10)),
      ])),
      Expanded(child: IndexedStack(index: tab, children: [_dashboard(), _mapPage(), _historyPage()])),
    ])),
    bottomNavigationBar: NavigationBar(backgroundColor: const Color(0xFF0C1929), selectedIndex: tab, onDestinationSelected: (v) => setState(() => tab = v), destinations: const [
      NavigationDestination(icon: Icon(Icons.dashboard_rounded), label: 'Kontrol'),
      NavigationDestination(icon: Icon(Icons.map_rounded), label: 'Harita'),
      NavigationDestination(icon: Icon(Icons.history_rounded), label: 'Geçmiş'),
    ]),
  );

  Widget _dashboard() => ListView(padding: const EdgeInsets.all(18), children: [
    const Text('SÜRÜŞ MERKEZİ', style: TextStyle(color: muted, fontSize: 11, letterSpacing: 2, fontWeight: FontWeight.bold)),
    const SizedBox(height: 5), const Text('Güvenliğin tek ekranda.', style: TextStyle(fontSize: 23, fontWeight: FontWeight.w800)),
    const SizedBox(height: 16),
    Container(padding: const EdgeInsets.all(18), decoration: BoxDecoration(borderRadius: BorderRadius.circular(22), gradient: const LinearGradient(colors: [Color(0xFF173A56), Color(0xFF14243A), Color(0xFF111C30)]), border: Border.all(color: cyan.withOpacity(.25))), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Row(children: [Icon(Icons.bluetooth_searching, color: cyan), SizedBox(width: 8), Text('KASK BAĞLANTISI', style: TextStyle(fontWeight: FontWeight.bold, letterSpacing: 1)), Spacer(),]),
      const SizedBox(height: 12), const Text('HELYX SMART HELMET', style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800)),
      const SizedBox(height: 5), Text(status, style: const TextStyle(color: Color(0xFFB3C6D8), fontSize: 12)),
      const SizedBox(height: 14), Row(children: [
        Expanded(child: FilledButton.icon(onPressed: scanning || connecting ? null : _scan, icon: scanning || connecting ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.search), label: Text(scanning ? 'ARANIYOR…' : connecting ? 'BAĞLANIYOR…' : 'CİHAZ ARA'), style: FilledButton.styleFrom(backgroundColor: cyan, foregroundColor: navy))),
        if (device != null) ...[const SizedBox(width: 8), IconButton.filledTonal(onPressed: () async { await device?.disconnect(); setState(() { device = null; status = 'Bağlantı kesildi'; }); }, icon: const Icon(Icons.link_off))],
      ]),
      if (discoveredDevices.isNotEmpty) ...[
        const SizedBox(height: 14),
        const Text('BULUNAN CİHAZLAR', style: TextStyle(color: cyan, fontSize: 10, fontWeight: FontWeight.bold, letterSpacing: 1.3)),
        const SizedBox(height: 6),
        ...discoveredDevices.map((r) {
          final advertised = r.advertisementData.advName;
          final name = advertised.isNotEmpty ? advertised : r.device.platformName;
          final displayName = name.isNotEmpty ? name : 'İsimsiz Bluetooth cihazı';
          final isHelmet = name == 'AKILLI_KASK';
          return Container(
            margin: const EdgeInsets.only(bottom: 7),
            decoration: BoxDecoration(color: const Color(0xFF0B1B2C), borderRadius: BorderRadius.circular(12), border: Border.all(color: isHelmet ? cyan.withOpacity(.65) : Colors.white10)),
            child: ListTile(
              dense: true,
              leading: Icon(isHelmet ? Icons.shield : Icons.bluetooth, color: isHelmet ? cyan : muted),
              title: Text(displayName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
              subtitle: Text('${r.device.remoteId}  •  Sinyal: ${r.rssi} dBm', style: const TextStyle(color: muted, fontSize: 10)),
              trailing: const Icon(Icons.chevron_right, color: cyan),
              onTap: connecting ? null : () => _connect(r.device),
            ),
          );
        }),
      ],
    ])),
    const SizedBox(height: 14),
    Row(children: [Expanded(child: _metric('DUMAN', sensor['smoke'] == null ? '—' : sensor['smoke'] == true ? 'UYARI' : 'NORMAL', Icons.air, sensor['smoke'] == true)), const SizedBox(width: 10), Expanded(child: _metric('DÜŞME / DARBE', sensor['crash'] == null ? '—' : sensor['crash'] == true ? 'ALGILANDI' : 'NORMAL', Icons.health_and_safety, sensor['crash'] == true))]),
    const SizedBox(height: 10),
    Row(children: [Expanded(child: _metric('HIZ', sensor['speed'] == null ? '— km/sa' : sensor['speed'].toString() + ' km/sa', Icons.speed, false)), const SizedBox(width: 10), Expanded(child: _metric('İVME', sensor['acceleration']?.toString() ?? '—', Icons.show_chart, false))]),
    const SizedBox(height: 10),
    Row(children: [
      Expanded(child: _metric('ENGEL MESAFESİ', sensor['distanceCm'] == null ? '— cm' : '${sensor['distanceCm']} cm', Icons.social_distance, sensor['warningLevel'] == 'danger' || sensor['warningLevel'] == 'critical')),
      const SizedBox(width: 10),
      Expanded(child: _metric('UYARI SEVİYESİ', _warningText(), Icons.warning_amber_rounded, sensor['warningLevel'] == 'danger' || sensor['warningLevel'] == 'critical')),
    ]),
    const SizedBox(height: 10),
    Container(padding: const EdgeInsets.all(16), decoration: BoxDecoration(color: panel, borderRadius: BorderRadius.circular(18)), child: Row(children: [const Icon(Icons.sos, color: Color(0xFFFF647C), size: 28), const SizedBox(width: 12), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const Text('ACİL DURUM / SOS', style: TextStyle(fontWeight: FontWeight.bold)), Text(sensor['sos'] == true ? 'SOS AKTİF' : 'Geri sayım: ' + (sensor['countdown']?.toString() ?? '0') + ' sn', style: const TextStyle(color: muted, fontSize: 12))]))])),
    const SizedBox(height: 10), Text('Telefon GPS: ' + (position == null ? 'konum bekleniyor' : 'aktif'), style: const TextStyle(color: muted, fontSize: 11)),
  ]);

  String _warningText() {
    switch (sensor['warningLevel']) {
      case 'normal': return 'NORMAL';
      case 'attention': return 'DİKKAT';
      case 'danger': return 'TEHLİKE';
      case 'critical': return 'KRİTİK';
      default: return sensor['obstacle'] == true ? 'ENGEL' : 'BEKLENİYOR';
    }
  }

  Widget _metric(String title, String value, IconData icon, bool alert) => Container(
    constraints: const BoxConstraints(minHeight: 124), padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(color: panel, borderRadius: BorderRadius.circular(18), border: Border.all(color: alert ? Colors.redAccent.withOpacity(.5) : Colors.white.withOpacity(.05))),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Icon(icon, color: alert ? Colors.redAccent : cyan, size: 20), const SizedBox(height: 12), Text(title, style: const TextStyle(color: muted, fontSize: 9, letterSpacing: 1, fontWeight: FontWeight.bold)), const SizedBox(height: 5), Text(value, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800))]),
  );

  Widget _mapPage() {
    final point = position == null ? const LatLng(37.887, 41.132) : LatLng(position!.latitude, position!.longitude);
    return Padding(padding: const EdgeInsets.fromLTRB(14, 8, 14, 14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('CANLI KONUM', style: TextStyle(color: muted, fontSize: 11, letterSpacing: 2, fontWeight: FontWeight.bold)), const SizedBox(height: 8),
      Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(22), child: FlutterMap(options: MapOptions(initialCenter: point, initialZoom: position == null ? 12 : 16), children: [
        TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png', userAgentPackageName: 'com.helyx.helyx'),
        if (position != null) MarkerLayer(markers: [Marker(point: point, width: 48, height: 48, child: Container(decoration: BoxDecoration(color: cyan, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 3)), child: const Icon(Icons.my_location, color: navy)))]),
        RichAttributionWidget(attributions: [
          TextSourceAttribution('OpenStreetMap contributors'),
        ]),
      ]))),
      const SizedBox(height: 10), Row(children: [
        Expanded(child: Text(position == null ? 'Harita Batman merkezinde açılır. Konum izniyle işaretçiniz gösterilir.' : 'Enlem ' + position!.latitude.toStringAsFixed(5) + '  Boylam ' + position!.longitude.toStringAsFixed(5), style: const TextStyle(color: muted, fontSize: 11))),
        FilledButton.icon(onPressed: locating ? null : () => _locate(), icon: locating ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.my_location), label: const Text('KONUMUM')),
      ]),
    ]));
  }

  Widget _historyPage() => events.isEmpty
    ? const Center(child: Padding(padding: EdgeInsets.all(28), child: Column(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.shield_outlined, color: cyan, size: 48), SizedBox(height: 14), Text('Henüz olay kaydı yok', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)), SizedBox(height: 6), Text('Kasktan duman, darbe veya SOS olayı geldiğinde burada görünecek.', textAlign: TextAlign.center, style: TextStyle(color: muted))])))
    : ListView(padding: const EdgeInsets.all(18), children: [const Text('OLAY GEÇMİŞİ', style: TextStyle(color: muted, fontSize: 11, letterSpacing: 2, fontWeight: FontWeight.bold)), for (final e in events) ListTile(leading: const Icon(Icons.warning_amber_rounded, color: Color(0xFFFFB454)), title: Text(e))]);
}

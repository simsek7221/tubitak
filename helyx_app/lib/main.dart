import 'package:flutter/material.dart';

void main() => runApp(const HelyxApp());

const Color navy = Color(0xFF08111F);
const Color panel = Color(0xFF111F32);
const Color cyan = Color(0xFF38D9F5);
const Color muted = Color(0xFF91A4BA);

class HelyxApp extends StatelessWidget {
  const HelyxApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'HELYX',
    theme: ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: navy,
      colorScheme: ColorScheme.fromSeed(seedColor: cyan, brightness: Brightness.dark),
    ),
    home: const HelyxShell(),
  );
}

class HelyxShell extends StatefulWidget {
  const HelyxShell({super.key});
  @override
  State<HelyxShell> createState() => _HelyxShellState();
}

class _HelyxShellState extends State<HelyxShell> {
  int tab = 0;
  static const pages = [DashboardPage(), LocationPage(), HistoryPage()];

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(child: Column(children: [
      const _TopBar(),
      Expanded(child: pages[tab]),
    ])),
    bottomNavigationBar: NavigationBar(
      backgroundColor: const Color(0xFF0C1929),
      indicatorColor: cyan.withOpacity(.16),
      selectedIndex: tab,
      onDestinationSelected: (v) => setState(() => tab = v),
      destinations: const [
        NavigationDestination(icon: Icon(Icons.grid_view_rounded), label: 'Kontrol'),
        NavigationDestination(icon: Icon(Icons.map_outlined), label: 'Konum'),
        NavigationDestination(icon: Icon(Icons.history_rounded), label: 'Geçmiş'),
      ],
    ),
  );
}

class _TopBar extends StatelessWidget {
  const _TopBar();
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(22, 18, 22, 16),
    child: Row(children: [
      Container(
        width: 42, height: 42,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          gradient: const LinearGradient(colors: [cyan, Color(0xFF397BFF)]),
        ),
        child: const Icon(Icons.shield_moon_rounded, color: navy, size: 25),
      ),
      const SizedBox(width: 12),
      const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('HELYX', style: TextStyle(fontSize: 21, fontWeight: FontWeight.w900, letterSpacing: 2.6)),
        Text('SMART HELMET SYSTEM', style: TextStyle(color: muted, fontSize: 9, letterSpacing: 1.65, fontWeight: FontWeight.w600)),
      ]),
      const Spacer(),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
        decoration: BoxDecoration(color: const Color(0xFF17263A), borderRadius: BorderRadius.circular(30)),
        child: const Row(children: [
          Icon(Icons.bluetooth_disabled, color: muted, size: 15),
          SizedBox(width: 6),
          Text('BAĞLI DEĞİL', style: TextStyle(fontSize: 9, color: muted, letterSpacing: .6)),
        ]),
      ),
    ]),
  );
}

class DashboardPage extends StatelessWidget {
  const DashboardPage({super.key});
  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
    children: [
      const Text('SÜRÜŞ MERKEZİ', style: TextStyle(color: muted, fontSize: 11, letterSpacing: 2, fontWeight: FontWeight.bold)),
      const SizedBox(height: 7),
      const Text('Her şey kontrol altında.', style: TextStyle(fontSize: 23, fontWeight: FontWeight.w800)),
      const SizedBox(height: 18),
      const _ConnectionCard(),
      const SizedBox(height: 14),
      const Row(children: [
        Expanded(child: _StatusCard(title: 'DUMAN', value: '—', detail: 'Sensör verisi bekleniyor', icon: Icons.air_rounded)),
        SizedBox(width: 12),
        Expanded(child: _StatusCard(title: 'DÜŞME / DARBE', value: '—', detail: 'IMU verisi bekleniyor', icon: Icons.health_and_safety_outlined)),
      ]),
      const SizedBox(height: 12),
      const Row(children: [
        Expanded(child: _StatusCard(title: 'HIZ', value: '— km/sa', detail: 'GPS verisi bekleniyor', icon: Icons.speed_rounded)),
        SizedBox(width: 12),
        Expanded(child: _StatusCard(title: 'İVME', value: '—', detail: 'Sensör verisi bekleniyor', icon: Icons.show_chart_rounded)),
      ]),
      const SizedBox(height: 14),
      Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(color: panel, borderRadius: BorderRadius.circular(22), border: Border.all(color: Colors.white.withOpacity(.06))),
        child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(Icons.emergency_outlined, color: Color(0xFFFF647C)),
            SizedBox(width: 9),
            Text('ACİL DURUM', style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: 1)),
          ]),
          SizedBox(height: 10),
          Text('SOS ve geri sayım durumu, kask bağlantısı kurulduğunda burada görüntülenecek.', style: TextStyle(color: muted, height: 1.45, fontSize: 12)),
        ]),
      ),
      const SizedBox(height: 14),
      const Text('GÜVENLİK NOTU', style: TextStyle(color: muted, fontSize: 10, letterSpacing: 1.5, fontWeight: FontWeight.bold)),
      const SizedBox(height: 5),
      const Text('Bu ilk sürüm arayüzüdür. Bağlantı kurulana kadar sensör değerleri boş gösterilir; örnek veri kullanılmaz.', style: TextStyle(color: muted, fontSize: 11, height: 1.5)),
    ],
  );
}

class _ConnectionCard extends StatelessWidget {
  const _ConnectionCard();
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(19),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(23),
      gradient: const LinearGradient(colors: [Color(0xFF173A56), Color(0xFF14243A), Color(0xFF111C30)], begin: Alignment.topLeft, end: Alignment.bottomRight),
      border: Border.all(color: cyan.withOpacity(.2)),
    ),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Row(children: [
        Icon(Icons.bluetooth_searching_rounded, color: cyan, size: 20),
        SizedBox(width: 8),
        Text('KASK BAĞLANTISI', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, letterSpacing: 1.2)),
        Spacer(),
        Icon(Icons.circle, color: Color(0xFFFFB454), size: 8),
        SizedBox(width: 6),
        Text('BEKLENİYOR', style: TextStyle(color: Color(0xFFFFC477), fontSize: 9, fontWeight: FontWeight.bold)),
      ]),
      const SizedBox(height: 18),
      const Text('AKILLI KASK', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
      const SizedBox(height: 4),
      const Text('AKILLI_KASK cihazı ile bağlantı henüz kurulmadı.', style: TextStyle(color: Color(0xFFB3C6D8), fontSize: 11)),
      const SizedBox(height: 16),
      SizedBox(width: double.infinity, child: FilledButton.icon(
        onPressed: null,
        icon: const Icon(Icons.bluetooth_searching, size: 18),
        label: const Text('CİHAZ ARA — SONRAKİ AŞAMA'),
        style: FilledButton.styleFrom(
          backgroundColor: cyan, foregroundColor: navy,
          disabledBackgroundColor: cyan.withOpacity(.22), disabledForegroundColor: Colors.white70,
          padding: const EdgeInsets.symmetric(vertical: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
        ),
      )),
    ]),
  );
}

class _StatusCard extends StatelessWidget {
  final String title, value, detail;
  final IconData icon;
  const _StatusCard({required this.title, required this.value, required this.detail, required this.icon});
  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minHeight: 142),
    padding: const EdgeInsets.all(15),
    decoration: BoxDecoration(color: panel, borderRadius: BorderRadius.circular(19), border: Border.all(color: Colors.white.withOpacity(.055))),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Icon(icon, color: cyan, size: 20),
      const SizedBox(height: 13),
      Text(title, style: const TextStyle(color: muted, fontSize: 9, letterSpacing: 1, fontWeight: FontWeight.bold)),
      const SizedBox(height: 5),
      Text(value, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800)),
      const SizedBox(height: 4),
      Text(detail, style: const TextStyle(color: muted, fontSize: 9, height: 1.3)),
    ]),
  );
}

class LocationPage extends StatelessWidget {
  const LocationPage({super.key});
  @override
  Widget build(BuildContext context) => const _EmptyPage(
    icon: Icons.my_location_rounded, title: 'CANLI KONUM',
    message: 'Telefon GPS izni ve kask konum verisi bağlandığında canlı konum burada gösterilecek.',
  );
}

class HistoryPage extends StatelessWidget {
  const HistoryPage({super.key});
  @override
  Widget build(BuildContext context) => const _EmptyPage(
    icon: Icons.receipt_long_rounded, title: 'OLAY GEÇMİŞİ',
    message: 'Duman, düşme ve SOS olayları gerçekleştiğinde kayıtlar burada listelenecek.',
  );
}

class _EmptyPage extends StatelessWidget {
  final IconData icon;
  final String title, message;
  const _EmptyPage({required this.icon, required this.title, required this.message});
  @override
  Widget build(BuildContext context) => Center(child: Padding(
    padding: const EdgeInsets.all(30),
    child: Column(mainAxisSize: MainAxisSize.min, children: [
      Container(width: 76, height: 76,
        decoration: BoxDecoration(color: cyan.withOpacity(.1), borderRadius: BorderRadius.circular(24)),
        child: Icon(icon, color: cyan, size: 35)),
      const SizedBox(height: 20),
      Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, letterSpacing: 1.5)),
      const SizedBox(height: 9),
      Text(message, textAlign: TextAlign.center, style: const TextStyle(color: muted, fontSize: 12, height: 1.6)),
    ]),
  ));
}

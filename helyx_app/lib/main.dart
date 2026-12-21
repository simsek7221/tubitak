import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:flutter_tts/flutter_tts.dart';

const bg=Color(0xFF070D17), panel=Color(0xFF111C2B), cyan=Color(0xFF28C8FF), muted=Color(0xFF91A4BA);
final serviceId=Guid('12345678-1234-1234-1234-123456789000');
final characteristicId=Guid('12345678-1234-1234-1234-123456789001');
void main()=>runApp(const HelyxApp());

class HelyxApp extends StatelessWidget{
 const HelyxApp({super.key});
 @override Widget build(BuildContext context)=>MaterialApp(debugShowCheckedModeBanner:false,title:'HELYX',theme:ThemeData(useMaterial3:true,brightness:Brightness.dark,scaffoldBackgroundColor:bg,colorScheme:ColorScheme.fromSeed(seedColor:cyan,brightness:Brightness.dark)),home:const HelyxHome());
}
class HelyxHome extends StatefulWidget{const HelyxHome({super.key});@override State<HelyxHome> createState()=>_HelyxHomeState();}
class _HelyxHomeState extends State<HelyxHome>{
 int tab=0; bool scanning=false,connecting=false,listening=false,locating=false;
 String status='Kask bağlantısı bekleniyor',gpsSource='Telefon GPS',reply='Merhaba! Sürüş bilgilerini sorabilirsin.';
 BluetoothDevice? device; BluetoothCharacteristic? characteristic;
 StreamSubscription<List<ScanResult>>? scanSub; StreamSubscription<List<int>>? dataSub; StreamSubscription<Position>? posSub;
 final devices=<ScanResult>[]; final events=<String>[];
 final speech=stt.SpeechToText(); final tts=FlutterTts();
 Position? phonePos,helmetPos,previousHelmet; DateTime? previousHelmetTime;
 Map<String,dynamic> sensor={}; SharedPreferences? prefs; Timer? timer;
 double speed=0,totalKm=0,maxSpeed=0,averageSpeed=0,speedSum=0; int rideSeconds=0,samples=0;

 @override void initState(){super.initState();_init();}
 Future<void> _init()async{
  prefs=await SharedPreferences.getInstance();
  totalKm=prefs?.getDouble('totalKm')??0; maxSpeed=prefs?.getDouble('maxSpeed')??0; averageSpeed=prefs?.getDouble('averageSpeed')??0; rideSeconds=prefs?.getInt('rideSeconds')??0;
  await _locate(true);
  timer=Timer.periodic(const Duration(seconds:1),(_){if(speed>2&&mounted){setState(()=>rideSeconds++);_save();}});
 }
 Future<void> _save()async{await prefs?.setDouble('totalKm',totalKm);await prefs?.setDouble('maxSpeed',maxSpeed);await prefs?.setDouble('averageSpeed',averageSpeed);await prefs?.setInt('rideSeconds',rideSeconds);}
 void _record(double v){if(!v.isFinite||v<0||v>350)return;speed=v;if(v>2){samples++;speedSum+=v;averageSpeed=speedSum/samples;if(v>maxSpeed)maxSpeed=v;}}
 Future<void> _locate([bool silent=false])async{
  if(mounted)setState(()=>locating=true);
  try{
   var p=await Geolocator.checkPermission();if(p==LocationPermission.denied)p=await Geolocator.requestPermission();
   if(p==LocationPermission.denied||p==LocationPermission.deniedForever){if(!silent)_toast('Konum izni gerekli.');}
   else if(await Geolocator.isLocationServiceEnabled()){
    final current=await Geolocator.getCurrentPosition(locationSettings:const LocationSettings(accuracy:LocationAccuracy.best,timeLimit:Duration(seconds:20)));
    if(mounted)setState(()=>phonePos=current);
    posSub??=Geolocator.getPositionStream(locationSettings:const LocationSettings(accuracy:LocationAccuracy.best,distanceFilter:3)).listen((p){if(!mounted)return;setState((){phonePos=p;if(gpsSource!='Kask GPS'){gpsSource='Telefon GPS';_record(math.max(0.0,p.speed*3.6));}});});
   }else if(!silent)_toast('Telefon GPS hizmetini aç.');
  }catch(e){if(!silent)_toast('Konum alınamadı: '+e.toString());}
  if(mounted)setState(()=>locating=false);
 }
 Future<void> _scan()async{
  if(scanning||connecting)return;
  try{
   if(!await FlutterBluePlus.isSupported){_toast('Bluetooth LE desteklenmiyor.');return;}
   if(await FlutterBluePlus.adapterState.first!=BluetoothAdapterState.on)await FlutterBluePlus.turnOn();
   await scanSub?.cancel();setState((){scanning=true;devices.clear();status='Bluetooth cihazları aranıyor…';});
   scanSub=FlutterBluePlus.onScanResults.listen((results){if(!mounted)return;setState((){for(final r in results){final i=devices.indexWhere((x)=>x.device.remoteId==r.device.remoteId);if(i<0){devices.add(r);}else{devices[i]=r;}}devices.sort((a,b)=>b.rssi.compareTo(a.rssi));});});
   FlutterBluePlus.cancelWhenScanComplete(scanSub!);await FlutterBluePlus.startScan(timeout:const Duration(seconds:12));
   if(mounted)setState((){scanning=false;status=devices.isEmpty?'Cihaz bulunamadı.':'Bağlanmak için cihaz seç.';});
  }catch(e){if(mounted)setState((){scanning=false;status='Bluetooth hatası: '+e.toString();});}
 }
 Future<void> _connect(BluetoothDevice d)async{
  try{
   setState((){connecting=true;status='Kaska bağlanılıyor…';});await FlutterBluePlus.stopScan();await d.connect(timeout:const Duration(seconds:15),license:License.free);
   final services=await d.discoverServices();BluetoothCharacteristic? found;
   for(final s in services){if(s.serviceUuid==serviceId){for(final c in s.characteristics){if(c.characteristicUuid==characteristicId)found=c;}}}
   if(found==null)throw Exception('HELYX veri kanalı bulunamadı.');
   device=d;characteristic=found;await found.setNotifyValue(true);await dataSub?.cancel();dataSub=found.onValueReceived.listen(_handleData);
   final initial=await found.read();if(initial.isNotEmpty)_handleData(initial);
   if(mounted)setState((){connecting=false;status='HELYX kaskına bağlandı';});
   d.connectionState.listen((s){if(s==BluetoothConnectionState.disconnected&&mounted)setState((){device=null;characteristic=null;status='Bağlantı kesildi';gpsSource='Telefon GPS';});});
  }catch(e){try{await d.disconnect();}catch(_){}if(mounted)setState((){connecting=false;status='Bağlantı kurulamadı: '+e.toString();});}
 }
 void _handleData(List<int> bytes){
  try{
   final v=jsonDecode(utf8.decode(bytes)) as Map<String,dynamic>;if(!mounted)return;
   setState((){
    sensor=v;final lat=(v['lat'] as num?)?.toDouble(),lon=(v['lng'] as num?)?.toDouble();
    final valid=v['gps']==true&&lat!=null&&lon!=null&&lat.abs()>.0001&&lon.abs()>.0001;
    if(valid){
     final now=DateTime.now();helmetPos=Position(longitude:lon,latitude:lat,timestamp:now,accuracy:5,altitude:0,altitudeAccuracy:0,heading:0,headingAccuracy:0,speed:0,speedAccuracy:0,isMocked:false);
     if(previousHelmet!=null&&previousHelmetTime!=null){final m=Geolocator.distanceBetween(previousHelmet!.latitude,previousHelmet!.longitude,lat,lon);final s=now.difference(previousHelmetTime!).inMilliseconds/1000;if(s>.5&&s<15&&m<500){_record(m/s*3.6);totalKm+=m/1000;_save();}}
     previousHelmet=helmetPos;previousHelmetTime=now;gpsSource='Kask GPS';
    }else if(phonePos!=null){gpsSource='Telefon GPS';_record(math.max(0.0,phonePos!.speed*3.6));}
    if(v['smoke']==true)_event('Duman uyarısı');if(v['crash']==true)_event('Darbe / düşme algılandı');if(v['sos']==true)_event('SOS sinyali');
   });
  }catch(_){if(mounted)setState(()=>status='Kask verisi okunamadı.');}
 }
 void _event(String e){if(events.isEmpty||events.first!=e)events.insert(0,DateTime.now().toString().substring(0,16)+' • '+e);if(events.length>60)events.removeLast();}
 Future<void> _listen()async{
  final ok=await speech.initialize(onStatus:(s){if(s=='done'||s=='notListening'){if(mounted)setState(()=>listening=false);}},onError:(_){if(mounted)setState(()=>listening=false);});
  if(!ok){_toast('Bu cihazda ses tanıma kullanılamıyor.');return;}setState(()=>listening=true);
  await speech.listen(localeId:'tr_TR',listenFor:const Duration(seconds:12),onResult:(r){if(r.finalResult)_answer(r.recognizedWords);});
 }
 Future<void> _answer(String words)async{
  final q=words.toLowerCase();String a;
  if(q.contains('hız')){a='Şu anki hızın '+speed.toStringAsFixed(0)+' kilometre saat. Kaynak '+gpsSource+'.';}
  else if(q.contains('duman')){a=sensor['smoke']==true?'Duman uyarısı aktif. Güvenli yerde dur.':'Duman sensöründe aktif uyarı yok.';}
  else if(q.contains('kaza')||q.contains('darbe')){a=sensor['crash']==true?'Darbe algılandı.':'Darbe alarmı görünmüyor.';}
  else if(q.contains('mesafe')||q.contains('engel')){a='Engel mesafesi '+(sensor['distanceCm']?.toString()??'henüz yok')+' santimetre.';}
  else if(q.contains('gps')||q.contains('konum')){a='Hız kaynağı '+gpsSource+'.';}
  else if(q.contains('istatistik')||q.contains('ortalama')){a='Ortalama hız '+averageSpeed.toStringAsFixed(1)+', en yüksek hız '+maxSpeed.toStringAsFixed(0)+' kilometre saat. Toplam mesafe '+totalKm.toStringAsFixed(1)+' kilometre.';}
  else if(q.contains('sos')){a=sensor['sos']==true?'SOS aktif.':'SOS şu anda aktif değil.';}
  else{a='Hız, GPS, duman, kaza, engel ve sürüş istatistiklerini sorabilirsin.';}
  setState(()=>reply=a);await tts.setLanguage('tr-TR');await tts.speak(a);
 }
 String _warning(){switch(sensor['warningLevel']){case 'normal':return 'NORMAL';case 'attention':return 'DİKKAT';case 'danger':return 'TEHLİKE';case 'critical':return 'KRİTİK';default:return 'BEKLENİYOR';}}
 Position? get activePos=>gpsSource=='Kask GPS'?helmetPos:phonePos;
 void _toast(String s){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(s)));}
 @override void dispose(){timer?.cancel();scanSub?.cancel();dataSub?.cancel();posSub?.cancel();speech.stop();tts.stop();device?.disconnect();super.dispose();}

 @override Widget build(BuildContext context)=>Scaffold(
  appBar:AppBar(backgroundColor:bg,titleSpacing:18,title:Row(children:[
   Container(width:39,height:39,decoration:BoxDecoration(borderRadius:BorderRadius.circular(12),gradient:const LinearGradient(colors:[cyan,Color(0xFF2468D9)])),child:const Icon(Icons.shield_moon_rounded,color:bg,size:25)),
   const SizedBox(width:10),const Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('HELYX',style:TextStyle(fontWeight:FontWeight.w900,letterSpacing:2.5,fontSize:20)),Text('SMART HELMET SYSTEM',style:TextStyle(fontSize:8,color:muted,letterSpacing:1.4))]),
   const Spacer(),Icon(device==null?Icons.bluetooth_disabled:Icons.bluetooth_connected,color:device==null?muted:cyan),const SizedBox(width:5),Text(device==null?'OFFLINE':'ONLINE',style:const TextStyle(fontSize:9,color:muted))
  ])),
  body:IndexedStack(index:tab,children:[_dashboard(),_mapPage(),_statsPage(),_assistantPage()]),
  bottomNavigationBar:NavigationBar(backgroundColor:const Color(0xFF0B1523),selectedIndex:tab,onDestinationSelected:(v)=>setState(()=>tab=v),destinations:const[
   NavigationDestination(icon:Icon(Icons.speed),label:'Kokpit'),NavigationDestination(icon:Icon(Icons.map_outlined),label:'Harita'),NavigationDestination(icon:Icon(Icons.insights),label:'İstatistik'),NavigationDestination(icon:Icon(Icons.mic_none),label:'Asistan')])
 );

 Widget _dashboard()=>ListView(padding:const EdgeInsets.fromLTRB(16,8,16,22),children:[
  const Text('SÜRÜŞ KOKPİTİ',style:TextStyle(color:muted,fontSize:10,letterSpacing:2,fontWeight:FontWeight.bold)),const SizedBox(height:4),const Text('Yolculuğun kontrolü sende.',style:TextStyle(fontSize:21,fontWeight:FontWeight.w800)),const SizedBox(height:12),
  Container(padding:const EdgeInsets.all(16),decoration:BoxDecoration(borderRadius:BorderRadius.circular(24),gradient:const LinearGradient(colors:[Color(0xFF132C45),Color(0xFF101B2B),Color(0xFF0B1421)]),border:Border.all(color:cyan.withOpacity(.25))),child:Column(children:[
   Row(children:[const Icon(Icons.radar,color:cyan),const SizedBox(width:8),const Text('CANLI HIZ',style:TextStyle(letterSpacing:1.5,fontWeight:FontWeight.bold)),const Spacer(),Text(gpsSource,style:const TextStyle(color:cyan,fontSize:10,fontWeight:FontWeight.bold))]),
   SizedBox(height:205,width:double.infinity,child:CustomPaint(painter:SpeedPainter(speed:speed),child:Center(child:Padding(padding:const EdgeInsets.only(top:42),child:Column(mainAxisSize:MainAxisSize.min,children:[Text(speed.toStringAsFixed(0),style:const TextStyle(fontSize:65,fontWeight:FontWeight.w900,letterSpacing:-2)),const Text('km/sa',style:TextStyle(color:muted,fontSize:14,letterSpacing:2))]))))),
   Text(gpsSource=='Kask GPS'?'Kask GPS • Birincil kaynak':'Telefon GPS • Yedek kaynak',style:const TextStyle(color:muted,fontSize:10))
  ])),
  const SizedBox(height:12),Row(children:[Expanded(child:_tile('DUMAN',sensor['smoke']==null?'BEKLENİYOR':sensor['smoke']==true?'UYARI':'NORMAL',Icons.air,sensor['smoke']==true)),const SizedBox(width:9),Expanded(child:_tile('KAZA / DARBE',sensor['crash']==null?'BEKLENİYOR':sensor['crash']==true?'ALGILANDI':'GÜVENLİ',Icons.health_and_safety,sensor['crash']==true))]),
  const SizedBox(height:9),Row(children:[Expanded(child:_tile('ENGEL',sensor['distanceCm']==null?'— cm':sensor['distanceCm'].toString()+' cm',Icons.social_distance,sensor['warningLevel']=='danger'||sensor['warningLevel']=='critical')),const SizedBox(width:9),Expanded(child:_tile('UYARI',_warning(),Icons.warning_amber_rounded,sensor['warningLevel']=='danger'||sensor['warningLevel']=='critical'))]),
  const SizedBox(height:9),Container(padding:const EdgeInsets.all(14),decoration:BoxDecoration(color:panel,borderRadius:BorderRadius.circular(17)),child:Row(children:[const Icon(Icons.sos,color:Color(0xFFFF617A),size:28),const SizedBox(width:12),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const Text('ACİL DURUM',style:TextStyle(fontWeight:FontWeight.bold)),Text(sensor['sos']==true?'SOS AKTİF':'Geri sayım: '+(sensor['countdown']?.toString()??'0')+' sn',style:const TextStyle(color:muted,fontSize:11))]))])),
  const SizedBox(height:12),Container(padding:const EdgeInsets.all(14),decoration:BoxDecoration(color:panel,borderRadius:BorderRadius.circular(17)),child:Row(children:[const Icon(Icons.bluetooth_searching,color:cyan),const SizedBox(width:9),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const Text('KASK BAĞLANTISI',style:TextStyle(fontWeight:FontWeight.bold)),Text(status,style:const TextStyle(color:muted,fontSize:10))])),FilledButton(onPressed:scanning||connecting?null:_scan,child:Text(scanning?'Aranıyor':connecting?'Bağlanıyor':'Cihaz ara'))])),
  if(devices.isNotEmpty)...devices.map((r){final n=r.advertisementData.advName.isNotEmpty?r.advertisementData.advName:r.device.platformName;return Card(color:panel,child:ListTile(dense:true,title:Text(n.isEmpty?'Bluetooth cihazı':n),subtitle:Text(r.device.remoteId.toString()+' • '+r.rssi.toString()+' dBm'),trailing:const Icon(Icons.chevron_right,color:cyan),onTap:connecting?null:()=>_connect(r.device)));})
 ]);
 Widget _tile(String title,String value,IconData icon,bool alert)=>Container(padding:const EdgeInsets.all(13),decoration:BoxDecoration(color:panel,borderRadius:BorderRadius.circular(17),border:Border.all(color:alert?Colors.redAccent.withOpacity(.5):Colors.white10)),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Icon(icon,color:alert?Colors.redAccent:cyan,size:19),const SizedBox(height:9),Text(title,style:const TextStyle(color:muted,fontSize:9,letterSpacing:1)),const SizedBox(height:4),Text(value,style:const TextStyle(fontWeight:FontWeight.w800,fontSize:16))]));

 Widget _mapPage(){final p=activePos;final point=p==null?const LatLng(41.0082,28.9784):LatLng(p.latitude,p.longitude);return Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
  const Text('CANLI ROTA',style:TextStyle(color:muted,letterSpacing:2,fontSize:11)),const SizedBox(height:10),
  Expanded(child:ClipRRect(borderRadius:BorderRadius.circular(20),child:FlutterMap(options:MapOptions(initialCenter:point,initialZoom:p==null?11:16),children:[
   TileLayer(urlTemplate:'https://tile.openstreetmap.org/{z}/{x}/{y}.png',userAgentPackageName:'com.helyx.helyx'),
   if(p!=null)MarkerLayer(markers:[Marker(point:point,width:44,height:44,child:const Icon(Icons.navigation_rounded,color:cyan,size:36))]),
   RichAttributionWidget(attributions:[TextSourceAttribution('OpenStreetMap contributors')])
  ]))),const SizedBox(height:10),Row(children:[Expanded(child:Text(p==null?'Konum bekleniyor.':p.latitude.toStringAsFixed(5)+', '+p.longitude.toStringAsFixed(5)+' • '+gpsSource,style:const TextStyle(color:muted,fontSize:11))),FilledButton.icon(onPressed:locating?null:()=>_locate(),icon:const Icon(Icons.my_location),label:const Text('Konumum'))])
 ]));}

 Widget _statsPage()=>ListView(padding:const EdgeInsets.all(16),children:[
  const Text('SÜRÜŞ ANALİZİ',style:TextStyle(color:muted,letterSpacing:2,fontSize:11,fontWeight:FontWeight.bold)),const SizedBox(height:12),
  Row(children:[Expanded(child:_stat('Toplam mesafe',totalKm.toStringAsFixed(1)+' km',Icons.route)),const SizedBox(width:9),Expanded(child:_stat('Sürüş süresi',(rideSeconds~/3600).toString()+' sa '+((rideSeconds%3600)~/60).toString()+' dk',Icons.timer_outlined))]),
  const SizedBox(height:9),Row(children:[Expanded(child:_stat('Ortalama hız',averageSpeed.toStringAsFixed(1)+' km/sa',Icons.speed)),const SizedBox(width:9),Expanded(child:_stat('En yüksek hız',maxSpeed.toStringAsFixed(0)+' km/sa',Icons.trending_up))]),
  const SizedBox(height:14),Container(padding:const EdgeInsets.all(16),decoration:BoxDecoration(color:panel,borderRadius:BorderRadius.circular(18)),child:const Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('HELYX ÖĞRENME PROFİLİ',style:TextStyle(fontWeight:FontWeight.bold,letterSpacing:1)),SizedBox(height:8),Text('Sürüş hızları, süreleri ve sensör olayları cihazda istatistiksel olarak biriktirilir. Veri arttıkça kişisel sürüş profili ve uyarlanabilir uyarı eşikleri geliştirilecektir.',style:TextStyle(color:muted,height:1.5,fontSize:12))])),
  const SizedBox(height:14),const Text('SON GÜVENLİK OLAYLARI',style:TextStyle(color:muted,fontSize:10,letterSpacing:1.5)),if(events.isEmpty)const Text('Henüz olay kaydı yok.',style:TextStyle(color:muted))else ...events.map((e)=>ListTile(contentPadding:EdgeInsets.zero,leading:const Icon(Icons.shield_outlined,color:cyan),title:Text(e,style:const TextStyle(fontSize:12))))
 ]);
 Widget _stat(String label,String value,IconData icon)=>Container(padding:const EdgeInsets.all(15),decoration:BoxDecoration(color:panel,borderRadius:BorderRadius.circular(17)),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Icon(icon,color:cyan),const SizedBox(height:10),Text(value,style:const TextStyle(fontSize:21,fontWeight:FontWeight.w900)),Text(label,style:const TextStyle(color:muted,fontSize:10))]));

 Widget _assistantPage()=>Center(child:Padding(padding:const EdgeInsets.all(24),child:Column(mainAxisAlignment:MainAxisAlignment.center,children:[
  const Text('HELYX AI ASİSTAN',style:TextStyle(letterSpacing:2,color:muted,fontWeight:FontWeight.bold)),const SizedBox(height:28),
  Container(width:156,height:156,decoration:BoxDecoration(shape:BoxShape.circle,border:Border.all(color:cyan,width:2),boxShadow:[BoxShadow(color:cyan.withOpacity(.2),blurRadius:35,spreadRadius:8)]),child:Icon(listening?Icons.graphic_eq:Icons.mic_rounded,color:cyan,size:72)),
  const SizedBox(height:22),Text(listening?'Seni dinliyorum…':'Konuşmak için mikrofona dokun',style:const TextStyle(fontSize:17,fontWeight:FontWeight.bold)),const SizedBox(height:14),
  Container(width:double.infinity,padding:const EdgeInsets.all(17),decoration:BoxDecoration(color:panel,borderRadius:BorderRadius.circular(17)),child:Text(reply,textAlign:TextAlign.center,style:const TextStyle(color:muted,height:1.5))),
  const SizedBox(height:22),FilledButton.icon(onPressed:()async{if(listening){await speech.stop();setState(()=>listening=false);}else{await _listen();}},icon:Icon(listening?Icons.stop:Icons.mic),label:Text(listening?'DİNLEMEYİ BİTİR':'KONUŞMAYA BAŞLA'),style:FilledButton.styleFrom(backgroundColor:cyan,foregroundColor:bg,padding:const EdgeInsets.symmetric(horizontal:24,vertical:15))),
  const SizedBox(height:18),const Text('Örnek: “Hızım kaç?”, “Duman durumu nasıl?”, “Ortalama hızım kaç?”',textAlign:TextAlign.center,style:TextStyle(color:muted,fontSize:11))
 ])));
}

class SpeedPainter extends CustomPainter{
 final double speed;SpeedPainter({required this.speed});
 @override void paint(Canvas canvas,Size size){
  final c=Offset(size.width/2,size.height*.91);final r=math.min(size.width*.43,size.height*.88);final rect=Rect.fromCircle(center:c,radius:r);
  canvas.drawArc(rect,math.pi,math.pi,false,Paint()..color=Colors.white10..style=PaintingStyle.stroke..strokeWidth=12..strokeCap=StrokeCap.round);
  final p=(speed/180).clamp(0.0,1.0);
  canvas.drawArc(rect,math.pi,math.pi*p,false,Paint()..shader=const LinearGradient(colors:[Color(0xFF1C79FF),cyan]).createShader(rect)..style=PaintingStyle.stroke..strokeWidth=12..strokeCap=StrokeCap.round);
  final tick=Paint()..color=muted..strokeWidth=1.2;
  for(int i=0;i<=18;i++){final a=math.pi+i*math.pi/18;canvas.drawLine(Offset(c.dx+(r-19)*math.cos(a),c.dy+(r-19)*math.sin(a)),Offset(c.dx+(r-7)*math.cos(a),c.dy+(r-7)*math.sin(a)),tick);}
  final tp=TextPainter(textDirection:TextDirection.ltr);
  for(int i=0;i<=6;i++){final a=math.pi+i*math.pi/6;tp.text=TextSpan(text:(i*30).toString(),style:const TextStyle(color:muted,fontSize:10));tp.layout();tp.paint(canvas,Offset(c.dx+(r-37)*math.cos(a)-tp.width/2,c.dy+(r-37)*math.sin(a)-tp.height/2));}
 }
 @override bool shouldRepaint(covariant SpeedPainter old)=>old.speed!=speed;
}
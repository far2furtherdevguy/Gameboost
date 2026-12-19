import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _ch = MethodChannel('game_booster');

class Native {
  static Future<Map<String, dynamic>> battery() async =>
      Map<String, dynamic>.from(await _ch.invokeMethod('batteryInfo') as Map);
  static Future<bool> hasDnd() async => (await _ch.invokeMethod('hasDndAccess')) == true;
  static Future<bool> hasWrite() async => (await _ch.invokeMethod('hasWriteAccess')) == true;
  static Future<void> openDnd() async => await _ch.invokeMethod('openDndSettings');
  static Future<void> openWrite() async => await _ch.invokeMethod('openWriteSettings');
  static Future<int> getFilter() async => (await _ch.invokeMethod('getFilter')) as int? ?? 1;
  static Future<void> setFilter(int f) async => await _ch.invokeMethod('setFilter', {'filter': f});
  static Future<int> getBright() async => (await _ch.invokeMethod('getBrightness')) as int? ?? 128;
  static Future<void> setBright(int v) async => await _ch.invokeMethod('setBrightness', {'value': v});
  static Future<List<Map<String, String>>> apps() async {
    final r = await _ch.invokeMethod<List>('listApps');
    return (r ?? []).map((e) => Map<String, String>.from(e as Map)).toList();
  }

  static Future<bool> hasOverlay() async => (await _ch.invokeMethod('hasOverlayAccess')) == true;
  static Future<void> openOverlay() async => await _ch.invokeMethod('openOverlaySettings');
  static Future<void> startOverlay(String host, int port) async =>
      await _ch.invokeMethod('startOverlay', {'host': host, 'port': port});
  static Future<void> stopOverlay() async => await _ch.invokeMethod('stopOverlay');
  static Future<void> requestNotif() async => await _ch.invokeMethod('requestNotif');

  static Future<bool> launch(String pkg) async =>
      (await _ch.invokeMethod('launchApp', {'pkg': pkg})) == true;
}

void main() => runApp(const BoosterApp());

class BoosterApp extends StatelessWidget {
  const BoosterApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Game Booster',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF00C853), brightness: Brightness.dark),
        scaffoldBackgroundColor: const Color(0xFF0B1410),
      ),
      home: const Home(),
    );
  }
}

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  int tab = 0;
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Game Booster'), backgroundColor: Colors.transparent),
      body: IndexedStack(index: tab, children: const [GameModePage(), PingPage(), TempPage()]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (i) => setState(() => tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.sports_soccer), label: 'Game Mode'),
          NavigationDestination(icon: Icon(Icons.network_ping), label: 'Ping'),
          NavigationDestination(icon: Icon(Icons.thermostat), label: 'Temp'),
        ],
      ),
    );
  }
}

class Panel extends StatelessWidget {
  final Widget child;
  const Panel({super.key, required this.child});
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0xFF14231B),
          borderRadius: BorderRadius.circular(16),
        ),
        child: child,
      );
}

// ---------------------------------------------------------------- GAME MODE

class GameModePage extends StatefulWidget {
  const GameModePage({super.key});
  @override
  State<GameModePage> createState() => _GameModeState();
}

class _GameModeState extends State<GameModePage> with WidgetsBindingObserver {
  bool dnd = false, write = false, active = false, overlayAccess = false, overlayOn = true;
  List<Map<String, String>> apps = [];
  String? pkg, appName;
  double bright = 70;
  SharedPreferences? prefs;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _init();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) _checkAccess();
  }

  Future<void> _init() async {
    prefs = await SharedPreferences.getInstance();
    pkg = prefs!.getString('pkg');
    appName = prefs!.getString('appName');
    bright = prefs!.getDouble('bright') ?? 70;
    active = prefs!.getBool('active') ?? false;
    overlayOn = prefs!.getBool('overlay') ?? true;
    Native.requestNotif();
    await _checkAccess();
    final a = await Native.apps();
    if (!mounted) return;
    setState(() => apps = a);
  }

  Future<void> _checkAccess() async {
    final d = await Native.hasDnd();
    final w = await Native.hasWrite();
    final o = await Native.hasOverlay();
    if (!mounted) return;
    setState(() {
      dnd = d;
      write = w;
      overlayAccess = o;
    });
  }

  Future<void> _pick() async {
    final r = await showModalBottomSheet<Map<String, String>>(
      context: context,
      isScrollControlled: true,
      builder: (_) => AppPicker(apps: apps),
    );
    if (r == null) return;
    setState(() {
      pkg = r['pkg'];
      appName = r['label'];
    });
    prefs?.setString('pkg', pkg!);
    prefs?.setString('appName', appName!);
  }

  Future<void> _start() async {
    if (pkg == null) {
      _pick();
      return;
    }
    if (dnd) {
      await prefs?.setInt('prevFilter', await Native.getFilter());
      await Native.setFilter(3); // alarms only
    }
    if (write) {
      await prefs?.setInt('prevBright', await Native.getBright());
      await Native.setBright((bright * 2.55).round());
    }
    if (overlayOn && overlayAccess) {
      await Native.startOverlay(prefs?.getString('pingHost') ?? '1.1.1.1', prefs?.getInt('pingPort') ?? 443);
    }
    await prefs?.setBool('active', true);
    setState(() => active = true);
    final ok = await Native.launch(pkg!);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not open that game')));
    }
  }

  Future<void> _stop() async {
    await Native.stopOverlay();
    if (dnd) await Native.setFilter(prefs?.getInt('prevFilter') ?? 1);
    if (write) await Native.setBright(prefs?.getInt('prevBright') ?? 128);
    await prefs?.setBool('active', false);
    if (mounted) setState(() => active = false);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ListView(padding: const EdgeInsets.all(16), children: [
      if (!dnd)
        Panel(
          child: Row(children: [
            const Icon(Icons.do_not_disturb_on, color: Colors.amber),
            const SizedBox(width: 12),
            const Expanded(child: Text('Allow Do Not Disturb so calls and pings stay quiet during matches')),
            TextButton(onPressed: Native.openDnd, child: const Text('Allow')),
          ]),
        ),
      if (!write)
        Panel(
          child: Row(children: [
            const Icon(Icons.brightness_6, color: Colors.amber),
            const SizedBox(width: 12),
            const Expanded(child: Text('Allow brightness control to set your screen for the game')),
            TextButton(onPressed: Native.openWrite, child: const Text('Allow')),
          ]),
        ),
      if (!overlayAccess)
        Panel(
          child: Row(children: [
            const Icon(Icons.layers, color: Colors.amber),
            const SizedBox(width: 12),
            const Expanded(child: Text('Allow "Display over other apps" to show the ping and temp bubble on top of your game')),
            TextButton(onPressed: Native.openOverlay, child: const Text('Allow')),
          ]),
        ),
      Panel(
        child: SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Floating ping and temp bubble'),
          subtitle: const Text('Long-press and drag to move it'),
          value: overlayOn,
          onChanged: (v) {
            setState(() => overlayOn = v);
            prefs?.setBool('overlay', v);
          },
        ),
      ),
      Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Your game', style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: apps.isEmpty ? null : _pick,
            icon: const Icon(Icons.videogame_asset),
            label: Text(appName ?? (apps.isEmpty ? 'Loading apps...' : 'Choose a game')),
          ),
        ]),
      ),
      Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Game brightness: ${bright.round()}%', style: const TextStyle(fontWeight: FontWeight.bold)),
          Slider(
            value: bright,
            min: 10,
            max: 100,
            onChanged: (v) => setState(() => bright = v),
            onChangeEnd: (v) => prefs?.setDouble('bright', v),
          ),
        ]),
      ),
      const SizedBox(height: 8),
      SizedBox(
        height: 64,
        child: active
            ? FilledButton.tonalIcon(
                onPressed: _stop,
                icon: const Icon(Icons.stop_circle),
                label: const Text('Game over - restore my phone', style: TextStyle(fontSize: 16)),
              )
            : FilledButton.icon(
                onPressed: _start,
                style: FilledButton.styleFrom(backgroundColor: cs.primary, foregroundColor: Colors.black),
                icon: const Icon(Icons.sports_soccer),
                label: const Text('Kick off', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              ),
      ),
      const SizedBox(height: 12),
      const Text(
        'Kick off turns on Do Not Disturb (alarms still ring), sets your brightness, and opens the game. '
        'Come back here after the match to put everything back.',
        style: TextStyle(color: Colors.white60),
      ),
    ]);
  }
}

class AppPicker extends StatefulWidget {
  final List<Map<String, String>> apps;
  const AppPicker({super.key, required this.apps});
  @override
  State<AppPicker> createState() => _AppPickerState();
}

class _AppPickerState extends State<AppPicker> {
  String q = '';
  @override
  Widget build(BuildContext context) {
    final list = widget.apps.where((a) => (a['label'] ?? '').toLowerCase().contains(q.toLowerCase())).toList();
    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.8,
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: TextField(
            autofocus: false,
            decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search apps'),
            onChanged: (v) => setState(() => q = v),
          ),
        ),
        Expanded(
          child: ListView.builder(
            itemCount: list.length,
            itemBuilder: (_, i) => ListTile(
              title: Text(list[i]['label'] ?? ''),
              subtitle: Text(list[i]['pkg'] ?? '', style: const TextStyle(fontSize: 11)),
              onTap: () => Navigator.pop(context, list[i]),
            ),
          ),
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------- PING

class PingPage extends StatefulWidget {
  const PingPage({super.key});
  @override
  State<PingPage> createState() => _PingState();
}

class _PingState extends State<PingPage> {
  final presets = const {'Cloudflare': '1.1.1.1', 'Google': '8.8.8.8'};
  String choice = 'Cloudflare';
  final custom = TextEditingController();
  bool running = false;
  Timer? timer;
  final List<int?> results = [];

  @override
  void dispose() {
    timer?.cancel();
    custom.dispose();
    super.dispose();
  }

  (String, int) _target() {
    if (choice != 'Custom') return (presets[choice]!, 443);
    final t = custom.text.trim();
    if (t.isEmpty) return ('1.1.1.1', 443);
    final parts = t.split(':');
    return (parts[0], parts.length > 1 ? int.tryParse(parts[1]) ?? 443 : 443);
  }

  Future<void> _savePrefs() async {
    final p = await SharedPreferences.getInstance();
    final (h, pt) = _target();
    await p.setString('pingHost', h);
    await p.setInt('pingPort', pt);
  }

  Future<void> _probe() async {
    final (host, port) = _target();
    final sw = Stopwatch()..start();
    int? ms;
    try {
      final s = await Socket.connect(host, port, timeout: const Duration(seconds: 2));
      ms = sw.elapsedMilliseconds;
      s.destroy();
    } catch (_) {
      ms = null;
    }
    if (!mounted || !running) return;
    setState(() {
      results.add(ms);
      if (results.length > 40) results.removeAt(0);
    });
  }

  void _toggle() {
    if (running) {
      timer?.cancel();
      setState(() => running = false);
    } else {
      results.clear();
      _savePrefs();
      setState(() => running = true);
      _probe();
      timer = Timer.periodic(const Duration(seconds: 1), (_) => _probe());
    }
  }

  @override
  Widget build(BuildContext context) {
    final ok = results.whereType<int>().toList();
    final avg = ok.isEmpty ? 0 : ok.reduce((a, b) => a + b) ~/ ok.length;
    double jitter = 0;
    if (ok.length > 1) {
      var sum = 0;
      for (var i = 1; i < ok.length; i++) {
        sum += (ok[i] - ok[i - 1]).abs();
      }
      jitter = sum / (ok.length - 1);
    }
    final loss = results.isEmpty ? 0 : (results.where((r) => r == null).length * 100 / results.length);
    final last = results.isNotEmpty ? results.last : null;

    String verdict;
    Color color;
    if (results.isEmpty) {
      verdict = 'Tap start to test';
      color = Colors.white60;
    } else if (loss > 10) {
      verdict = 'Dropping packets - expect rubber-banding';
      color = Colors.redAccent;
    } else if (avg < 50) {
      verdict = 'Great connection';
      color = Colors.greenAccent;
    } else if (avg < 100) {
      verdict = 'Good - fine for online matches';
      color = Colors.lightGreen;
    } else if (avg < 150) {
      verdict = 'Okay - you may notice delay';
      color = Colors.amber;
    } else {
      verdict = 'Laggy - try closer to the router or mobile data';
      color = Colors.redAccent;
    }

    return ListView(padding: const EdgeInsets.all(16), children: [
      Panel(
        child: Column(children: [
          Text(last == null ? (results.isEmpty ? '--' : 'lost') : '$last ms',
              style: TextStyle(fontSize: 48, fontWeight: FontWeight.bold, color: color)),
          Text(verdict, style: TextStyle(color: color)),
          const SizedBox(height: 16),
          SizedBox(
            height: 80,
            width: double.infinity,
            child: CustomPaint(painter: Spark(results.map((e) => e?.toDouble()).toList(), color)),
          ),
          const SizedBox(height: 16),
          Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
            Stat('Average', results.isEmpty ? '--' : '$avg ms'),
            Stat('Jitter', results.isEmpty ? '--' : '${jitter.toStringAsFixed(0)} ms'),
            Stat('Loss', results.isEmpty ? '--' : '${loss.toStringAsFixed(0)}%'),
          ]),
        ]),
      ),
      Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Test against', style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, children: [
            for (final c in ['Cloudflare', 'Google', 'Custom'])
              ChoiceChip(
                label: Text(c),
                selected: choice == c,
                onSelected: (_) {
                  setState(() {
                    choice = c;
                    results.clear();
                  });
                  _savePrefs();
                },
              ),
          ]),
          if (choice == 'Custom')
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: TextField(
                controller: custom,
                onChanged: (_) => _savePrefs(),
                decoration: const InputDecoration(hintText: 'server address, e.g. 203.0.113.5:443'),
              ),
            ),
        ]),
      ),
      SizedBox(
        height: 56,
        child: FilledButton.icon(
          onPressed: _toggle,
          icon: Icon(running ? Icons.stop : Icons.play_arrow),
          label: Text(running ? 'Stop' : 'Start test'),
        ),
      ),
      const SizedBox(height: 12),
      const Text(
        'Cloudflare and Google show how your own internet is doing. If those are fast but the game lags, '
        'the problem is the game server, not your Wi-Fi.',
        style: TextStyle(color: Colors.white60),
      ),
    ]);
  }
}

class Stat extends StatelessWidget {
  final String label, value;
  const Stat(this.label, this.value, {super.key});
  @override
  Widget build(BuildContext context) => Column(children: [
        Text(value, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        Text(label, style: const TextStyle(color: Colors.white60, fontSize: 12)),
      ]);
}

class Spark extends CustomPainter {
  final List<double?> v;
  final Color color;
  final double floor;
  Spark(this.v, this.color, {this.floor = 100});

  @override
  void paint(Canvas canvas, Size size) {
    if (v.length < 2) return;
    final vals = v.whereType<double>();
    final maxV = max(floor, vals.isEmpty ? floor : vals.reduce(max));
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    final red = Paint()
      ..color = Colors.redAccent
      ..strokeWidth = 3;
    final dx = size.width / (v.length - 1);
    final path = Path();
    var started = false;
    for (var i = 0; i < v.length; i++) {
      final x = i * dx;
      final val = v[i];
      if (val == null) {
        canvas.drawLine(Offset(x, size.height - 10), Offset(x, size.height), red);
        started = false;
        continue;
      }
      final y = size.height - (val.clamp(0, maxV) / maxV) * size.height;
      if (started) {
        path.lineTo(x, y);
      } else {
        path.moveTo(x, y);
        started = true;
      }
    }
    canvas.drawPath(path, line);
  }

  @override
  bool shouldRepaint(covariant Spark old) => true;
}

// ---------------------------------------------------------------- TEMP

class TempPage extends StatefulWidget {
  const TempPage({super.key});
  @override
  State<TempPage> createState() => _TempState();
}

class _TempState extends State<TempPage> {
  Timer? timer;
  double temp = 0, maxSeen = 0;
  int level = 0;
  bool charging = false, loaded = false;
  int lastLevel = 0;
  final List<double?> history = [];

  @override
  void initState() {
    super.initState();
    _poll();
    timer = Timer.periodic(const Duration(seconds: 4), (_) => _poll());
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  int _lvl(double t) => t >= 43 ? 3 : t >= 40 ? 2 : t >= 37 ? 1 : 0;

  Future<void> _poll() async {
    try {
      final b = await Native.battery();
      if (!mounted) return;
      final t = (b['temp'] as num).toDouble();
      final l = _lvl(t);
      if (l > lastLevel && l >= 2) HapticFeedback.heavyImpact();
      setState(() {
        temp = t;
        level = b['level'] as int;
        charging = b['charging'] as bool;
        maxSeen = max(maxSeen, t);
        history.add(t);
        if (history.length > 40) history.removeAt(0);
        lastLevel = l;
        loaded = true;
      });
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final l = _lvl(temp);
    final colors = [Colors.greenAccent, Colors.lightGreen, Colors.amber, Colors.redAccent];
    final labels = ['Cool', 'Warm', 'Hot - may start throttling', 'Too hot - take a break'];
    final c = colors[l];
    return ListView(padding: const EdgeInsets.all(16), children: [
      Panel(
        child: Column(children: [
          Text(loaded ? '${temp.toStringAsFixed(1)}°C' : '--',
              style: TextStyle(fontSize: 48, fontWeight: FontWeight.bold, color: c)),
          Text(loaded ? labels[l] : 'Reading...', style: TextStyle(color: c)),
          const SizedBox(height: 12),
          LinearProgressIndicator(
            value: ((temp - 25) / 25).clamp(0.0, 1.0),
            color: c,
            minHeight: 8,
            borderRadius: BorderRadius.circular(4),
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 80,
            width: double.infinity,
            child: CustomPaint(painter: Spark(history.map((e) => e == null ? null : e - 25).toList(), c, floor: 25)),
          ),
          const SizedBox(height: 16),
          Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
            Stat('Battery', '$level%'),
            Stat('Highest', '${maxSeen.toStringAsFixed(1)}°C'),
            Stat('Charging', charging ? 'Yes' : 'No'),
          ]),
        ]),
      ),
      if (l >= 2)
        Panel(
          child: Row(children: [
            Icon(Icons.warning_amber, color: c),
            const SizedBox(width: 12),
            Expanded(
              child: Text(charging
                  ? 'Unplug the charger while you play - gaming and charging together heats the phone fast.'
                  : 'Close other apps, lower brightness, or pause for a few minutes to cool down.'),
            ),
          ]),
        ),
      const Text(
        'This is the battery temperature the phone reports. It updates every few seconds while this app is open.',
        style: TextStyle(color: Colors.white60),
      ),
    ]);
  }
}

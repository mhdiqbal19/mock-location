import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() => runApp(const MockLocationApp());

class MockLocationApp extends StatelessWidget {
  const MockLocationApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Mock Location',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: Colors.indigo, useMaterial3: true),
      home: const MapPage(),
    );
  }
}

class Native {
  static const _ch = MethodChannel('com.iqbal.mock_location/native');

  static Future<Map<String, dynamic>> status() async =>
      Map<String, dynamic>.from(await _ch.invokeMethod('status'));
  static Future<void> requestPermission() => _ch.invokeMethod('requestPermission');
  static Future<void> start(LatLng p) =>
      _ch.invokeMethod('start', {'lat': p.latitude, 'lng': p.longitude});
  static Future<void> stop() => _ch.invokeMethod('stop');
  static Future<void> openDevSettings() => _ch.invokeMethod('openDevSettings');
}

class SearchResult {
  final String name;
  final LatLng point;
  SearchResult(this.name, this.point);
}

class SavedLocation {
  final String name;
  final double lat;
  final double lng;
  SavedLocation(this.name, this.lat, this.lng);

  LatLng get point => LatLng(lat, lng);

  Map<String, dynamic> toJson() => {'name': name, 'lat': lat, 'lng': lng};
  factory SavedLocation.fromJson(Map<String, dynamic> j) =>
      SavedLocation(j['name'] as String, (j['lat'] as num).toDouble(), (j['lng'] as num).toDouble());
}

class SavedStore {
  static const _key = 'saved_locations';

  static Future<List<SavedLocation>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return [];
    try {
      return (jsonDecode(raw) as List)
          .map((e) => SavedLocation.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> save(List<SavedLocation> list) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(list.map((e) => e.toJson()).toList()));
  }
}

class MapPage extends StatefulWidget {
  const MapPage({super.key});

  @override
  State<MapPage> createState() => _MapPageState();
}

class _MapPageState extends State<MapPage> with WidgetsBindingObserver {
  final _map = MapController();
  final _search = TextEditingController();

  // Default: ATRIA @Sudirman, Jakarta
  LatLng _selected = const LatLng(-6.2136866, 106.8174658);
  LatLng? _active;
  bool _running = false;
  bool _mockSelected = false;
  bool _permission = false;
  bool _searching = false;
  List<SearchResult> _results = [];
  List<SavedLocation> _saved = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh(initial: true);
    SavedStore.load().then((v) => setState(() => _saved = v));
  }

  Future<void> _saveCurrent() async {
    final ctrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Simpan lokasi'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_fmt(_selected), style: Theme.of(ctx).textTheme.bodySmall),
            const SizedBox(height: 8),
            TextField(
              controller: ctrl,
              autofocus: true,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Nama lokasi', hintText: 'mis. Kantor, Rumah'),
              onSubmitted: (v) => Navigator.pop(ctx, v),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: const Text('Simpan')),
        ],
      ),
    );
    if (name == null) return;
    final n = name.trim().isEmpty ? _fmt(_selected) : name.trim();
    setState(() => _saved.insert(0, SavedLocation(n, _selected.latitude, _selected.longitude)));
    await SavedStore.save(_saved);
    _toast('Lokasi "$n" disimpan');
  }

  Future<void> _deleteSaved(SavedLocation s) async {
    setState(() => _saved.remove(s));
    await SavedStore.save(_saved);
  }

  void _showSavedList() {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.6),
          child: _saved.isEmpty
              ? const Padding(
                  padding: EdgeInsets.fromLTRB(24, 8, 24, 32),
                  child: Text('Belum ada lokasi tersimpan.\nPilih titik di peta lalu tekan ikon bookmark.',
                      textAlign: TextAlign.center),
                )
              : ListView.builder(
                  shrinkWrap: true,
                  itemCount: _saved.length,
                  itemBuilder: (_, i) {
                    final s = _saved[i];
                    return Dismissible(
                      key: ObjectKey(s),
                      direction: DismissDirection.endToStart,
                      background: Container(
                        color: Theme.of(ctx).colorScheme.errorContainer,
                        alignment: Alignment.centerRight,
                        padding: const EdgeInsets.only(right: 24),
                        child: const Icon(Icons.delete_outline),
                      ),
                      onDismissed: (_) {
                        _deleteSaved(s);
                        setSheet(() {});
                      },
                      child: ListTile(
                        leading: const Icon(Icons.bookmark),
                        title: Text(s.name),
                        subtitle: Text(_fmt(s.point)),
                        trailing: IconButton(
                          tooltip: 'Set lokasi ini',
                          icon: const Icon(Icons.my_location),
                          onPressed: () {
                            Navigator.pop(ctx);
                            _pick(s.point, zoom: 16);
                            _start();
                          },
                        ),
                        onTap: () {
                          Navigator.pop(ctx);
                          _pick(s.point, zoom: 16);
                        },
                      ),
                    );
                  },
                ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _search.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Re-check after returning from Developer Options / permission dialog.
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh({bool initial = false}) async {
    try {
      final s = await Native.status();
      setState(() {
        _running = s['running'] == true;
        _mockSelected = s['mockSelected'] == true;
        _permission = s['permission'] == true;
        if (_running) {
          _active = LatLng((s['lat'] as num).toDouble(), (s['lng'] as num).toDouble());
          if (initial) {
            _selected = _active!;
            _map.move(_selected, 15);
          }
        } else {
          _active = null;
        }
      });
      if (initial && !_permission) await Native.requestPermission();
    } catch (_) {}
  }

  Future<void> _start() async {
    try {
      await Native.start(_selected);
      _toast('Lokasi diset ke ${_fmt(_selected)}');
    } on PlatformException catch (e) {
      if (e.code == 'NOT_MOCK_APP') {
        _showSetupDialog();
      } else {
        _toast(e.message ?? e.code);
      }
    }
    await _refresh();
  }

  Future<void> _stop() async {
    await Native.stop();
    _toast('Mock location dimatikan');
    await _refresh();
  }

  Future<void> _doSearch(String q) async {
    if (q.trim().isEmpty) return;
    FocusScope.of(context).unfocus();
    final m = RegExp(r'^\s*(-?\d+(?:\.\d+)?)\s*[,\s]\s*(-?\d+(?:\.\d+)?)\s*$').firstMatch(q);
    if (m != null) {
      final lat = double.parse(m.group(1)!), lng = double.parse(m.group(2)!);
      if (lat.abs() <= 90 && lng.abs() <= 180) {
        _pick(LatLng(lat, lng), zoom: 16);
        return;
      }
    }
    setState(() => _searching = true);
    try {
      final uri = Uri.https('nominatim.openstreetmap.org', '/search', {
        'q': q,
        'format': 'json',
        'limit': '8',
      });
      final res = await http.get(uri, headers: {'User-Agent': 'mock-location-app/1.0'});
      final list = jsonDecode(res.body) as List;
      setState(() {
        _results = list
            .map((e) => SearchResult(
                  e['display_name'] as String,
                  LatLng(double.parse(e['lat']), double.parse(e['lon'])),
                ))
            .toList();
      });
      if (_results.isEmpty) _toast('Lokasi tidak ditemukan');
    } catch (e) {
      _toast('Gagal mencari: $e');
    } finally {
      setState(() => _searching = false);
    }
  }

  void _pick(LatLng p, {double? zoom}) {
    setState(() {
      _selected = p;
      _results = [];
    });
    _map.move(p, zoom ?? _map.camera.zoom);
  }

  void _showSetupDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Setup sekali saja'),
        content: const Text(
          '1. Buka Settings > About phone, tap "Build number" 7x untuk aktifkan Developer Options.\n\n'
          '2. Buka Developer Options > "Select mock location app" > pilih "Mock Location".\n\n'
          '3. Kembali ke app ini lalu tekan "Set Lokasi".',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Nanti')),
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              Native.openDevSettings();
            },
            child: const Text('Buka Developer Options'),
          ),
        ],
      ),
    );
  }

  void _toast(String msg) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));

  String _fmt(LatLng p) => '${p.latitude.toStringAsFixed(6)}, ${p.longitude.toStringAsFixed(6)}';

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      body: Stack(
        children: [
          FlutterMap(
            mapController: _map,
            options: MapOptions(
              initialCenter: _selected,
              initialZoom: 15,
              onTap: (_, p) => _pick(p),
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.iqbal.mock_location',
              ),
              MarkerLayer(markers: [
                for (final s in _saved)
                  Marker(
                    point: s.point,
                    width: 28,
                    height: 28,
                    child: GestureDetector(
                      onTap: () => _pick(s.point),
                      child: Icon(Icons.bookmark, color: cs.tertiary, size: 28),
                    ),
                  ),
                if (_active != null)
                  Marker(
                    point: _active!,
                    width: 26,
                    height: 26,
                    child: Container(
                      decoration: BoxDecoration(
                        color: Colors.blue,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 3),
                        boxShadow: const [BoxShadow(blurRadius: 6, color: Colors.black26)],
                      ),
                    ),
                  ),
                Marker(
                  point: _selected,
                  width: 48,
                  height: 48,
                  alignment: Alignment.topCenter,
                  child: Icon(Icons.location_on, size: 48, color: cs.error),
                ),
              ]),
              const RichAttributionWidget(attributions: [
                TextSourceAttribution('OpenStreetMap contributors'),
              ]),
            ],
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                children: [
                  Material(
                    elevation: 4,
                    borderRadius: BorderRadius.circular(28),
                    child: TextField(
                      controller: _search,
                      textInputAction: TextInputAction.search,
                      onSubmitted: _doSearch,
                      decoration: InputDecoration(
                        hintText: 'Cari tempat atau "lat, lng"',
                        prefixIcon: const Icon(Icons.search),
                        suffixIcon: _searching
                            ? const Padding(
                                padding: EdgeInsets.all(14),
                                child: SizedBox(
                                    width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                              )
                            : IconButton(
                                icon: const Icon(Icons.clear),
                                onPressed: () => setState(() {
                                  _search.clear();
                                  _results = [];
                                }),
                              ),
                        border: InputBorder.none,
                        contentPadding: const EdgeInsets.symmetric(vertical: 16),
                      ),
                    ),
                  ),
                  if (_results.isNotEmpty)
                    Card(
                      margin: const EdgeInsets.only(top: 8),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 300),
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: _results.length,
                          separatorBuilder: (_, _) => const Divider(height: 1),
                          itemBuilder: (_, i) => ListTile(
                            dense: true,
                            leading: const Icon(Icons.place_outlined),
                            title: Text(_results[i].name, maxLines: 2, overflow: TextOverflow.ellipsis),
                            onTap: () => _pick(_results[i].point, zoom: 16),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!_mockSelected)
                Card(
                  color: cs.errorContainer,
                  child: ListTile(
                    dense: true,
                    leading: const Icon(Icons.warning_amber),
                    title: const Text('Belum dipilih sebagai mock location app'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _showSetupDialog,
                  ),
                ),
              Row(
                children: [
                  Icon(_running ? Icons.gps_fixed : Icons.gps_off,
                      color: _running ? Colors.green : cs.outline, size: 18),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      _running ? 'Aktif: ${_fmt(_active!)}' : 'Tidak aktif',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: SelectableText('Dipilih: ${_fmt(_selected)}',
                        style: Theme.of(context).textTheme.titleSmall),
                  ),
                  IconButton(
                    tooltip: 'Simpan lokasi',
                    icon: const Icon(Icons.bookmark_add_outlined),
                    onPressed: _saveCurrent,
                  ),
                  IconButton(
                    tooltip: 'Lokasi tersimpan',
                    icon: Badge(
                      isLabelVisible: _saved.isNotEmpty,
                      label: Text('${_saved.length}'),
                      child: const Icon(Icons.bookmarks_outlined),
                    ),
                    onPressed: _showSavedList,
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  if (_running) ...[
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _stop,
                        icon: const Icon(Icons.stop),
                        label: const Text('Stop'),
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    flex: 2,
                    child: FilledButton.icon(
                      onPressed: _start,
                      icon: const Icon(Icons.my_location),
                      label: Text(_running ? 'Pindah ke sini' : 'Set Lokasi'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

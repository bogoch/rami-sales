import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../data.dart';
import '../models.dart';
import '../settings.dart';
import '../ui.dart';

/// "My stores": the stores the user switches between, plus adding a store by location or by name.
class StorePicker extends StatefulWidget {
  final Settings settings;
  final Api api;
  const StorePicker({super.key, required this.settings, required this.api});

  @override
  State<StorePicker> createState() => _StorePickerState();
}

class _StorePickerState extends State<StorePicker> {
  List<Store>? _stores;
  String? _error;
  String _query = '';
  bool _locating = false;
  Map<String, double> _distKm = {};

  Settings get s => widget.settings;

  @override
  void initState() {
    super.initState();
    s.addListener(_changed);
    _loadStores();
  }

  @override
  void dispose() {
    s.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _loadStores() async {
    try {
      final v = await widget.api.stores();
      if (mounted) setState(() => _stores = v);
    } catch (_) {
      if (mounted) setState(() => _error = 'לא הצלחתי לטעון את רשימת הסניפים');
    }
  }

  Future<void> _nearest() async {
    setState(() => _locating = true);
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw 'שירותי המיקום כבויים בטלפון';
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
        throw 'אין הרשאת מיקום';
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.low),
      );
      final d = <String, double>{};
      for (final st in _stores ?? <Store>[]) {
        if (st.lat != null && st.lon != null) {
          d[st.id] = Geolocator.distanceBetween(pos.latitude, pos.longitude, st.lat!, st.lon!) / 1000;
        }
      }
      setState(() => _distKm = d);
      if (d.isEmpty) throw 'עדיין אין מיקום לסניפים. אפשר לחפש סניף לפי שם';
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('הסניפים ממוינים לפי המרחק ממך')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
      }
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  void _show(String id, String name) {
    Haptics.commit();
    s.setStore(id, name);
    Navigator.of(context).pop();
  }

  void _add(Store st) {
    Haptics.commit();
    s.addMyStore(st.id, st.name);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(persist: false, 
      content: Text('${st.name} נוסף לסניפים שלך'),
      action: SnackBarAction(label: 'הצג עכשיו', onPressed: () => s.setStore(st.id, st.name)),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final stores = _stores;
    final byId = {for (final st in stores ?? <Store>[]) st.id: st};
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    List<Store> others = [];
    if (stores != null) {
      others = stores
          .where((st) => !s.isMine(st.id))
          .where((st) => _query.isEmpty || '${st.name} ${st.address} ${st.city}'.contains(_query))
          .toList()
        ..sort((a, b) {
          if (a.hasData != b.hasData) return a.hasData ? -1 : 1;
          final da = _distKm[a.id], db = _distKm[b.id];
          if (da != null && db != null) return da.compareTo(db);
          if ((da != null) != (db != null)) return da != null ? -1 : 1;
          return a.name.compareTo(b.name);
        });
    }
    return Scaffold(
      appBar: AppBar(title: const Text('הסניפים שלי')),
      body: ListView(physics: kScrollPhysics, padding: const EdgeInsets.only(bottom: 32), children: [
        for (final m in s.myStores)
          ListTile(
            leading: Icon(
              m.id == s.storeId ? Icons.radio_button_checked : Icons.radio_button_off,
              color: m.id == s.storeId ? cs.primary : null,
            ),
            title: Text(m.name),
            subtitle: Text(_freshness(byId[m.id])),
            trailing: s.myStores.length > 1
                ? IconButton(
                    icon: const Icon(Icons.remove_circle_outline),
                    tooltip: 'הסר מהסניפים שלי',
                    onPressed: () {
                      Haptics.select();
                      s.removeMyStore(m.id);
                    },
                  )
                : null,
            onTap: () => _show(m.id, m.name),
          ),
        const Divider(height: 24),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
          child: Text('הוספת סניף', style: tt.titleSmall),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: FilledButton.tonalIcon(
            icon: _locating
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.my_location),
            label: const Text('סניפים קרובים אליי'),
            onPressed: _locating || stores == null ? null : _nearest,
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: TextField(
            decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'חיפוש סניף או עיר'),
            onChanged: (v) => setState(() => _query = v.trim()),
          ),
        ),
        if (stores == null)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Center(child: _error != null ? Text(_error!) : const CircularProgressIndicator()),
          ),
        for (final st in others)
          ListTile(
            enabled: st.hasData,
            title: Text(st.name),
            subtitle: Text([
              if (st.address.isNotEmpty) st.address,
              if (_distKm[st.id] != null) '${_distKm[st.id]!.toStringAsFixed(1)} ק״מ',
              if (!st.hasData) 'אין נתונים עדיין',
            ].join(' · ')),
            trailing: st.hasData
                ? IconButton(
                    icon: const Icon(Icons.add_circle_outline),
                    tooltip: 'הוסף לסניפים שלי',
                    onPressed: () => _add(st),
                  )
                : null,
            onTap: st.hasData ? () => _show(st.id, st.name) : null,
          ),
      ]),
    );
  }

  String _freshness(Store? st) {
    if (st == null) return _stores == null ? '' : 'אין נתונים לסניף הזה כרגע';
    if (!st.hasData) return 'אין נתונים לסניף הזה כרגע';
    return st.fixed ? 'מתעדכן כל 3 שעות' : 'מתעדכן פעם ביום, בלילה';
  }
}

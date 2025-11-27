import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class ARRendererSearchPage extends StatefulWidget {
  const ARRendererSearchPage({super.key});

  @override
  State<ARRendererSearchPage> createState() => _ARRendererSearchPageState();
}

class _ARRendererSearchPageState extends State<ARRendererSearchPage> {
  static const _channel = MethodChannel('ar_route_channel');

  String _status = 'Loading destinations...';
  bool _loading = true;
  String _query = '';
  List<_Dest> _all = const [];
  bool _inventoryMode = true; // Prefer listing actual route asset files over campus plan
  // Reserved for future gating by a scanned QR (currently always true).

  @override
  void initState() {
    super.initState();
    _loadInventoryFirst();
  }

  Future<void> _loadInventoryFirst() async {
    setState(() {
      _loading = true;
      _status = 'Loading routes...';
    });
    try {
      // Prefer a native-provided inventory of actual route JSONs under assets/routes/
      final list = await _channel.invokeMethod<List<dynamic>>('listRouteJsons');
      if (list != null && list.isNotEmpty) {
        final routes = list.whereType<Map>()
            .map((raw) {
          final m = raw.cast<String, dynamic>();
          final file = ((m['file'] as String?) ?? (m['filename'] as String?) ?? '').trim();
          final name = (m['route_name'] as String?)?.trim();
          final qr = (m['qr_id'] as String?)?.trim();
          final display = (name != null && name.isNotEmpty)
              ? name
              : (file.isNotEmpty ? file.replaceAll(RegExp(r'^.*/'), '') : 'Unnamed');
          return _Dest(
            id: file,
            name: display,
            qrId: qr,
            aliases: [if (qr != null && qr.isNotEmpty) qr],
          );
        })
            // Only keep assets physically inside routes/ to drop legacy or moved files.
            .where((d) => d.id.isNotEmpty && d.id.startsWith('routes/'))
            .toList();
        setState(() {
          _inventoryMode = true;
          _all = routes;
          _loading = false;
          _status = 'Loaded ${routes.length} route files';
        });
        return;
      }
      // No inventory (empty): show explicit empty state (do NOT fallback to campus plan to avoid stale popups)
      setState(() {
        _inventoryMode = true;
        _all = const [];
        _loading = false;
        _status = 'No route files found in assets/routes';
      });
    } on PlatformException catch (e) {
      setState(() {
        _inventoryMode = true;
        _all = const [];
        _loading = false;
        _status = 'Failed to load route inventory: ${e.message}';
      });
    } catch (e) {
      setState(() {
        _inventoryMode = true;
        _all = const [];
        _loading = false;
        _status = 'Error loading route inventory: $e';
      });
    }
  }

  Future<void> _startPlannedNav(String destId) async {
    try {
      // Always inventory mode now: direct route rendering (destId is asset path)
      await _channel.invokeMethod('launchArRoute', {
        'fileName': destId,
      });
    } on PlatformException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to start AR: ${e.message}')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
  final results = _rankedFilter(_all, _query);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Find Destination'),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: TextField(
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Search (e.g., comlab 9, cl9, computer lab 10)',
                  border: OutlineInputBorder(),
                ),
                onChanged: (v) => setState(() => _query = v),
              ),
            ),
            if (_loading)
              const LinearProgressIndicator(),
            if (!_loading)
              Expanded(
                child: results.isEmpty
                    ? Center(
                        child: Text(
                          _query.trim().isEmpty ? 'No destinations available' : 'No matches for "$_query"',
                          style: const TextStyle(color: Colors.black54),
                        ),
                      )
                    : ListView.separated(
                        itemCount: results.length,
                        separatorBuilder: (_, __) => const Divider(height: 1),
                        itemBuilder: (ctx, i) {
                          final d = results[i];
                          return ListTile(
                            leading: const Icon(Icons.location_on_outlined),
                            title: Text(d.name),
                            subtitle: Text(_inventoryMode ? 'asset: ${d.id}' : d.id),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => _startPlannedNav(d.id),
                          );
                        },
                      ),
              ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                _status,
                style: const TextStyle(fontSize: 12, color: Colors.black54),
              ),
            )
          ],
        ),
      ),
    );
  }
}

class _Dest {
  final String id; // full asset path
  final String name; // human display name
  final String? qrId; // optional starting anchor QR id
  final List<String> aliases;
  late final String _searchable = _buildSearchable();
  late final Set<String> _numericTokens = _extractNumericTokens();
  _Dest({required this.id, required this.name, this.qrId, this.aliases = const []});

  String _buildSearchable() {
    final parts = <String>{name, ...aliases};
    // Include filename (without directories and extension) for better matching.
    final fname = id.replaceAll(RegExp(r'^.*/'), '').replaceAll('.json', '');
    parts.add(fname);
    if (qrId != null) parts.add(qrId!);
    return _norm(parts.where((s) => s.trim().isNotEmpty).join(' '));
  }

  Set<String> _extractNumericTokens() {
    final nums = RegExp(r'\b\d+\b').allMatches(_searchable).map((m) => m.group(0)!).toSet();
    return nums;
  }

  bool matches(String query) {
    if (query.trim().isEmpty) return true;
    final q = _norm(_expandSynonyms(query));
    if (q.isEmpty) return true;
    final tokens = q.split(' ');
    // Require all non-numeric tokens to appear; numeric tokens must intersect if any provided.
    final queryNums = tokens.where((t) => RegExp(r'^\d+$').hasMatch(t)).toSet();
    final nonNums = tokens.where((t) => !queryNums.contains(t));
    final nonNumOk = nonNums.every((t) => _searchable.contains(t));
    final numsOk = queryNums.isEmpty || queryNums.any((n) => _numericTokens.contains(n));
    return nonNumOk && numsOk;
  }
}

String _norm(String s) {
  final lower = s.toLowerCase();
  final stripped = lower.replaceAll(RegExp(r'[^a-z0-9]+'), ' ');
  return stripped.trim().replaceAll(RegExp(r'\s+'), ' ');
}

String _expandSynonyms(String s) {
  var x = s.toLowerCase();
  x = x.replaceAll(RegExp(r'\bcomlab\b'), 'computer laboratory');
  x = x.replaceAll(RegExp(r'\bcl\b'), 'computer laboratory');
  x = x.replaceAll(RegExp(r'\bdept\b'), 'department');
  return x;
}

List<_Dest> _rankedFilter(List<_Dest> all, String query) {
  if (query.trim().isEmpty) return all;
  final qn = _norm(_expandSynonyms(query));
  if (qn.isEmpty) return all;
  final tokens = qn.split(' ');
  final queryNums = tokens.where((t) => RegExp(r'^\d+$').hasMatch(t)).toSet();
  int score(_Dest d) {
    var s = 0;
    final hay = d._searchable;
    final joined = tokens.join(' ');
    if (hay.startsWith(joined)) s += 80; // stronger boost for exact prefix phrase
    if (hay.contains(joined)) s += 40;
    for (final t in tokens) {
      if (hay.startsWith(t)) s += 15;
      if (hay.contains(t)) s += 6;
    }
    // Numeric intersection bonus
    if (queryNums.isNotEmpty && queryNums.any((n) => d._numericTokens.contains(n))) s += 25;
    // Penalty if numeric tokens provided but none match
    if (queryNums.isNotEmpty && !queryNums.any((n) => d._numericTokens.contains(n))) s -= 20;
    return s;
  }
  final matches = all.where((d) => d.matches(query)).toList();
  matches.sort((a, b) => score(b).compareTo(score(a)));
  return matches;
}

import 'dart:async';
// import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

/// Flutter-first QR scanning and route selection for indoor AR navigation.
/// Flow:
/// 1) Scan any building QR (text or URL)
/// 2) Type to search among ACTUAL route files in android/assets/routes
/// 3) If scanned QR != route.qr_id, prompt for the correct QR and keep scanning
/// 4) When the correct QR is scanned, auto-launch native renderer with that route file
class ArQrScanAndSearchPage extends StatefulWidget {
	const ArQrScanAndSearchPage({super.key});

	@override
	State<ArQrScanAndSearchPage> createState() => _ArQrScanAndSearchPageState();
}

class _ArQrScanAndSearchPageState extends State<ArQrScanAndSearchPage> {
	static const _channel = MethodChannel('ar_route_channel');

	final MobileScannerController _scanner = MobileScannerController(
		formats: const [BarcodeFormat.qrCode],
		detectionSpeed: DetectionSpeed.noDuplicates,
		facing: CameraFacing.back,
	);

	// Live inventory from android native assets/routes
	final TextEditingController _searchController = TextEditingController();

	String? _composeFriendlyScanLabel(String? building, String? floor) {
		final b = building?.trim();
		final f = floor?.trim();
		if (b != null && b.isNotEmpty && f != null && f.isNotEmpty) {
			return 'Scanned: $b $f';
		}
		if (b != null && b.isNotEmpty) return 'Scanned: $b';
		if (f != null && f.isNotEmpty) return 'Scanned: $f';
		return null;
	}

	void _cancelNavigation() {
		// Cancel current navigation flow and reset UI; ensure camera scanning is active
		// Force a clean restart of the camera pipeline to ensure scanner is ready
		unawaited(_scanner.stop());
		unawaited(_scanner.start());
		setState(() {
			_awaitQr = null;
			_selected = null;
			_scannedQr = null;
			_query = '';
			_searchController.text = '';
			_showSuggestions = false;
			_status = 'Scan a QR to begin';
		});
		// Remove keyboard focus/cursor from the search field
		FocusScope.of(context).unfocus();
	}
	List<_RouteItem> _routes = const [];
	String _status = 'Scan a QR to begin';
	String? _scannedQr; // normalized like "nab1_third_floor_middle"
	String? _awaitQr; // when set, auto-launch when this id is scanned
	_RouteItem? _selected; // pending selection awaiting correct floor
	String _query = '';
	bool _busy = false;
	int _lastWarnAtMs = 0;
	// Current building slug inferred from scanned QR (e.g., 'college_building', 'new_academic_building')
	String? _buildingSlug;
	// Whether to show the suggestions popup
	bool _showSuggestions = false;

	@override
	void initState() {
		super.initState();
		_loadInventory();
	}

	@override
	void dispose() {
		_searchController.dispose();
		_scanner.dispose();
		super.dispose();
	}

	Future<void> _loadInventory() async {
		try {
			final list = await _channel.invokeListMethod<dynamic>('listRouteJsons');
			if (!mounted) return;
			final items = (list ?? const [])
					.whereType<Map>()
					.map((e) => _RouteItem.fromNativeMap(e.cast<String, dynamic>()))
					.where((r) => r.file.startsWith('routes/'))
					.toList();
			setState(() => _routes = items);
		} catch (e) {
			if (!mounted) return;
			setState(() => _status = 'Failed to load routes: $e');
		}
	}

	void _onDetect(BarcodeCapture cap) {
		if (_busy) return;
		final codes = cap.barcodes
				.map((b) => b.rawValue?.trim())
				.whereType<String>()
				.where((s) => s.isNotEmpty)
				.toList();
		if (codes.isEmpty) return;
		final norm = _normalizePayload(codes.first);
		if (norm == _scannedQr) return;
		final slug = _inferBuildingSlugFromQr(norm);
		setState(() {
			_scannedQr = norm;
			_buildingSlug = slug;
			final b = _buildingNameForQr(norm);
			final f = _floorLabelForQr(norm);
			final friendly = _composeFriendlyScanLabel(b, f) ?? 'Scanned: $norm';
			_status = friendly;
		});
		// If we're awaiting a specific floor QR, auto-launch when matched
		if (_awaitQr != null && norm == _awaitQr && _selected != null) {
			_launchRouteFor(_selected!, _awaitQr!);
		} else if (_awaitQr != null && norm != _awaitQr && _selected != null) {
			// Re-prompt user to scan the correct floor, throttled to avoid spam
			final now = DateTime.now().millisecondsSinceEpoch;
			if (now - _lastWarnAtMs > 2000) {
				_lastWarnAtMs = now;
				final target = _awaitQr!;
				final fl = _floorLabelForQr(target);
				final bld = _buildingNameForQr(target, route: _selected);
				final msg = _composeWrongFloorMessage(bld, fl);
				_showRescanDialog(msg);
			}
		}
	}

	String _normalizePayload(String s) {
		final trimmed = s.trim();
		final end = trimmed.substring(trimmed.lastIndexOf('/') + 1);
		final noExt = end.contains('.') ? end.substring(0, end.lastIndexOf('.')) : end;
		return noExt.toLowerCase();
	}

	// Try to infer a canonical building slug from a scanned QR id.
	// We match against known building slugs used elsewhere in the app/assets.
	String? _inferBuildingSlugFromQr(String qr) {
		final known = const <String>[
			'college_building',
			'elementary_building',
			'junior_highschool_building',
			'new_academic_building',
			'senior_highschool_building',
		];
		for (final k in known) {
			if (qr.contains(k)) return k;
		}
		// Heuristic fallback: take tokens before a floor indicator
		final lower = qr.toLowerCase();
		final tokens = lower.split(RegExp(r'[_\-\s]+'));
		const floors = {
			'ug','basement','underground','ground','first','1st','second','2nd','third','3rd','fourth','4th','fifth','5th','sixth','6th','seventh','7th','eighth','8th','ninth','9th','tenth','10th','floor'
		};
		final bldr = <String>[];
		for (final t in tokens) {
			if (floors.contains(t)) break;
			bldr.add(t);
		}
		if (bldr.isEmpty) return null;
		return bldr.join('_');
	}

	void _onChooseRoute(_RouteItem d) {
		// Reflect the chosen destination in the search bar and hide suggestions
		_searchController.text = d.name;
		setState(() {
			_query = d.name;
			_showSuggestions = false;
		});
		if (_scannedQr == null) {
			ScaffoldMessenger.of(context).showSnackBar(
				const SnackBar(content: Text('Scan a QR first')),
			);
			return;
		}
		// Each route has a single qrId; require match before launching
		final expected = d.qrId;
		if (expected == null) {
			ScaffoldMessenger.of(context).showSnackBar(
				const SnackBar(content: Text('Route missing qr_id; cannot launch.')),
			);
			return;
		}
		if (_scannedQr == expected) {
			_launchRouteFor(d, expected);
		} else {
			// Prompt and keep scanning until correct floor QR appears
			final floor = _floorLabelForQr(expected);
			final bld = _buildingNameForQr(expected, route: d);
			final msg = _composeWrongFloorMessage(bld, floor);
			setState(() {
				_selected = d;
				_awaitQr = expected;
				_status = msg;
			});
			_showRescanDialog(msg);
		}
	}

	Future<void> _showRescanDialog(String message) async {
		if (!mounted) return;
		await showDialog<void>(
			context: context,
			barrierDismissible: false,
			builder: (ctx) => AlertDialog(
				title: const Text('Wrong Floor'),
				content: Text(message),
				actions: [
					TextButton(
						onPressed: () {
							// Ensure we're back to live scanning state and the dialog is closed
							Navigator.of(ctx).pop();
							// Restart camera if it was paused by any overlay focus changes
							unawaited(_scanner.start());
							// Keep awaiting the expected QR but refresh the UI status
							if (mounted) {
								final target = _awaitQr;
								final fl = target == null ? null : _floorLabelForQr(target);
								final bld = (target == null) ? null : _buildingNameForQr(target, route: _selected);
								setState(() {
									// Update guidance text
									_status = target == null
										? 'Scan a QR to begin'
										: _composeWrongFloorMessage(bld, fl);
									// Reflect previously chosen destination in the search bar and hide suggestions
									final chosen = _selected?.name ?? '';
									_searchController.text = chosen;
									_query = chosen;
									_showSuggestions = false;
								});
							}
						},
						child: const Text('Rescan'),
					),
				],
			),
		);
	}

	/// Return a full building name from a qrId or route context.
	String? _buildingNameForQr(String qrId, { _RouteItem? route }) {
		final lower = qrId.toLowerCase();
		// Prefer explicit slugs present in many QR ids
		if (lower.contains('new_academic_building')) return 'New Academic Building';
		if (lower.contains('college_building')) return 'College Building';
		if (lower.contains('elementary_building')) return 'Elementary Building';
		if (lower.contains('junior_highschool_building')) return 'Junior High School Building';
		if (lower.contains('senior_highschool_building')) return 'Senior High School Building';

		// Heuristic shortcuts commonly seen in filenames/ids
		if (lower.contains(RegExp(r'\bnab\b')) || lower.startsWith('nab')) return 'New Academic Building';
		if (lower.contains(RegExp(r'\bshs\b'))) return 'Senior High School Building';
		if (lower.contains(RegExp(r'\bjhs\b'))) return 'Junior High School Building';
		if (lower.contains(RegExp(r'\belem\b'))) return 'Elementary Building';

		// Consider route file path as fallback
		final file = route?.file.toLowerCase() ?? '';
		if (file.contains('/nab') || file.contains('nab')) return 'New Academic Building';
		if (file.contains('/cb') || file.contains('college')) return 'College Building';
		if (file.contains('/elem') || file.contains('elementary')) return 'Elementary Building';
		if (file.contains('/jhs') || file.contains('junior')) return 'Junior High School Building';
		if (file.contains('/shs') || file.contains('senior')) return 'Senior High School Building';

		return null;
	}

	/// Compose the standardized wrong-floor guidance message.
	String _composeWrongFloorMessage(String? buildingName, String? floorLabel) {
		final b = buildingName?.trim();
		final f = floorLabel?.trim();
		if (b != null && b.isNotEmpty && f != null && f.isNotEmpty) {
			return 'Please go to $b $f and scan the PCU Maps QR Code.';
		}
		if (b != null && b.isNotEmpty) {
			return 'Please go to $b and scan the PCU Maps QR Code.';
		}
		if (f != null && f.isNotEmpty) {
			return 'Please go to the $f and scan the PCU Maps QR Code.';
		}
		return 'Please go to the correct floor and scan the PCU Maps QR Code.';
	}

	/// Extract a human-friendly floor label from a QR id.
	/// Examples:
	/// - "nab1_first_floor_middle" -> "1st floor"
	/// - "qr_college_building_third_floor" -> "3rd floor"
	/// - "nab1_underground_floor_middle" -> "Underground floor"
	String? _floorLabelForQr(String qrId) {
		final lower = qrId.toLowerCase();
		// Quick checks for special floors
		if (lower.contains('underground')) return 'Underground floor';
		if (lower.contains('basement')) return 'Basement';
		if (lower.contains('ground')) return 'Ground floor';

		// Look for explicit ordinal words or numbers before the token "floor"
		final tokens = lower.split(RegExp(r'[_\-\s]+'));
		for (int i = 0; i < tokens.length; i++) {
			final t = tokens[i];
			if (t == 'floor' && i > 0) {
				final prev = tokens[i - 1];
				final ord = _toOrdinal(prev);
				if (ord != null) return '$ord floor';
			}
			// also handle patterns like "third_floor" in a single token scan
			if (t.endsWith('floor') && t != 'floor') {
				final base = t.replaceFirst('_floor', '').replaceFirst('-floor', '').replaceFirst('floor', '');
				final ord = _toOrdinal(base);
				if (ord != null) return '$ord floor';
			}
		}
		return null;
	}

	String? _toOrdinal(String s) {
		switch (s) {
			case 'first':
				return '1st';
			case 'second':
				return '2nd';
			case 'third':
				return '3rd';
			case 'fourth':
				return '4th';
			case 'fifth':
				return '5th';
			case 'sixth':
				return '6th';
			case 'seventh':
				return '7th';
			case 'eighth':
				return '8th';
			case 'ninth':
				return '9th';
			case 'tenth':
				return '10th';
		}
		// Numeric
		final n = int.tryParse(s.replaceAll(RegExp(r'[^0-9]'), ''));
		if (n == null) return null;
		if (n >= 11 && n <= 13) return '${n}th';
		switch (n % 10) {
			case 1:
				return '${n}st';
			case 2:
				return '${n}nd';
			case 3:
				return '${n}rd';
			default:
				return '${n}th';
		}
	}

	Future<void> _launchRouteFor(_RouteItem d, String expectedQr) async {
		if (_busy) return;
		setState(() => _busy = true);
		try {
			// Close the scanner to free the camera before opening AR renderer
			await _scanner.stop();
			await _channel.invokeMethod('launchArRoute', {
				'fileName': d.file,
				'disableBarcode': true, // disable native barcode scanning; Flutter owns scanning now
				'autoPlace': true, // auto-place once image anchor stabilizes
			});
		} on PlatformException catch (e) {
			if (!mounted) return;
			ScaffoldMessenger.of(context).showSnackBar(
				SnackBar(content: Text('Failed to start AR: ${e.message}')),
			);
			// Resume scanning on failure
			unawaited(_scanner.start());
		} finally {
			if (mounted) {
				setState(() {
					_busy = false;
					_awaitQr = null;
					_selected = null;
					_status = 'Renderer opened. Scan a QR to start another.';
				});
			}
		}
	}

	@override
	Widget build(BuildContext context) {
		final results = _rankedFilterRoutes(_routes, _query, buildingSlug: _buildingSlug);

		return WillPopScope(
			onWillPop: () async {
				// If keyboard is open, close it first instead of leaving the page
				final viewInsets = MediaQuery.of(context).viewInsets.bottom;
				if (viewInsets > 0) {
					FocusScope.of(context).unfocus();
					return false;
				}
				// Otherwise, return to the app's homepage
				Navigator.of(context).popUntil((route) => route.isFirst);
				return false;
			},
			child: Scaffold(
				// Prevent layout from resizing when the keyboard shows to avoid camera flicker
				resizeToAvoidBottomInset: false,
				body: SafeArea(
					child: Stack(
						children: [
							// Scanner as full-bleed background
							Positioned.fill(
								child: MobileScanner(
									controller: _scanner,
									onDetect: _onDetect,
									fit: BoxFit.cover,
								),
							),
							// Bottom status overlay
							Positioned(
								left: 12,
								right: 12,
								bottom: 12,
								child: Card(
									color: Colors.black.withOpacity(0.55),
									shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
									child: Padding(
										padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
										child: Text(
											_status,
											style: const TextStyle(color: Colors.white),
											textAlign: TextAlign.center,
										),
									),
								),
							),

							// Top search and suggestions panel
							Align(
								alignment: Alignment.topCenter,
								child: Padding(
									padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
									child: Column(
										mainAxisSize: MainAxisSize.min,
										crossAxisAlignment: CrossAxisAlignment.stretch,
										children: [
											Material(
												elevation: 2,
												borderRadius: BorderRadius.circular(28),
												child: TextField(
													controller: _searchController,
													textInputAction: TextInputAction.search,
													decoration: InputDecoration(
														prefixIcon: const Icon(Icons.search),
														hintText: 'Search rooms or offices',
														suffixIcon: (_query.isNotEmpty || _showSuggestions)
															? IconButton(
																icon: const Icon(Icons.close),
																onPressed: () {
																	setState(() {
																		_query = '';
																		_searchController.text = '';
																		_showSuggestions = false;
																	});
																	FocusScope.of(context).unfocus();
																},
															)
															: null,
														filled: true,
														fillColor: Colors.white,
														contentPadding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
														border: OutlineInputBorder(
															borderRadius: BorderRadius.circular(28),
															borderSide: BorderSide.none,
														),
													),
													onChanged: (v) => setState(() {
														_query = v;
														_showSuggestions = v.trim().isNotEmpty;
													}),
												),
											),
											const SizedBox(height: 8),
											if (_showSuggestions)
												ConstrainedBox(
													constraints: BoxConstraints(
														maxHeight: MediaQuery.of(context).size.height * 0.4,
													),
													child: Material(
														elevation: 4,
														borderRadius: BorderRadius.circular(16),
														color: Colors.white,
														child: _buildSuggestions(results),
													),
												),
										],
									),
								),
							),


											// Show Cancel Navigation only when a destination is selected / awaiting QR
				if (_selected != null || _awaitQr != null)
					Positioned(
						bottom: 130, // moved up to avoid blocking the bottom status card
						right: 12,
						child: SafeArea(
							child: ElevatedButton.icon(
								style: ElevatedButton.styleFrom(
									padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
									shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
								),
								onPressed: _cancelNavigation,
								icon: const Icon(Icons.cancel, size: 18),
								label: const Text('Cancel Navigation'),
							),
						),
					),
						],
					),
				),
			),
		);
	}

	Widget _buildSuggestions(List<_RouteItem> results) {
		if (_scannedQr == null) {
			return Padding(
				padding: const EdgeInsets.all(16.0),
				child: Text(
					'Scan a QR to show routes',
					style: const TextStyle(color: Colors.black54),
					textAlign: TextAlign.center,
				),
			);
		}
		if (_query.trim().isEmpty && results.isEmpty) {
			return Padding(
				padding: const EdgeInsets.all(16.0),
				child: Text(
					'No routes found',
					style: const TextStyle(color: Colors.black54),
					textAlign: TextAlign.center,
				),
			);
		}
		if (results.isEmpty) {
			return Padding(
				padding: const EdgeInsets.all(16.0),
				child: Text(
					'No matches for "$_query"',
					style: const TextStyle(color: Colors.black54),
					textAlign: TextAlign.center,
				),
			);
		}
		return ListView.separated(
			padding: const EdgeInsets.symmetric(vertical: 8),
			shrinkWrap: true,
			itemCount: results.length,
			separatorBuilder: (_, __) => const Divider(height: 1),
			itemBuilder: (ctx, i) {
				final d = results[i];
				return ListTile(
					leading: const Icon(Icons.location_on_outlined),
					title: Text(d.name),
					subtitle: Text([d.file, if (d.qrId != null) 'QR: ${d.qrId!}'].join(' • ')),
					onTap: () => _onChooseRoute(d),
				);
			},
		);
	}
}

String _norm(String s) {
	final lower = s.toLowerCase();
	final stripped = lower.replaceAll(RegExp(r'[^a-z0-9]+'), ' ');
	return stripped.trim().replaceAll(RegExp(r'\s+'), ' ');
}

class _RouteItem {
	final String file; // e.g., routes/nab202.json
	final String name; // route_name or filename
	final String? qrId; // may be null for malformed files

	const _RouteItem({required this.file, required this.name, this.qrId});

	factory _RouteItem.fromNativeMap(Map<String, dynamic> m) {
		final file = (m['file'] as String?) ?? (m['filename'] as String? ?? '');
		final name = (m['route_name'] as String?)?.trim();
		final qr = (m['qr_id'] as String?)?.trim();
		final useName = (name == null || name.isEmpty)
				? file.substring(file.lastIndexOf('/') + 1).replaceAll('.json', '')
				: name;
		return _RouteItem(file: file, name: useName, qrId: (qr == null || qr.isEmpty) ? null : qr);
	}

	String get searchable => _norm('$file $name ${qrId ?? ''}');
}

// Expand common synonyms and remove generic stopwords like "room" so queries like
// "room 201", "Room201", or "RM 201" all reduce to just "201" for matching.
String _expandAndNorm(String s) {
  // basic synonym expansion
  var x = s.toLowerCase();
  x = x.replaceAll(RegExp(r'\bcomlab\b'), 'computer laboratory');
  x = x.replaceAll(RegExp(r'\bcl\b'), 'computer laboratory');
  // normalize and split
  final normed = _norm(x);
  final stop = <String>{'room', 'rm', 'r', 'no'};
  final toks = normed
	  .split(' ')
	  .where((t) => t.isNotEmpty && !stop.contains(t))
	  .toList();
  return toks.join(' ');
}

List<_RouteItem> _rankedFilterRoutes(List<_RouteItem> all, String query, {String? buildingSlug}) {
	// Restrict to same building as the scanned QR if available.
	Iterable<_RouteItem> pool = all;
	if (buildingSlug != null && buildingSlug.trim().isNotEmpty) {
		final slug = buildingSlug.toLowerCase();
		pool = pool.where((d) {
			final qr = d.qrId?.toLowerCase() ?? '';
			final hay = _norm('${d.name} ${d.file} $qr');
			// Prefer qrId match; fallback to filename/name containing slug
			return (qr.contains(slug)) || hay.contains(slug);
		});
	}

	if (query.trim().isEmpty) return pool.toList();
	final qn = _expandAndNorm(query);
	if (qn.isEmpty) return pool.toList();

	int score(_RouteItem d) {
		var s = 0;
		final hay = _norm('${d.name} ${d.file} ${d.qrId ?? ''}');
		if (hay.startsWith(qn)) s += 20;
		if (hay.contains(qn)) s += 10;
		for (final t in qn.split(' ')) {
			if (hay.startsWith(t)) s += 5;
			if (hay.contains(t)) s += 2;
		}
		return s;
	}

	final matches = pool.toList();
	matches.sort((a, b) => score(b).compareTo(score(a)));
	return matches.where((d) {
		final hay = _norm('${d.name} ${d.file} ${d.qrId ?? ''}');
		final tokens = qn.split(' ');
		return tokens.every((t) => hay.contains(t));
	}).toList();
}

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

/// Is build ka number. GitHub Actions `--dart-define=BUILD_NUMBER=<run>` se bharta hai.
const int kBuild = int.fromEnvironment('BUILD_NUMBER', defaultValue: 0);
const String kReleasesApi =
    'https://api.github.com/repos/hamadchatgpt11-maker/kk-manager-app/releases/latest';

class UpdateInfo {
  final int build;
  final String apkUrl;
  final String notes;
  UpdateInfo(this.build, this.apkUrl, this.notes);
}

/// Naya version mile to UpdateInfo, warna null (offline / koi masla ho to bhi null:
/// ایپ بغیر اپ ڈیٹ کے چلتی رہے).
Future<UpdateInfo?> checkForUpdate() async {
  final c = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  try {
    final req = await c.getUrl(Uri.parse(kReleasesApi));
    req.headers.set('Accept', 'application/vnd.github+json');
    req.headers.set('User-Agent', 'kk-manager-app');
    final res = await req.close().timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) return null;
    final body = await res.transform(utf8.decoder).join();
    final j = jsonDecode(body) as Map<String, dynamic>;
    final tag = (j['tag_name'] ?? '').toString();
    final m = RegExp(r'(\d+)\s*$').firstMatch(tag);
    if (m == null) return null;
    final build = int.parse(m.group(1)!);
    if (build <= kBuild) return null;
    String? url;
    for (final a in (j['assets'] as List? ?? [])) {
      final n = (a['name'] ?? '').toString();
      if (n.endsWith('.apk')) {
        url = a['browser_download_url']?.toString();
        break;
      }
    }
    if (url == null) return null;
    return UpdateInfo(build, url, (j['body'] ?? '').toString());
  } catch (_) {
    return null;
  } finally {
    c.close(force: true);
  }
}

/// Wraps the app. When a newer version exists a small card appears at the bottom with
/// two choices: update now, or later. Nothing is blocked.
class UpdateGuard extends StatefulWidget {
  final Widget child;
  const UpdateGuard({super.key, required this.child});
  @override
  State<UpdateGuard> createState() => _UpdateGuardState();
}

class _UpdateGuardState extends State<UpdateGuard> with WidgetsBindingObserver {
  UpdateInfo? _info;
  bool _busy = false;
  int _pct = 0;
  String _msg = '';
  DateTime _last = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _cleanOld();
    _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) _check();
  }

  Future<void> _cleanOld() async {
    try {
      final d = await getTemporaryDirectory();
      for (final f in d.listSync()) {
        if (f is File && f.path.contains('kk-update-')) f.deleteSync();
      }
    } catch (_) {}
  }

  Future<void> _check() async {
    if (_info != null || _busy) return;
    if (DateTime.now().difference(_last) < const Duration(minutes: 20)) return;
    _last = DateTime.now();
    final i = await checkForUpdate();
    if (i == null || !mounted) return;
    final p = await SharedPreferences.getInstance();
    final later = p.getInt('upd_later_${i.build}') ?? 0;
    if (DateTime.now().millisecondsSinceEpoch - later < 12 * 3600 * 1000) return; // said "later": ask again after 12 hours
    setState(() {
      _info = i;
      _msg = '';
    });
  }

  Future<void> _later() async {
    final i = _info;
    if (i != null) {
      final p = await SharedPreferences.getInstance();
      await p.setInt('upd_later_${i.build}', DateTime.now().millisecondsSinceEpoch);
    }
    if (mounted) setState(() => _info = null);
  }

  Future<void> _update() async {
    final i = _info;
    if (i == null || _busy) return;
    setState(() {
      _busy = true;
      _pct = 0;
      _msg = '';
    });
    HttpClient? c;
    try {
      var st = await Permission.requestInstallPackages.status;
      if (!st.isGranted) st = await Permission.requestInstallPackages.request();
      if (!st.isGranted) {
        _fail('پہلے سیٹنگ میں اس ایپ کو «انسٹال کی اجازت» دیں، پھر دوبارہ دبائیں۔');
        return;
      }
      final dir = await getTemporaryDirectory();
      final f = File('${dir.path}/kk-update-${i.build}.apk');
      if (f.existsSync()) f.deleteSync();
      c = HttpClient()..connectionTimeout = const Duration(seconds: 15);
      final req = await c.getUrl(Uri.parse(i.apkUrl));
      req.followRedirects = true;
      req.maxRedirects = 10;
      final res = await req.close();
      if (res.statusCode != 200) {
        _fail('ڈاؤنلوڈ نہیں ہو سکا (کوڈ ${res.statusCode})۔ دوبارہ کوشش کریں۔');
        return;
      }
      final total = res.contentLength;
      var got = 0;
      final sink = f.openWrite();
      await for (final chunk in res) {
        sink.add(chunk);
        got += chunk.length;
        if (total > 0 && mounted) setState(() => _pct = (got * 100 ~/ total));
      }
      await sink.flush();
      await sink.close();
      if (got < 1000000 || (total > 0 && got != total)) {
        f.deleteSync();
        _fail('ڈاؤنلوڈ ادھورا رہ گیا۔ انٹرنیٹ دیکھ کر دوبارہ کوشش کریں۔');
        return;
      }
      final r = await OpenFilex.open(f.path, type: 'application/vnd.android.package-archive');
      if (!mounted) return;
      setState(() {
        _busy = false;
        _msg = r.type == ResultType.done
            ? 'انسٹال کی اسکرین کھل گئی ہے۔ «اپ ڈیٹ» یا «انسٹال» دبائیں۔'
            : 'انسٹال کی اسکرین نہیں کھل سکی (${r.type.name}: ${r.message})۔';
      });
    } catch (e) {
      _fail('ڈاؤنلوڈ نہیں ہو سکا۔ دوبارہ کوشش کریں۔');
    } finally {
      c?.close(force: true);
    }
  }

  void _fail(String m) {
    if (!mounted) return;
    setState(() {
      _busy = false;
      _msg = m;
    });
  }

  @override
  Widget build(BuildContext context) {
    final i = _info;
    return Stack(children: [
      widget.child,
      if (i != null)
        Positioned(
          left: 12,
          right: 12,
          bottom: 16,
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: SafeArea(
              child: Material(
                elevation: 10,
                borderRadius: BorderRadius.circular(18),
                color: Colors.white,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    const Text('نیا ورژن آ گیا ہے',
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Color(0xFF1B1A63))),
                    const SizedBox(height: 4),
                    const Text('چاہیں تو ابھی اپ ڈیٹ کر لیں، ورنہ بعد میں۔', style: TextStyle(fontSize: 14)),
                    const SizedBox(height: 12),
                    if (_busy) ...[
                      LinearProgressIndicator(value: _pct > 0 ? _pct / 100 : null, minHeight: 8),
                      const SizedBox(height: 6),
                      Text(_pct > 0 ? 'ڈاؤنلوڈ ہو رہا ہے... $_pct%' : 'ڈاؤنلوڈ ہو رہا ہے...', textAlign: TextAlign.center),
                    ] else
                      Row(children: [
                        Expanded(
                          child: FilledButton(onPressed: _update, child: const Text('اپ ڈیٹ کریں')),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: OutlinedButton(onPressed: _later, child: const Text('بعد میں')),
                        ),
                      ]),
                    if (_msg.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text(_msg, textAlign: TextAlign.center, style: const TextStyle(fontSize: 13)),
                    ],
                  ]),
                ),
              ),
            ),
          ),
        ),
    ]);
  }
}

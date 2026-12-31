import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:ota_update/ota_update.dart';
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

/// Neeche wali ایپ ko lapait'ta hai: naya version ho to update screen dikhata hai
/// (jab tak update na ho, ایپ aage nahi khulti).
class UpdateGuard extends StatefulWidget {
  final Widget child;
  const UpdateGuard({super.key, required this.child});
  @override
  State<UpdateGuard> createState() => _UpdateGuardState();
}

class _UpdateGuardState extends State<UpdateGuard> with WidgetsBindingObserver {
  UpdateInfo? _info;
  DateTime _last = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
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

  Future<void> _check() async {
    if (_info != null) return;
    if (DateTime.now().difference(_last) < const Duration(minutes: 20)) return;
    _last = DateTime.now();
    final i = await checkForUpdate();
    if (i != null && mounted) setState(() => _info = i);
  }

  @override
  Widget build(BuildContext context) {
    final i = _info;
    if (i == null) return widget.child;
    return UpdatePage(info: i);
  }
}

class UpdatePage extends StatefulWidget {
  final UpdateInfo info;
  const UpdatePage({super.key, required this.info});
  @override
  State<UpdatePage> createState() => _UpdatePageState();
}

class _UpdatePageState extends State<UpdatePage> {
  bool _busy = false;
  int _pct = 0;
  String _msg = '';

  Future<void> _start() async {
    // Android needs "install unknown apps" allowed for this app before it can open the installer
    try {
      var st = await Permission.requestInstallPackages.status;
      if (!st.isGranted) st = await Permission.requestInstallPackages.request();
      if (!st.isGranted) {
        if (!mounted) return;
        setState(() {
          _busy = false;
          _msg = 'پہلے سیٹنگ میں اس ایپ کو «انسٹال کی اجازت» دیں، پھر دوبارہ دبائیں۔';
        });
        return;
      }
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _busy = true;
      _pct = 0;
      _msg = 'ڈاؤنلوڈ ہو رہا ہے...';
    });
    try {
      OtaUpdate()
          .execute(widget.info.apkUrl, destinationFilename: 'kk-manager.apk')
          .listen((e) {
        if (!mounted) return;
        setState(() {
          switch (e.status) {
            case OtaStatus.DOWNLOADING:
              _pct = int.tryParse(e.value ?? '') ?? _pct;
              _msg = 'ڈاؤنلوڈ ہو رہا ہے...';
              break;
            case OtaStatus.INSTALLING:
              _busy = false;
              _msg = 'انسٹال کی اسکرین کھل گئی ہے۔ "اپ ڈیٹ" دبائیں۔';
              break;
            case OtaStatus.PERMISSION_NOT_GRANTED_ERROR:
              _busy = false;
              _msg = 'انسٹال کی اجازت نہیں ملی۔ اجازت دے کر دوبارہ کوشش کریں۔';
              break;
            default:
              _busy = false;
              _msg = 'ڈاؤنلوڈ نہیں ہو سکا۔ انٹرنیٹ دیکھ کر دوبارہ کوشش کریں۔';
          }
        });
      }, onError: (_) {
        if (!mounted) return;
        setState(() {
          _busy = false;
          _msg = 'ڈاؤنلوڈ نہیں ہو سکا۔ دوبارہ کوشش کریں۔';
        });
      });
    } catch (_) {
      setState(() {
        _busy = false;
        _msg = 'ڈاؤنلوڈ نہیں ہو سکا۔ دوبارہ کوشش کریں۔';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          backgroundColor: Colors.white,
          body: SafeArea(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.system_update, size: 72, color: Color(0xFF1B5E20)),
                  const SizedBox(height: 18),
                  const Text('نیا ورژن آ گیا ہے',
                      style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 10),
                  const Text('ایپ استعمال کرنے کے لیے پہلے اپ ڈیٹ کریں۔',
                      textAlign: TextAlign.center, style: TextStyle(fontSize: 16)),
                  const SizedBox(height: 24),
                  if (_busy) ...[
                    LinearProgressIndicator(value: _pct > 0 ? _pct / 100 : null, minHeight: 8),
                    const SizedBox(height: 8),
                    Text(_pct > 0 ? '$_pct%' : ''),
                  ] else
                    SizedBox(
                      width: double.infinity,
                      height: 52,
                      child: FilledButton(
                        onPressed: _start,
                        child: const Text('اپ ڈیٹ کریں', style: TextStyle(fontSize: 18)),
                      ),
                    ),
                  if (_msg.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Text(_msg, textAlign: TextAlign.center),
                  ],
                  if (!_busy && _msg.contains('نہیں')) ...[
                    const SizedBox(height: 10),
                    TextButton(
                      onPressed: () => launchUrl(Uri.parse(widget.info.apkUrl),
                          mode: LaunchMode.externalApplication),
                      child: const Text('براؤزر سے ڈاؤنلوڈ کریں'),
                    ),
                  ],
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

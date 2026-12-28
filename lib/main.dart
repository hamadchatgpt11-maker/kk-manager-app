import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

// Site ka address. Public site ke liye sirf yahi line badlein.
const String kSiteUrl = 'https://kutubkhana.web.app';
const Color kBrand = Color(0xFF1B5E20);

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: kBrand,
    statusBarIconBrightness: Brightness.light,
  ));
  runApp(const KkApp());
}

class KkApp extends StatelessWidget {
  const KkApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Kutub Khana Manager',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(colorSchemeSeed: kBrand, useMaterial3: true),
        home: const HomePage(),
      );
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late final WebViewController _c;
  bool _loading = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _c = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.white)
      ..setNavigationDelegate(NavigationDelegate(
        onPageStarted: (_) => setState(() {
          _loading = true;
          _failed = false;
        }),
        onPageFinished: (_) => setState(() => _loading = false),
        onWebResourceError: (e) {
          if (e.isForMainFrame ?? true) setState(() => _failed = true);
        },
        onNavigationRequest: (req) {
          final u = Uri.parse(req.url);
          final inside = u.host.endsWith('.web.app') ||
              u.host.endsWith('firebaseapp.com') ||
              u.host.endsWith('accounts.google.com') ||
              u.host.endsWith('googleapis.com');
          if (u.scheme == 'http' || u.scheme == 'https') {
            if (inside) return NavigationDecision.navigate;
          }
          // wa.me, whatsapp:, tel:, mailto:, ya bahar ki site -> bahar kholein
          launchUrl(u, mode: LaunchMode.externalApplication);
          return NavigationDecision.prevent;
        },
      ))
      ..loadRequest(Uri.parse(kSiteUrl));

    final p = _c.platform;
    if (p is AndroidWebViewController) {
      // Mic / camera sirf tab jab site khud maange (voice assistant, photo)
      p.setOnPlatformPermissionRequest((req) async {
        final need = <Permission>[];
        for (final t in req.types) {
          if (t == WebViewPermissionResourceType.microphone) {
            need.add(Permission.microphone);
          }
          if (t == WebViewPermissionResourceType.camera) {
            need.add(Permission.camera);
          }
        }
        final r = await need.request();
        if (r.values.every((s) => s.isGranted)) {
          await req.grant();
        } else {
          await req.deny();
        }
      });
      p.setMediaPlaybackRequiresUserGesture(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _c.canGoBack()) {
          await _c.goBack();
        } else {
          SystemNavigator.pop();
        }
      },
      child: Scaffold(
        backgroundColor: Colors.white,
        body: SafeArea(
          child: Stack(children: [
            if (!_failed) WebViewWidget(controller: _c),
            if (_loading && !_failed)
              const LinearProgressIndicator(minHeight: 3, color: kBrand),
            if (_failed)
              Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.wifi_off, size: 64, color: kBrand),
                  const SizedBox(height: 12),
                  const Text('Internet nahi hai',
                      style: TextStyle(fontSize: 20)),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: () {
                      setState(() => _failed = false);
                      _c.loadRequest(Uri.parse(kSiteUrl));
                    },
                    icon: const Icon(Icons.refresh),
                    label: const Text('Dobara koshish karein'),
                  ),
                ]),
              ),
          ]),
        ),
      ),
    );
  }
}

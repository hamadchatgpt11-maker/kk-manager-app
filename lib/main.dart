import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

// Site ka address. Public site ke liye sirf yahi line badlein.
const String kSiteUrl = 'https://kutubkhana.web.app';
const Color kBrand = Color(0xFF1B5E20);

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.white,
    statusBarIconBrightness: Brightness.dark,
    systemNavigationBarColor: Colors.white,
    systemNavigationBarIconBrightness: Brightness.dark,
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
      ..addJavaScriptChannel('KK', onMessageReceived: (m) => _onNative(m.message))
      ..setNavigationDelegate(NavigationDelegate(
        onPageStarted: (_) { _c.runJavaScript(_bridgeJs); setState(() {
          _loading = true;
          _failed = false;
        }); },
        onPageFinished: (_) { _c.runJavaScript(_bridgeJs); setState(() => _loading = false); },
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
      p.setTextZoom(100);
    }
  }

  Future<void> _onNative(String raw) async {
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      if (m['kind'] != 'share') return;
      final dir = await getTemporaryDirectory();
      final files = <XFile>[];
      for (final f in (m['files'] as List)) {
        final name = (f['name'] as String).replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
        final path = '${dir.path}/$name';
        await File(path).writeAsBytes(base64Decode(f['data'] as String));
        files.add(XFile(path, mimeType: f['type'] as String?));
      }
      final text = (m['text'] as String?) ?? '';
      final title = (m['title'] as String?) ?? '';
      if (files.isNotEmpty) {
        await Share.shareXFiles(files, text: text.isEmpty ? null : text, subject: title.isEmpty ? null : title);
      } else if (text.isNotEmpty) {
        await Share.share(text);
      }
    } catch (_) {}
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

// Site ki share / download ko app ke asli share se jorta hai
const String _bridgeJs = r"""
(function(){
 if(window.__kkBridge) return; window.__kkBridge=true;
 function b64(f){return new Promise(function(res,rej){var r=new FileReader();r.onload=function(){res(String(r.result).split(',')[1]);};r.onerror=rej;r.readAsDataURL(f);});}
 async function send(files,title,text){
  var out=[]; for(var i=0;i<files.length;i++){var f=files[i]; out.push({name:f.name,type:f.type||'application/octet-stream',data:await b64(f)});}
  KK.postMessage(JSON.stringify({kind:'share',title:title||'',text:text||'',files:out}));
 }
 navigator.canShare=function(d){return true;};
 navigator.share=function(d){d=d||{};return send(d.files||[],d.title,d.text||d.url||'');};
 var oc=HTMLAnchorElement.prototype.click;
 HTMLAnchorElement.prototype.click=function(){
  if(this.download && this.href && this.href.indexOf('blob:')===0){
   var n=this.download;
   fetch(this.href).then(function(r){return r.blob();}).then(function(bl){return send([new File([bl],n,{type:bl.type})],n,'');});
   return;
  }
  return oc.apply(this,arguments);
 };
})();
""";

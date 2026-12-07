import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

const _origin = 'http://localhost:8080';
final _server = InAppLocalhostServer(port: 8080, documentRoot: 'assets/www');

const _bridgeJs = r'''
(function () {
  const call = (n, ...a) => window.flutter_inappwebview.callHandler(n, ...a);
  window.open = function (u) { if (u) call('openUrl', String(u)); return null; };
  window.print = function () { call('printPage'); };
  const orig = HTMLAnchorElement.prototype.click;
  HTMLAnchorElement.prototype.click = function () {
    if (this.hasAttribute('download')) {
      const name = this.download || 'file';
      fetch(this.href).then(r => r.blob()).then(b => {
        const fr = new FileReader();
        fr.onload = () => call('saveFile', name, String(fr.result).split(',')[1]);
        fr.readAsDataURL(b);
      }).catch(() => {});
      return;
    }
    return orig.call(this);
  };
})();
''';

const _afterLoadJs = r'''
(function () {
  const s = document.createElement('style');
  s.textContent = '#install-banner{display:none!important}';
  document.head.appendChild(s);
})();
''';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Color(0xFF090A0D),
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: Color(0xFF090A0D),
    systemNavigationBarIconBrightness: Brightness.light,
  ));
  runApp(const App());
}

class App extends StatelessWidget {
  const App({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'نجم الجملة',
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF090A0D),
        colorScheme: const ColorScheme.dark(primary: Color(0xFFD4AF37)),
      ),
      builder: (context, child) =>
          Directionality(textDirection: TextDirection.rtl, child: child!),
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
  InAppWebViewController? _ctl;
  bool _ready = false;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    setState(() => _error = null);
    try {
      if (!_server.isRunning()) await _server.start();
      if (mounted) setState(() => _ready = true);
    } catch (e) {
      if (mounted) setState(() => _error = 'تعذر تشغيل التطبيق: $e');
    }
  }

  void _msg(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _open(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok) _msg('لا يوجد تطبيق لفتح هذا الرابط');
    } catch (_) {
      _msg('لا يوجد تطبيق لفتح هذا الرابط');
    }
  }

  Future<void> _save(String name, String b64) async {
    try {
      final dir = await getTemporaryDirectory();
      final safe = name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
      final file = File('${dir.path}/$safe');
      await file.writeAsBytes(base64Decode(b64));
      final mime = safe.endsWith('.png')
          ? 'image/png'
          : safe.endsWith('.json')
              ? 'application/json'
              : 'application/octet-stream';
      await Share.shareXFiles([XFile(file.path, mimeType: mime)]);
    } catch (_) {
      _msg('فشل حفظ الملف');
    }
  }

  Future<void> _alert(String text) => showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          content: Text(text),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('حسنًا')),
          ],
        ),
      );

  Future<bool> _confirm(String text) async {
    final r = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        content: Text(text),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('موافق')),
        ],
      ),
    );
    return r ?? false;
  }

  Future<String?> _prompt(String text, String? def) {
    final tc = TextEditingController(text: def);
    return showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [Text(text), TextField(controller: tc, autofocus: true)],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('إلغاء')),
          TextButton(onPressed: () => Navigator.pop(c, tc.text), child: const Text('موافق')),
        ],
      ),
    );
  }

  Widget _body() {
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              ElevatedButton(onPressed: _start, child: const Text('إعادة المحاولة')),
            ],
          ),
        ),
      );
    }
    if (!_ready) return const Center(child: CircularProgressIndicator());
    return Stack(
      children: [
        InAppWebView(
          initialUrlRequest: URLRequest(url: WebUri('$_origin/index.html')),
          initialUserScripts: UnmodifiableListView<UserScript>([
            UserScript(
              source: _bridgeJs,
              injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
            ),
            UserScript(
              source: _afterLoadJs,
              injectionTime: UserScriptInjectionTime.AT_DOCUMENT_END,
            ),
          ]),
          initialSettings: InAppWebViewSettings(
            javaScriptEnabled: true,
            domStorageEnabled: true,
            databaseEnabled: true,
            useShouldOverrideUrlLoading: true,
            supportZoom: false,
            transparentBackground: true,
            useHybridComposition: true,
          ),
          onWebViewCreated: (c) {
            _ctl = c;
            c.addJavaScriptHandler(
              handlerName: 'openUrl',
              callback: (a) => _open(a.first.toString()),
            );
            c.addJavaScriptHandler(
              handlerName: 'printPage',
              callback: (a) => c.printCurrentPage(),
            );
            c.addJavaScriptHandler(
              handlerName: 'saveFile',
              callback: (a) => _save(a[0].toString(), a[1].toString()),
            );
          },
          shouldOverrideUrlLoading: (c, action) async {
            final url = action.request.url?.toString() ?? '';
            if (url.startsWith(_origin) ||
                url.startsWith('about:') ||
                url.startsWith('blob:') ||
                url.startsWith('data:')) {
              return NavigationActionPolicy.ALLOW;
            }
            await _open(url);
            return NavigationActionPolicy.CANCEL;
          },
          onJsAlert: (c, req) async {
            await _alert(req.message ?? '');
            return JsAlertResponse(
              handledByClient: true,
              action: JsAlertResponseAction.CONFIRM,
            );
          },
          onJsConfirm: (c, req) async {
            final ok = await _confirm(req.message ?? '');
            return JsConfirmResponse(
              handledByClient: true,
              action: ok
                  ? JsConfirmResponseAction.CONFIRM
                  : JsConfirmResponseAction.CANCEL,
            );
          },
          onJsPrompt: (c, req) async {
            final v = await _prompt(req.message ?? '', req.defaultValue);
            return JsPromptResponse(
              handledByClient: true,
              action: v == null
                  ? JsPromptResponseAction.CANCEL
                  : JsPromptResponseAction.CONFIRM,
              value: v,
            );
          },
          onLoadStop: (c, url) {
            if (mounted) setState(() => _loading = false);
          },
          onReceivedError: (c, req, err) {
            if (mounted) setState(() => _loading = false);
          },
        ),
        if (_loading) const LinearProgressIndicator(minHeight: 2),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final c = _ctl;
        if (c != null && await c.canGoBack()) {
          await c.goBack();
        } else {
          SystemNavigator.pop();
        }
      },
      child: Scaffold(body: SafeArea(child: _body())),
    );
  }
}

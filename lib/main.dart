import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'admin.dart';
import 'ads.dart';
import 'core.dart';
import 'splash.dart';
import 'update.dart';
import 'user.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: webOptions);
  await adsInit();
  runApp(const App());
}

class App extends StatelessWidget {
  const App({super.key});
  @override
  Widget build(BuildContext c) => MaterialApp(
        builder: (c, child) => SplashGate(UpdateGate(child!)),
        title: 'DB EARN',
        debugShowCheckedModeBanner: false,
        theme: ThemeData.dark().copyWith(
          scaffoldBackgroundColor: const Color(0xFF0A0A0A),
          colorScheme: const ColorScheme.dark(primary: gold, secondary: green),
          inputDecorationTheme: InputDecorationTheme(filled: true, fillColor: const Color(0xFF0F0F0F), border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Colors.white24))),
        ),
        home: StreamBuilder<User?>(stream: auth.authStateChanges(), builder: (c, s) => s.data == null ? const NarrowBox(AuthPage()) : const Gate()),
      );
}

// ---------- routing: admin / maintenance / suspended / user ----------
class Gate extends StatefulWidget {
  const Gate({super.key});
  @override
  State<Gate> createState() => _GateState();
}
class _GateState extends State<Gate> {
  late final Future<IdTokenResult> tok = auth.currentUser!.getIdTokenResult(true);
  @override
  Widget build(BuildContext c) => StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: db.doc('settings/app').snapshots(),
        builder: (c, ss) {
          final s = ss.data?.data() ?? {};
          return FutureBuilder<IdTokenResult>(
            future: tok,
            builder: (c, ts) {
              if (!ts.hasData) return const Scaffold(body: Center(child: CircularProgressIndicator()));
              if (ts.data!.claims?['admin'] == true) return NarrowBox(AdminPage(s: s), w: 1000);
              if (on(s['maint'])) return const Scaffold(body: Center(child: Text('App in Maintenance', style: TextStyle(fontSize: 22))));
              return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                stream: db.doc('users/${auth.currentUser!.uid}').snapshots(),
                builder: (c, us) {
                  final u = us.data?.data();
                  if (u == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
                  if (u['susp'] == true) return Scaffold(body: Center(child: TextButton(onPressed: auth.signOut, child: const Text('Account suspended. Logout'))));
                  return UserShell(x: Ctx(u, s));
                },
              );
            },
          );
        },
      );
}

// ---------- Login / Sign Up / Forgot password ----------
class AuthPage extends StatefulWidget {
  const AuthPage({super.key});
  @override
  State<AuthPage> createState() => _AuthPageState();
}
class _AuthPageState extends State<AuthPage> {
  bool signup = false, agree = false, busy = false, byPhone = true;
  String num0(String v) => v.replaceAll(RegExp(r'\D'), '').replaceFirst(RegExp(r'^0+'), '');
  Map<String, dynamic> st = {}; StreamSubscription? sub;
  bool get cash => kCashEnabled && st['mode'] == 'cash';
  @override
  void initState() {
    super.initState();
    // opened from an invite link: go to Sign Up with the code filled in
    final code = Uri.base.queryParameters['ref'] ?? '';
    if (code.isNotEmpty) { ref.text = code; signup = true; }
    sub = db.doc('settings/app').snapshots().listen((d) { if (mounted) setState(() => st = d.data() ?? {}); });
  }
  @override
  void dispose() { sub?.cancel(); super.dispose(); }
  int ci = 0;
  String get cc => kCountries[ci][2];
  final name = TextEditingController(), phone = TextEditingController(), email = TextEditingController(),
      pass = TextEditingController(), ref = TextEditingController(), id = TextEditingController();

  Future<void> login() async {
    setState(() => busy = true);
    try {
      var e = id.text.trim();
      if (byPhone) {
        if (num0(phone.text).isEmpty) return snack(context, 'Enter your phone number');
        final r = await call(context, 'emailForPhone', {'phone': cc + num0(phone.text)});
        if (r == null) return;
        e = r['email'] as String;
      }
      await auth.signInWithEmailAndPassword(email: e, password: pass.text);
    } on FirebaseAuthException catch (e) {
      snack(context, e.message ?? 'Login failed');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> register() async {
    if (!agree) return snack(context, 'Please accept the Policies (18+)');
    if (name.text.trim().isEmpty || phone.text.trim().isEmpty || pass.text.length < 6) return snack(context, 'Fill all fields (password min 6)');
    setState(() => busy = true);
    try {
      final digits = (cc + num0(phone.text)).replaceAll(RegExp(r'\D'), '');
      final mail = email.text.trim().isEmpty ? '$digits@phone.dbearn.app' : email.text.trim();   // phone-only accounts use a hidden login e-mail
      await auth.createUserWithEmailAndPassword(email: mail, password: pass.text);
      final r = await call(context, 'onboard', {'name': name.text.trim(), 'phone': num0(phone.text), 'cc': cc, 'email': email.text.trim(), 'ref': ref.text.trim()});
      if (r == null) await auth.currentUser?.delete();
    } on FirebaseAuthException catch (e) {
      snack(context, e.message ?? 'Sign up failed');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget phoneRow() => Row(children: [
        DropdownButton<int>(
          value: ci,
          menuMaxHeight: 360,
          items: [for (var i = 0; i < kCountries.length; i++) DropdownMenuItem(value: i, child: Text('${kCountries[i][0]} ${kCountries[i][1]} (${kCountries[i][2]})'))],
          selectedItemBuilder: (_) => [for (final k in kCountries) Center(child: Text('${k[0]} ${k[2]}'))],
          onChanged: (v) => setState(() => ci = v!),
        ),
        const SizedBox(width: 8),
        Expanded(child: TextField(controller: phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(hintText: '📞 Phone number'))),
      ]);

  @override
  Widget build(BuildContext c) => Scaffold(
        body: SafeArea(
          child: ListView(padding: const EdgeInsets.all(16), children: [
            soonBar(st), const SizedBox(height: 20),
            Center(child: Container(width: 84, height: 84, alignment: Alignment.center, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0xFFC58F0A), width: 6), gradient: const RadialGradient(colors: [Color(0xFFFFF3B0), gold, Color(0xFF9A7208)])), child: const Text('DB', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w900, color: Color(0xFF6B4E00))))),
            const SizedBox(height: 8),
            Center(child: Text('${st['name'] ?? 'DB EARN'}', style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: gold))),
            Center(child: Text(cash ? '⛏️ Mine daily · 🎡 Play games · 💸 Cash out' : '⛏️ Mine daily · 🎡 Play games · 🛍️ Spend in the shop', style: const TextStyle(color: Colors.white54))),
            const SizedBox(height: 14),
            Row(children: [
              Expanded(child: Btn('🔑 Login', () => setState(() => signup = false), bc: signup ? BC.grey : BC.gold)),
              const SizedBox(width: 10),
              Expanded(child: Btn('✨ Sign Up', () => setState(() => signup = true), bc: signup ? BC.gold : BC.grey)),
            ]),
            Glass(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                h(signup ? 'Create your account' : 'Welcome back'),
                if (signup) ...[
                  TextField(controller: name, decoration: const InputDecoration(hintText: '👤 Full Name')), const SizedBox(height: 8),
                  phoneRow(), const SizedBox(height: 8),
                  TextField(controller: email, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(hintText: '✉️ Email (optional)')), const SizedBox(height: 8),
                  TextField(controller: ref, decoration: const InputDecoration(hintText: '🎁 Referral Code (Optional)')), const SizedBox(height: 8),
                ] else ...[
                  Row(children: [
                    Expanded(child: Btn('📞 Phone', () => setState(() => byPhone = true), bc: byPhone ? BC.blue : BC.grey)),
                    const SizedBox(width: 10),
                    Expanded(child: Btn('✉️ Email', () => setState(() => byPhone = false), bc: byPhone ? BC.grey : BC.blue)),
                  ]),
                  const SizedBox(height: 14),
                  if (byPhone) phoneRow() else TextField(controller: id, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(hintText: '✉️ Email')),
                  const SizedBox(height: 8),
                ],
                TextField(controller: pass, obscureText: true, decoration: const InputDecoration(hintText: '🔒 Password')),
                if (signup) CheckboxListTile(value: agree, onChanged: (v) => setState(() => agree = v!), contentPadding: EdgeInsets.zero, controlAffinity: ListTileControlAffinity.leading, title: GestureDetector(onTap: () => showDialog(context: c, builder: (_) => AlertDialog(content: SingleChildScrollView(child: Text(policyFor(cash))))), child: const Text('I am 18+ and accept the Policies', style: TextStyle(fontSize: 13)))),
                const SizedBox(height: 12),
                Btn(busy ? '…' : (signup ? '✨ Sign Up' : '🔑 Login'), busy ? null : (signup ? register : login), bc: signup ? BC.green : BC.gold),
                if (!signup) Center(child: TextButton(onPressed: () => showModalBottomSheet(context: c, isScrollControlled: true, builder: (_) => const ForgotSheet()), child: const Text('Forgot password?'))),
              ]),
            ),
          ]),
        ),
      );
}

/// Forgot password: e-mail account -> reset e-mail. Phone account -> SMS OTP (Firebase Phone Auth on a temporary app instance) -> new password.
class ForgotSheet extends StatefulWidget {
  const ForgotSheet({super.key});
  @override
  State<ForgotSheet> createState() => _ForgotState();
}
class _ForgotState extends State<ForgotSheet> {
  final id = TextEditingController();
  bool busy = false, byPhone = true;
  int ci = 0;

  @override
  void dispose() { id.dispose(); super.dispose(); }

  /// Every request goes to the admin panel (Reset tab). No OTP, no email link.
  Future<void> send() async {
    var v = id.text.trim();
    if (byPhone) v = v.replaceAll(RegExp(r'\D'), '').replaceFirst(RegExp(r'^0+'), '');
    if (v.isEmpty) return snack(context, byPhone ? 'Enter your phone number' : 'Enter your email');
    setState(() => busy = true);
    final r = await call(context, 'requestReset', byPhone ? {'phone': kCountries[ci][2] + v} : {'email': v});
    if (!mounted) return;
    if (r == null) return setState(() => busy = false);
    snack(context, 'Request sent to admin. If the account exists, admin will send you a new password.');
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext c) => Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(c).viewInsets.bottom + 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          h('🔐 Forgot password'),
          Row(children: [
            Expanded(child: Btn('📞 Phone', () => setState(() { byPhone = true; id.clear(); }), bc: byPhone ? BC.blue : BC.grey)),
            const SizedBox(width: 10),
            Expanded(child: Btn('✉️ Email', () => setState(() { byPhone = false; id.clear(); }), bc: byPhone ? BC.grey : BC.blue)),
          ]),
          const SizedBox(height: 14),
          Row(children: [
            if (byPhone) ...[
              DropdownButton<int>(
                value: ci, menuMaxHeight: 360,
                items: [for (var i = 0; i < kCountries.length; i++) DropdownMenuItem(value: i, child: Text('${kCountries[i][0]} ${kCountries[i][1]} (${kCountries[i][2]})'))],
                selectedItemBuilder: (_) => [for (final k in kCountries) Center(child: Text('${k[0]} ${k[2]}'))],
                onChanged: (v) => setState(() => ci = v!),
              ),
              const SizedBox(width: 8),
            ],
            Expanded(child: TextField(controller: id, keyboardType: byPhone ? TextInputType.phone : TextInputType.emailAddress, decoration: InputDecoration(hintText: byPhone ? '📞 Phone number' : '✉️ Email'))),
          ]),
          const SizedBox(height: 12),
          Btn('📩 Send request', busy ? null : send, bc: BC.green),
        ]),
      );
}

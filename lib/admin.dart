import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'core.dart';
import 'user.dart' show openLink;

/// Admin panel. Opens automatically for accounts that have the "admin" claim (see README: scripts/set-admin.js).
/// Anything saved in Config is read live by every user's app (settings/app).
class AdminPage extends StatelessWidget {
  final Map<String, dynamic> s;
  const AdminPage({super.key, required this.s});
  @override
  Widget build(BuildContext c) {
    final cash = kCashEnabled && s['mode'] == 'cash';   // cash mode: Withdraw tab, no ads | rewards mode: no Withdraw tab
    final tabs = <List<dynamic>>[
      if (cash) ['💸 Withdraw', const WithdrawTab()],
      ['👥 Users', const UsersTab()], ['🌐 IPs', const IpTab()], ['💬 Support', const SupportTab()], ['⚙️ Config', const ConfigTab()], ['🎟️ Promo', const PromoTab()], ['🔑 Reset', const ResetTab()], ['📺 Ads', const AdsTab()], ['🔗 Links', const LinksTab()],
    ];
    return DefaultTabController(
      length: tabs.length,
      child: Scaffold(
        appBar: AppBar(title: const Text('ADMIN PANEL', style: TextStyle(fontWeight: FontWeight.w800, color: gold)), actions: [IconButton(onPressed: auth.signOut, icon: const Icon(Icons.logout))],
            bottom: TabBar(isScrollable: true, tabs: tabs.map((t) => Tab(text: t[0] as String)).toList())),
        body: Column(children: [soonBar(s), Expanded(child: TabBarView(children: tabs.map((t) => t[1] as Widget).toList()))]),
      ),
    );
  }
}

class WithdrawTab extends StatelessWidget {
  const WithdrawTab({super.key});
  @override
  Widget build(BuildContext c) => StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: db.collection('withdrawals').orderBy('at', descending: true).limit(100).snapshots(),
        builder: (c, s) => ListView(children: (s.data?.docs ?? []).map((d) {
          final w = d.data();
          Widget b(String t, BC bc, String st) => Expanded(child: Padding(padding: const EdgeInsets.all(3), child: Btn(t, () => call(c, 'adminDecide', {'id': d.id, 'status': st}), bc: bc)));
          return Glass(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${w['name']} · ${w['amt']} DB', style: const TextStyle(fontWeight: FontWeight.w800)),
            mu('${w['method']}${'${w['bank']}'.isEmpty ? '' : ' – ${w['bank']}'} · ${w['acc']} · ${w['status']}'),
            Row(children: [b('✅ Approve', BC.green, 'Approved'), b('⏸ Hold', BC.orange, 'Hold'), b('❌ Reject', BC.red, 'Rejected')]),
          ]));
        }).toList()),
      );
}

class UsersTab extends StatelessWidget {
  const UsersTab({super.key});
  @override
  Widget build(BuildContext c) => StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: db.collection('users').limit(200).snapshots(),
        builder: (c, s) => ListView(children: (s.data?.docs ?? []).map((d) {
          final u = d.data();
          Future<void> act(String a, [int delta = 0]) => call(c, 'adminUser', {'uid': d.id, 'action': a, 'delta': delta});
          return Glass(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${u['name']} ${u['susp'] == true ? '🚫' : ''}', style: const TextStyle(fontWeight: FontWeight.w800)),
            mu('${u['email']} · ${u['phone']} · ${u['bal']} DB · ${u['refs']} refs · active days ${u['actDays'] ?? 0} · IP ${u['ip']}'),
            Wrap(spacing: 6, children: [
              ActionChip(label: const Text('＋100'), onPressed: () => act('coins', 100)), ActionChip(label: const Text('－100'), onPressed: () => act('coins', -100)),
              ActionChip(label: Text(u['susp'] == true ? 'Unsuspend' : '🚫 Suspend'), onPressed: () => act('suspend')),
              ActionChip(label: const Text('♻️ Reset timers'), onPressed: () => act('reset')),
              ActionChip(label: const Text('👑 VIP on/off'), onPressed: () => act('vip')),
              ActionChip(label: const Text('🗑 Delete'), onPressed: () => showDialog(context: c, builder: (_) => AlertDialog(title: const Text('Delete this user?'), actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')), TextButton(onPressed: () { Navigator.pop(c); act('delete'); }, child: const Text('Delete'))]))),
            ]),
          ]));
        }).toList()),
      );
}

class SupportTab extends StatelessWidget {
  const SupportTab({super.key});
  @override
  Widget build(BuildContext c) => StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: db.collection('support').orderBy('at', descending: true).limit(100).snapshots(),
        builder: (c, s) => ListView(children: (s.data?.docs ?? []).map((d) {
          final r = TextEditingController();
          return Glass(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${d['name']}', style: const TextStyle(fontWeight: FontWeight.w800)), Text('${d['q']}'),
            if (d.data()['reply'] != null) mu('✅ Replied: ${d['reply']}'),
            TextField(controller: r, decoration: const InputDecoration(hintText: 'Write a reply')),
            Row(children: [
              Expanded(child: Padding(padding: const EdgeInsets.all(3), child: Btn('💬 Reply', () => d.reference.update({'reply': r.text}), bc: BC.green))),
              Expanded(child: Padding(padding: const EdgeInsets.all(3), child: Btn('🗑 Delete', () => d.reference.delete(), bc: BC.red))),
            ]),
          ]));
        }).toList()),
      );
}

/// Edits settings/app. Numbers / text / switches get normal fields; lists (tiers, milestones, payout methods, banks, FAQ, streak, pool...) are edited as JSON.
class ConfigTab extends StatefulWidget {
  const ConfigTab({super.key});
  @override
  State<ConfigTab> createState() => _ConfigState();
}
class _ConfigState extends State<ConfigTab> {
  Map<String, dynamic>? cfg; final ctl = <String, TextEditingController>{}; final bools = <String, bool>{};
  @override
  void initState() { super.initState(); load(); }
  Future<void> load() async {
    final d = (await db.doc('settings/app').get()).data() ?? {};
    d.forEach((k, v) { if (v is bool) { bools[k] = v; } else { ctl[k] = TextEditingController(text: v is String || v is num ? '$v' : const JsonEncoder.withIndent('  ').convert(v)); } });
    if (mounted) setState(() => cfg = d);
  }
  Future<void> save() async {
    final out = <String, dynamic>{...bools};
    try {
      final md = ctl['mode']?.text.trim();
      if (md != 'rewards' && md != 'cash') throw 'mode must be rewards or cash';
      if (md == 'cash' && !kCashEnabled) throw 'Cash-out is switched off in this build (kCashEnabled = false)';
      if (md == 'rewards' && RegExp(r'usd|cash|money|dollar', caseSensitive: false).hasMatch(ctl['name']?.text ?? '')) { if (mounted) snack(context, '⚠️ The app name promises money. Without cash-out Google Play can reject it as misleading. Rename it, e.g. DB EARN.'); }
      cfg!.forEach((k, v) {
        if (v is bool) return;
        final t = ctl[k]!.text;
        out[k] = v is num ? num.parse(t) : v is String ? t : jsonDecode(t);
      });
      await db.doc('settings/app').set(out);
      if (mounted) snack(context, '✅ Saved — live for all users');
    } catch (e) { if (mounted) snack(context, 'Check the format: $e'); }
  }
  @override
  Widget build(BuildContext c) {
    if (cfg == null) return const Center(child: CircularProgressIndicator());
    return ListView(padding: const EdgeInsets.all(12), children: [
      mu('mode: "rewards" = AdMob ads ON, no cash-out (policy-safe)  |  "cash" = cash-out ON, ALL ads OFF. Both together are never allowed by Google AdMob policy.'),
      mu('Numbers, text and switches are normal fields. Lists (tiers, mile, pk, ot, banks, faq, streak, pool, tiles) are JSON: add or remove items by editing the list.'),
      ...cfg!.keys.map((k) => cfg![k] is bool
          ? SwitchListTile(title: Text(k), value: bools[k]!, onChanged: (v) => setState(() => bools[k] = v))
          : Padding(padding: const EdgeInsets.only(top: 10), child: TextField(controller: ctl[k], maxLines: (cfg![k] is String || cfg![k] is num) ? 1 : 6, keyboardType: cfg![k] is num ? TextInputType.number : TextInputType.multiline, decoration: InputDecoration(labelText: k)))),
      const SizedBox(height: 14), Btn('💾 Save settings', save, bc: BC.green),
    ]);
  }
}

class PromoTab extends StatefulWidget {
  const PromoTab({super.key});
  @override
  State<PromoTab> createState() => _PromoState();
}
class _PromoState extends State<PromoTab> {
  final f = {for (final k in ['code', 'coins', 'vipCode', 'vipCoins']) k: TextEditingController()};
  @override
  void initState() { super.initState(); send({}, load: true); }
  Future<void> send(Map<String, dynamic> d, {bool load = false}) async {
    final Map<String, dynamic>? r = load ? (await db.doc('admin/promo').get()).data() : await call(context, 'adminPromo', d);
    if (r == null || !mounted) return;
    f.forEach((k, v) => v.text = '${r[k] ?? ''}');
    if (!load) snack(context, 'Saved');
  }
  Widget field(String k, String label) => Padding(padding: const EdgeInsets.only(bottom: 8), child: TextField(controller: f[k], decoration: InputDecoration(labelText: label)));
  @override
  Widget build(BuildContext c) => ListView(padding: const EdgeInsets.all(12), children: [
        h('🎟️ Regular users'), field('code', 'Promo code'), field('coins', 'Coins'),
        Btn('🎲 Auto code', () => send({'generate': 'normal'}), bc: BC.purple),
        const SizedBox(height: 16),
        h('👑 VIP members'), field('vipCode', 'VIP code'), field('vipCoins', 'VIP coins'),
        Btn('🎲 Auto VIP code', () => send({'generate': 'vip'}), bc: BC.purple),
        const SizedBox(height: 16),
        Btn('💾 Save', () => send({for (final e in f.entries) e.key: e.value.text.trim()}), bc: BC.green),
      ]);
}

class IpTab extends StatelessWidget {
  const IpTab({super.key});
  @override
  Widget build(BuildContext c) => ListView(children: [
        Glass(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          h('🚫 Restricted IPs'),
          StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: db.collection('ipbans').snapshots(),
            builder: (c, s) {
              final d = s.data?.docs ?? [];
              if (d.isEmpty) return mu('No restricted IPs');
              return Column(children: d.map((b) => ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: iconBadge('🚫', const Color(0xFFE11D48)), title: Text('${b['ip']}'), trailing: Btn('Unblock', () => call(c, 'adminIp', {'ip': b['ip'], 'action': 'unban'}), wide: false, bc: BC.green))).toList());
            },
          ),
        ])),
        Glass(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          h('⚠️ Warnings'),
          StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: db.collection('ipstrikes').snapshots(),
            builder: (c, s) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [for (final w in s.data?.docs ?? []) Text('${w['ip']}: ${w['n']} warnings'), mu('Rule (editable in Config: ipMax, ipStrikes): max accounts per IP; every extra sign-up attempt = 1 warning; at the limit the IP is restricted and all its accounts are suspended.')]),
          ),
        ])),
      ]);
}

class ResetTab extends StatefulWidget {
  const ResetTab({super.key});
  @override
  State<ResetTab> createState() => _ResetState();
}
class _ResetState extends State<ResetTab> {
  List list = [];
  final done = <String, Map>{};
  @override
  void initState() { super.initState(); load(); }
  Future<void> load() async {
    final r = await call(context, 'adminResets');
    if (r != null && mounted) setState(() => list = r['list'] as List);
  }
  Future<void> make(String uid) async {
    final r = await call(context, 'adminSetPassword', {'uid': uid});
    if (r != null && mounted) setState(() => done[uid] = r);
  }
  @override
  Widget build(BuildContext c) => ListView(padding: const EdgeInsets.all(12), children: [
        Btn('🔄 Refresh', load, bc: BC.blue),
        if (list.isEmpty) mu('No password requests'),
        for (final x in list)
          Glass(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${x['name']} · ${x['phone']}'), const SizedBox(height: 8),
            if (done['${x['uid']}'] == null)
              Btn('♻️ New password', () => make('${x['uid']}'))
            else ...[
              SelectableText('New password: ${done['${x['uid']}']!['password']}'), const SizedBox(height: 8),
              Btn('💬 Send on WhatsApp', () => openLink(c, 'https://wa.me/${'${x['phone']}'.replaceAll(RegExp(r'[^0-9]'), '')}?text=${Uri.encodeComponent('DB EARN new password: ${done['${x['uid']}']!['password']}')}'), bc: BC.green),
            ],
          ])),
      ]);
}

class AdsTab extends StatefulWidget {
  const AdsTab({super.key});
  @override
  State<AdsTab> createState() => _AdsState();
}
class _AdsState extends State<AdsTab> {
  static const slots = {'home': 'Banner · Home', 'earn': 'Banner · Earn', 'rank': 'Banner · Rank', 'shop': 'Banner · Shop', 'inter': 'Interstitial (after a game)'};
  final ids = {for (final k in [...slots.keys, 'reward']) k: TextEditingController()};
  final on = <String, bool>{};
  bool loaded = false;
  @override
  void initState() {
    super.initState();
    db.doc('settings/app').get().then((d) {
      final a = (d.data()?['ads'] as Map?) ?? {};
      for (final k in slots.keys) {
        final s = a[k] is Map ? a[k] as Map : {};
        ids[k]!.text = '${s['id'] ?? ''}';
        on[k] = s['on'] == true;
      }
      ids['reward']!.text = '${a['reward'] ?? ''}';
      on['reward'] = a['rewardOn'] != false;
      if (mounted) setState(() => loaded = true);
    });
  }
  Widget slot(String k, String label) => Column(children: [
        SwitchListTile(title: Text(label), value: on[k] ?? false, onChanged: (v) => setState(() => on[k] = v)),
        TextField(controller: ids[k], decoration: const InputDecoration(hintText: 'Ad unit ID (empty = test)')),
      ]);
  Future<void> save() async {
    final r = await call(context, 'adminConfig', {'ads': {
      for (final k in slots.keys) k: {'on': on[k] ?? false, 'id': ids[k]!.text.trim()},
      'reward': ids['reward']!.text.trim(), 'rewardOn': on['reward'] ?? true,
    }});
    if (r != null && mounted) snack(context, 'Saved');
  }
  @override
  Widget build(BuildContext c) => !loaded
      ? const Center(child: CircularProgressIndicator())
      : ListView(padding: const EdgeInsets.all(12), children: [
          mu('AdMob App ID is set in the GitHub secret ADMOB_APP_ID (needs a new APK build).'),
          slot('reward', 'Rewarded'), for (final e in slots.entries) slot(e.key, e.value),
          const SizedBox(height: 12), Btn('💾 Save ads', save, bc: BC.green),
        ]);
}

class LinksTab extends StatefulWidget {
  const LinksTab({super.key});
  @override
  State<LinksTab> createState() => _LinksState();
}
class _LinksState extends State<LinksTab> {
  static const names = {'apk': 'Android APK download link', 'wa': 'WhatsApp support link', 'channel': 'WhatsApp channel link', 'supNo': 'Support number'};
  final f = {for (final k in names.keys) k: TextEditingController()};
  @override
  void initState() {
    super.initState();
    db.doc('settings/app').get().then((d) => f.forEach((k, v) => v.text = '${d.data()?[k] ?? ''}'));
  }
  @override
  Widget build(BuildContext c) => ListView(padding: const EdgeInsets.all(12), children: [
        for (final e in names.entries) Padding(padding: const EdgeInsets.only(bottom: 8), child: TextField(controller: f[e.key], decoration: InputDecoration(labelText: e.value))),
        Btn('💾 Save links', () async {
          final r = await call(context, 'adminConfig', {for (final e in f.entries) e.key: e.value.text.trim()});
          if (r != null && mounted) snack(context, 'Saved');
        }, bc: BC.green),
      ]);
}

import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'core.dart';
import 'update.dart';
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

class UsersTab extends StatefulWidget {
  const UsersTab({super.key});
  @override
  State<UsersTab> createState() => _UsersState();
}
class _UsersState extends State<UsersTab> {
  final box = TextEditingController();
  List<QueryDocumentSnapshot<Map<String, dynamic>>>? found; // null = not searching
  bool busy = false;
  late final latest = db.collection('users').limit(200).snapshots();

  Future<void> search() async {
    final q = box.text.trim();
    if (q.isEmpty) return setState(() => found = null);
    setState(() => busy = true);
    final low = q.toLowerCase(), digits = q.replaceAll(RegExp(r'\D'), '').replaceFirst(RegExp(r'^0+'), '');
    final users = db.collection('users');
    final res = await Future.wait([
      users.where('email', isEqualTo: low).limit(20).get(),
      users.where('phone', whereIn: [q, '+$digits', '+92$digits']).limit(20).get(),
      users.where('name', isGreaterThanOrEqualTo: q).where('name', isLessThan: '$q\uf8ff').limit(20).get(),
      users.limit(500).get(), // partial / any-case match
    ]);
    final all = <String, QueryDocumentSnapshot<Map<String, dynamic>>>{};
    for (var i = 0; i < res.length; i++) {
      for (final d in res[i].docs) {
        final u = d.data();
        final hit = i < 3 || '${u['name']} ${u['email']}'.toLowerCase().contains(low) || (digits.length >= 4 && '${u['phone']}'.contains(digits));
        if (hit) all[d.id] = d;
      }
    }
    if (mounted) setState(() { found = all.values.toList(); busy = false; });
  }

  Widget card(BuildContext c, QueryDocumentSnapshot<Map<String, dynamic>> d) {
    final u = d.data();
    final vip = '${u['title'] ?? ''}'.contains('VIP');
    Future<void> act(String a, [int delta = 0]) async {
      final r = await call(c, 'adminUser', {'uid': d.id, 'action': a, 'delta': delta});
      if (r == null || !c.mounted) return;
      snack(c, a == 'vip' ? (vip ? '${u['name']}: VIP OFF' : '${u['name']}: VIP ON 👑') : 'Done ✅');
      if (found != null) await search();
    }
    return Glass(key: ValueKey(d.id), border: vip ? gold : null, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('${u['name']} ${vip ? '👑' : ''} ${u['susp'] == true ? '🚫' : ''}', style: const TextStyle(fontWeight: FontWeight.w800)),
      mu('${u['email']} · ${u['phone']} · ${u['bal']} DB · ${u['refs']} refs · active days ${u['actDays'] ?? 0} · IP ${u['ip']}'),
      Wrap(spacing: 6, runSpacing: 6, children: [
        ActionChip(label: Text(vip ? '👑 VIP: ON' : 'VIP: OFF'), backgroundColor: vip ? const Color(0xFF15803D) : null, onPressed: () => act('vip')),
        ActionChip(label: const Text('＋100'), onPressed: () => act('coins', 100)),
        ActionChip(label: const Text('－100'), onPressed: () => act('coins', -100)),
        ActionChip(label: Text(u['susp'] == true ? 'Unsuspend' : '🚫 Suspend'), onPressed: () => act('suspend')),
        ActionChip(label: const Text('♻️ Reset timers'), onPressed: () => act('reset')),
        ActionChip(label: const Text('🗑 Delete'), onPressed: () => showDialog(context: c, builder: (dc) => AlertDialog(title: const Text('Delete this user?'), actions: [
          TextButton(onPressed: () => Navigator.pop(dc), child: const Text('Cancel')),
          TextButton(onPressed: () { Navigator.pop(dc); act('delete'); }, child: const Text('Delete')),
        ]))),
      ]),
    ]));
  }

  @override
  Widget build(BuildContext c) => Column(children: [
        Padding(padding: const EdgeInsets.all(12), child: TextField(
          controller: box, onSubmitted: (_) => search(),
          decoration: InputDecoration(hintText: '🔍 Name, email or phone', suffixIcon: Row(mainAxisSize: MainAxisSize.min, children: [
            IconButton(icon: const Icon(Icons.search), onPressed: search),
            IconButton(icon: const Icon(Icons.close), onPressed: () { box.clear(); setState(() => found = null); }),
          ])),
        )),
        if (busy) const LinearProgressIndicator(),
        Expanded(child: found != null
            ? ListView(children: [if (found!.isEmpty) Center(child: mu('No user found')), for (final d in found!) card(c, d)])
            : StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(stream: latest, builder: (c, s) => ListView(children: [for (final d in s.data?.docs ?? []) card(c, d)]))),
      ]);
}

class SupportTab extends StatelessWidget {
  const SupportTab({super.key});
  @override
  Widget build(BuildContext c) => StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: db.collection('support').orderBy('at', descending: true).limit(100).snapshots(),
        builder: (c, s) => ListView(children: (s.data?.docs ?? []).map((d) {
          final r = TextEditingController();
          return Glass(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${d['name']}', style: const TextStyle(fontWeight: FontWeight.w800)), Text('${d['q']}'), mu('🕒 ${fmtTime(d.data()['at'])}'),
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
/// Simple form: the admin only types words and numbers, never code.
class _ConfigState extends State<ConfigTab> {
  Map<String, dynamic>? d;
  @override
  void initState() {
    super.initState();
    db.doc('settings/app').get().then((x) { if (mounted) setState(() => d = x.data() ?? {}); });
  }

  Map<String, dynamic> map(String k) => (d![k] ??= <String, dynamic>{}) as Map<String, dynamic>;
  List list(String k) => (d![k] ??= []) as List;

  Widget field(String label, Object? value, ValueChanged<String> set, {bool number = false, int lines = 1}) => Padding(
        padding: const EdgeInsets.only(top: 10),
        child: TextFormField(
          initialValue: '${value ?? ''}', maxLines: lines,
          keyboardType: number ? const TextInputType.numberWithOptions(decimal: true) : null,
          decoration: InputDecoration(labelText: label),
          onChanged: set,
        ),
      );
  Widget numIn(String label, dynamic box, Object key) => field(label, box[key], (v) { final n = num.tryParse(v); if (n != null) box[key] = n; }, number: true);
  Widget textIn(String label, dynamic box, Object key, {int lines = 1}) => field(label, box[key], (v) => box[key] = v, lines: lines);
  Widget onOff(String label, bool value, ValueChanged<bool> set) => SwitchListTile(title: Text(label), value: value, onChanged: (v) => setState(() => set(v)));
  bool isOn(Object? v) => v == true || v == 1;
  Widget part(String title, List<Widget> children) => Glass(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [h(title), ...children]));

  Future<void> push(String key, String who) async {
    if (kBuild == 0) return snack(context, 'This build has no version number');
    final play = key == 'minBuildPlay';
    final ok = await showDialog<bool>(context: context, builder: (dc) => AlertDialog(
      title: Text('Force $who to update?'),
      content: Text(play
          ? 'Press only after version $kBuild is LIVE on Play Store, or Play users will be locked out.'
          : 'Every APK older than version $kBuild will be blocked until it is updated.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dc, false), child: const Text('Cancel')),
        TextButton(onPressed: () => Navigator.pop(dc, true), child: const Text('Yes, update')),
      ],
    ));
    if (ok != true) return;
    await db.doc('settings/app').set({key: kBuild}, SetOptions(merge: true));
    if (!mounted) return;
    setState(() => d![key] = kBuild);
    snack(context, '✅ $who will now be asked to update');
  }

  Future<void> save() async {
    final out = Map<String, dynamic>.from(d!)..remove('mode');
    try {
      await db.doc('settings/app').set(out, SetOptions(merge: true));
      if (mounted) snack(context, '✅ Saved');
    } catch (e) {
      if (mounted) snack(context, 'Could not save: $e');
    }
  }

  @override
  Widget build(BuildContext c) {
    if (d == null) return const Center(child: CircularProgressIndicator());
    const coins = {
      'bonus': 'Sign up bonus', 'mine': 'Mining coins (24h)', 'refBonus': 'Referral bonus', 'refDays': 'Days a friend must be active',
      'allBonus': 'All games bonus', 'spinMin': 'Spin: minimum', 'spinMax': 'Spin: maximum', 'scratchMax': 'Scratch: maximum',
      'chestMin': 'Chest: minimum', 'chestMax': 'Chest: maximum', 'catchPer': 'Coin Catcher: coins per catch',
      'adSess': 'Ads for 1 Extra Play pass', 'ipMax': 'Accounts allowed per IP',
    };
    final streak = list('streak'), pool = list('poolDB'), faq = list('faq');
    return SingleChildScrollView(padding: const EdgeInsets.symmetric(vertical: 8), child: Column(children: [
      part('📱 App', [
        textIn('App name', d, 'name'),
        onOff('🛠️ Maintenance mode', isOn(d!['maint']), (v) => d!['maint'] = v),
        onOff('📲 Install APK button (off = Coming soon)', d!['apkOn'] != false, (v) => d!['apkOn'] = v),
        onOff('📢 Announcement', isOn(map('announce')['on']), (v) => map('announce')['on'] = v ? 1 : 0),
        textIn('Announcement text', map('announce'), 'text', lines: 2),
        onOff('💸 Top bar', isOn(map('soon')['on']), (v) => map('soon')['on'] = v ? 1 : 0),
        textIn('Top bar text', map('soon'), 'text', lines: 2),
      ]),
      part('⬆️ App update', [
        mu('This build: $kBuild. Use only after a code or design change, when the green build has finished. Coins and prices need no update.'),
        const SizedBox(height: 10),
        Btn('📲 Update APK users (now ${d!['minBuild'] ?? 0})', () => push('minBuild', 'APK users'), bc: BC.blue),
        const SizedBox(height: 10),
        Btn('▶️ Update Play Store users (now ${d!['minBuildPlay'] ?? 0})', () => push('minBuildPlay', 'Play Store users'), bc: BC.purple),
      ]),
      part('🪙 Coins and limits', [for (final e in coins.entries) numIn(e.value, d, e.key)]),
      part('📅 Daily check-in', [for (var i = 0; i < streak.length; i++) numIn('Day ${i + 1}', streak, i)]),
      part('🏆 Rank prizes', [for (var i = 0; i < pool.length; i++) numIn('Position ${i + 1}', pool, i)]),
      part('🎮 Games on/off', [for (final t in list('tiles')) onOff('${t['ic']} ${t['n']}', isOn(t['on']), (v) => t['on'] = v ? 1 : 0)]),
      part('🛍️ Shop', [for (final x in list('shop')) ...[textIn('${x['ic']} Item name', x, 'n'), numIn('Price (DB)', x, 'cost'), const SizedBox(height: 8)]]),
      part('🪜 Levels', [for (final x in list('tiers')) ...[textIn('Level name', x, 'n'), numIn('Invites needed', x, 'r'), numIn('Mining multiplier', x, 'm'), const SizedBox(height: 8)]]),
      part('🎯 Milestones', [for (final x in list('mile')) ...[numIn('Invites', x, 'r'), numIn('Reward (DB)', x, 'd'), const SizedBox(height: 8)]]),
      part('❓ Help questions', [
        for (final x in faq)
          Column(key: ObjectKey(x), crossAxisAlignment: CrossAxisAlignment.end, children: [
            textIn('Question', x, 'q'), textIn('Answer', x, 'a', lines: 3),
            TextButton(onPressed: () => setState(() => faq.remove(x)), child: const Text('🗑 Remove')),
          ]),
        Btn('➕ Add question', () => setState(() => faq.add(<String, dynamic>{'q': '', 'a': ''})), bc: BC.blue),
      ]),
      Padding(padding: const EdgeInsets.all(12), child: Btn('💾 Save settings', save, bc: BC.green)),
    ]));
  }
}

class PromoTab extends StatefulWidget {
  const PromoTab({super.key});
  @override
  State<PromoTab> createState() => _PromoState();
}
class _PromoState extends State<PromoTab> {
  final f = {for (final k in ['code', 'coins', 'maxUses', 'vipCode', 'vipCoins', 'vipMaxUses']) k: TextEditingController()};
  int used = 0, vipUsed = 0;
  @override
  void initState() { super.initState(); send({}, load: true); }
  Future<void> send(Map<String, dynamic> d, {bool load = false}) async {
    final Map<String, dynamic>? r = load ? (await db.doc('admin/promo').get()).data() : await call(context, 'adminPromo', d);
    if (r == null || !mounted) return;
    f.forEach((k, v) => v.text = '${r[k] ?? ''}');
    setState(() { used = (r['usedCount'] as num?)?.toInt() ?? 0; vipUsed = (r['vipUsedCount'] as num?)?.toInt() ?? 0; });
    if (!load) snack(context, 'Saved');
  }
  Widget field(String k, String label) => Padding(padding: const EdgeInsets.only(bottom: 8), child: TextField(controller: f[k], decoration: InputDecoration(labelText: label)));
  @override
  Widget build(BuildContext c) => ListView(padding: const EdgeInsets.all(12), children: [
        h('🎟️ Regular users'), field('code', 'Promo code'), field('coins', 'Coins'),
        field('maxUses', 'How many users can use it (0 = no limit)'), mu('Used by $used users'),
        Btn('🎲 Auto code', () => send({'generate': 'normal'}), bc: BC.purple),
        const SizedBox(height: 16),
        h('👑 VIP members'), field('vipCode', 'VIP code'), field('vipCoins', 'VIP coins'),
        field('vipMaxUses', 'How many VIP users can use it (0 = no limit)'), mu('Used by $vipUsed users'),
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
            Text('${x['name']} · ${x['phone']}'), mu('${x['email'] ?? ''}  🕒 ${fmtTime(x['at'])}'), const SizedBox(height: 8),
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

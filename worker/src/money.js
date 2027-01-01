// Part 3: promo (normal + VIP), shop, withdraw (locked), AdMob server-side verification
import { HttpsError } from './auth.js';
import { FV } from './db.js';
import { run, credit, cdLeft } from './game.js';

export const isVip = (u, cf) => String(u.title || '').includes('VIP') ||
  (cf.tiers || []).some((t) => String(t.n).includes('VIP') && (u.refs || 0) >= t.r);

const redeemPromo = (req) => run(req, async (t, ref, u, cf, p) => {
  const promoRef = req.db.doc('admin/promo');
  const pr = (await t.get(promoRef)).data() || {};
  const code = String(req.data.code || '').trim().toUpperCase();
  const is = (c) => !!c && String(c).trim().toUpperCase() === code;
  const vipCode = is(pr.vipCode);
  if (!vipCode && !is(pr.code)) throw new HttpsError('not-found', 'Invalid code');
  if (vipCode && !isVip(u, cf)) throw new HttpsError('permission-denied', 'This code is for VIP members only');
  const used = u.used || [];
  if (used.some((c) => String(c).toUpperCase() === code)) throw new HttpsError('failed-precondition', 'Already used');
  const n = +(vipCode ? pr.vipCoins : pr.coins) || 0;
  // how many users may redeem this code (0 = no limit)
  const max = +(vipCode ? pr.vipMaxUses : pr.maxUses) || 0;
  const countKey = vipCode ? 'vipUsedCount' : 'usedCount';
  if (max > 0 && (+pr[countKey] || 0) >= max) throw new HttpsError('failed-precondition', 'This code has reached its user limit');
  t.update(promoRef, { [countKey]: FV.increment(1) });
  p.used = [...used, code];
  credit(t, ref, p, 'promo', n);
  return { n };
});

const buyItem = (req) => run(req, async (t, ref, u, cf, p) => {
  if (cf.mode === 'cash') throw new HttpsError('failed-precondition', 'Shop is not available');
  const it = (cf.shop || [])[Math.floor(+req.data.i)];
  if (!it) throw new HttpsError('not-found', 'No such item');
  const cost = Math.max(0, Math.floor(+it.cost) || 0);
  if ((u.bal || 0) < cost) throw new HttpsError('failed-precondition', 'Not enough DB');
  p.bal = FV.increment(-cost); p.bought = FV.increment(1);
  if (it.type === 'pass') {
    if (!Object.keys(u.cdt || {}).some((k) => cdLeft(u, k) > 0)) throw new HttpsError('failed-precondition', 'Everything is already ready');
    p.cdt = {}; p.adN = 0; // all games, ads and mining are ready again
  }
  else p.title = String(it.val || it.n).slice(0, 30);
  t.set(ref.collection('activity').doc(), { s: 'shop', n: -cost, t: Date.now() });
});

const requestWithdraw = (req) => run(req, async (t, ref, u, cf, p) => {
  if (cf.mode !== 'cash') throw new HttpsError('failed-precondition', 'Cash-out is not available');
  const d = req.data, amt = Math.floor(+d.amt || 0), min = +cf.minPayout || 0;
  if (!d.name || !d.acc || !d.method) throw new HttpsError('invalid-argument', 'Fill all fields');
  if (amt <= 0 || amt < min) throw new HttpsError('failed-precondition', 'Minimum payout is ' + min + ' DB');
  if (amt > (u.bal || 0)) throw new HttpsError('failed-precondition', 'Insufficient balance');
  p.bal = FV.increment(-amt);
  t.set(req.db.collection('withdrawals').doc(), {
    uid: req.auth.uid, name: String(d.name).slice(0, 80), acc: String(d.acc).slice(0, 60),
    method: String(d.method).slice(0, 40), bank: String(d.bank || '').slice(0, 60), amt, status: 'Pending', at: Date.now(),
  });
});

const bytes = (s) => Uint8Array.from(atob(s.replace(/-/g, '+').replace(/_/g, '/')), (c) => c.charCodeAt(0));
// Google sends a DER signature; WebCrypto wants r||s (32 bytes each)
const derToRaw = (d) => {
  const out = new Uint8Array(64);
  let i = d[1] & 0x80 ? 2 + (d[1] & 0x7f) : 2;
  for (const end of [32, 64]) {
    const len = d[i + 1];
    let v = d.slice(i + 2, i + 2 + len);
    while (v.length > 32) v = v.slice(1);
    out.set(v, end - v.length);
    i += 2 + len;
  }
  return out;
};

let keys = null;
async function verifierKeys() {
  if (!keys || Date.now() - keys.t > 864e5) {
    const r = await fetch('https://www.gstatic.com/admob/reward/verifier-keys.json');
    if (!r.ok) throw new Error('admob keys ' + r.status);
    keys = { t: Date.now(), k: (await r.json()).keys };
  }
  return keys.k;
}

export async function admobSSV(url, db) {
  const qs = url.search.slice(1), i = qs.indexOf('&signature='), q = url.searchParams;
  const k = (await verifierKeys()).find((x) => String(x.keyId) === q.get('key_id'));
  if (i < 0 || !k) return new Response('bad signature', { status: 400 });
  const alg = { name: 'ECDSA', namedCurve: 'P-256' };
  const key = await crypto.subtle.importKey('spki', bytes(k.base64), alg, false, ['verify']);
  const ok = await crypto.subtle.verify({ name: 'ECDSA', hash: 'SHA-256' }, key,
    derToRaw(bytes(q.get('signature') || '')), new TextEncoder().encode(qs.slice(0, i)));
  if (!ok) return new Response('bad signature', { status: 400 });

  const uid = q.get('user_id'), tx = q.get('transaction_id');
  if (!uid || !tx) return new Response('ok'); // AdMob console "verify URL" test
  await db.runTransaction(async (t) => {
    const dup = db.doc('adtx/' + tx), ref = db.doc('users/' + uid);
    const [d, s, c] = await Promise.all([t.get(dup), t.get(ref), t.get(db.doc('settings/app'))]);
    if (d.exists || !s.exists) return;
    const u = s.data(), need = +(c.data() || {}).adSess || 10;
    t.set(dup, { at: Date.now() });
    if (u.susp || cdLeft(u, 'ad') > 0) return;
    const n = (u.adN || 0) + 1;
    if (n >= need) t.update(ref, { adN: 0, 'cdt.ad': Date.now(), pass: FV.increment(1) });
    else t.update(ref, { adN: n });
  });
  return new Response('ok');
}

export default { redeemPromo, buyItem, requestWithdraw };

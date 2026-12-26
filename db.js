// Small Firestore REST client with the same shape as the Admin SDK parts this app uses.
import { account, accessToken, HttpsError } from './auth.js';

class Inc { constructor(n) { this.n = n; } }
export const FV = { increment: (n) => new Inc(n) };

const val = (v) => {
  if (v === null || v === undefined) return { nullValue: null };
  if (typeof v === 'boolean') return { booleanValue: v };
  if (typeof v === 'number') return Number.isInteger(v) ? { integerValue: String(v) } : { doubleValue: v };
  if (typeof v === 'string') return { stringValue: v };
  if (Array.isArray(v)) return { arrayValue: { values: v.map(val) } };
  return { mapValue: { fields: fields(v) } };
};
const fields = (o) => Object.fromEntries(Object.entries(o).filter(([, v]) => v !== undefined).map(([k, v]) => [k, val(v)]));
const plain = (v) => {
  if ('integerValue' in v) return Number(v.integerValue);
  if ('doubleValue' in v) return Number(v.doubleValue);
  if ('mapValue' in v) return obj(v.mapValue.fields);
  if ('arrayValue' in v) return (v.arrayValue.values || []).map(plain);
  if ('nullValue' in v) return null;
  return Object.values(v)[0];
};
const obj = (f = {}) => Object.fromEntries(Object.entries(f).map(([k, v]) => [k, plain(v)]));
const fieldPath = (parts) => parts.map((s) => /^[A-Za-z_]\w*$/.test(s) ? s : '`' + s.replace(/[\\`]/g, '\\$&') + '`').join('.');
const newId = () => [...crypto.getRandomValues(new Uint8Array(20))].map((b) => 'abcdefghijklmnopqrstuvwxyz0123456789'[b % 36]).join('');

export function firestore(env) {
  const root = `projects/${account(env).project_id}/databases/(default)/documents`;
  const url = (p) => 'https://firestore.googleapis.com/v1/' + p.split('/').map(encodeURIComponent).join('/').replace(/%3A/g, ':');

  async function call(path, { method = 'GET', body, query = '' } = {}) {
    const res = await fetch(url(path) + query, {
      method,
      headers: { Authorization: 'Bearer ' + (await accessToken(env)), 'Content-Type': 'application/json' },
      body: body && JSON.stringify(body),
    });
    if (res.status === 404 && method === 'GET') return null;
    if (!res.ok) {
      const e = new Error('firestore ' + res.status + ' ' + (await res.text()));
      e.status = res.status;
      throw e;
    }
    return res.json();
  }

  const snap = (ref, d) => ({ id: ref.id, ref, exists: !!d, data: () => (d ? obj(d.fields) : undefined) });

  // one write; dotted = keys like 'cdt.ad' mean nested fields
  function write(ref, data, { mask, dotted, mustExist }) {
    const out = {}, paths = [], transforms = [];
    const walk = (o, target, prefix) => {
      for (const [k, v] of Object.entries(o)) {
        if (v === undefined) continue;
        const parts = dotted && !prefix.length ? k.split('.') : [k];
        const full = [...prefix, ...parts];
        let at = target;
        for (const s of parts.slice(0, -1)) at = at[s] ||= {};
        const last = parts[parts.length - 1];
        if (v instanceof Inc) {
          transforms.push({ fieldPath: fieldPath(full), increment: val(v.n) });
        } else if (mask === 'leaf' && v && typeof v === 'object' && !Array.isArray(v) && Object.keys(v).length) {
          walk(v, (at[last] ||= {}), full);
        } else {
          at[last] = v; paths.push(fieldPath(full));
        }
      }
    };
    walk(data, out, []);
    const w = { update: { name: ref.name, fields: fields(out) } };
    if (mask) w.updateMask = { fieldPaths: paths };
    if (transforms.length) w.updateTransforms = transforms;
    if (mustExist) w.currentDocument = { exists: true };
    return w;
  }
  const setW = (ref, data, o) => write(ref, data, { mask: o && o.merge ? 'leaf' : null });
  const updW = (ref, data) => write(ref, data, { mask: 'keys', dotted: true, mustExist: true });
  const commit = (writes, transaction) => call(root + ':commit', { method: 'POST', body: { writes, transaction } });

  function doc(path) {
    const parts = path.split('/');
    if (parts.length % 2 || parts.some((s) => !s || s === '.' || s === '..')) throw new HttpsError('invalid-argument', 'Bad id');
    const ref = {
      id: parts[parts.length - 1],
      name: root + '/' + path,
      get: async () => snap(ref, await call(ref.name)),
      set: (data, o) => commit([setW(ref, data, o)]),
      update: (data) => commit([updW(ref, data)]),
      delete: () => commit([{ delete: ref.name }]),
      collection: (c) => collection(path + '/' + c),
    };
    return ref;
  }

  function collection(path, filters = [], max) {
    const cut = path.lastIndexOf('/');
    const parent = cut < 0 ? root : root + '/' + path.slice(0, cut);
    const query = () => ({
      from: [{ collectionId: path.slice(cut + 1) }],
      ...(filters.length && { where: { compositeFilter: { op: 'AND', filters } } }),
      ...(max && { limit: max }),
    });
    return {
      doc: (id = newId()) => doc(path + '/' + id),
      async add(data) { const r = this.doc(); await r.set(data); return r; },
      where: (field, op, value) => {
        if (op !== '==') throw new Error('only == supported');
        return collection(path, [...filters, { fieldFilter: { field: { fieldPath: field }, op: 'EQUAL', value: val(value) } }], max);
      },
      limit: (n) => collection(path, filters, n),
      async get() {
        const rows = await call(parent + ':runQuery', { method: 'POST', body: { structuredQuery: query() } });
        const docs = rows.filter((r) => r.document).map((r) => snap(doc(r.document.name.slice(root.length + 1)), r.document));
        return { docs, empty: !docs.length };
      },
      count: () => ({
        async get() {
          const rows = await call(parent + ':runAggregationQuery', {
            method: 'POST',
            body: { structuredAggregationQuery: { structuredQuery: query(), aggregations: [{ alias: 'c', count: {} }] } },
          });
          const count = Number(rows[0].result.aggregateFields.c.integerValue);
          return { data: () => ({ count }) };
        },
      }),
    };
  }

  function batch() {
    const writes = [];
    return {
      set: (r, d, o) => writes.push(setW(r, d, o)),
      update: (r, d) => writes.push(updW(r, d)),
      delete: (r) => writes.push({ delete: r.name }),
      commit: async () => { for (let i = 0; i < writes.length; i += 500) await commit(writes.slice(i, i + 500)); },
    };
  }

  async function runTransaction(fn) {
    for (let attempt = 0; ; attempt++) {
      const { transaction } = await call(root + ':beginTransaction', { method: 'POST', body: {} });
      const writes = [];
      const t = {
        get: async (ref) => snap(ref, await call(ref.name, { query: '?transaction=' + encodeURIComponent(transaction) })),
        set: (r, d, o) => writes.push(setW(r, d, o)),
        update: (r, d) => writes.push(updW(r, d)),
        delete: (r) => writes.push({ delete: r.name }),
      };
      try {
        const out = await fn(t);
        await commit(writes, transaction);
        return out;
      } catch (e) {
        await call(root + ':rollback', { method: 'POST', body: { transaction } }).catch(() => {});
        if (e.status !== 409 || attempt >= 4) throw e;
        await new Promise((r) => setTimeout(r, 100 * 2 ** attempt));
      }
    }
  }

  return { doc, collection, batch, runTransaction };
}

export class HttpsError extends Error {
  constructor(code, message) { super(message); this.code = code; }
}
const enc = new TextEncoder();
const b64u = (b) => btoa(String.fromCharCode(...new Uint8Array(b))).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
const unb64 = (s) => Uint8Array.from(atob(s.replace(/-/g, '+').replace(/_/g, '/')), (c) => c.charCodeAt(0));
const json = (s) => JSON.parse(new TextDecoder().decode(unb64(s)));
const RS = { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' };

export const account = (env) => JSON.parse(env.FIREBASE_SERVICE_ACCOUNT);

let access = { token: '', exp: 0 };
export async function accessToken(env) {
  const now = Math.floor(Date.now() / 1000);
  if (access.exp > now + 60) return access.token;
  const sa = account(env);
  const part = (o) => b64u(enc.encode(JSON.stringify(o)));
  const body = part({ alg: 'RS256', typ: 'JWT' }) + '.' + part({
    iss: sa.client_email, scope: 'https://www.googleapis.com/auth/cloud-platform',
    aud: 'https://oauth2.googleapis.com/token', iat: now, exp: now + 3600,
  });
  const der = unb64(sa.private_key.replace(/-----[^-]+-----|\s/g, ''));
  const key = await crypto.subtle.importKey('pkcs8', der, RS, false, ['sign']);
  const sig = await crypto.subtle.sign(RS, key, enc.encode(body));
  const res = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    body: new URLSearchParams({ grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion: body + '.' + b64u(sig) }),
  });
  if (!res.ok) throw new Error('token ' + res.status + ' ' + (await res.text()));
  const j = await res.json();
  access = { token: j.access_token, exp: now + j.expires_in };
  return access.token;
}

let certs = { keys: [], exp: 0 };
async function publicKeys() {
  if (certs.exp > Date.now()) return certs.keys;
  const res = await fetch('https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com');
  if (!res.ok) throw new Error('jwk ' + res.status);
  certs = { keys: (await res.json()).keys, exp: Date.now() + 36e5 };
  return certs.keys;
}

// Firebase ID token -> { uid, token } ; no header -> null
export async function verifyUser(request, env) {
  const h = request.headers.get('Authorization') || '';
  if (!h.startsWith('Bearer ')) return null;
  const bad = () => new HttpsError('unauthenticated', 'Login required');
  let head, p, sig, parts;
  try {
    parts = h.slice(7).split('.');
    head = json(parts[0]); p = json(parts[1]); sig = unb64(parts[2]);
  } catch { throw bad(); }
  const pid = account(env).project_id, now = Date.now() / 1000;
  if (head.alg !== 'RS256' || p.aud !== pid || p.iss !== 'https://securetoken.google.com/' + pid ||
      !p.sub || !(p.exp > now) || !(p.iat <= now + 300)) throw bad();
  const jwk = (await publicKeys()).find((k) => k.kid === head.kid);
  if (!jwk) throw bad();
  const key = await crypto.subtle.importKey('jwk', jwk, RS, false, ['verify']);
  if (!(await crypto.subtle.verify(RS, key, sig, enc.encode(parts[0] + '.' + parts[1])))) throw bad();
  return { uid: p.sub, token: p };
}

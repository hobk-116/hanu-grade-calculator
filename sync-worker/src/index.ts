interface Env {
  VAULT_DB: D1Database;
  TOTP_ENCRYPTION_SECRET: string;
  SERVER_PEPPER: string;
}

type User = {
  id: string; email_normalized: string; kdf_salt: string; kdf_iterations: number;
  auth_hash: string; auth_salt: string; wrapped_dek: string;
  totp_secret_enc: string | null; totp_enabled: number; totp_last_step: number | null;
};
type Vault = { ciphertext: ArrayBuffer; etag: string; revision: number };
const enc = new TextEncoder();
const now = () => Math.floor(Date.now() / 1000);
const random = (n: number) => crypto.getRandomValues(new Uint8Array(n));
const b64 = (b: Uint8Array) => btoa(String.fromCharCode(...b));
const unb64 = (s: string) => Uint8Array.from(atob(s), c => c.charCodeAt(0));
const hash = async (s: string) => b64(new Uint8Array(await crypto.subtle.digest("SHA-256", enc.encode(s))));
const token = () => b64(random(32));
const json = (data: unknown, status = 200, headers?: HeadersInit) =>
  new Response(JSON.stringify(data), { status, headers: { "Content-Type": "application/json", ...headers } });
const err = (error: string, status: number) => json({ error }, status);
const id = () => crypto.randomUUID();
const sql = (env: Env, query: string, ...args: unknown[]) => env.VAULT_DB.prepare(query).bind(...args);
const normalize = (s: unknown) => typeof s === "string" ? s.trim().toLowerCase() : "";
const validEmail = (s: string) => s.length <= 254 && /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(s);
const bytes32 = (s: unknown) => {
  if (typeof s !== "string" || !/^[A-Za-z0-9+/]{43}=$/.test(s)) return false;
  try { return unb64(s).length === 32; } catch { return false; }
};
const equal = (a: string, b: string) => {
  let diff = a.length ^ b.length;
  for (let i = 0; i < Math.max(a.length, b.length); i++) diff |= (a.charCodeAt(i) || 0) ^ (b.charCodeAt(i) || 0);
  return diff === 0;
};
async function hmac(key: Uint8Array<ArrayBuffer>, message: Uint8Array<ArrayBuffer>, algorithm = "SHA-256") {
  const k = await crypto.subtle.importKey("raw", key, { name: "HMAC", hash: algorithm }, false, ["sign"]);
  return new Uint8Array(await crypto.subtle.sign("HMAC", k, message));
}
async function password(verifier: string, salt: string) {
  const key = await crypto.subtle.importKey("raw", unb64(verifier), "PBKDF2", false, ["deriveBits"]);
  return b64(new Uint8Array(await crypto.subtle.deriveBits({ name: "PBKDF2", hash: "SHA-256", salt: unb64(salt), iterations: 100000 }, key, 256)));
}
async function session(env: Env, userId: string) {
  const t = token(), time = now();
  await sql(env, "INSERT INTO sessions VALUES (?, ?, ?, ?, ?, ?)", id(), userId, await hash(t), time + 90 * 86400, time, time).run();
  return t;
}
async function authenticated(env: Env, request: Request) {
  const match = /^Bearer (.+)$/.exec(request.headers.get("Authorization") ?? "");
  if (!match) return null;
  const t = await hash(match[1]);
  const time = now();
  const row = await sql(env, "SELECT users.*, sessions.last_seen_at AS session_last_seen_at FROM users JOIN sessions ON sessions.user_id = users.id WHERE sessions.token_hash = ? AND sessions.expires_at > ?", t, time).first<User & { session_last_seen_at: number }>();
  if (row && time - row.session_last_seen_at >= 3600) {
    await sql(env, "UPDATE sessions SET last_seen_at = ? WHERE token_hash = ?", time, t).run();
  }
  return row ? { user: row, tokenHash: t } : null;
}
async function locked(env: Env, keys: string[]) {
  for (const key of keys) {
    const row = await sql(env, "SELECT locked_until FROM rate_limits WHERE bucket_key = ?", key).first<{ locked_until: number }>();
    if (row && row.locked_until > now()) return true;
  }
  return false;
}
async function fail(env: Env, keys: string[]) {
  const time = now();
  for (const key of keys) await sql(env, `INSERT INTO rate_limits VALUES (?, 1, 0, ?)
    ON CONFLICT(bucket_key) DO UPDATE SET
    attempts = CASE WHEN locked_until > 0 AND locked_until <= ? THEN 1 ELSE attempts + 1 END,
    locked_until = CASE WHEN locked_until > 0 AND locked_until <= ? THEN 0
      WHEN attempts + 1 >= 5 THEN ? ELSE 0 END, updated_at = ?`,
    key, time, time, time, time + 900, time).run();
}
async function reset(env: Env, keys: string[]) {
  for (const key of keys) await sql(env, "DELETE FROM rate_limits WHERE bucket_key = ?", key).run();
}
const alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567";
function base32(bytes: Uint8Array) {
  let bits = 0, value = 0, out = "";
  for (const byte of bytes) {
    value = (value << 8) | byte; bits += 8;
    while (bits >= 5) { bits -= 5; out += alphabet[(value >>> bits) & 31]; }
  }
  if (bits) out += alphabet[(value << (5 - bits)) & 31];
  return out;
}
function from32(text: string) {
  let bits = 0, value = 0; const out: number[] = [];
  for (const c of text) { value = (value << 5) | alphabet.indexOf(c); bits += 5; if (bits >= 8) { bits -= 8; out.push((value >>> bits) & 255); } }
  return new Uint8Array(out);
}
async function encryptionKey(secret: string) {
  const raw = /^[0-9a-fA-F]{64}$/.test(secret) ? new Uint8Array(secret.match(/../g)!.map(x => parseInt(x, 16))) : unb64(secret);
  if (raw.length !== 32) throw new Error("Invalid encryption secret");
  const key = await crypto.subtle.importKey("raw", raw, "HKDF", false, ["deriveKey"]);
  return crypto.subtle.deriveKey({ name: "HKDF", hash: "SHA-256", salt: new Uint8Array(32), info: enc.encode("hanu-grade-sync:totp") }, key, { name: "AES-GCM", length: 256 }, false, ["encrypt", "decrypt"]);
}
async function encrypt(env: Env, userId: string, secret: string) {
  const iv = random(12), key = await encryptionKey(env.TOTP_ENCRYPTION_SECRET);
  const data = await crypto.subtle.encrypt({ name: "AES-GCM", iv, additionalData: enc.encode("totp:" + userId) }, key, enc.encode(secret));
  return b64(iv) + "." + b64(new Uint8Array(data));
}
async function decrypt(env: Env, user: User) {
  const [iv, data] = user.totp_secret_enc!.split(".");
  const key = await encryptionKey(env.TOTP_ENCRYPTION_SECRET);
  return new TextDecoder().decode(await crypto.subtle.decrypt({ name: "AES-GCM", iv: unb64(iv), additionalData: enc.encode("totp:" + user.id) }, key, unb64(data)));
}
async function totpStep(secret: string, code: string) {
  if (!/^\d{6}$/.test(code)) return null;
  const step = Math.floor(now() / 30), key = from32(secret);
  for (const candidate of [step - 1, step, step + 1]) {
    const counter = new Uint8Array(8); new DataView(counter.buffer).setBigUint64(0, BigInt(candidate));
    const digest = await hmac(key, counter, "SHA-1"), off = digest[19] & 15;
    const n = ((digest[off] & 127) * 0x1000000 + (digest[off + 1] << 16) + (digest[off + 2] << 8) + digest[off + 3]) % 1000000;
    if (equal(String(n).padStart(6, "0"), code)) return candidate;
  }
  return null;
}
async function verifySecond(env: Env, user: User, code: string) {
  if (!user.totp_enabled || !user.totp_secret_enc) return false;
  const step = await totpStep(await decrypt(env, user), code);
  if (step !== null) {
    return !!await sql(env, "UPDATE users SET totp_last_step = ? WHERE id = ? AND totp_enabled = 1 AND (totp_last_step IS NULL OR totp_last_step < ?) RETURNING id", step, user.id, step).first();
  }
  const normalized = code.toUpperCase().replace(/[\s-]/g, "");
  if (!/^[A-Z0-9]{8}$/.test(normalized)) return false;
  return !!await sql(env, "UPDATE recovery_codes SET used_at = ? WHERE user_id = ? AND code_hash = ? AND used_at IS NULL RETURNING id", now(), user.id, await hash(env.SERVER_PEPPER + normalized)).first();
}
function recoveryCode() {
  const chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789";
  let out = "";
  while (out.length < 8) for (const b of random(12)) { if (b < 252 && out.length < 8) out += chars[b % chars.length]; }
  return out.slice(0, 4) + "-" + out.slice(4);
}
const publicUser = (user: User) => ({ userId: user.id, email: user.email_normalized, totpEnabled: !!user.totp_enabled, wrappedDek: user.wrapped_dek });

async function handle(request: Request, env: Env): Promise<Response> {
  const path = new URL(request.url).pathname, method = request.method;
  if (method === "OPTIONS") return new Response(null, { status: 204 });
  if (path === "/health" && method === "GET") return json({ ok: true, service: "hanu-grade-sync" });
  let body: Record<string, unknown> = {};
  if (method === "POST") {
    try {
      const raw = await request.text();
      if (raw.trim().length > 0) {
        const parsed = JSON.parse(raw);
        if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) return err("invalid_request", 400);
        body = parsed as Record<string, unknown>;
      }
    }
    catch { return err("invalid_request", 400); }
  }
  const email = normalize(body.email);
  if (path === "/v1/auth/kdf-params" && method === "POST") {
    if (!validEmail(email)) return err("invalid_request", 400);
    const user = await sql(env, "SELECT kdf_salt, kdf_iterations FROM users WHERE email_normalized = ?", email).first<User>();
    return json({ kdfSalt: user?.kdf_salt ?? b64((await hmac(enc.encode(env.SERVER_PEPPER), enc.encode("fake-kdf:" + email))).slice(0, 16)), kdfIterations: user?.kdf_iterations ?? 600000 });
  }
  if (path === "/v1/auth/register" && method === "POST") {
    if (!validEmail(email) || typeof body.kdfSalt !== "string" || !body.kdfSalt || !Number.isInteger(body.kdfIterations) || Number(body.kdfIterations) < 100000 || Number(body.kdfIterations) > 2000000 || !bytes32(body.authVerifier) || typeof body.wrappedDek !== "string" || !body.wrappedDek) return err("invalid_request", 400);
    const salt = b64(random(16)), userId = id();
    try {
      await sql(env, "INSERT INTO users (id,email_normalized,kdf_salt,kdf_iterations,auth_hash,auth_salt,wrapped_dek,created_at) VALUES (?,?,?,?,?,?,?,?)", userId, email, body.kdfSalt, body.kdfIterations, await password(body.authVerifier as string, salt), salt, body.wrappedDek, now()).run();
    } catch (e) {
      if (await sql(env, "SELECT id FROM users WHERE email_normalized = ?", email).first()) return err("email_exists", 409);
      throw e;
    }
    return json({ sessionToken: await session(env, userId), userId, email, totpEnabled: false, wrappedDek: body.wrappedDek }, 201);
  }
  const ip = request.headers.get("CF-Connecting-IP") ?? "unknown";
  if (path === "/v1/auth/login" && method === "POST") {
    if (!validEmail(email) || !bytes32(body.authVerifier)) return err("invalid_request", 400);
    const keys = ["login:email:" + await hash(email), "login:ip:" + ip];
    if (await locked(env, keys)) return err("rate_limited", 429);
    const user = await sql(env, "SELECT * FROM users WHERE email_normalized = ?", email).first<User>();
    const computed = await password(body.authVerifier as string, user?.auth_salt ?? b64(new Uint8Array(16)));
    if (!user || !equal(computed, user.auth_hash)) { await fail(env, keys); return err("invalid_credentials", 401); }
    await reset(env, keys);
    if (user.totp_enabled) {
      const t = token();
      await sql(env, "INSERT INTO login_challenges VALUES (?, ?, ?, ?)", id(), user.id, await hash(t), now() + 300).run();
      return json({ requires2FA: true, challengeToken: t });
    }
    return json({ requires2FA: false, sessionToken: await session(env, user.id), ...publicUser(user) });
  }
  if (path === "/v1/auth/login/2fa" && method === "POST") {
    if (typeof body.challengeToken !== "string" || typeof body.code !== "string") return err("invalid_request", 400);
    const th = await hash(body.challengeToken), keys = ["2fa:" + ip, "2fa:" + th.slice(0, 16)];
    if (await locked(env, keys)) return err("rate_limited", 429);
    await sql(env, "DELETE FROM login_challenges WHERE token_hash = ? AND expires_at <= ?", th, now()).run();
    const user = await sql(env, "SELECT users.* FROM users JOIN login_challenges ON login_challenges.user_id = users.id WHERE login_challenges.token_hash = ? AND login_challenges.expires_at > ?", th, now()).first<User>();
    if (!user || !await verifySecond(env, user, body.code)) { await fail(env, keys); return err("invalid_code", 401); }
    const consumed = await sql(env, "DELETE FROM login_challenges WHERE token_hash = ? AND expires_at > ? RETURNING id", th, now()).first();
    if (!consumed) return err("invalid_code", 401);
    await reset(env, keys);
    return json({ sessionToken: await session(env, user.id), ...publicUser(user) });
  }
  if (path === "/v1/auth/link-exchange" && method === "POST") {
    if (typeof body.linkToken !== "string") return err("invalid_request", 400);
    const link = await sql(env, "DELETE FROM link_tokens WHERE token_hash = ? AND expires_at > ? RETURNING user_id, encrypted_payload", await hash(body.linkToken), now()).first<{ user_id: string; encrypted_payload: string }>();
    if (!link) return err("invalid_link", 401);
    const user = await sql(env, "SELECT * FROM users WHERE id = ?", link.user_id).first<User>();
    if (!user) return err("invalid_link", 401);
    return json({ sessionToken: await session(env, user.id), userId: user.id, email: user.email_normalized, totpEnabled: !!user.totp_enabled, encryptedPayload: link.encrypted_payload });
  }
  const auth = await authenticated(env, request);
  if (!auth) return err("unauthorized", 401);
  const user = auth.user;
  if (path === "/v1/auth/logout" && method === "POST") {
    if (body.deleteVault === true) {
      await env.VAULT_DB.batch([
        sql(env, "DELETE FROM vaults WHERE user_id = ?", user.id),
        sql(env, "DELETE FROM sessions WHERE user_id = ?", user.id)
      ]);
    } else {
      await sql(env, "DELETE FROM sessions WHERE token_hash = ?", auth.tokenHash).run();
    }
    return json({ ok: true });
  }
  if (path === "/v1/auth/2fa/setup" && method === "POST") {
    if (user.totp_enabled) return err("already_enabled", 409);
    const secret = base32(random(20)), encrypted = await encrypt(env, user.id, secret);
    const row = await sql(env, "UPDATE users SET totp_secret_enc = ?, totp_last_step = NULL WHERE id = ? AND totp_enabled = 0 RETURNING id", encrypted, user.id).first();
    if (!row) return err("already_enabled", 409);
    const issuer = "HANU%20Grade%20Calculator";
    return json({ otpauthUri: `otpauth://totp/${issuer}:${encodeURIComponent(user.email_normalized)}?secret=${secret}&issuer=${issuer}&digits=6&period=30`, manualSecret: secret });
  }
  if (path === "/v1/auth/2fa/confirm" && method === "POST") {
    if (typeof body.code !== "string" || !user.totp_secret_enc || user.totp_enabled) return err("invalid_request", 400);
    const manageKeys = ["2fa_manage:" + user.id];
    if (await locked(env, manageKeys)) return err("rate_limited", 429);
    const step = await totpStep(await decrypt(env, user), body.code);
    if (step === null) { await fail(env, manageKeys); return err("invalid_code", 401); }
    await reset(env, manageKeys);
    const codes = Array.from({ length: 8 }, recoveryCode);
    const values = await Promise.all(codes.map(async code => [id(), user.id, await hash(env.SERVER_PEPPER + code.replace("-", ""))]));
    const statements = [
      sql(env, "UPDATE users SET totp_enabled = 1, totp_last_step = ? WHERE id = ? AND totp_enabled = 0 AND totp_secret_enc = ?", step, user.id, user.totp_secret_enc),
      sql(env, `INSERT INTO recovery_codes SELECT column1, column2, column3, NULL FROM (VALUES ${codes.map(() => "(?,?,?)").join(",")}) WHERE changes() = 1`, ...values.flat())
    ];
    const result = await env.VAULT_DB.batch(statements);
    if (!result[0].meta.changes) return err("invalid_request", 409);
    return json({ recoveryCodes: codes });
  }
  if (path === "/v1/auth/2fa/disable" && method === "POST") {
    if (typeof body.code !== "string") return err("invalid_request", 400);
    const manageKeys = ["2fa_manage:" + user.id];
    if (await locked(env, manageKeys)) return err("rate_limited", 429);
    if (!await verifySecond(env, user, body.code)) { await fail(env, manageKeys); return err("invalid_code", 401); }
    await reset(env, manageKeys);
    await env.VAULT_DB.batch([sql(env, "UPDATE users SET totp_enabled = 0, totp_secret_enc = NULL, totp_last_step = NULL WHERE id = ?", user.id), sql(env, "DELETE FROM recovery_codes WHERE user_id = ?", user.id)]);
    return json({ disabled: true });
  }
  if (path === "/v1/auth/link-token" && method === "POST") {
    if (typeof body.encryptedPayload !== "string" || !body.encryptedPayload || body.encryptedPayload.length > 4096) return err("invalid_request", 400);
    const t = token(), expiresAt = now() + 120;
    await sql(env, "INSERT INTO link_tokens VALUES (?, ?, ?, ?, ?)", id(), user.id, await hash(t), body.encryptedPayload, expiresAt).run();
    return json({ linkToken: t, expiresAt });
  }
  if (path === "/v1/vault") {
    if (method === "DELETE") { await sql(env, "DELETE FROM vaults WHERE user_id = ?", user.id).run(); return json({ deleted: true }); }
    const get = () => sql(env, "SELECT ciphertext, etag, revision FROM vaults WHERE user_id = ?", user.id).first<Vault>();
    const binary = (vault: Vault, status: number) => new Response(new Uint8Array(vault.ciphertext), { status, headers: { "Content-Type": "application/octet-stream", ETag: vault.etag, "X-Vault-Revision": String(vault.revision) } });
    if (method === "GET") {
      const vault = await get();
      if (!vault) return err("vault_not_found", 404);
      if (request.headers.get("If-None-Match") === vault.etag) return new Response(null, { status: 304, headers: { ETag: vault.etag } });
      return binary(vault, 200);
    }
    if (method === "PUT") {
      const none = request.headers.get("If-None-Match"), match = request.headers.get("If-Match");
      if (none !== "*" && !match) return err("precondition_required", 428);
      if (Number(request.headers.get("Content-Length")) > 2097152) return err("too_large", 413);
      const bytes = await request.arrayBuffer();
      if (bytes.byteLength > 2097152) return err("too_large", 413);
      const time = now();
      const row = none === "*"
        ? await sql(env, `INSERT INTO vaults (user_id,ciphertext,etag,revision,updated_at) VALUES (?, ?, '"v1"', 1, ?) ON CONFLICT(user_id) DO NOTHING RETURNING revision, etag`, user.id, bytes, time).first<{ revision: number; etag: string }>()
        : await sql(env, `UPDATE vaults SET ciphertext = ?, revision = revision + 1, etag = '"v' || (revision + 1) || '"', updated_at = ? WHERE user_id = ? AND etag = ? RETURNING revision, etag`, bytes, time, user.id, match).first<{ revision: number; etag: string }>();
      if (row) return json({ ...row, updatedAt: time }, 200, { ETag: row.etag });
      const current = await get();
      return current ? binary(current, 409) : new Response(null, { status: 409, headers: { "X-Vault-Missing": "1" } });
    }
  }
  return err("not_found", 404);
}
export default {
  async scheduled(_controller: ScheduledController, env: Env): Promise<void> {
    const time = now();
    for (const table of ["sessions", "login_challenges", "link_tokens"]) {
      await sql(env, `DELETE FROM ${table} WHERE id IN (
        SELECT id FROM ${table} WHERE expires_at <= ? ORDER BY expires_at LIMIT 1000
      )`, time).run();
    }
  },
  async fetch(request: Request, env: Env): Promise<Response> {
    let response: Response;
    try { response = await handle(request, env); } catch { response = err("internal_error", 500); }
    const headers = new Headers(response.headers);
    headers.set("Access-Control-Allow-Origin", "*");
    headers.set("Access-Control-Allow-Headers", "Content-Type, Authorization, If-Match, If-None-Match");
    headers.set("Access-Control-Expose-Headers", "ETag, X-Vault-Revision, X-Vault-Missing");
    headers.set("Access-Control-Allow-Methods", "GET, POST, PUT, DELETE, OPTIONS");
    return new Response(response.body, { status: response.status, headers });
  }
};

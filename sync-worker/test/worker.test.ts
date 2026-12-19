import { DatabaseSync } from "node:sqlite";
import { readFileSync } from "node:fs";
import { beforeEach, describe, expect, it, vi } from "vitest";
import worker from "../src/index";

class Database {
  db = new DatabaseSync(":memory:");
  constructor() {
    for (const file of ["0001_init.sql", "0002_expiry_indexes.sql"]) {
      this.db.exec(readFileSync(new URL(`../migrations/${file}`, import.meta.url), "utf8"));
    }
  }
  prepare(query: string) {
    const db = this.db;
    const statement = {
      args: [] as unknown[],
      bind(...args: unknown[]) { this.args = args.map(x => x instanceof ArrayBuffer ? new Uint8Array(x) : x); return this; },
      async first<T>() { return (db.prepare(query).get(...this.args as never[]) ?? null) as T | null; },
      async run() { const r = db.prepare(query).run(...this.args as never[]); return { meta: { changes: Number(r.changes) } }; },
      async all() { return { results: db.prepare(query).all(...this.args as never[]) }; }
    };
    return statement;
  }
  async batch(statements: ReturnType<Database["prepare"]>[]) {
    this.db.exec("BEGIN");
    try { const results = []; for (const statement of statements) results.push(await statement.run()); this.db.exec("COMMIT"); return results; }
    catch (e) { this.db.exec("ROLLBACK"); throw e; }
  }
}
let db: Database;
let env: Parameters<typeof worker.fetch>[1];
const verifier = btoa("a".repeat(32));
const wrong = btoa("b".repeat(32));
beforeEach(() => {
  db = new Database();
  env = { VAULT_DB: db as unknown as D1Database, SERVER_PEPPER: "test-pepper", TOTP_ENCRYPTION_SECRET: btoa("k".repeat(32)) };
});
function call(path: string, body?: unknown, bearer?: string, method = "POST", headers: Record<string, string> = {}) {
  return worker.fetch(new Request("https://example.test" + path, {
    method, headers: { ...(bearer ? { Authorization: `Bearer ${bearer}` } : {}), ...headers },
    body: body === undefined ? undefined : body instanceof Uint8Array ? new Uint8Array(body).buffer : JSON.stringify(body)
  }), env);
}
async function register() {
  const response = await call("/v1/auth/register", { email: " User@Example.com ", kdfSalt: "salt", kdfIterations: 600000, authVerifier: verifier, wrappedDek: "wrapped" });
  expect(response.status).toBe(201);
  return await response.json() as { sessionToken: string; userId: string };
}
async function totp(secret: string, step: number) {
  const alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567"; let value = 0, bits = 0; const bytes: number[] = [];
  for (const c of secret) { value = value * 32 + alphabet.indexOf(c); bits += 5; if (bits >= 8) { bits -= 8; bytes.push((value >> bits) & 255); value &= (1 << bits) - 1; } }
  const key = await crypto.subtle.importKey("raw", new Uint8Array(bytes), { name: "HMAC", hash: "SHA-1" }, false, ["sign"]);
  const counter = new Uint8Array(8); new DataView(counter.buffer).setBigUint64(0, BigInt(step));
  const digest = new Uint8Array(await crypto.subtle.sign("HMAC", key, counter)), offset = digest[19] & 15;
  const n = ((digest[offset] & 127) * 0x1000000 + (digest[offset + 1] << 16) + (digest[offset + 2] << 8) + digest[offset + 3]) % 1000000;
  return String(n).padStart(6, "0");
}
describe("sync worker", () => {
  it("dọn tối đa 1000 bản ghi hết hạn mỗi bảng và giữ dữ liệu khác", async () => {
    const time = 1_800_000_000;
    using clock = vi.spyOn(Date, "now").mockReturnValue(time * 1000);
    for (let i = 0; i < 1001; i++) {
      db.db.prepare("INSERT INTO sessions VALUES (?, 'user', ?, ?, 0, 0)").run(`s${i}`, `s${i}`, time - (i === 1000 ? 0 : 1));
      db.db.prepare("INSERT INTO login_challenges VALUES (?, 'user', ?, ?)").run(`c${i}`, `c${i}`, time - (i === 1000 ? 0 : 1));
      db.db.prepare("INSERT INTO link_tokens VALUES (?, 'user', ?, 'payload', ?)").run(`l${i}`, `l${i}`, time - (i === 1000 ? 0 : 1));
    }
    db.db.prepare("INSERT INTO sessions VALUES ('valid', 'user', 'valid', ?, 0, 0)").run(time + 1);
    db.db.prepare("INSERT INTO login_challenges VALUES ('valid', 'user', 'valid', ?)").run(time + 1);
    db.db.prepare("INSERT INTO link_tokens VALUES ('valid', 'user', 'valid', 'payload', ?)").run(time + 1);
    db.db.exec("INSERT INTO vaults VALUES ('keep', x'01', 'etag', 1, 0)");
    db.db.exec("INSERT INTO rate_limits VALUES ('keep', 1, 0, 0)");
    await worker.scheduled({} as ScheduledController, env);
    for (const table of ["sessions", "login_challenges", "link_tokens"]) {
      expect(db.db.prepare(`SELECT count(*) AS n FROM ${table}`).get()?.n).toBe(2);
      expect(db.db.prepare(`SELECT count(*) AS n FROM ${table} WHERE id = 'valid'`).get()?.n).toBe(1);
    }
    expect(db.db.prepare("SELECT count(*) AS n FROM rate_limits").get()?.n).toBe(1);
    await worker.scheduled({} as ScheduledController, env);
    for (const table of ["sessions", "login_challenges", "link_tokens"]) {
      expect(db.db.prepare(`SELECT id FROM ${table}`).all()).toEqual([{ id: "valid" }]);
    }
    expect(db.db.prepare("SELECT user_id FROM vaults").all()).toEqual([{ user_id: "keep" }]);
  });
  it("trả salt giả ổn định, salt thật và từ chối đăng ký trùng", async () => {
    const fake = await (await call("/v1/auth/kdf-params", { email: "user@example.com" })).json();
    expect(await (await call("/v1/auth/kdf-params", { email: " USER@example.com " })).json()).toEqual(fake);
    await register();
    expect(await (await call("/v1/auth/kdf-params", { email: "user@example.com" })).json()).toEqual({ kdfSalt: "salt", kdfIterations: 600000 });
    expect((await call("/v1/auth/register", { email: "user@example.com", kdfSalt: "salt", kdfIterations: 600000, authVerifier: verifier, wrappedDek: "wrapped" })).status).toBe(409);
  });
  it("khóa đăng nhập sau năm lần sai", async () => {
    await register();
    for (let i = 0; i < 5; i++) expect((await call("/v1/auth/login", { email: "user@example.com", authVerifier: wrong })).status).toBe(401);
    expect((await call("/v1/auth/login", { email: "user@example.com", authVerifier: verifier })).status).toBe(429);
  });
  it("bật 2FA, chặn dùng lại TOTP và mã khôi phục, rồi tắt", async () => {
    const { sessionToken } = await register();
    const setup = await (await call("/v1/auth/2fa/setup", {}, sessionToken)).json() as { manualSecret: string };
    const step = Math.floor(Date.now() / 30000);
    const code = await totp(setup.manualSecret, step);
    const confirmed = await (await call("/v1/auth/2fa/confirm", { code }, sessionToken)).json() as { recoveryCodes: string[] };
    expect(confirmed.recoveryCodes).toHaveLength(8);
    const login = async () => await (await call("/v1/auth/login", { email: "user@example.com", authVerifier: verifier })).json() as { challengeToken: string };
    const challenge = await login();
    expect((await call("/v1/auth/login/2fa", { ...challenge, code })).status).toBe(401);
    expect((await call("/v1/auth/login/2fa", { ...challenge, code: confirmed.recoveryCodes[0] })).status).toBe(200);
    const next = await login();
    expect((await call("/v1/auth/login/2fa", { ...next, code: confirmed.recoveryCodes[0] })).status).toBe(401);
    expect((await call("/v1/auth/2fa/disable", { code: confirmed.recoveryCodes[1] }, sessionToken)).status).toBe(200);
  });
  it("chỉ trao đổi link một lần và từ chối link hết hạn", async () => {
    const { sessionToken } = await register();
    const make = async () => await (await call("/v1/auth/link-token", { encryptedPayload: "ciphertext" }, sessionToken)).json() as { linkToken: string };
    const link = await make();
    expect((await call("/v1/auth/link-exchange", link)).status).toBe(200);
    expect((await call("/v1/auth/link-exchange", link)).status).toBe(401);
    const expired = await make();
    db.db.exec("UPDATE link_tokens SET expires_at = 0");
    expect((await call("/v1/auth/link-exchange", expired)).status).toBe(401);
  });
  it("kiểm soát phiên bản vault và trả dữ liệu xung đột", async () => {
    const { sessionToken } = await register();
    const put = (data: Uint8Array, headers: Record<string, string>) => call("/v1/vault", data, sessionToken, "PUT", headers);
    expect((await put(new Uint8Array([1]), { "If-None-Match": "*" })).status).toBe(200);
    expect((await put(new Uint8Array([2]), { "If-Match": '"v1"' })).status).toBe(200);
    const conflict = await put(new Uint8Array([3]), { "If-Match": '"v1"' });
    expect(conflict.status).toBe(409);
    expect(conflict.headers.get("ETag")).toBe('"v2"');
    expect([...new Uint8Array(await conflict.arrayBuffer())]).toEqual([2]);
    expect((await call("/v1/vault", undefined, sessionToken, "GET", { "If-None-Match": '"v2"' })).status).toBe(304);
    expect((await put(new Uint8Array(2097153), { "If-Match": '"v2"' })).status).toBe(413);
    expect((await call("/v1/vault", undefined, sessionToken, "DELETE")).status).toBe(200);
    expect((await call("/v1/vault", undefined, sessionToken, "GET")).status).toBe(404);
  });
});

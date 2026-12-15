CREATE TABLE users (
 id TEXT PRIMARY KEY, email_normalized TEXT UNIQUE NOT NULL,
 kdf_salt TEXT NOT NULL, kdf_iterations INTEGER NOT NULL,
 auth_hash TEXT NOT NULL, auth_salt TEXT NOT NULL, wrapped_dek TEXT NOT NULL,
 totp_secret_enc TEXT, totp_enabled INTEGER NOT NULL DEFAULT 0,
 totp_last_step INTEGER, created_at INTEGER NOT NULL
);
CREATE TABLE sessions (
 id TEXT PRIMARY KEY, user_id TEXT NOT NULL, token_hash TEXT UNIQUE NOT NULL,
 expires_at INTEGER NOT NULL, created_at INTEGER NOT NULL, last_seen_at INTEGER NOT NULL
);
CREATE INDEX sessions_user_id ON sessions(user_id);
CREATE INDEX sessions_expires_at ON sessions(expires_at);
CREATE TABLE login_challenges (
 id TEXT PRIMARY KEY, user_id TEXT NOT NULL, token_hash TEXT UNIQUE NOT NULL, expires_at INTEGER NOT NULL
);
CREATE TABLE link_tokens (
 id TEXT PRIMARY KEY, user_id TEXT NOT NULL, token_hash TEXT UNIQUE NOT NULL,
 encrypted_payload TEXT NOT NULL, expires_at INTEGER NOT NULL
);
CREATE TABLE recovery_codes (
 id TEXT PRIMARY KEY, user_id TEXT NOT NULL, code_hash TEXT NOT NULL, used_at INTEGER
);
CREATE INDEX recovery_codes_user_id ON recovery_codes(user_id);
CREATE TABLE vaults (
 user_id TEXT PRIMARY KEY, ciphertext BLOB NOT NULL, etag TEXT NOT NULL,
 revision INTEGER NOT NULL DEFAULT 1, updated_at INTEGER NOT NULL
);
CREATE TABLE rate_limits (
 bucket_key TEXT PRIMARY KEY, attempts INTEGER NOT NULL, locked_until INTEGER NOT NULL, updated_at INTEGER NOT NULL
);

-- @carry_v0_account
INSERT OR IGNORE INTO accounts (id, name, created) SELECT id, name, created FROM account;

-- @add_account
INSERT INTO accounts (id, name, created) VALUES (@id, @name, @created);

-- @add_identity
INSERT INTO identities (provider, subject, account) VALUES (@provider, @subject, @account);

-- @account_of_identity
SELECT accounts.id, accounts.name
FROM identities JOIN accounts ON accounts.id = identities.account
WHERE identities.provider = @provider AND identities.subject = @subject LIMIT 1;

-- @add_account_session
INSERT INTO account_sessions (digest, account, expires) VALUES (@digest, @account, @expires);

-- @account_of_session
SELECT accounts.id, accounts.name
FROM account_sessions JOIN accounts ON accounts.id = account_sessions.account
WHERE account_sessions.digest = @digest AND account_sessions.expires > @now LIMIT 1;

-- @add_device
INSERT INTO devices (id, account, name, sign_key, box_key, enrolled, kind) VALUES (@id, @account, @name, @sign_key, @box_key, @enrolled, @kind);

-- @device_kinds_readable
SELECT COUNT(kind) FROM devices;

-- @record_device_kind
UPDATE devices SET kind = @kind WHERE id = @id AND kind IS NULL;

-- @live_devices
SELECT id, name, sign_key, box_key, kind FROM devices WHERE account = @account AND revoked IS NULL ORDER BY enrolled, id;

-- @live_device_named
SELECT id FROM devices WHERE account = @account AND name = @name AND revoked IS NULL LIMIT 1;

-- @live_device_keyed
SELECT id, name, sign_key, box_key, kind FROM devices WHERE account = @account AND sign_key = @sign_key AND revoked IS NULL ORDER BY enrolled, id LIMIT 1;

-- @device_standing
SELECT account, name, sign_key, box_key, kind, revoked FROM devices WHERE id = @id;

-- @revoke_device
UPDATE devices SET revoked = @revoked WHERE id = @id AND account = @account AND revoked IS NULL;

-- @forget_device_sessions
DELETE FROM device_sessions WHERE device = @device;

-- @forget_device_challenges
DELETE FROM challenges WHERE device = @device;

-- @add_challenge
INSERT INTO challenges (digest, device, expires) VALUES (@digest, @device, @expires);

-- @take_challenge
DELETE FROM challenges WHERE digest = @digest AND device = @device AND expires > @now;

-- @forget_expired
DELETE FROM challenges WHERE expires <= @now;

-- @add_device_session
INSERT INTO device_sessions (digest, device, expires) VALUES (@digest, @device, @expires);

-- @device_of_session
SELECT devices.id, devices.account, devices.name, devices.sign_key, devices.box_key, devices.kind
FROM device_sessions JOIN devices ON devices.id = device_sessions.device
WHERE device_sessions.digest = @digest AND device_sessions.expires > @now AND devices.revoked IS NULL LIMIT 1;

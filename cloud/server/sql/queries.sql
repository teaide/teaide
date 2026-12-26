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

-- @forget_account_email
DELETE FROM account_emails WHERE account = @account;

-- @add_account_email
INSERT INTO account_emails (account, email, domain, voucher, tenant, seen) VALUES (@account, @email, @domain, @voucher, @tenant, @seen);

-- @email_of_account
SELECT email, voucher, tenant, seen FROM account_emails WHERE account = @account LIMIT 1;

-- @accounts_at_domain
SELECT account, email, voucher, tenant FROM account_emails WHERE domain = @domain ORDER BY account;

-- @forget_company_setup
DELETE FROM company_setups WHERE account = @account;

-- @add_company_setup
INSERT INTO company_setups (account, name, email, domain, record, looked) VALUES (@account, @name, @email, @domain, @record, NULL);

-- @company_setup
SELECT name, email, record, looked FROM company_setups WHERE account = @account LIMIT 1;

-- @look_company_setup
UPDATE company_setups SET looked = @looked WHERE account = @account;

-- @add_company
INSERT INTO companies (id, name, domain, rule, provider, tenant, since) VALUES (@id, @name, @domain, @rule, @provider, @tenant, @since);

-- @company_of_domain
SELECT id, name, domain, rule, since, provider, tenant FROM companies WHERE domain = @domain LIMIT 1;

-- @company_run_by
SELECT companies.id, companies.name, companies.domain, companies.rule, companies.since, companies.provider, companies.tenant
FROM company_admins JOIN companies ON companies.id = company_admins.company
WHERE company_admins.account = @account ORDER BY companies.since, companies.id LIMIT 1;

-- @set_company_rule
UPDATE companies SET rule = @rule WHERE id = @id;

-- @add_company_admin
INSERT OR IGNORE INTO company_admins (company, account, added) VALUES (@company, @account, @added);

-- @company_admins
SELECT accounts.id, accounts.name
FROM company_admins JOIN accounts ON accounts.id = company_admins.account
WHERE company_admins.company = @company ORDER BY company_admins.added, accounts.id;

-- @add_company_awaited
INSERT OR IGNORE INTO company_awaited (company, email, added) VALUES (@company, @email, @added);

-- @company_awaited
SELECT email FROM company_awaited WHERE company = @company ORDER BY added, email;

-- @forget_company_awaited
DELETE FROM company_awaited WHERE company = @company AND email = @email;

-- @add_pass
INSERT INTO passes (digest, domain, door, box, email, expires) VALUES (@digest, @domain, @door, @box, @email, @expires);

-- @pass_held
SELECT domain, door, box, email, expires FROM passes WHERE digest = @digest AND expires > @now LIMIT 1;

-- @forget_expired_passes
DELETE FROM passes WHERE expires <= @now;

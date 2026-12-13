-- The one account this server serves: the slot check makes a second row impossible.
CREATE TABLE IF NOT EXISTS account (
  slot INTEGER PRIMARY KEY CHECK (slot = 1),
  id TEXT NOT NULL UNIQUE,
  name TEXT NOT NULL,
  created REAL NOT NULL
);

-- How the person signs in: (dev, name) now; GitHub, Apple and Google later.
CREATE TABLE IF NOT EXISTS identities (
  provider TEXT NOT NULL,
  subject TEXT NOT NULL,
  account TEXT NOT NULL,
  PRIMARY KEY (provider, subject),
  FOREIGN KEY (account) REFERENCES account (id)
);

-- Account sessions, kept as SHA-256 digests only.
CREATE TABLE IF NOT EXISTS account_sessions (
  digest TEXT PRIMARY KEY,
  account TEXT NOT NULL,
  expires REAL NOT NULL,
  FOREIGN KEY (account) REFERENCES account (id)
);

-- The account's cores, by the public halves of their keys.
CREATE TABLE IF NOT EXISTS devices (
  id TEXT PRIMARY KEY,
  account TEXT NOT NULL,
  name TEXT NOT NULL,
  sign_key TEXT NOT NULL,
  box_key TEXT NOT NULL,
  enrolled REAL NOT NULL,
  revoked REAL,
  FOREIGN KEY (account) REFERENCES account (id)
);

-- What each device is, phone or computer, as its enrolment said; NULL for a device enrolled before kinds were recorded.
-- Added to a database made before the column existed; run on every open, it fails harmlessly once the column is there.
-- @add_device_kind
ALTER TABLE devices ADD COLUMN kind TEXT;

-- Challenges a device may sign once, by digest.
CREATE TABLE IF NOT EXISTS challenges (
  digest TEXT PRIMARY KEY,
  device TEXT NOT NULL,
  expires REAL NOT NULL,
  FOREIGN KEY (device) REFERENCES devices (id)
);

-- Device sessions for /link, kept as SHA-256 digests only.
CREATE TABLE IF NOT EXISTS device_sessions (
  digest TEXT PRIMARY KEY,
  device TEXT NOT NULL,
  expires REAL NOT NULL,
  FOREIGN KEY (device) REFERENCES devices (id)
);

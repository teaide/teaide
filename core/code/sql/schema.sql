-- What a text gives, by its hash: its module, how many definitions its outline has (null with no outline), and the server that gave its symbols.
CREATE TABLE IF NOT EXISTS texts (
  id INTEGER PRIMARY KEY,
  hash TEXT NOT NULL UNIQUE,
  module_name TEXT NULL,
  definitions INTEGER NULL,
  server TEXT NULL
);

-- A folder whose files are indexed: the project, or a worktree of it.
CREATE TABLE IF NOT EXISTS trees (
  id INTEGER PRIMARY KEY,
  root TEXT NOT NULL UNIQUE
);

-- A tree's files as they were read; body is null for a file too big to read.
CREATE TABLE IF NOT EXISTS files (
  tree INTEGER NOT NULL,
  path TEXT NOT NULL,
  body INTEGER NULL,
  size INTEGER NOT NULL,
  mtime REAL NOT NULL,
  read_at REAL NOT NULL,
  PRIMARY KEY (tree, path)
);

CREATE INDEX IF NOT EXISTS files_by_body ON files (body);

-- The definitions of a text's outline.
CREATE TABLE IF NOT EXISTS outlined (
  id INTEGER PRIMARY KEY,
  body INTEGER NOT NULL,
  line INTEGER NOT NULL,
  name TEXT NOT NULL COLLATE NOCASE,
  signature TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS outlined_by_name ON outlined (name);
CREATE INDEX IF NOT EXISTS outlined_by_body ON outlined (body);

-- The symbols a language server gave for a text.
CREATE TABLE IF NOT EXISTS symbols (
  id INTEGER PRIMARY KEY,
  body INTEGER NOT NULL,
  line INTEGER NOT NULL,
  depth INTEGER NOT NULL,
  name TEXT NOT NULL COLLATE NOCASE,
  kind TEXT NOT NULL,
  detail TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS symbols_by_name ON symbols (name);
CREATE INDEX IF NOT EXISTS symbols_by_body ON symbols (body);

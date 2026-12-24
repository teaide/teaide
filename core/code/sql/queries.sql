-- @add_tree
INSERT OR IGNORE INTO trees (root) VALUES (@root);

-- @tree_of_root
SELECT id FROM trees WHERE root = @root LIMIT 1;

-- @roots
SELECT id, root FROM trees;

-- @drop_tree
DELETE FROM trees WHERE id = @tree;

-- @drop_files_of_tree
DELETE FROM files WHERE tree = @tree;

-- @read_files
SELECT path, size, mtime, read_at FROM files WHERE tree = @tree;

-- @keep_file
INSERT OR REPLACE INTO files (tree, path, body, size, mtime, read_at) VALUES (@tree, @path, @body, @size, @mtime, @read_at);

-- @drop_file
DELETE FROM files WHERE tree = @tree AND path = @path;

-- @text_of_hash
SELECT id FROM texts WHERE hash = @hash LIMIT 1;

-- @add_text
INSERT INTO texts (hash, module_name, definitions) VALUES (@hash, @module_name, @definitions);

-- @add_outlined
INSERT INTO outlined (body, line, name, signature) VALUES (@body, @line, @name, @signature);

-- @add_symbol
INSERT INTO symbols (body, line, depth, name, kind, detail) VALUES (@body, @line, @depth, @name, @kind, @detail);

-- @serve_text
UPDATE texts SET server = @server WHERE id = @body;

-- @drop_symbols_of
DELETE FROM symbols WHERE body = @body;

-- @unused_texts
SELECT id FROM texts WHERE NOT EXISTS (SELECT 1 FROM files WHERE files.body = texts.id);

-- @drop_text
DELETE FROM texts WHERE id = @body;

-- @drop_outlined_of
DELETE FROM outlined WHERE body = @body;

-- @files_of_tree
SELECT files.path, texts.module_name, texts.definitions, texts.server
FROM files LEFT JOIN texts ON texts.id = files.body
WHERE files.tree = @tree ORDER BY files.path;

-- @unserved_files
SELECT files.path, texts.hash FROM files JOIN texts ON texts.id = files.body
WHERE files.tree = @tree AND texts.server IS NULL ORDER BY files.path;

-- @text_of_file
SELECT texts.id, texts.hash, texts.module_name, texts.definitions, texts.server
FROM files JOIN texts ON texts.id = files.body
WHERE files.tree = @tree AND files.path = @path LIMIT 1;

-- @file_at
SELECT path FROM files WHERE tree = @tree AND path = @path LIMIT 1;

-- @outlined_of
SELECT line, name, signature FROM outlined WHERE body = @body ORDER BY id;

-- @symbols_of
SELECT line, depth, name, kind, detail FROM symbols WHERE body = @body ORDER BY id;

-- @outlined_named
SELECT files.path, outlined.line, outlined.name, outlined.signature
FROM outlined JOIN texts ON texts.id = outlined.body JOIN files ON files.body = texts.id
WHERE outlined.name = @name AND files.tree = @tree AND texts.server IS NULL;

-- @symbols_named
SELECT files.path, symbols.line, symbols.depth, symbols.name, symbols.kind, symbols.detail, texts.server
FROM symbols JOIN texts ON texts.id = symbols.body JOIN files ON files.body = texts.id
WHERE symbols.name = @name AND files.tree = @tree;

-- @outlined_holding
SELECT files.path, outlined.name
FROM outlined JOIN texts ON texts.id = outlined.body JOIN files ON files.body = texts.id
WHERE outlined.name LIKE @pattern AND files.tree = @tree AND texts.server IS NULL;

-- @symbols_holding
SELECT files.path, symbols.name
FROM symbols JOIN files ON files.body = symbols.body
WHERE symbols.name LIKE @pattern AND files.tree = @tree;

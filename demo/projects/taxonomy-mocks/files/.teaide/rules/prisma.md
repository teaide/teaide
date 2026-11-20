---
description: Prisma schema and queries
globs: prisma/**, lib/db.ts
---
- The demo database is SQLite (`prisma/dev.db`); change the schema with `prisma db push`, never `prisma migrate`.
- `Post.content` is a `String` holding Editor.js JSON: stringify on write, parse on read.
- Select only the columns a route needs (`select: { id: true, title: true }`).

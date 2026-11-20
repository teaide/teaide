# Taxonomy: rules for agents

- Next.js 13 app router, TypeScript in strict mode. Run `npx tsc --noEmit` before proposing a change.
- Imports use the `@/` alias for the project root (`@/lib/db`, `@/components/ui/button`), never long relative paths.
- Data goes through Prisma (`db` from `@/lib/db`); no raw SQL.
- Keep changes small and in the style of the file around them: two-space indent, double quotes, no semicolons.
- Do not touch `.env`, `prisma/dev.db` or the demo mocks (`lib/demo.ts`, the Stripe and Postmark stubs).

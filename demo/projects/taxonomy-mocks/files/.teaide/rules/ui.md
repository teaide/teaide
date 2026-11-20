---
description: Building or changing React components under components/ and app/(dashboard)
---
- Use the shadcn/ui primitives in `components/ui` before writing a new one.
- Style with Tailwind classes through `cn` from `@/lib/utils`; no inline styles.
- Server components by default; add `"use client"` only for state, effects or browser APIs.

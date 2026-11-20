# API routes

- Every handler checks the session with `getServerSession(authOptions)` first and answers 403 without one.
- Validate request bodies with the route's zod schema; a `ZodError` answers 422 with `error.issues`.
- In a `catch`, log with `console.error("<METHOD> <route> failed", error)` before answering, and answer JSON
  (`{ error: "<snake_case_code>" }`) with a status that says what happened (503 when the database is down), never a bare 500.

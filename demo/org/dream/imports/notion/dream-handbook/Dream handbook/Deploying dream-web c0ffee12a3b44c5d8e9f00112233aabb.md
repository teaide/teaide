# Deploying dream-web

1. A change merges into its goal branch once a person accepts it, then into main through review.
2. CI builds with dune build @check @default and runs dune test.
3. Lena tags the release (dream-web@1.4.1 next) and deploys to production.
4. Watch Sentry for the release for an hour; a new issue there becomes a draft goal.

See [Your first week](Your%20first%20week%208b1d2e3f4a5b4c6d9e0f1a2b3c4d5e6f.md) if you are new.

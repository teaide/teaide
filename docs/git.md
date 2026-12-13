# Git in a shared room: what we take, what we build (2026-12-13)

The maintainer asked for honest commits, his and Asya's, and for the git modes worth borrowing, without reinventing anything. This page records the stack we found and the choices that follow. It is a companion to [harness.md](harness.md) and [collaboration.md](collaboration.md).

## Who wrote a commit

In git, authorship is whatever the local config and environment say, not whoever pushed. Honest attribution therefore needs three layers.

1. **Author and committer.**
   - The author is the person the work is for: the one who asked, or whose agent did it.
   - The committer is the TeaIDE that made the commit, on the owner's machine.
2. **Trailers.**
   - `Assisted-by: <agent>/<model>` is the emerging convention for AI help, with the human as author (FluxCD's agent skills, and LLVM's 2026 policy as reported). Plain `Co-authored-by` is reserved for humans there.
   - Commonly stamps agent commits with `Co-authored-by` plus an `Agent-Model` trailer, through a per-spawn git hook. If the attribution is missing, the commit fails loudly.
   - An IETF individual draft (draft-morrison-identity-attributed-commits, August 2026) separates Sovereign (a person with keys), Bot (an agent under delegation) and Instrument (a model without keys). It is a draft, not a standard.
   - We keep our `TeaIDE-Agent` and `TeaIDE-For` trailers (collaboration.md) and add `Assisted-by` in the common form, so other tools read it.
3. **Signatures.**
   - Git signs commits with SSH keys (`gpg.format ssh`), and an `allowed_signers` file maps each person's email to their public key, so one repository verifies several people.
   - **Asya's key never leaves her device.** The owner's TeaIDE builds the commit object and sends its bytes over the room's encrypted channel. Asya's TeaIDE signs them with her key and returns the signature, and the commit lands on Gleb's disk signed by Asya.
   - This uses git's own format and verification, with a remote signer. We have not seen it done elsewhere.
   - Gleb's own commits are signed by his TeaIDE locally.

**Decision (decided 2026-12-13): a commit by Asya's agent is Asya's, even though it is made on Gleb's computer.**
- **Author: Asya.** The work is for her and done by her agent.
- **Committer: Asya,** because she signs. Check whether GitHub's "Verified" needs the signing key to belong to the committer.
- **Signature: Asya's key, signed remotely.** It never leaves her device, so Gleb cannot forge her commits.
- **Trailers record where and how:** `TeaIDE-Host: <owner's machine>`, `Assisted-by: codex/<model>`, `TeaIDE-Agent`, `TeaIDE-For`.
- **Gleb's part:** his lane holds his commits, and the push to his remote stays his decision ("main as Gleb's decision", board L).

Attribution is a room setting, because owners differ: trailers on or off, and signatures required or optional. TeaIDE's own repository, for example, takes commits with one author and no AI trailers.

## Git modes worth borrowing

| Mode | What it gives a room | Licence | Use |
|---|---|---|---|
| Worktrees | A lane per agent with real isolation; Claude Code agent teams and Codex do the same | git | Now (lanes) |
| Jujutsu (jj): change ids | A checkpoint keeps its id when rewritten, so "checkpoint 7" stays true after a rebase | Apache-2.0 | Borrow the idea now (our checkpoint ids); jj itself optional later |
| jj: operation log | Undo any operation, not only the last; concurrent commands never corrupt | Apache-2.0 | Room-wide Undo over our journal; consider jj as the backend |
| jj: first-class conflicts | A merge with a conflict still succeeds; the conflict is recorded and resolved later | Apache-2.0 | Continuous merge records conflicts instead of stopping; an agent or person resolves them as a task |
| Virtual branches (GitButler) | Several agents in one working directory, hunks assigned to lanes; no duplicated installs, but no runtime isolation | Fair Source (FSL), not open source: learn, don't ship | Idea only, for cheap lanes on big repos |
| Stacked branches (jj, git-branchless, GitButler stacks) | A task that depends on another stacks on its lane | jj Apache-2.0; git-branchless permissive | Plan tasks with "after" become stacked lanes |
| git notes (`refs/notes/teaide`) | Attach the agent's transcript, plan entry and cost to a commit without changing its hash | git | Provenance: "Show why" on any commit |
| Ref namespaces | `refs/teaide/lanes/<person>/<agent>`: each lane is a branch; Asya's lanes show up in her clone | git | Lanes as branches in each owner's clone (board L) |
| rerere | Reuse recorded conflict resolutions across rebases of lanes | git | On for room repos |
| git absorb | Fold a fix into the commit it belongs to | BSD-3 | Tidy a lane before it merges |
| Merge queue | One integrator serializes merges into the room's branch | concept (GitHub, GitLab) | The integrator's race on board L |

Not usable: Sapling and Pijul are GPL (memory: no copyleft, even as a separate program).

## Sources

- Commonly: [repository](https://github.com/Team-Commonly/commonly), [agent commit attribution PR](https://github.com/Team-Commonly/commonly/pull/2058), [bring your own agent PR](https://github.com/Team-Commonly/commonly/pull/2196)
- [IETF draft: identity-attributed commits](https://datatracker.ietf.org/doc/draft-morrison-identity-attributed-commits/)
- [FluxCD skill: commit Assisted-by](https://tessl.io/registry/skills/github/fluxcd/agent-skills/commit-assisted-by)
- [Co-authored-by is not enough](https://dev.to/piiiico/co-authored-by-is-not-enough-1nee)
- [GitLab: sign commits with SSH keys (allowed signers)](https://docs.gitlab.com/user/project/repository/signed_commits/ssh)
- Jujutsu: [repository](https://github.com/jj-vcs/jj), [conflicts](https://docs.rs/crate/jj-cli/0.41.0/source/docs/conflicts.md), [operation log](https://sources.debian.org/src/jujutsu/0.30.0-1/docs/operation-log.md)
- GitButler: [parallel agents](https://docs.gitbutler.com/ai-agents/parallel-agents), [virtual branches](https://docs.gitbutler.com/features/branch-management/virtual-branches)
- [Claude Code agent teams](https://code.claude.com/docs/en/agent-teams)

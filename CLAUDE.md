# Notes for Claude sessions

- **`origin/main` is the first draft and the only branch.** Everything is there. Start from the
  latest `main` and push tested work straight to it (`git push origin HEAD:main`). Never push
  another branch.
- **Stay in step with GitHub.** `git fetch` before starting and before every commit, push each
  tested piece as soon as it passes, then fast-forward the local `main` checkout
  (`git merge --ff-only origin/main`) if it has no uncommitted work. Leave nothing unpushed at
  the end of a task; if something can't be pushed yet, say so.
- **It only moves forward.** No force pushes or rewritten history; fix mistakes with a new commit.
- **Nothing is considered complete yet.** Report which checks passed and what is still open, and
  don't call a design finished.

See "Where work goes" in [README.md](README.md).

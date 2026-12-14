# Agent instructions

## Required handoff review

Before starting work, read these repository files in order:

1. .ai/TASK.md for the active scope and constraints.
2. .ai/PROGRESS.md for completed stages, commits, and changed files.
3. .ai/HANDOFF.md for the checkout, current state, next action, and build commands.
4. .ai/TESTS.md for observed test results, run links, and open verification.
5. .ai/DECISIONS.md for technical decisions and their rationale.

Check git status, the active branch, and the latest commit before editing. Continue from the documented state and preserve local changes. After each completed stage or material failure, immediately update the relevant .ai files with the affected files, evidence, root cause, tried approaches, test outcomes, and next action. Commit each stable stage separately and record its identifier and any GitHub Actions links. Follow the user's current instructions for branch changes, pushes, merges, and releases.

Keep API keys, passwords, tokens, session data, private signing material, credential output, and real signed media URLs out of all handoff documents. Distinguish observed results from planned checks and simulator coverage from physical-device testing.

## Permanent no-build rule

Do not run Xcode builds, `xcodebuild`, simulators, XCTest, archives, IPA packaging, cloud build workflows, GitHub CLI builds, or release tags unless the user explicitly asks in the current conversation. The user builds manually on their own machine. Windows-only static checks are allowed and must be reported as static verification, never as runtime or device evidence.

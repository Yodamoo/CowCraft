# CowCraft project guidance

- When a user gives a recipe or profession as an example of a requested fix, apply the fix across all professions and all recipes in the game, including recipes outside leveling guides. Inventory coverage against the available input datasets and report missing or uncertain data explicitly. Never invent coordinates or claim complete game coverage from an incomplete dataset.
- Keep generated data reproducible through its generator and checked-in source inputs. See `tools/gen/QUEST-SOURCES.md` for quest sources and their limitations.
- Never read `.env`, publish character saved data, or change other addons as part of CowCraft work.

## Standing publishing authorization

The user explicitly authorizes workers to automatically publish authorized CowCraft changes after building, testing and verification, without asking for each push. This supersedes previous local-only approval gates for authorized CowCraft work; it does not authorize unrelated projects or Discord actions. Automatic installation of the authorized addon is covered below.

Read the shared log and parent guidance, inspect git status/upstream and Ruga (`tekmahoraga`) PRs, coordinate active work to avoid overlapping pushes, and keep a backup/checkpoint first. Complete and review changes, run the relevant regressions/build checks, update the version in both `CowCraft.toc` and `Version.lua` plus the changelog, and push through the normal main/release workflow. Preserve unrelated work and never force-push over it. Monitor hosted tests/build/release to completion and verify release assets. Report genuine failures/conflicts/credentials or materially ambiguous scope as blockers. Lack of automated WoW access is not a routine per-push approval gate; report remaining live checks and never call mocked tests in-game testing.

## Required final handoff

Use the WoW Forever coordinator chat as the user's primary interface for normal requests, clarifications, corrections, progress, blockers and outcomes. Workers execute self-contained handoffs and return evidence through monitored final results. Do not require the user to open worker chats or repeat context; occasional direct user messages to workers are welcome. The coordinator owns context transfer, tracking, independent completion verification and concise reports to the user.

Report: requested outcome; concise actual changes; exact branch/commit and files; tests/builds with actual results; backup; push/PR/release links and hosted-check status; shared-log update; remaining gaps/manual in-game checks; and anything incomplete. The coordinator collects this final result through chat monitoring and independently verifies the evidence before summarizing for the user. Report after verified authorized publication; this is not a further approval gate. Send no separate coordinator-chat message without direct human authorization.

## Required reload/restart classification

Every worker final handoff and coordinator/user release summary for a pushed addon update must explicitly say whether `/reload` is sufficient or a full game restart is required, and briefly explain why from the actual changes. Existing loaded Lua changes often allow `/reload`; added/renamed addon files, TOC load-list changes and other client-discovery changes can require a full restart. Inspect the specific change/client behavior instead of blindly generalizing; state any unresolved uncertainty. Documentation-only changes require neither. CowCraft 1.0.67 requires a full game restart because `QuestData.lua` and `QuestSources.lua` were added to its TOC load list. The reporting rule applies to future authorized addon work generally and does not authorize modifying other addons.

## Automatic installation after verified publication

The user explicitly authorized automatic local installation of completed, tested/verified and published addon updates on 10 December 2026, with no separate permission prompt. This supersedes the former no-local-AddOns-installation default. For each authorized addon update, finish publication and hosted checks, verify the published artifact, then install that artifact into the correct verified WoW edition's Interface/AddOns/<addon> folder. This installation authorization does not expand the scope of which addons may be changed.

Before copying, back up the existing target addon outside the active AddOns directory, record its version and load list, and retain the backup for rollback. Prefer the established updater's validated staging-and-swap flow, with a retained backup; validate resolved paths and scope every operation to the intended addon. Verify the installed file set, checksums and version against the published artifact. Preserve WTF/SavedVariables, unrelated addons and other workers' changes; never launch or close WoW automatically. Report genuine installation failures as incomplete work. Documentation-only policy changes need no addon version bump or duplicate release.

Every final handoff/coordinator summary must report the installation destination, previous/new version, backup path, verification result and whether /reload suffices or a full game restart is required, based on the actual previously installed files and TOC load list. Separate installed-on-disk verification from actual in-game testing. Report completion through the coordinator's normal monitored handoff; installation is part of completing the authorized update, not a new approval gate.

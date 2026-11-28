# MINK agent instructions

MINK is a local-first monorepo. macOS uses SwiftUI, AppKit and SQLite. Android uses Kotlin, Compose and Room. Web uses React and local browser storage. Shared fixtures and Supabase migrations keep the clients interoperable.

- Do all Phase 3 product work in `/Users/ayushm/Documents/project/MINK/MINK-Phase-3` on `feature/phase-3`. Keep the Phase 2 checkout and installed app separate. Replacing the installed app requires explicit approval.
- Use `MINK_PROFILE=dev` and isolated data. Keep stable bundle IDs, Android application IDs, database formats and Keychain identity compatible. Preserve Phase 1 and Phase 2 functionality. Never deploy experimental production migrations or reset user data.
- Prefer existing components and state flows. Preserve local-first writes, stable IDs, pending changes, and cross-client sync semantics. Use local or fake sync for automated tests, and review RLS policies before schema changes.
- Follow [platform build and test commands](CONTRIBUTING.md). macOS targets 14+, and Android targets API 36 with minimum API 24. Verify the affected user-facing path as well as unit tests, and record unverified behavior.
- Checkpoint verified milestones locally. Push approved commits to the phase branch. Keep `main` verified. Avoid force pushes, published tag reuse, and merging unverified work.
- Never add private keys, tokens, signing files, personal databases, or logs. Follow [release checks](docs/RELEASING.md) and keep docs aligned with implementation.

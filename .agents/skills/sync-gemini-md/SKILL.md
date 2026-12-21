---
name: sync-gemini-md
description: >-
  Audits synchronization between the local AutoScaling_MatLab Git repository and
  the four project knowledge-base Markdown files in
  N:\AutoScaling_MatLab\.antigravity_md\ (ARCHITECTURE_AND_DATA.md,
  PHYSICS_NOTES.md, CURRENT_STATUS_AND_TODO.md, SYNC_LOG.md) used alongside
  Gemini App (AutoScaling_project). Use when the user asks to check
  documentation drift, prepare a sync summary or handoff file in
  N:\Antigravity_Data for Gemini App, or update .antigravity_md after code,
  model, physics, or Stage 2 changes.
---

# Sync `AutoScaling_MatLab` with `.antigravity_md` & `N:\Antigravity_Data`

This skill keeps the local MATLAB repository (`N:\AutoScaling_MatLab`) aligned with the 4-file project knowledge base in `N:\AutoScaling_MatLab\.antigravity_md\` and prepares handoffs in `N:\Antigravity_Data` for **Gemini App (`AutoScaling_project`)**.

## 1. Safety & Output Modes (Read-Only Default)

Never modify files in `N:\AutoScaling_MatLab\.antigravity_md\`, `N:\Antigravity_Data`, or `N:\Antigravity_Download` without explicit user instruction in the current turn. Choose one of three modes based on what the user asked:

1. **Mode A — Audit & Patch Preview in Chat (Default):**
   - Report detected drift and output ready-to-paste Markdown blocks in chat. Do not modify `.antigravity_md` or `N:\Antigravity_Data`.
2. **Mode B — Handoff File in `N:\Antigravity_Data` (When user asks for a handoff file):**
   - Write a self-contained report to `N:\Antigravity_Data\handoffs\YYYY-MM-DD_<topic>.md` summarizing new scripts, metrics/plots, and exact patch blocks so the user can upload/attach it in Gemini App.
3. **Mode C — Direct `.antigravity_md` Update (Only when user explicitly asks to update `.antigravity_md`):**
   - Apply targeted edits directly to the relevant files in `N:\AutoScaling_MatLab\.antigravity_md\` using `edit_file`, updating the sync metadata header at the top of each touched file.

## 2. Step-by-Step Procedure

### Step 1: Gather Repository & Knowledge-Base State (Parallel Read-Only)
1. In `N:\AutoScaling_MatLab`, inspect Git state and active root scripts (excluding legacy `2DELETE/`):
   - Current branch (`git branch --show-current`), working tree status (`git status -s`), recent commits (`git log -n 15 --oneline`), and total count of root `*.m` files.
2. Read all four knowledge-base files in `N:\AutoScaling_MatLab\.antigravity_md\`:
   - `N:\AutoScaling_MatLab\.antigravity_md\ARCHITECTURE_AND_DATA.md`
   - `N:\AutoScaling_MatLab\.antigravity_md\PHYSICS_NOTES.md`
   - `N:\AutoScaling_MatLab\.antigravity_md\CURRENT_STATUS_AND_TODO.md`
   - `N:\AutoScaling_MatLab\.antigravity_md\SYNC_LOG.md`
3. Read `N:\AutoScaling_MatLab\README.md` and `N:\AutoScaling_MatLab\CORRELATION.md` as needed to verify new or modified scripts from recent commits.

### Step 2: Check Drift by File Role
- **`ARCHITECTURE_AND_DATA.md`:**
  - Compare stated `.m` file count and branch status (`main` vs. `testing`) against actual root `.m` files.
  - Check whether newly added scripts, U-Net model variants (e.g., `center`-mask models), correlation tools (`CORRELATION.md`), or oblique validation runners are documented.
  - Verify path strings, tensor shapes, and known doc alignment notes.
- **`PHYSICS_NOTES.md`:**
  - Verify physical constants and conventions (`f_H` standardized at ground level `h = 0 km`, `TEC` `0.00124` TECU factor, `D = 521.95 km`, `R_E = 6371.2 km`, `is_half_path = true`), QP fit bounds, and empirical findings.
  - Keep wording measured (distinguish confirmed metrics from hypotheses/calibration tasks; avoid overstating Lynn 2018 unfiltered degradation).
- **`CURRENT_STATUS_AND_TODO.md`:**
  - Check completed vs. pending Stage 2 items (Tasks `3.1c–d`, `3.2d`, `3.3d` toward the March 15, 2027 Final Report) and formatting/alignment checklist items.
- **`SYNC_LOG.md`:**
  - Identify commits, experiments, or validation runs completed after the latest dated entry in `SYNC_LOG.md`.

### Step 3: Format Updates & Sync Header
- Keep all four `.antigravity_md` files in **English** (matching existing terminology and LaTeX math notation) and concise (~25–35 KB combined across all 4 files) so they fit cleanly into Gemini App context windows when uploaded/synced.
- Maintain (or add) a single-line sync metadata header right below the `# Title` of each updated `.antigravity_md` file:
  ```markdown
  > **Last synced:** YYYY-MM-DD | **Repo branch / commit:** `<branch>` (`<short-sha>`) | **Root `.m` files:** `<count>`
  ```

### Step 4: Verification
- If **Mode B** or **Mode C** wrote or edited any Markdown files, re-read the changed sections to verify:
  - Balanced `$` / `$$` LaTeX math delimiters and clean table alignment;
  - No unintended edits outside the targeted sections;
  - Clickable `file:///` links reported back to the user in chat.

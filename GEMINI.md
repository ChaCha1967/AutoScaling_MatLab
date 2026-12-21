# GEMINI.md — Agent Guidelines for AutoScaling_MatLab

## 1. Environment, Stack, and Repository Reference
- **Primary stack:** MATLAB R2026b on Windows 11 (with GPU acceleration where configured) and Python supporting scripts. *(Note: `AutoScaling_MatLab` targets Windows 11; cross-platform Windows/Linux portability is deferred to a future successor script suite derived from this project.)*
- **Single Source of Truth:**
  - Keep **stable engineering, execution, and safety rules** here in `GEMINI.md`.
  - Read live project architecture, physics methodology, current Stage 2 status/backlog, and chronological sync history from `N:\AutoScaling_MatLab\.antigravity_md\` (synchronized with **Gemini App — `AutoScaling_project`**).
- **Repository documentation (consult before making edits):**
  - **`README.md`:** per-script inventory and functional descriptions for the MATLAB modules in the repository root.
  - **`CORRELATION.md`:** dedicated documentation for standalone `foF2` (U-Net vs. POLAN) correlation and distribution diagnostics (`cadi_analyze_annual_stats_correlation.m`, `run_cadi_analyze_annual_stats_correlation.m`).
- **Project tracks:**
  - **(a) Vertical CADI ionogram autoscaling pipeline:** 5-stage pipeline (`cadi_stage1..5_*.m`, `cadi_run_pipeline.m`), multi-variant U-Net trace segmentation (operational baseline `3ch_noisy_only` plus comparison/experimental variants including `center`-mask runs), POLAN true-height inversion (`polan_fortran_exact.m`), annual statistics/correlation diagnostics, and 6-category QC (`C1–C6`).
  - **(b) Lynn (2018) histogram-based `foF2` estimation:** retained as an inexpensive polarization-based cross-check (`run_cadi_histogram_fof2_eval.m`).
  - **(c) Oblique ionogram ray tracing and profile fitting:** Blissville (NB) – Newton (MA) path (`D = 521.95 km`, `R_E = 6371.2 km`, `is_half_path = true`), including `Method A` warping, vectorized QP-ART (`qp_art_oblique.m`, `fit_qp_profile_to_oblique.m`), synthetic and manual batch validation (`run_qp_synthetic_validation.m`, `run_qp_batch_manual_blissville.m`, `make_step5b_qp_figures.m`), `demo_oblique_qp_vs_polan.m`, and manual scaling (`cadi_interactive_oblique_scaler.m`) on the `testing` branch; future porting to Resolute–Eureka once data arrive.
- Respect existing directory layout, Windows data paths (`N:\...`), coordinate/height/frequency grids, and units; do not invent new file paths or alter input/output schemas unless explicitly requested. Never add legacy archive subfolders such as `2DELETE/` to the MATLAB path (`genpath`), as they contain older copies of pipeline scripts.

## 2. Project Knowledge Base & Staging Folders
- **Project knowledge base (`N:\AutoScaling_MatLab\.antigravity_md\`, synchronized with Gemini App `AutoScaling_project`):**
  - **`ARCHITECTURE_AND_DATA.md`:** pipeline stages, MATLAB R2026b modules/scripts, data formats, grids, units, `f_H`/TEC conventions, and repository/branch conventions (`main` vs. `testing`).
  - **`PHYSICS_NOTES.md`:** physical models, equations, filtering/selection criteria, standardized ground-level `f_H` (`h = 0 km`) notation, solar-minimum 2009 threshold findings, and physical interpretation of artifacts and offsets.
  - **`CURRENT_STATUS_AND_TODO.md`:** Stage 1 completion baseline, known report formatting/alignment defects to polish, and active Stage 2 backlog (Tasks 3.1c–d, 3.2d, 3.3d toward the Final Report, deadline March 15, 2027).
  - **`SYNC_LOG.md`:** chronological sync log across physics, code/data, and report/presentation updates.
- **Antigravity staging, downloads & handoff folders (`N:\Antigravity_Data` and `N:\Antigravity_Download`):**
  - `N:\Antigravity_Data` is reserved for shared `.mat` inspection samples, downloads/exports, and (when requested) structured Markdown handoffs (`N:\Antigravity_Data\handoffs\YYYY-MM-DD_<topic>.md`) prepared for Gemini App via the workspace `sync-gemini-md` skill (`.agents/skills/sync-gemini-md/SKILL.md`).
  - Binary `.mat` files cannot be read directly as text; inspect them via MATLAB R2026b (`matlab -batch`) in read-only mode when requested.
- **Strict read-only default:** Do **not** create, modify, move, or delete any files inside `N:\AutoScaling_MatLab\.antigravity_md\`, `N:\Antigravity_Data`, or `N:\Antigravity_Download` unless explicitly instructed by the user in the current turn.

## 3. Protected / Stable Modules & Scientific Wording
- Treat the Stage 1 validated vertical CADI pipeline (5 stages, trained U-Net weights/artifacts, `polan_fortran_exact.m`) and the Lynn (2018) histogram `foF2` method as settled baselines.
- Do **not** modify working vertical pipeline scripts, trained model weights/artifacts, or unrelated modules when working on oblique ionogram (`Blissville–Newton`) or Stage 2 tasks unless explicitly instructed.
- **Known Stage 2 alignment items (do not silently alter without instruction):**
  - Script-naming mismatch in docs: `cadi_compare_with_david.m` / `run_cadi_compare_with_david.m` (Section 3.5.1) vs. `cadi_compare_with_david_mat.m` (Appendix A).
  - TEC scaling consistency: verify `0.00124` (TECU) alignment between `compare_pipeline_vs_david.m` and `cadi_analyze_annual_stats.m` (legacy `0.0124` bug existed only in deprecated `plot_david_annual_stats.m`).
  - `f_H` ground reference (`h = 0 km`): `run_cadi_histogram_fof2_eval.m` uses an internal `fH_map` (default `1.56 MHz`), planned to be coupled to `CADI_site_mtrx.m`.
- Clearly distinguish confirmed results from hypotheses, approximations, or open issues. Maintain measured scientific wording (e.g., avoid claiming Lynn 2018 "failed on unfiltered data"; note degraded accuracy/outliers instead).

## 4. Local Edits, Diffs, and Git Discipline
- Make edits strictly in the local workspace (`n:\AutoScaling_MatLab`); do not touch remote resources or external services autonomously.
- When adding or modifying MATLAB scripts, keep `README.md` (or `CORRELATION.md` for `foF2` correlation diagnostics) updated when requested.
- **Code review workflow:** Summarize key changes concisely in chat so I can review diffs in the Side Panel (`Ctrl+Shift+B`) before running or committing in MATLAB/GitKraken.
- **Git safety:** Never run `git commit`, `git push`, branch switches, or destructive Git operations autonomously. All version control operations to GitHub (`ChaCha1967/AutoScaling_MatLab`) are performed manually (via GitKraken or explicit confirmation).

## 5. MATLAB R2026b (Windows 11) Execution Rules
- **Headless verification (`-batch`):** Use `matlab -batch "..."` in the terminal for quick syntax/`checkcode` checks, unit tests, and inspecting `.mat` file metadata/variables (e.g., `matlab -batch "whos('-file', 'path/to/file.mat')"`). Keep printed output concise (dimensions, classes, `NaN` counts, `min`/`max`) — never dump full arrays to stdout. *(Note: On Windows, `matlab -batch` requires running outside the sandbox because MATLAB needs the `USERPROFILE` environment variable for its R2026b preferences folder.)*
- **Long-running & GPU jobs:** Do **not** autonomously launch multi-hour training runs, full-year batch reprocessing, or scripts that overwrite production `.mat` archives. Prepare or edit the code and ask for confirmation before running heavy jobs.
- **GUI & interactive scripts:** Do **not** invoke interactive/GUI tools (such as `cadi_interactive_oblique_scaler.m` or `cadi_visualize_from_mat_single.m`) or scripts requiring manual figure inspection/zoom via `matlab -batch`. Edit the `.m` files and report that they are ready to run manually in the MATLAB R2026b IDE.
- **File locking / MATLAB IDE coordination:** Assume I may have the repository open in the MATLAB R2026b IDE. Only modify the specific `.m` files requested, and avoid renaming or moving files referenced by MATLAB path/scripts without explicit instruction.
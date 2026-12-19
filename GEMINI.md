# GEMINI.md — Agent Guidelines for AutoScaling_MatLab

## 1. Environment, Stack, and Project Reference
- **Primary stack:** MATLAB R2026b on Windows 11 (with GPU acceleration where configured) and Python supporting scripts.
- **Stage status:** Stage 1 (`AutoScaling_PreliminaryReport_final.pdf`, 83 pages including Appendix A from p. 69) was submitted on **December 15, 2026**. Current focus is **Stage 2**: presentation deck preparation (`AutoScaling_Presentation_PowerPoint_Comments.pdf`), post-submission supervisor notes, and Tasks 3.1c–d, 3.2d, and 3.3d toward the **Final Report (deadline: March 15, 2027)**.
- Always consult `README.md` in the repository root and the project documentation before making edits. Use the attached project files by role:
  - **`ARCHITECTURE_AND_DATA.md`:** pipeline stages, MATLAB R2026b modules/scripts, data formats, grids, units, `f_H`/TEC conventions, and repository/branch conventions (`main` vs. `testing`).
  - **`PHYSICS_NOTES.md`:** physical models, equations, filtering/selection criteria, standardized ground-level `f_H` notation, solar-minimum 2009 threshold findings, and interpretation of artifacts and model differences.
  - **`CURRENT_STATUS_AND_TODO.md`:** Stage 1 completion baseline, known PDF/formatting defects to polish, Stage 2 backlog, priorities, and open risks.
  - **`SYNC_LOG.md`:** chronological links across physics, code/data, and report/presentation updates.
- Respect existing directory layout, data paths, coordinate/height/frequency grids, and units; do not invent new file paths or alter input/output schemas unless explicitly requested.
- **Project tracks:**
  - **(a) Vertical CADI ionogram autoscaling pipeline:** 5 stages, 6 trained U-Net models (operational `3ch_noisy_only`), POLAN true-height inversion (`polan_fortran_exact.m`), and 6-category QC (`C1–C6`).
  - **(b) Lynn (2018) histogram-based `foF2` estimation:** retained as an inexpensive cross-check (`run_cadi_histogram_fof2_eval.m`).
  - **(c) Oblique ionogram ray tracing and profile fitting:** Blissville (NB) – Newton (MA) path (`D = 521.95 km`, `R_E = 6371.2 km`, `is_half_path = true`), including `qp_art_oblique.m`, `fit_qp_profile_to_oblique.m`, `run_qp_synthetic_validation.m`, `demo_oblique_qp_vs_polan.m`, and manual scaling in `cadi_interactive_oblique_scaler.m` on the `testing` branch; future porting to Resolute–Eureka once data arrive.

### 2. External Reference & Data Folders (Outside Repository Root)
- **Project documentation (Google Drive, offline-synced):** `I:\My Drive\GEMINI\MD`
  - Contains the active baseline files: `ARCHITECTURE_AND_DATA.md`, `PHYSICS_NOTES.md`, `CURRENT_STATUS_AND_TODO.md`, and `SYNC_LOG.md`.
  - Treat these files as the primary read-only reference for project architecture, physics notes, status, and sync history before planning or editing scripts.
- **Antigravity workspace / staging data folder (Google Drive, offline-synced):** `I:\My Drive\GEMINI\ANTIGRAVITY`
  - Reserved for shared `.md` references, exports, and future `.mat` data files/handoffs.
  - Note: Binary `.mat` files cannot be read directly as text; inspect them via MATLAB R2026b scripts in read-only mode when requested.
- Do not modify, move, or delete files inside `I:\My Drive\GEMINI\MD` or `I:\My Drive\GEMINI\ANTIGRAVITY` unless explicitly instructed.

## 3. Protected / Stable Modules (Do Not Modify Without Explicit Instruction)
- Treat the Stage 1 validated vertical CADI pipeline (5 stages, trained U-Net weights/artifacts, POLAN inversion) and the Lynn (2018) histogram `foF2` method as settled baselines.
- Do NOT modify working vertical pipeline scripts, trained model weights/artifacts, or unrelated modules when working on oblique ionogram (`Blissville–Newton`) or Stage 2 tasks unless explicitly instructed.
- **Known Stage 2 alignment items (do not silently alter without instruction):**
  - Script-naming mismatch in docs: `cadi_compare_with_david.m` / `run_cadi_compare_with_david.m` (Section 3.5.1) vs. `cadi_compare_with_david_mat.m` (Appendix A).
  - TEC scaling consistency: verify `0.00124` (TECU) alignment between `compare_pipeline_vs_david.m` and `cadi_analyze_annual_stats.m` (legacy `0.0124` bug existed only in deprecated `plot_david_annual_stats.m`).
  - `f_H` ground reference (`h = 0 km`): `run_cadi_histogram_fof2_eval.m` uses an internal `fH_map` (default `1.56 MHz`), planned to be coupled to `CADI_site_mtrx.m`.
- Clearly distinguish confirmed results from hypotheses, approximations, or open issues. Maintain measured wording (e.g., avoid claiming Lynn 2018 "failed on unfiltered data"; note degraded accuracy/outliers instead).

## 4. Local Edits, Diffs, and Git Discipline
- Make edits strictly in the local workspace; do not touch remote resources or external services autonomously.
- **Code review workflow:** Summarize key changes concisely in chat so I can review diffs in the Side Panel (`Ctrl+Shift+B`) before running or committing in MATLAB/GitKraken.
- **Git safety:** Never run `git commit`, `git push`, branch switches, or destructive Git operations autonomously. All version control operations to GitHub (`ChaCha1967/AutoScaling_MatLab`) are performed manually (via GitKraken or explicit confirmation).

## 5. MATLAB Environment & Execution Rules
- **Headless verification (`-batch`):** Use `matlab -batch "..."` in the terminal for quick syntax checks, unit tests, and inspecting `.mat` file metadata/variables (e.g., `matlab -batch "whos('-file', 'path/to/file.mat')"`). Always keep printed output concise (dimensions, classes, `NaN` counts, `min`/`max`)—never dump full arrays to stdout.
- **Long-running & GPU jobs:** Do **not** autonomously launch multi-hour training runs, full-year batch reprocessing, or scripts that overwrite production `.mat` archives. Prepare or edit the code and ask for confirmation before running heavy jobs.
- **GUI & interactive scripts:** Do **not** invoke interactive/GUI tools (such as `cadi_interactive_oblique_scaler.m`) or scripts requiring manual figure inspection/zoom via `matlab -batch`. Edit the `.m` files and report that they are ready to run manually in the MATLAB IDE.
- **File locking / coordination:** Assume I may have the repository open in the MATLAB IDE. Only modify the specific `.m` files requested, and avoid renaming or moving files referenced by MATLAB path/scripts without explicit instruction.
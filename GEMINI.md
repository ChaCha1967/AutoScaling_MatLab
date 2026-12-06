# GEMINI.md — Agent Guidelines for AutoScaling_MatLab

## 1. Environment, Stack, and Project Reference
- Primary stack: MATLAB R2026b (with GPU acceleration where configured) and Python supporting scripts.
- Always consult `README.md` in the repository root and project documentation (`ARCHITECTURE_AND_DATA.md`, `PHYSICS_NOTES.md`, `CURRENT_STATUS_AND_TODO.md`, `SYNC_LOG.md`) before making edits.
- Respect existing directory layout, data paths, coordinate/height/frequency grids, and units; do not invent new file paths or alter input/output schemas unless explicitly requested.
- Project tracks/subprojects:
  (a) Vertical CADI ionogram autoscaling pipeline (5 stages, U-Net segmentation, POLAN electron-density profile inversion).
  (b) Lynn (2018) histogram-based `foF2` estimation.
  (c) Oblique ionogram ray tracing and profile fitting on the Blissville (NB) – Newton (MA) path (`D ~ 521.95 km`), including `qp_art_oblique.m`, `fit_qp_profile_to_oblique.m`, `demo_oblique_qp_vs_polan.m`, and manual scaling in `cadi_interactive_oblique_scaler.m` on the `testing` branch.

## 2. Protected / Stable Modules (Do Not Modify Without Explicit Instruction)
- Treat the validated vertical CADI autoscaling pipeline (5 stages, U-Net models, POLAN inversion) and the Lynn (2018) histogram `foF2` method as stable baselines for the upcoming report/presentation milestones (December 15, 2026 and March 15, 2027).
- Do NOT modify working vertical pipeline scripts, trained model weights/artifacts, or unrelated modules when working on oblique ionogram (`Blissville–Newton`) tasks unless explicitly instructed.
- Clearly distinguish confirmed results from hypotheses, approximations, or open issues.

## 3. Local Edits, Diffs, and Git Discipline
- Make edits strictly in the local workspace; do not touch remote resources or external services autonomously.
- Always summarize changes clearly and show the diff / modified code sections so changes can be reviewed and tested on real data and plots in MATLAB R2026b.
- NEVER run `git commit`, `git push`, branch switches, or destructive Git operations on your own — all commits and pushes to GitHub (`ChaCha1967/AutoScaling_MatLab`) are performed manually.
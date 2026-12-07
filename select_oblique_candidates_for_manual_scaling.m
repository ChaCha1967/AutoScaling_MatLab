function res = select_oblique_candidates_for_manual_scaling(opts)
% SELECT_OBLIQUE_CANDIDATES_FOR_MANUAL_SCALING Two-stage stratified candidate
% indexing, selection, and copy-out tool for manual scaling and Direct QP-ART
% verification on the Blissville, NB - Newton, MA oblique link.
%
% Strictly READ-ONLY on source archives (copyfile only; never moves, renames,
% or modifies files inside source directories).
%
% Data Sources:
%   1. done_legacy  : raw *.mat, *_ion.mat, and *_ion.png colocated inside
%                     YYYY-MM-DD subfolders under opts.src_done_legacy
%                     (default: 'N:\Data_Blissville-Boston\Matlab_data_done').
%   2. not_done_new : raw *.mat inside YYYY-MM-DD subfolders under
%                     opts.src_not_done_raw (excluding 'done'), matched with
%                     *_ion.mat and *_ion.png under opts.src_not_done_ion
%                     (default: '...\Matlab_data_not_done' and '...\done').
%
% Stratification (4 Seasons x 3 UT Time Slots = 12 Categories):
%   - Seasons  : Winter (Dec-Feb), Spring (Mar-May), Summer (Jun-Aug), Autumn (Sep-Nov)
%   - UT slots : configurable via opts.ut_edges (default: [0, 8, 16, 24] ->
%                UT00_08 [00:00-07:59], UT08_16 [08:00-15:59], UT16_24 [16:00-23:59])
%
% Two-Stage Workflow:
%   Stage 1 (opts.run_stage1 = true):
%     Scans both sources, deduplicates by session_id (YYYYMMDD_HHMMSS), checks
%     full triplet availability (*.mat, *_ion.mat, *_ion.png), computes
%     lightweight signal metrics from pwr/freq/hght and auxiliary flags from
%     common *_ion.mat fields (never requiring pwr_shifted or scaled_cadi_shifted),
%     and saves candidates_index.mat and candidates_index.csv under opts.output_root.
%
%   Stage 2 (opts.run_stage2 = true):
%     Loads/uses the Stage 1 index, filters out clear blackouts/empty noise,
%     selects up to opts.N_target (default 20, range 15-25) sessions per category
%     mixing clean/extended traces with a configurable share (opts.featured_frac)
%     of featured/challenging sessions with valid echoes, spreads picks across
%     distinct days, copies triplets into:
%       <output_root>\<Season>_<UT_slot>\raw\
%       <output_root>\<Season>_<UT_slot>\ion\
%       <output_root>\<Season>_<UT_slot>\png\
%       <output_root>\<Season>_<UT_slot>\manual\   (created empty)
%     and saves selected_manifest.mat and selected_manifest.csv.
%
% Usage Examples:
%   % Full two-stage run (default 20 files/category -> 240 files max):
%   res = select_oblique_candidates_for_manual_scaling();
%
%   % Fast Stage 2 re-selection from saved index with 25 files/category:
%   res = select_oblique_candidates_for_manual_scaling(struct( ...
%       'run_stage1', false, 'N_target', 25));
%
%   % Dry-run (evaluate quotas/table without copying triplets):
%   res = select_oblique_candidates_for_manual_scaling(struct( ...
%       'run_stage1', false, 'dry_run', true));

    if nargin < 1 || isempty(opts)
        opts = struct();
    end

    % =====================================================================
    % 1. CONFIGURABLE PARAMETERS & DEFAULTS
    % =====================================================================
    cfg = struct();

    % Source & destination roots (sources are strictly read-only)
    cfg.src_done_legacy  = 'N:\Data_Blissville-Boston\Matlab_data_done';
    cfg.src_not_done_raw = 'N:\Data_Blissville-Boston\Matlab_data_not_done';
    cfg.src_not_done_ion = 'N:\Data_Blissville-Boston\Matlab_data_not_done\done';
    cfg.output_root      = 'N:\Data_Blissville-Boston\Selected_for_Manual_Scaling';

    % Stage control
    cfg.run_stage1        = true;   % Scan sources & build candidates_index.{mat,csv}
    cfg.run_stage2        = true;   % Select candidates, copy triplets & save manifest
    cfg.dry_run           = false;  % If true, skip creating category folders / copying files
    cfg.overwrite_copies  = false;  % If false, skip copyfile when destination already exists
    cfg.index_file        = '';     % Optional custom path to existing candidates_index.mat
    cfg.max_files_per_day = Inf;    % Cap per day folder (set e.g. 2-3 for fast smoke test)
    cfg.progress_every    = 500;    % Stage 1 progress print interval (files)

    % Stratification: 4 Seasons x 3 UT time slots
    cfg.ut_edges = [0, 8, 16, 24];  % 3 slots: [00-08), [08-16), [16-24) UT

    % Stage 2 selection quotas & diversity
    cfg.N_target       = 20;        % Target sessions per category (recommended 15-25)
    cfg.featured_frac  = 0.20;      % Share of featured/complex valid echoes (e.g. 4 of 20)
    cfg.max_per_day_1  = 1;         % Pass 1 cap per day within each category
    cfg.max_per_day_2  = 2;         % Pass 2 relaxed cap per day if needed

    % Stage 1 physical signal analysis window & thresholds
    cfg.f_min_mhz            = 1.5;   % Minimum oblique frequency (MHz) for F-region metrics
    cfg.h_win_km             = [180.0, 650.0]; % Apparent range window R' (km)
    cfg.active_peak_db       = 8.0;   % Min column peak power (dB) to count as active
    cfg.active_prominence_db = 6.0;   % Min (col_peak - col_median) dB (rejects RFI stripes)
    cfg.freq_gap_thresh_mhz  = 0.50;  % Frequency gap (MHz) considered a break in trace

    % Stage 2 blackout rejection & clean-vs-featured criteria
    cfg.min_valid_peak_db     = 10.0; % Reject clear blackouts / empty noise
    cfg.min_valid_snr_db      = 8.0;
    cfg.min_valid_active_cols = 8;
    cfg.min_valid_run_cols    = 4;
    cfg.min_valid_f_span_mhz  = 0.8;

    cfg.clean_min_active_cols = 18;   % Clean/extended trace thresholds
    cfg.clean_min_run_cols    = 12;
    cfg.clean_min_f_span_mhz  = 2.0;
    cfg.clean_min_snr_db      = 12.0;
    cfg.clean_min_run_frac    = 0.45;
    cfg.clean_max_smooth_km   = 25.0;

    % Apply user overrides
    opt_fields = fieldnames(opts);
    for i = 1:numel(opt_fields)
        cfg.(opt_fields{i}) = opts.(opt_fields{i});
    end

    % Validate UT slot edges (must define 3 contiguous slots covering [0, 24])
    if numel(cfg.ut_edges) ~= 4 || cfg.ut_edges(1) ~= 0 || cfg.ut_edges(end) ~= 24 || any(diff(cfg.ut_edges) <= 0)
        error('select_oblique_candidates_for_manual_scaling:InvalidUTEdges', ...
              'opts.ut_edges must be a 4-element strictly increasing vector from 0 to 24 (e.g. [0 8 16 24]).');
    end

    season_names = {'Winter', 'Spring', 'Summer', 'Autumn'};
    ut_labels    = cell(1, 3);
    for u = 1:3
        ut_labels{u} = sprintf('UT%02d_%02d', cfg.ut_edges(u), cfg.ut_edges(u+1));
    end

    cat_names = cell(12, 1);
    c_idx = 0;
    for s = 1:4
        for u = 1:3
            c_idx = c_idx + 1;
            cat_names{c_idx} = sprintf('%s_%s', season_names{s}, ut_labels{u});
        end
    end

    if ~exist(cfg.output_root, 'dir')
        mkdir(cfg.output_root);
    end

    if isempty(cfg.index_file)
        index_mat_path = fullfile(cfg.output_root, 'candidates_index.mat');
    else
        index_mat_path = cfg.index_file;
    end
    index_csv_path    = fullfile(cfg.output_root, 'candidates_index.csv');
    manifest_mat_path = fullfile(cfg.output_root, 'selected_manifest.mat');
    manifest_csv_path = fullfile(cfg.output_root, 'selected_manifest.csv');

    fprintf('============================================================================================\n');
    fprintf('  OBLIQUE CANDIDATE INDEXING & STRATIFIED SELECTION (BLISSVILLE-NEWTON)\n');
    fprintf('============================================================================================\n');
    fprintf('[CFG] Source 1 (done_legacy)  : %s\n', cfg.src_done_legacy);
    fprintf('[CFG] Source 2 (not_done_new) : raw=%s | ion/png=%s\n', cfg.src_not_done_raw, cfg.src_not_done_ion);
    fprintf('[CFG] Output Root             : %s\n', cfg.output_root);
    fprintf('[CFG] Stages                  : Stage1=%d | Stage2=%d | DryRun=%d | N_target=%d (feat=%.0f%%)\n', ...
            cfg.run_stage1, cfg.run_stage2, cfg.dry_run, cfg.N_target, 100 * cfg.featured_frac);
    fprintf('[CFG] UT Slots                : %s | %s | %s\n', ut_labels{1}, ut_labels{2}, ut_labels{3});

    % =====================================================================
    % 2. STAGE 1 — SCAN BOTH SOURCES & BUILD CANDIDATES INDEX
    % =====================================================================
    if cfg.run_stage1
        t_s1 = tic;
        fprintf('\n[STAGE 1] Scanning source archives for session triplets...\n');

        rec1 = scan_source_done_legacy(cfg.src_done_legacy, cfg.max_files_per_day);
        rec2 = scan_source_not_done_new(cfg.src_not_done_raw, cfg.src_not_done_ion, cfg.max_files_per_day);
        all_rec = [rec1; rec2];

        fprintf('[STAGE 1] Raw scan counts: done_legacy=%d | not_done_new=%d | combined=%d\n', ...
                numel(rec1), numel(rec2), numel(all_rec));

        % Deduplicate by session_id (prefer complete triplet; on tie keep first)
        all_rec = deduplicate_records(all_rec);
        n_total = numel(all_rec);
        n_trip  = sum([all_rec.has_triplet]);
        fprintf('[STAGE 1] After deduplication: %d unique sessions (%d full triplets, %d incomplete)\n', ...
                n_total, n_trip, n_total - n_trip);

        % Compute lightweight physical signal metrics & auxiliary *_ion.mat flags
        T_index = evaluate_all_candidates(all_rec, cfg, season_names, ut_labels);

        fprintf('[STAGE 1] Saving index (%d rows) to:\n  %s\n  %s\n', ...
                height(T_index), index_mat_path, index_csv_path);
        index_meta = struct('created_at', char(datetime('now', 'Format', 'yyyy-MM-dd HH:mm:ss')), ...
                            'cfg', cfg, 'cat_names', {cat_names});
        save(index_mat_path, 'T_index', 'index_meta', '-v7.3');
        writetable(T_index, index_csv_path);
        fprintf('[STAGE 1] Complete in %.1f s.\n', toc(t_s1));
    else
        if ~exist(index_mat_path, 'file')
            error('select_oblique_candidates_for_manual_scaling:IndexMissing', ...
                  'Stage 1 skipped, but index file not found: %s', index_mat_path);
        end
        fprintf('\n[STAGE 1] Skipped — loading cached index: %s\n', index_mat_path);
        loaded  = load(index_mat_path, 'T_index');
        T_index = loaded.T_index;
        % Re-assign UT slots / category names in case opts.ut_edges changed
        T_index = assign_categories_table(T_index, cfg.ut_edges, season_names, ut_labels);
        fprintf('[STAGE 1] Loaded %d indexed sessions.\n', height(T_index));
    end

    % =====================================================================
    % 3. STAGE 2 — STRATIFIED SELECTION & COPY-OUT INTO 12 CATEGORIES
    % =====================================================================
    T_selected = table();
    T_summary  = table();
    copy_stats = struct('copied_files', 0, 'skipped_existing', 0, 'copy_errors', 0);

    if cfg.run_stage2
        t_s2 = tic;
        fprintf('\n[STAGE 2] Selecting up to %d candidates per category across 12 categories...\n', cfg.N_target);

        [T_selected, T_summary] = select_stratified_candidates(T_index, cat_names, cfg);

        if ~cfg.dry_run
            fprintf('[STAGE 2] Copying %d selected triplets into category folders under %s...\n', ...
                    height(T_selected), cfg.output_root);
            [T_selected, copy_stats] = copy_selected_triplets(T_selected, cat_names, cfg);
        else
            fprintf('[STAGE 2] Dry-run enabled: skipping folder creation and file copying.\n');
            T_selected.dst_raw_path    = repmat("", height(T_selected), 1);
            T_selected.dst_ion_path    = repmat("", height(T_selected), 1);
            T_selected.dst_png_path    = repmat("", height(T_selected), 1);
            T_selected.dst_manual_dir  = repmat("", height(T_selected), 1);
        end

        manifest_meta = struct('created_at', char(datetime('now', 'Format', 'yyyy-MM-dd HH:mm:ss')), ...
                               'cfg', cfg, 'copy_stats', copy_stats);
        save(manifest_mat_path, 'T_selected', 'T_summary', 'manifest_meta', '-v7.3');
        writetable(T_selected, manifest_csv_path);

        fprintf('[STAGE 2] Saved manifest:\n  %s\n  %s\n', manifest_mat_path, manifest_csv_path);
        fprintf('[STAGE 2] Complete in %.1f s (copied=%d files, skipped=%d, errors=%d).\n', ...
                toc(t_s2), copy_stats.copied_files, copy_stats.skipped_existing, copy_stats.copy_errors);
    end

    % =====================================================================
    % 4. PRINT COMPACT 12-CATEGORY SUMMARY TABLE
    % =====================================================================
    if ~isempty(T_summary)
        print_summary_table(T_summary, cfg.N_target);
    end

    res = struct( ...
        'cfg',               cfg, ...
        'T_index',           T_index, ...
        'T_selected',        T_selected, ...
        'T_summary',         T_summary, ...
        'copy_stats',        copy_stats, ...
        'index_mat_path',    index_mat_path, ...
        'index_csv_path',    index_csv_path, ...
        'manifest_mat_path', manifest_mat_path, ...
        'manifest_csv_path', manifest_csv_path);
end

% =========================================================================
% SOURCE SCANNERS (STRICTLY READ-ONLY)
% =========================================================================
function rec = scan_source_done_legacy(root_dir, max_per_day)
    rec = empty_scan_record();
    if ~exist(root_dir, 'dir')
        warning('Source 1 (done_legacy) not found: %s', root_dir);
        return;
    end
    dirs = dir(root_dir);
    dirs = dirs([dirs.isdir] & ~ismember({dirs.name}, {'.', '..'}));
    [~, ord] = sort({dirs.name});
    dirs = dirs(ord);

    chunks = {};
    for d = 1:numel(dirs)
        dname = dirs(d).name;
        dfull = fullfile(dirs(d).folder, dname);
        mats  = dir(fullfile(dfull, '*.mat'));
        if isempty(mats), continue; end

        names   = {mats.name};
        is_excl = endsWith(names, {'_ion.mat', '_pol.mat'}, 'IgnoreCase', true) | ...
                  startsWith(names, 'cadi_unet_', 'IgnoreCase', true) | [mats.isdir];
        raw_mats = mats(~is_excl);
        if isempty(raw_mats), continue; end

        [~, ford] = sort({raw_mats.name});
        raw_mats  = raw_mats(ford);
        if isfinite(max_per_day) && numel(raw_mats) > max_per_day
            pick = round(linspace(1, numel(raw_mats), max_per_day));
            raw_mats = raw_mats(pick);
        end

        n_m = numel(raw_mats);
        sub = repmat(empty_scan_record_scalar(), n_m, 1);
        for k = 1:n_m
            [~, base, ~] = fileparts(raw_mats(k).name);
            raw_p = fullfile(dfull, raw_mats(k).name);
            ion_p = fullfile(dfull, [base, '_ion.mat']);
            png_p = fullfile(dfull, [base, '_ion.png']);

            has_raw = raw_mats(k).bytes > 0;
            has_ion = file_nonempty(ion_p);
            has_png = file_nonempty(png_p);

            sub(k).session_id  = string(base);
            sub(k).source_name = "done_legacy";
            sub(k).day_folder  = string(dname);
            sub(k).raw_path    = string(raw_p);
            sub(k).ion_path    = string(ion_p);
            sub(k).png_path    = string(png_p);
            sub(k).has_raw     = has_raw;
            sub(k).has_ion     = has_ion;
            sub(k).has_png     = has_png;
            sub(k).has_triplet = has_raw && has_ion && has_png;
        end
        chunks{end+1, 1} = sub; %#ok<AGROW>
    end
    if ~isempty(chunks)
        rec = vertcat(chunks{:});
    end
end

function rec = scan_source_not_done_new(raw_root, ion_root, max_per_day)
    rec = empty_scan_record();
    if ~exist(raw_root, 'dir')
        warning('Source 2 raw root (not_done_new) not found: %s', raw_root);
        return;
    end
    ion_norm = '';
    if exist(ion_root, 'dir')
        ion_norm = lower(char(java.io.File(ion_root).getCanonicalPath()));
    end

    dirs = dir(raw_root);
    dirs = dirs([dirs.isdir] & ~ismember({dirs.name}, {'.', '..'}));
    [~, ord] = sort({dirs.name});
    dirs = dirs(ord);

    chunks = {};
    for d = 1:numel(dirs)
        dname = dirs(d).name;
        dfull = fullfile(dirs(d).folder, dname);
        dnorm = lower(char(java.io.File(dfull).getCanonicalPath()));

        % Strictly exclude the 'done' output subfolder
        if strcmpi(dname, 'done') || (~isempty(ion_norm) && (strcmp(dnorm, ion_norm) || startsWith(dnorm, [ion_norm, filesep])))
            continue;
        end

        mats = dir(fullfile(dfull, '*.mat'));
        if isempty(mats), continue; end

        names   = {mats.name};
        is_excl = endsWith(names, {'_ion.mat', '_pol.mat'}, 'IgnoreCase', true) | ...
                  startsWith(names, 'cadi_unet_', 'IgnoreCase', true) | [mats.isdir];
        raw_mats = mats(~is_excl);
        if isempty(raw_mats), continue; end

        [~, ford] = sort({raw_mats.name});
        raw_mats  = raw_mats(ford);
        if isfinite(max_per_day) && numel(raw_mats) > max_per_day
            pick = round(linspace(1, numel(raw_mats), max_per_day));
            raw_mats = raw_mats(pick);
        end

        ion_day_dir = fullfile(ion_root, dname);
        n_m = numel(raw_mats);
        sub = repmat(empty_scan_record_scalar(), n_m, 1);
        for k = 1:n_m
            [~, base, ~] = fileparts(raw_mats(k).name);
            raw_p = fullfile(dfull, raw_mats(k).name);
            ion_p = fullfile(ion_day_dir, [base, '_ion.mat']);
            png_p = fullfile(ion_day_dir, [base, '_ion.png']);

            has_raw = raw_mats(k).bytes > 0;
            has_ion = file_nonempty(ion_p);
            has_png = file_nonempty(png_p);

            sub(k).session_id  = string(base);
            sub(k).source_name = "not_done_new";
            sub(k).day_folder  = string(dname);
            sub(k).raw_path    = string(raw_p);
            sub(k).ion_path    = string(ion_p);
            sub(k).png_path    = string(png_p);
            sub(k).has_raw     = has_raw;
            sub(k).has_ion     = has_ion;
            sub(k).has_png     = has_png;
            sub(k).has_triplet = has_raw && has_ion && has_png;
        end
        chunks{end+1, 1} = sub; %#ok<AGROW>
    end
    if ~isempty(chunks)
        rec = vertcat(chunks{:});
    end
end

function rec = deduplicate_records(rec)
    if isempty(rec), return; end
    % Sort so complete triplets come first before unique(..., 'stable')
    trip_flag = double([rec.has_triplet]');
    [~, ord]  = sort(trip_flag, 'descend');
    rec       = rec(ord);
    [~, keep] = unique([rec.session_id]', 'stable');
    rec       = rec(sort(keep));
    % Sort chronologically by session_id
    [~, tord] = sort([rec.session_id]);
    rec       = rec(tord);
end

function tf = file_nonempty(p)
    tf = false;
    if exist(p, 'file') == 2
        d = dir(p);
        tf = ~isempty(d) && d(1).bytes > 0;
    end
end

function s = empty_scan_record_scalar()
    s = struct('session_id', "", 'source_name', "", 'day_folder', "", ...
               'raw_path', "", 'ion_path', "", 'png_path', "", ...
               'has_raw', false, 'has_ion', false, 'has_png', false, 'has_triplet', false);
end

function rec = empty_scan_record()
    rec = repmat(empty_scan_record_scalar(), 0, 1);
end

% =========================================================================
% STAGE 1: SIGNAL & AUXILIARY METRICS EVALUATION
% =========================================================================
function T = evaluate_all_candidates(all_rec, cfg, season_names, ut_labels)
    n = numel(all_rec);

    session_id   = [all_rec.session_id]';
    source_name  = [all_rec.source_name]';
    day_folder   = [all_rec.day_folder]';
    raw_path     = [all_rec.raw_path]';
    ion_path     = [all_rec.ion_path]';
    png_path     = [all_rec.png_path]';
    has_raw      = [all_rec.has_raw]';
    has_ion      = [all_rec.has_ion]';
    has_png      = [all_rec.has_png]';
    has_triplet  = [all_rec.has_triplet]';

    year_val   = nan(n, 1);
    month_val  = nan(n, 1);
    day_val    = nan(n, 1);
    hour_ut    = nan(n, 1);
    ut_str_col = repmat("", n, 1);

    bg_db              = nan(n, 1);
    noise_sigma_db     = nan(n, 1);
    peak_db            = nan(n, 1);
    peak_snr_db        = nan(n, 1);
    peak_snr_z         = nan(n, 1);
    n_freq_win         = zeros(n, 1);
    n_active_cols      = zeros(n, 1);
    active_frac        = zeros(n, 1);
    f_span_mhz         = zeros(n, 1);
    max_run_cols       = zeros(n, 1);
    longest_run_frac   = zeros(n, 1);
    n_freq_gaps        = zeros(n, 1);
    max_freq_gap_mhz   = zeros(n, 1);
    ridge_smoothness_km = nan(n, 1);

    unet_mask_px       = zeros(n, 1);
    unet_max_prob      = nan(n, 1);
    has_unet_mask      = false(n, 1);
    foF2_polan         = nan(n, 1);
    hmF2_polan         = nan(n, 1);
    ScaleHt_polan      = nan(n, 1);
    has_finite_hmF2    = false(n, 1);
    has_finite_ScaleHt = false(n, 1);
    has_valid_polan    = false(n, 1);
    polan_status       = repmat("", n, 1);
    read_ok            = false(n, 1);
    read_err           = repmat("", n, 1);

    t_eval = tic;
    for k = 1:n
        % Parse timestamp from filename first (YYYYMMDD_HHMMSS), then day folder
        [yr, mo, dy, hr, ut_s] = parse_session_datetime(char(session_id(k)), char(day_folder(k)), '');
        year_val(k) = yr; month_val(k) = mo; day_val(k) = dy; hour_ut(k) = hr; ut_str_col(k) = string(ut_s);

        if ~has_triplet(k)
            read_err(k) = "Incomplete triplet";
            continue;
        end

        try
            % Fast single-file partial load of common *_ion.mat fields (no pwr_shifted required)
            w_ion = load_common_ion_fields(char(ion_path(k)), char(raw_path(k)));

            % Backfill timestamp from ut_timestamp if filename/folder parse failed
            if isnan(month_val(k)) || isnan(hour_ut(k))
                [yr, mo, dy, hr, ut_s] = parse_session_datetime(char(session_id(k)), char(day_folder(k)), w_ion.ut_timestamp);
                year_val(k) = yr; month_val(k) = mo; day_val(k) = dy; hour_ut(k) = hr; ut_str_col(k) = string(ut_s);
            elseif ~isempty(w_ion.ut_timestamp)
                ut_str_col(k) = string(w_ion.ut_timestamp);
            end

            % Compute physical signal metrics on raw pwr (with freq, hght)
            m = compute_oblique_signal_metrics(w_ion.pwr, w_ion.freq, w_ion.hght, cfg);

            bg_db(k)               = m.bg_db;
            noise_sigma_db(k)      = m.noise_sigma_db;
            peak_db(k)             = m.peak_db;
            peak_snr_db(k)         = m.peak_snr_db;
            peak_snr_z(k)          = m.peak_snr_z;
            n_freq_win(k)          = m.n_freq_win;
            n_active_cols(k)       = m.n_active_cols;
            active_frac(k)         = m.active_frac;
            f_span_mhz(k)          = m.f_span_mhz;
            max_run_cols(k)        = m.max_run_cols;
            longest_run_frac(k)    = m.longest_run_frac;
            n_freq_gaps(k)         = m.n_freq_gaps;
            max_freq_gap_mhz(k)    = m.max_freq_gap_mhz;
            ridge_smoothness_km(k) = m.ridge_smoothness_km;

            % Auxiliary *_ion.mat flags
            unet_mask_px(k)  = w_ion.unet_mask_px;
            unet_max_prob(k) = w_ion.unet_max_prob;
            has_unet_mask(k) = (w_ion.unet_mask_px >= 5);

            foF2_polan(k)         = w_ion.foF2;
            hmF2_polan(k)         = w_ion.hmF2;
            ScaleHt_polan(k)      = w_ion.H_scale;
            has_finite_hmF2(k)    = isfinite(w_ion.hmF2);
            has_finite_ScaleHt(k) = isfinite(w_ion.H_scale);
            has_valid_polan(k)    = has_finite_hmF2(k) && has_finite_ScaleHt(k) && ...
                                    (w_ion.hmF2 >= 160.0) && (w_ion.hmF2 <= 500.0) && ...
                                    (w_ion.H_scale >= 15.0) && (w_ion.H_scale <= 120.0);
            polan_status(k)       = string(w_ion.polan_status);
            read_ok(k)            = true;

        catch ME
            read_ok(k)  = false;
            read_err(k) = string(sprintf('%s: %s', ME.identifier, ME.message));
        end

        if k == n || mod(k, cfg.progress_every) == 0
            el  = toc(t_eval);
            eta = (el / k) * (n - k);
            fprintf('[STAGE 1] %6d / %6d (%5.1f%%) | elapsed=%.1fs | ETA=%.1fs\n', ...
                    k, n, 100.0 * k / n, el, eta);
        end
    end

    T = table(session_id, source_name, day_folder, year_val, month_val, day_val, hour_ut, ut_str_col, ...
              has_raw, has_ion, has_png, has_triplet, read_ok, read_err, ...
              bg_db, noise_sigma_db, peak_db, peak_snr_db, peak_snr_z, ...
              n_freq_win, n_active_cols, active_frac, f_span_mhz, ...
              max_run_cols, longest_run_frac, n_freq_gaps, max_freq_gap_mhz, ridge_smoothness_km, ...
              unet_mask_px, unet_max_prob, has_unet_mask, ...
              foF2_polan, hmF2_polan, ScaleHt_polan, has_finite_hmF2, has_finite_ScaleHt, has_valid_polan, polan_status, ...
              raw_path, ion_path, png_path);

    T = assign_categories_table(T, cfg.ut_edges, season_names, ut_labels);
end

function w = load_common_ion_fields(ion_path, raw_path)
    % Load only common fields present across both done_legacy and not_done_new
    % (never requests pwr_shifted or scaled_cadi_shifted)
    warn_state = warning('off', 'MATLAB:load:variableNotFound');
    cleanup_w  = onCleanup(@() warning(warn_state));

    S = load(ion_path, 'pwr', 'freq', 'hght', 'real_profile', 'unet_mask', 'unet_prob', 'ut_timestamp');

    % Fallback to raw *.mat if any raw signal array was omitted in *_ion.mat
    if ~all(isfield(S, {'pwr', 'freq', 'hght'}))
        R = load(raw_path, 'pwr', 'freq', 'hght');
        if ~isfield(S, 'pwr')  && isfield(R, 'pwr'),  S.pwr  = R.pwr;  end
        if ~isfield(S, 'freq') && isfield(R, 'freq'), S.freq = R.freq; end
        if ~isfield(S, 'hght') && isfield(R, 'hght'), S.hght = R.hght; end
    end
    if ~all(isfield(S, {'pwr', 'freq', 'hght'}))
        error('select_oblique_candidates_for_manual_scaling:MissingSignalArrays', ...
              'Missing pwr/freq/hght in both ion and raw MAT files.');
    end

    w = struct();
    w.pwr  = S.pwr;
    w.freq = S.freq;
    w.hght = S.hght;

    if isfield(S, 'ut_timestamp') && ~isempty(S.ut_timestamp)
        w.ut_timestamp = char(string(S.ut_timestamp));
    else
        w.ut_timestamp = '';
    end

    if isfield(S, 'unet_mask') && ~isempty(S.unet_mask)
        w.unet_mask_px = nnz(S.unet_mask);
    else
        w.unet_mask_px = 0;
    end

    if isfield(S, 'unet_prob') && ~isempty(S.unet_prob)
        w.unet_max_prob = double(max(S.unet_prob(:), [], 'omitnan'));
    else
        w.unet_max_prob = NaN;
    end

    w.foF2 = NaN; w.hmF2 = NaN; w.H_scale = NaN; w.polan_status = '';
    if isfield(S, 'real_profile') && isstruct(S.real_profile)
        rp = S.real_profile;
        if isfield(rp, 'foF2')    && ~isempty(rp.foF2),    w.foF2    = double(rp.foF2(1));    end
        if isfield(rp, 'hmF2')    && ~isempty(rp.hmF2),    w.hmF2    = double(rp.hmF2(1));    end
        if isfield(rp, 'H_scale') && ~isempty(rp.H_scale), w.H_scale = double(rp.H_scale(1)); end
        if isfield(rp, 'status')  && ~isempty(rp.status),  w.polan_status = char(string(rp.status)); end
    end
end

function m = compute_oblique_signal_metrics(pwr_in, freq_in, hght_in, cfg)
    f = double(freq_in(:)');
    if max(f) > 1e4
        f = f / 1e6;
    end
    h = double(hght_in(:));
    P = double(pwr_in);

    if size(P, 1) ~= numel(h) || size(P, 2) ~= numel(f)
        if size(P, 1) == numel(f) && size(P, 2) == numel(h)
            P = P.';
        else
            error('select_oblique_candidates_for_manual_scaling:DimMismatch', ...
                  'pwr [%dx%d] mismatch with hght (%d) x freq (%d).', ...
                  size(P, 1), size(P, 2), numel(h), numel(f));
        end
    end

    % Restrict to physical F-region apparent range and frequency window
    h_mask = (h >= cfg.h_win_km(1)) & (h <= cfg.h_win_km(2));
    f_mask = (f >= cfg.f_min_mhz);
    if ~any(h_mask), h_mask = true(size(h)); end
    if ~any(f_mask), f_mask = true(size(f)); end

    P_win = P(h_mask, f_mask);
    h_win = h(h_mask);
    f_win = f(f_mask);
    P_pos = max(0.0, P_win);

    vals = P_win(~isnan(P_win));
    if isempty(vals)
        m = struct('bg_db', NaN, 'noise_sigma_db', NaN, 'peak_db', 0, 'peak_snr_db', 0, 'peak_snr_z', 0, ...
                   'n_freq_win', numel(f_win), 'n_active_cols', 0, 'active_frac', 0, 'f_span_mhz', 0, ...
                   'max_run_cols', 0, 'longest_run_frac', 0, 'n_freq_gaps', 0, 'max_freq_gap_mhz', 0, ...
                   'ridge_smoothness_km', NaN);
        return;
    end

    bg    = median(vals);
    mad_p = median(abs(vals - bg));
    sigma = max(0.5, 1.4826 * mad_p);
    p995  = prctile(vals, 99.5);
    pk_db = max(P_pos(:), [], 'omitnan');
    if isempty(pk_db) || isnan(pk_db), pk_db = 0.0; end

    % Per-column active echo check (column prominence suppresses vertical RFI stripes)
    [col_pk, col_row] = max(P_pos, [], 1, 'omitnan');
    col_med   = median(P_pos, 1, 'omitnan');
    is_active = (col_pk >= cfg.active_peak_db) & ((col_pk - col_med) >= cfg.active_prominence_db);

    n_f   = numel(f_win);
    n_act = sum(is_active);
    act_f = f_win(is_active);
    act_h = h_win(col_row(is_active));

    if n_act >= 2
        f_span = act_f(end) - act_f(1);
        df     = diff(act_f);
        gaps   = df > cfg.freq_gap_thresh_mhz;
        n_gaps = sum(gaps);
        max_g  = max(df);

        % Longest contiguous frequency run (broken by gaps > freq_gap_thresh_mhz)
        brk     = [0, find(gaps), n_act];
        run_len = diff(brk);
        max_run = max(run_len);

        % Median step in ridge range along active columns
        smooth_km = median(abs(diff(act_h)));
    elseif n_act == 1
        f_span = 0.0; n_gaps = 0; max_g = 0.0; max_run = 1; smooth_km = NaN;
    else
        f_span = 0.0; n_gaps = 0; max_g = 0.0; max_run = 0; smooth_km = NaN;
    end

    m = struct();
    m.bg_db               = bg;
    m.noise_sigma_db      = sigma;
    m.peak_db             = pk_db;
    m.peak_snr_db         = pk_db - max(0.0, bg);
    m.peak_snr_z          = (p995 - bg) / sigma;
    m.n_freq_win          = n_f;
    m.n_active_cols       = n_act;
    m.active_frac         = n_act / max(1, n_f);
    m.f_span_mhz          = f_span;
    m.max_run_cols        = max_run;
    m.longest_run_frac    = max_run / max(1, n_act);
    m.n_freq_gaps         = n_gaps;
    m.max_freq_gap_mhz    = max_g;
    m.ridge_smoothness_km = smooth_km;
end

function [yr, mo, dy, hr, ut_s] = parse_session_datetime(base_name, day_folder, ut_timestamp)
    yr = NaN; mo = NaN; dy = NaN; hr = NaN; ut_s = '';

    tok = regexp(base_name, '(\d{4})(\d{2})(\d{2})_(\d{2})(\d{2})(\d{2})', 'tokens', 'once');
    if ~isempty(tok)
        yr = str2double(tok{1}); mo = str2double(tok{2}); dy = str2double(tok{3});
        hr = str2double(tok{4}) + str2double(tok{5})/60 + str2double(tok{6})/3600;
        ut_s = sprintf('%s-%s-%s %s:%s:%s UT', tok{1}, tok{2}, tok{3}, tok{4}, tok{5}, tok{6});
        return;
    end

    if ~isempty(ut_timestamp)
        tok2 = regexp(ut_timestamp, '(\d{4})-(\d{2})-(\d{2})\s+(\d{2}):(\d{2}):(\d{2})', 'tokens', 'once');
        if ~isempty(tok2)
            yr = str2double(tok2{1}); mo = str2double(tok2{2}); dy = str2double(tok2{3});
            hr = str2double(tok2{4}) + str2double(tok2{5})/60 + str2double(tok2{6})/3600;
            ut_s = ut_timestamp;
            return;
        end
    end

    tok3 = regexp(day_folder, '(\d{4})-(\d{2})-(\d{2})', 'tokens', 'once');
    if ~isempty(tok3)
        yr = str2double(tok3{1}); mo = str2double(tok3{2}); dy = str2double(tok3{3});
    end
end

function T = assign_categories_table(T, ut_edges, season_names, ut_labels)
    n = height(T);
    season   = repmat("", n, 1);
    ut_slot  = repmat("", n, 1);
    category = repmat("", n, 1);

    for k = 1:n
        mo = T.month_val(k);
        hr = T.hour_ut(k);
        if isnan(mo) || isnan(hr)
            continue;
        end
        if ismember(mo, [12, 1, 2])
            s_idx = 1; % Winter
        elseif ismember(mo, [3, 4, 5])
            s_idx = 2; % Spring
        elseif ismember(mo, [6, 7, 8])
            s_idx = 3; % Summer
        else
            s_idx = 4; % Autumn
        end

        u_idx = find(hr >= ut_edges(1:3) & hr < ut_edges(2:4), 1, 'first');
        if isempty(u_idx) && hr >= ut_edges(3) && hr <= 24.0
            u_idx = 3;
        end
        if isempty(u_idx)
            continue;
        end

        season(k)   = string(season_names{s_idx});
        ut_slot(k)  = string(ut_labels{u_idx});
        category(k) = season(k) + "_" + ut_slot(k);
    end

    T.season   = season;
    T.ut_slot  = ut_slot;
    T.category = category;
end

% =========================================================================
% STAGE 2: STRATIFIED CANDIDATE SELECTION & COPY-OUT
% =========================================================================
function [T_sel, T_sum] = select_stratified_candidates(T_idx, cat_names, cfg)
    % Valid non-blackout echo gate
    is_valid_echo = T_idx.has_triplet & T_idx.read_ok & ...
                    (T_idx.peak_db >= cfg.min_valid_peak_db) & ...
                    (T_idx.peak_snr_db >= cfg.min_valid_snr_db) & ...
                    (T_idx.n_active_cols >= cfg.min_valid_active_cols) & ...
                    (T_idx.max_run_cols >= cfg.min_valid_run_cols) & ...
                    (T_idx.f_span_mhz >= cfg.min_valid_f_span_mhz);

    smooth_ok = isnan(T_idx.ridge_smoothness_km) | (T_idx.ridge_smoothness_km <= cfg.clean_max_smooth_km);

    is_clean_cand = is_valid_echo & ...
                    (T_idx.n_active_cols >= cfg.clean_min_active_cols) & ...
                    (T_idx.max_run_cols >= cfg.clean_min_run_cols) & ...
                    (T_idx.f_span_mhz >= cfg.clean_min_f_span_mhz) & ...
                    (T_idx.peak_snr_db >= cfg.clean_min_snr_db) & ...
                    (T_idx.longest_run_frac >= cfg.clean_min_run_frac) & ...
                    (T_idx.has_valid_polan | (T_idx.has_unet_mask & smooth_ok));

    is_featured_cand = is_valid_echo & ( ...
                       (T_idx.n_freq_gaps >= 1) | ...
                       (T_idx.longest_run_frac < 0.70) | ...
                       (~T_idx.has_valid_polan & T_idx.peak_snr_db >= 12.0 & T_idx.n_active_cols >= 12));

    % Clean quality score (higher = cleaner, more extended, better-behaved 1F trace)
    sm_pen = min(40.0, fillmissing(T_idx.ridge_smoothness_km, 'constant', 15.0)) / 40.0;
    clean_score = 2.0 .* min(T_idx.f_span_mhz, 8.0) / 8.0 + ...
                  1.5 .* min(T_idx.peak_snr_db, 28.0) / 28.0 + ...
                  1.5 .* T_idx.longest_run_frac + ...
                  1.0 .* min(T_idx.max_run_cols, 50.0) / 50.0 + ...
                  0.8 .* double(T_idx.has_valid_polan) + ...
                  0.4 .* double(T_idx.has_unet_mask) - ...
                  0.6 .* sm_pen;

    % Featured quality score (strong real echo with interesting structure/breaks)
    feat_score = 1.8 .* min(T_idx.peak_snr_db, 28.0) / 28.0 + ...
                 1.4 .* min(T_idx.n_active_cols, 45.0) / 45.0 + ...
                 1.0 .* min(T_idx.f_span_mhz, 7.0) / 7.0 + ...
                 0.6 .* double(T_idx.n_freq_gaps >= 1) + ...
                 0.5 .* double(~T_idx.has_valid_polan);

    T_idx.is_valid_echo = is_valid_echo;
    T_idx.clean_score   = clean_score;
    T_idx.feat_score    = feat_score;

    n_cats      = numel(cat_names);
    sel_chunks  = {};

    sum_cat      = strings(n_cats, 1);
    sum_total    = zeros(n_cats, 1);
    sum_triplets = zeros(n_cats, 1);
    sum_valid    = zeros(n_cats, 1);
    sum_selected = zeros(n_cats, 1);
    sum_clean    = zeros(n_cats, 1);
    sum_feat     = zeros(n_cats, 1);
    sum_src1     = zeros(n_cats, 1);
    sum_src2     = zeros(n_cats, 1);
    sum_short    = false(n_cats, 1);

    n_feat_quota  = max(0, min(cfg.N_target, round(cfg.N_target * cfg.featured_frac)));
    n_clean_quota = cfg.N_target - n_feat_quota;

    for c = 1:n_cats
        cname  = string(cat_names{c});
        in_cat = (T_idx.category == cname);

        idx_all   = find(in_cat);
        idx_trip  = find(in_cat & T_idx.has_triplet);
        idx_valid = find(in_cat & is_valid_echo);

        % 1) Pick clean/extended traces up to n_clean_quota with day diversity
        pool_clean = find(in_cat & is_clean_cand);
        pick_clean = pick_diverse_top(pool_clean, clean_score(pool_clean), T_idx.day_folder(pool_clean), ...
                                      n_clean_quota, cfg.max_per_day_1, cfg.max_per_day_2, []);

        % 2) Pick featured/complex valid-echo sessions up to n_feat_quota
        pool_feat = setdiff(find(in_cat & is_featured_cand), pick_clean, 'stable');
        used_days = T_idx.day_folder(pick_clean);
        pick_feat = pick_diverse_top(pool_feat, feat_score(pool_feat), T_idx.day_folder(pool_feat), ...
                                     n_feat_quota, cfg.max_per_day_1, cfg.max_per_day_2, used_days);

        picked_ids   = [pick_clean; pick_feat];
        picked_tiers = [repmat("clean", numel(pick_clean), 1); repmat("featured", numel(pick_feat), 1)];

        % 3) Backfill up to N_target if either pool was short (clean first, then any valid)
        need_more = cfg.N_target - numel(picked_ids);
        if need_more > 0
            rem_clean = setdiff(pool_clean, picked_ids, 'stable');
            extra_c   = pick_diverse_top(rem_clean, clean_score(rem_clean), T_idx.day_folder(rem_clean), ...
                                         need_more, cfg.max_per_day_1, cfg.max_per_day_2, T_idx.day_folder(picked_ids));
            picked_ids   = [picked_ids; extra_c]; %#ok<AGROW>
            picked_tiers = [picked_tiers; repmat("clean", numel(extra_c), 1)]; %#ok<AGROW>
        end

        need_more = cfg.N_target - numel(picked_ids);
        if need_more > 0
            rem_valid = setdiff(idx_valid, picked_ids, 'stable');
            extra_v   = pick_diverse_top(rem_valid, clean_score(rem_valid), T_idx.day_folder(rem_valid), ...
                                         need_more, cfg.max_per_day_1, cfg.max_per_day_2, T_idx.day_folder(picked_ids));
            picked_ids   = [picked_ids; extra_v]; %#ok<AGROW>
            picked_tiers = [picked_tiers; repmat("valid_backfill", numel(extra_v), 1)]; %#ok<AGROW>
        end

        if ~isempty(picked_ids)
            sub_t = T_idx(picked_ids, :);
            sub_t.selection_tier  = picked_tiers;
            sub_t.selection_score = clean_score(picked_ids);
            is_f = (picked_tiers == "featured");
            sub_t.selection_score(is_f) = feat_score(picked_ids(is_f));
            [~, s_ord] = sort(sub_t.session_id);
            sub_t = sub_t(s_ord, :);
            sel_chunks{end+1, 1} = sub_t; %#ok<AGROW>

            n_s1 = sum(sub_t.source_name == "done_legacy");
            n_s2 = sum(sub_t.source_name == "not_done_new");
            n_cl = sum(sub_t.selection_tier == "clean");
            n_ft = sum(sub_t.selection_tier ~= "clean");
        else
            n_s1 = 0; n_s2 = 0; n_cl = 0; n_ft = 0;
        end

        sum_cat(c)      = cname;
        sum_total(c)    = numel(idx_all);
        sum_triplets(c) = numel(idx_trip);
        sum_valid(c)    = numel(idx_valid);
        sum_selected(c) = numel(picked_ids);
        sum_clean(c)    = n_cl;
        sum_feat(c)     = n_ft;
        sum_src1(c)     = n_s1;
        sum_src2(c)     = n_s2;
        sum_short(c)    = (numel(picked_ids) < cfg.N_target);
    end

    if ~isempty(sel_chunks)
        T_sel = vertcat(sel_chunks{:});
    else
        T_sel = T_idx(1:0, :);
        T_sel.selection_tier  = strings(0, 1);
        T_sel.selection_score = zeros(0, 1);
    end

    T_sum = table(sum_cat, sum_total, sum_triplets, sum_valid, sum_selected, ...
                  sum_clean, sum_feat, sum_src1, sum_src2, sum_short, ...
                  'VariableNames', {'Category', 'TotalFound', 'FullTriplets', 'ValidEcho', ...
                  'Selected', 'CleanSel', 'FeatSel', 'Src_done_legacy', 'Src_not_done_new', 'BelowTarget'});
end

function picked = pick_diverse_top(pool_idx, scores, pool_days, quota, cap1, cap2, init_used_days)
    picked = zeros(0, 1);
    if isempty(pool_idx) || quota <= 0
        return;
    end
    [~, ord]  = sort(scores, 'descend');
    pool_idx  = pool_idx(ord);
    pool_days = pool_days(ord);

    day_counts = containers.Map('KeyType', 'char', 'ValueType', 'double');
    for i = 1:numel(init_used_days)
        dk = char(init_used_days(i));
        if isKey(day_counts, dk), day_counts(dk) = day_counts(dk) + 1; else, day_counts(dk) = 1; end
    end

    caps = [cap1, cap2, Inf];
    taken = false(numel(pool_idx), 1);

    for p = 1:numel(caps)
        cur_cap = caps(p);
        for k = 1:numel(pool_idx)
            if numel(picked) >= quota, break; end
            if taken(k), continue; end
            dk = char(pool_days(k));
            cur_n = 0;
            if isKey(day_counts, dk), cur_n = day_counts(dk); end
            if cur_n < cur_cap
                picked(end+1, 1) = pool_idx(k); %#ok<AGROW>
                taken(k) = true;
                day_counts(dk) = cur_n + 1;
            end
        end
        if numel(picked) >= quota, break; end
    end
end

function [T_sel, stats] = copy_selected_triplets(T_sel, cat_names, cfg)
    % Ensure all 12 category folders + 4 required subfolders exist
    for c = 1:numel(cat_names)
        cdir = fullfile(cfg.output_root, cat_names{c});
        sub_list = {'raw', 'ion', 'png', 'manual'};
        for s = 1:numel(sub_list)
            sdir = fullfile(cdir, sub_list{s});
            if ~exist(sdir, 'dir')
                mkdir(sdir);
            end
        end
    end

    n = height(T_sel);
    dst_raw    = strings(n, 1);
    dst_ion    = strings(n, 1);
    dst_png    = strings(n, 1);
    dst_manual = strings(n, 1);

    n_copied  = 0;
    n_skipped = 0;
    n_errors  = 0;

    for k = 1:n
        cdir = fullfile(cfg.output_root, char(T_sel.category(k)));
        [~, raw_name, raw_ext] = fileparts(char(T_sel.raw_path(k)));
        [~, ion_name, ion_ext] = fileparts(char(T_sel.ion_path(k)));
        [~, png_name, png_ext] = fileparts(char(T_sel.png_path(k)));

        d_raw = fullfile(cdir, 'raw',    [raw_name, raw_ext]);
        d_ion = fullfile(cdir, 'ion',    [ion_name, ion_ext]);
        d_png = fullfile(cdir, 'png',    [png_name, png_ext]);
        d_man = fullfile(cdir, 'manual');

        dst_raw(k)    = string(d_raw);
        dst_ion(k)    = string(d_ion);
        dst_png(k)    = string(d_png);
        dst_manual(k) = string(d_man);

        pairs = {char(T_sel.raw_path(k)), d_raw; ...
                 char(T_sel.ion_path(k)), d_ion; ...
                 char(T_sel.png_path(k)), d_png};

        for p = 1:3
            src_f = pairs{p, 1};
            dst_f = pairs{p, 2};
            if ~cfg.overwrite_copies && file_nonempty(dst_f)
                n_skipped = n_skipped + 1;
                continue;
            end
            try
                [ok, msg] = copyfile(src_f, dst_f);
                if ok
                    n_copied = n_copied + 1;
                else
                    n_errors = n_errors + 1;
                    fprintf('[COPY ERROR] %s -> %s (%s)\n', src_f, dst_f, msg);
                end
            catch ME
                n_errors = n_errors + 1;
                fprintf('[COPY ERROR] %s -> %s (%s)\n', src_f, dst_f, ME.message);
            end
        end
    end

    T_sel.dst_raw_path   = dst_raw;
    T_sel.dst_ion_path   = dst_ion;
    T_sel.dst_png_path   = dst_png;
    T_sel.dst_manual_dir = dst_manual;

    stats = struct('copied_files', n_copied, 'skipped_existing', n_skipped, 'copy_errors', n_errors);
end

function print_summary_table(T_sum, N_target)
    fprintf('\n========================================================================================================\n');
    fprintf('  STRATIFIED SELECTION SUMMARY (Target N = %d per category)\n', N_target);
    fprintf('========================================================================================================\n');
    fprintf('%-16s | %6s | %8s | %6s | %8s | %5s | %4s | %11s | %12s | %s\n', ...
            'Category', 'Found', 'Triplets', 'Valid', 'Selected', 'Clean', 'Feat', 'done_legacy', 'not_done_new', 'Note');
    fprintf('--------------------------------------------------------------------------------------------------------\n');
    for k = 1:height(T_sum)
        note_str = 'OK';
        if T_sum.BelowTarget(k)
            note_str = sprintf('SHORT (<%d)', N_target);
        end
        fprintf('%-16s | %6d | %8d | %6d | %8d | %5d | %4d | %11d | %12d | %s\n', ...
                char(T_sum.Category(k)), T_sum.TotalFound(k), T_sum.FullTriplets(k), ...
                T_sum.ValidEcho(k), T_sum.Selected(k), T_sum.CleanSel(k), T_sum.FeatSel(k), ...
                T_sum.Src_done_legacy(k), T_sum.Src_not_done_new(k), note_str);
    end
    fprintf('--------------------------------------------------------------------------------------------------------\n');
    fprintf('%-16s | %6d | %8d | %6d | %8d | %5d | %4d | %11d | %12d |\n', ...
            'TOTAL', sum(T_sum.TotalFound), sum(T_sum.FullTriplets), sum(T_sum.ValidEcho), ...
            sum(T_sum.Selected), sum(T_sum.CleanSel), sum(T_sum.FeatSel), ...
            sum(T_sum.Src_done_legacy), sum(T_sum.Src_not_done_new));
    fprintf('========================================================================================================\n');
end

function batch_res = run_qp_batch_manual_blissville(opts)
% RUN_QP_BATCH_MANUAL_BLISSVILLE Step 5A batch runner evaluating Direct QP-ART
% (fit_qp_profile_to_oblique.m + qp_art_oblique.m) across manually scaled
% Blissville, NB - Newton, MA oblique ionograms (*_ion.mat) in category raw\
% and raw_bad\ folders.
%
% Strictly read-only on source *_ion.mat / *.mat files; writes all summary
% outputs (.mat, .csv, optional .log) to opts.output_dir.
%
% Usage:
%   % Full Step 5A batch (all ~131 raw + deterministic 25-file raw_bad subset):
%   batch_res = run_qp_batch_manual_blissville();
%
%   % Custom options (e.g., 5-session smoke test):
%   batch_res = run_qp_batch_manual_blissville(struct( ...
%       'max_raw', 3, 'max_raw_bad', 2, 'enable_diary', false));
%
% Key Configurable Options (opts struct):
%   .root_dir       : Root of Selected_for_Manual_Scaling
%                     (default: 'N:\Data_Blissville-Boston\Selected_for_Manual_Scaling')
%   .output_dir     : Dedicated output directory for results
%                     (default: 'N:\Data_Blissville-Boston\QP_ART_Manual_Validation')
%   .max_raw        : Max sessions from raw\ folders (default = Inf -> all ~131)
%   .max_raw_bad    : Max sessions from raw_bad\ folders via deterministic
%                     stratified sampling across categories (default = 25; Inf = all)
%   .trace_source   : 'dense' (default, scaled_oblique.f_ob_mhz/R_ob_km),
%                     'cadi' (f_ob_cadi_mhz/R_ob_cadi_km), or
%                     'clicks' (f_ob_clicks_mhz/R_ob_clicks_km)
%   .mof_mode       : 'free' (default, MOF_obs = []), 'trace_max' (max lower-ray f_ob),
%                     or 'trace_max_plus' (max lower-ray f_ob + mof_offset_mhz)
%   .mof_offset_mhz : Offset (MHz) for 'trace_max_plus' (default = 0.12)
%   .f_min_F2       : Optional minimum oblique frequency (MHz), default = 0.5
%   .D_km           : Great-circle ground distance (km), default = 521.95
%   .R_E            : Mean Earth radius (km), default = 6371.2
%   .is_half_path   : Logical flag (default = true -> R' = P'/2)
%   .enable_diary   : Save console log inside output_dir (default = true)

    if nargin < 1 || isempty(opts)
        opts = struct();
    end

    % =====================================================================
    % 1. CONFIGURATION & DEFAULTS
    % =====================================================================
    cfg = struct();
    cfg.root_dir       = 'N:\Data_Blissville-Boston\Selected_for_Manual_Scaling';
    cfg.output_dir     = 'N:\Data_Blissville-Boston\QP_ART_Manual_Validation';
    cfg.max_raw        = Inf;
    cfg.max_raw_bad    = 25;
    cfg.trace_source   = 'dense';
    cfg.mof_mode       = 'free';
    cfg.mof_offset_mhz = 0.12;
    cfg.f_min_F2       = 0.5;
    cfg.D_km           = 521.95;
    cfg.R_E            = 6371.2;
    cfg.is_half_path   = true;
    cfg.enable_diary   = true;
    cfg.progress_every = 10;

    % Bounds mirrored from fit_qp_profile_to_oblique.m for boundary-hit flags
    cfg.lb_qp    = [1.5, 180.0, 30.0];
    cfg.ub_qp    = [18.0, 450.0, 130.0];
    cfg.hb_min   = 100.0;
    cfg.tol_fo   = 0.005;  % MHz
    cfg.tol_km   = 0.05;   % km (e.g. ymF2 <= 30.05 km)
    cfg.tol_hb   = 0.50;   % km

    opt_fields = fieldnames(opts);
    for i = 1:numel(opt_fields)
        cfg.(opt_fields{i}) = opts.(opt_fields{i});
    end

    % =====================================================================
    % 2. VALIDATE PATHS, DEPENDENCIES, AND LOGGING
    % =====================================================================
    if ~exist(cfg.root_dir, 'dir')
        error('run_qp_batch_manual_blissville:RootNotFound', ...
              'Root directory not found: %s', cfg.root_dir);
    end
    if exist('fit_qp_profile_to_oblique', 'file') ~= 2 || exist('qp_art_oblique', 'file') ~= 2
        error('run_qp_batch_manual_blissville:MissingModules', ...
              'fit_qp_profile_to_oblique.m and qp_art_oblique.m must be on the MATLAB path.');
    end
    if ~exist(cfg.output_dir, 'dir')
        mkdir(cfg.output_dir);
    end

    ts_str   = char(datetime('now', 'Format', 'yyyyMMdd_HHmmss'));
    log_path = fullfile(cfg.output_dir, sprintf('qp_manual_batch_%s.log', ts_str));
    if cfg.enable_diary
        diary off;
        diary(log_path);
        diary on;
        cleanup_diary = onCleanup(@() diary('off'));
    end

    t_all = tic;

    fprintf('====================================================================================================\n');
    fprintf('  STEP 5A: DIRECT QP-ART BATCH VALIDATION ON MANUAL OBLIQUE SCALINGS (BLISSVILLE-NEWTON)\n');
    fprintf('====================================================================================================\n');
    fprintf('[INIT] Start Time   : %s\n', char(datetime('now', 'Format', 'yyyy-MM-dd HH:mm:ss')));
    fprintf('[INIT] Input Root   : %s\n', cfg.root_dir);
    fprintf('[INIT] Output Dir   : %s\n', cfg.output_dir);
    fprintf('[INIT] Link Physics : D = %.2f km | R_E = %.1f km | is_half_path = %d\n', ...
            cfg.D_km, cfg.R_E, cfg.is_half_path);
    fprintf('[INIT] Fitting Mode : trace_source=''%s'' | mof_mode=''%s'' | f_min_F2=%.2f MHz\n', ...
            cfg.trace_source, cfg.mof_mode, cfg.f_min_F2);
    fprintf('[INIT] Caps         : max_raw=%g | max_raw_bad=%g (deterministic stratified)\n', ...
            cfg.max_raw, cfg.max_raw_bad);

    % =====================================================================
    % 3. DISCOVER & SAMPLE MANUAL *_ion.mat FILES (raw + raw_bad)
    % =====================================================================
    [items_raw, total_raw_found] = collect_group_files(cfg.root_dir, 'raw', cfg.max_raw);
    [items_bad, total_bad_found] = collect_group_files(cfg.root_dir, 'raw_bad', cfg.max_raw_bad);
    all_items = [items_raw; items_bad];
    n_sched   = numel(all_items);

    fprintf('[SCAN] Discovered: raw=%d (scheduled %d) | raw_bad=%d (scheduled %d) | total scheduled=%d\n', ...
            total_raw_found, numel(items_raw), total_bad_found, numel(items_bad), n_sched);
    fprintf('====================================================================================================\n');

    if n_sched == 0
        error('run_qp_batch_manual_blissville:NoFiles', ...
              'No *_ion.mat files found under raw/ or raw_bad/ subfolders of %s.', cfg.root_dir);
    end

    % =====================================================================
    % 4. PREALLOCATE RESULTS ARRAYS
    % =====================================================================
    session_id      = strings(n_sched, 1);
    source_group    = strings(n_sched, 1);
    category        = strings(n_sched, 1);
    season          = strings(n_sched, 1);
    ut_slot         = strings(n_sched, 1);
    ut_timestamp    = strings(n_sched, 1);
    mat_path        = strings(n_sched, 1);

    status          = repmat("PENDING", n_sched, 1);
    status_msg      = strings(n_sched, 1);
    trace_used      = strings(n_sched, 1);
    n_raw_pts       = zeros(n_sched, 1);
    n_upper_trimmed = zeros(n_sched, 1);
    n_trace_pts     = zeros(n_sched, 1);
    f_ob_min_MHz    = nan(n_sched, 1);
    f_ob_max_MHz    = nan(n_sched, 1);
    R_ob_min_km     = nan(n_sched, 1);
    R_ob_max_km     = nan(n_sched, 1);
    MOF_obs_used    = nan(n_sched, 1);

    foF2_qp         = nan(n_sched, 1);
    hmF2_qp         = nan(n_sched, 1);
    ymF2_qp         = nan(n_sched, 1);
    hb_qp           = nan(n_sched, 1);
    MOF_fit         = nan(n_sched, 1);
    p_at_MOF_km     = nan(n_sched, 1);
    delay_F2_fit_km = nan(n_sched, 1);
    n_fwd_low       = zeros(n_sched, 1);
    n_fwd_high      = zeros(n_sched, 1);

    RMSE_R_km       = nan(n_sched, 1);
    MAE_R_km        = nan(n_sched, 1);
    n_matched       = zeros(n_sched, 1);
    n_total         = zeros(n_sched, 1);
    cost_init       = nan(n_sched, 1);
    cost_final      = nan(n_sched, 1);
    cost_decreased  = false(n_sched, 1);
    exitflag        = nan(n_sched, 1);
    iterations      = zeros(n_sched, 1);
    funcCount       = zeros(n_sched, 1);
    elapsed_sec     = nan(n_sched, 1);

    hit_ym_lb       = false(n_sched, 1);
    hit_ym_ub       = false(n_sched, 1);
    hit_hm_lb       = false(n_sched, 1);
    hit_hm_ub       = false(n_sched, 1);
    hit_fo_lb       = false(n_sched, 1);
    hit_fo_ub       = false(n_sched, 1);
    hit_hb_lb       = false(n_sched, 1);
    any_bound_hit   = false(n_sched, 1);

    foF2_polan      = nan(n_sched, 1);
    hmF2_polan      = nan(n_sched, 1);
    ScaleHt_polan   = nan(n_sched, 1);
    dfoF2_qp_polan  = nan(n_sched, 1);
    dhmF2_qp_polan  = nan(n_sched, 1);
    ym_over_SH      = nan(n_sched, 1);

    fit_details = repmat(struct('session_id', "", 'source_group', "", 'category', "", ...
        'status', "", 'p0', [], 'params_qp', [], 'art_fwd', [], 'history', []), n_sched, 1);

    % =====================================================================
    % 5. MAIN BATCH PROCESSING LOOP
    % =====================================================================
    t_loop = tic;
    for k = 1:n_sched
        it = all_items(k);
        session_id(k)   = it.session_id;
        source_group(k) = it.source_group;
        category(k)     = it.category;
        season(k)       = it.season;
        ut_slot(k)      = it.ut_slot;
        mat_path(k)     = it.mat_path;

        fit_details(k).session_id   = it.session_id;
        fit_details(k).source_group = it.source_group;
        fit_details(k).category     = it.category;

        try
            S = load(char(it.mat_path));

            if isfield(S, 'ut_timestamp') && ~isempty(S.ut_timestamp)
                ut_timestamp(k) = string(S.ut_timestamp);
            end

            % Extract manual POLAN reference (if present)
            [fo_p, hm_p, sh_p] = extract_polan_reference(S);
            foF2_polan(k)    = fo_p;
            hmF2_polan(k)    = hm_p;
            ScaleHt_polan(k) = sh_p;

            % Check empty-annotated sessions explicitly
            if isfield(S, 'scaled_params') && isstruct(S.scaled_params) && ...
                    isfield(S.scaled_params, 'is_empty') && logical(S.scaled_params.is_empty)
                status(k)     = "SKIP_EMPTY";
                status_msg(k) = "Session finalized as empty";
                fit_details(k).status = status(k);
                continue;
            end

            % Extract & clean lower-ray oblique trace (truncating any Pedersen bend-back past MUF nose)
            [f_ob, R_ob, tr_info] = extract_oblique_lower_ray(S, cfg);
            trace_used(k)      = string(tr_info.source_used);
            n_raw_pts(k)       = tr_info.n_raw;
            n_upper_trimmed(k) = tr_info.n_upper_trimmed;
            n_trace_pts(k)     = numel(f_ob);

            if numel(f_ob) < 4
                status(k)     = "SKIP_TOO_FEW_PTS";
                status_msg(k) = string(sprintf('Only %d valid lower-ray points (< 4)', numel(f_ob)));
                fit_details(k).status = status(k);
                continue;
            end

            f_ob_min_MHz(k) = min(f_ob);
            f_ob_max_MHz(k) = max(f_ob);
            R_ob_min_km(k)  = min(R_ob);
            R_ob_max_km(k)  = max(R_ob);

            % Resolve MOF_obs constraint mode
            mof_arg = [];
            if strcmpi(cfg.mof_mode, 'trace_max')
                mof_arg = max(f_ob);
                MOF_obs_used(k) = mof_arg;
            elseif strcmpi(cfg.mof_mode, 'trace_max_plus')
                mof_arg = max(f_ob) + cfg.mof_offset_mhz;
                MOF_obs_used(k) = mof_arg;
            end

            % Run Direct QP-ART inverse fitting
            fit_res = fit_qp_profile_to_oblique(f_ob, R_ob, cfg.D_km, cfg.is_half_path, [], mof_arg);

            % Explicit forward ray-tracing evaluation via qp_art_oblique.m on fitted [foF2, hmF2, ymF2]
            f_fwd_grid = linspace(max(1.0, min(f_ob) * 0.9), max(f_ob) * 1.15, 160);
            art_fwd = qp_art_oblique(fit_res.foF2, fit_res.hmF2, fit_res.ymF2, ...
                                     cfg.D_km, f_fwd_grid, cfg.is_half_path, cfg.R_E);

            foF2_qp(k)         = fit_res.foF2;
            hmF2_qp(k)         = fit_res.hmF2;
            ymF2_qp(k)         = fit_res.ymF2;
            hb_qp(k)           = fit_res.hmF2 - fit_res.ymF2;
            MOF_fit(k)         = art_fwd.MOF_F2;
            p_at_MOF_km(k)     = art_fwd.p_at_MOF;
            delay_F2_fit_km(k) = art_fwd.delay_F2;
            n_fwd_low(k)       = numel(art_fwd.f_low);
            n_fwd_high(k)      = numel(art_fwd.f_high);

            RMSE_R_km(k)   = fit_res.rmse_km;
            MAE_R_km(k)    = fit_res.mae_km;
            n_matched(k)   = fit_res.n_matched;
            n_total(k)     = fit_res.n_total;
            exitflag(k)    = fit_res.exitflag;
            iterations(k)  = fit_res.iterations;
            elapsed_sec(k) = fit_res.elapsed_sec;

            if isfield(fit_res, 'funcCount')
                funcCount(k) = fit_res.funcCount;
            end
            if isfield(fit_res, 'history') && ~isempty(fit_res.history.cost)
                cost_init(k)      = fit_res.history.cost(1);
                cost_final(k)     = fit_res.history.cost(end);
                cost_decreased(k) = (cost_final(k) < cost_init(k));
            else
                cost_final(k) = fit_res.cost;
            end

            % Boundary-hit diagnostic flags
            hit_fo_lb(k)     = (foF2_qp(k) <= cfg.lb_qp(1) + cfg.tol_fo);
            hit_fo_ub(k)     = (foF2_qp(k) >= cfg.ub_qp(1) - cfg.tol_fo);
            hit_hm_lb(k)     = (hmF2_qp(k) <= cfg.lb_qp(2) + cfg.tol_km);
            hit_hm_ub(k)     = (hmF2_qp(k) >= cfg.ub_qp(2) - cfg.tol_km);
            hit_ym_lb(k)     = (ymF2_qp(k) <= cfg.lb_qp(3) + cfg.tol_km);
            hit_ym_ub(k)     = (ymF2_qp(k) >= cfg.ub_qp(3) - cfg.tol_km);
            hit_hb_lb(k)     = (hb_qp(k)   <= cfg.hb_min   + cfg.tol_hb);
            any_bound_hit(k) = hit_fo_lb(k) || hit_fo_ub(k) || hit_hm_lb(k) || ...
                               hit_hm_ub(k) || hit_ym_lb(k) || hit_ym_ub(k) || hit_hb_lb(k);

            % Comparison vs manual POLAN
            if isfinite(fo_p), dfoF2_qp_polan(k) = foF2_qp(k) - fo_p; end
            if isfinite(hm_p), dhmF2_qp_polan(k) = hmF2_qp(k) - hm_p; end
            if isfinite(sh_p) && sh_p > 0, ym_over_SH(k) = ymF2_qp(k) / sh_p; end

            status(k) = "OK";
            fit_details(k).status    = status(k);
            fit_details(k).p0        = fit_res.p0;
            fit_details(k).params_qp = [fit_res.foF2, fit_res.hmF2, fit_res.ymF2];
            fit_details(k).art_fwd   = art_fwd;
            if isfield(fit_res, 'history')
                fit_details(k).history = fit_res.history;
            end

        catch ME
            status(k)     = "ERROR";
            status_msg(k) = string(sprintf('%s: %s', ME.identifier, ME.message));
            fit_details(k).status = status(k);
            fprintf('[%3d/%3d | ERROR] %s/%s/%s -> %s\n', ...
                    k, n_sched, char(category(k)), char(source_group(k)), char(session_id(k)), char(status_msg(k)));
        end

        if k == 1 || k == n_sched || n_sched <= 15 || mod(k, cfg.progress_every) == 0
            el  = toc(t_loop);
            eta = (el / k) * (n_sched - k);
            btag = '';
            if hit_ym_lb(k), btag = ' [ym=LB]'; elseif any_bound_hit(k), btag = ' [BOUND]'; end
            fprintf('[%3d/%3d | %5.1f%% | ETA:%4.0fs] %-15s %-7s %-15s | %-4s | fo=%.2f hm=%5.1f ym=%5.1f hb=%5.1f | RMSE=%5.2f (%d/%d) | it=%3d fe=%3d (%.2fs)%s\n', ...
                    k, n_sched, 100.0 * k / n_sched, eta, char(category(k)), char(source_group(k)), ...
                    char(session_id(k)), char(status(k)), foF2_qp(k), hmF2_qp(k), ymF2_qp(k), hb_qp(k), ...
                    RMSE_R_km(k), n_matched(k), n_total(k), iterations(k), funcCount(k), elapsed_sec(k), btag);
        end
    end

    % =====================================================================
    % 6. ASSEMBLE TABLE, SUMMARY STATS & SAVE OUTPUTS (.mat + .csv)
    % =====================================================================
    T_results = table( ...
        session_id, source_group, category, season, ut_slot, ut_timestamp, ...
        status, status_msg, trace_used, n_raw_pts, n_upper_trimmed, n_trace_pts, ...
        f_ob_min_MHz, f_ob_max_MHz, R_ob_min_km, R_ob_max_km, MOF_obs_used, ...
        foF2_qp, hmF2_qp, ymF2_qp, hb_qp, MOF_fit, p_at_MOF_km, delay_F2_fit_km, n_fwd_low, n_fwd_high, ...
        RMSE_R_km, MAE_R_km, n_matched, n_total, cost_init, cost_final, cost_decreased, ...
        exitflag, iterations, funcCount, elapsed_sec, ...
        hit_ym_lb, hit_ym_ub, hit_hm_lb, hit_hm_ub, hit_fo_lb, hit_fo_ub, hit_hb_lb, any_bound_hit, ...
        foF2_polan, hmF2_polan, ScaleHt_polan, dfoF2_qp_polan, dhmF2_qp_polan, ym_over_SH, mat_path);

    T_group_summary = build_group_summary_table(T_results);
    total_elapsed   = toc(t_all);

    out_mat_path = fullfile(cfg.output_dir, 'qp_manual_batch_results.mat');
    out_csv_path = fullfile(cfg.output_dir, 'qp_manual_batch_results.csv');

    summary_stats = struct( ...
        'created_at',      char(datetime('now', 'Format', 'yyyy-MM-dd HH:mm:ss')), ...
        'total_raw_found', total_raw_found, ...
        'total_bad_found', total_bad_found, ...
        'scheduled_total', n_sched, ...
        'n_ok',            sum(status == "OK"), ...
        'n_skipped',       sum(startsWith(status, "SKIP")), ...
        'n_error',         sum(status == "ERROR"), ...
        'elapsed_sec',     total_elapsed, ...
        'out_mat_path',    out_mat_path, ...
        'out_csv_path',    out_csv_path, ...
        'log_path',        log_path);

    save(out_mat_path, 'T_results', 'T_group_summary', 'summary_stats', 'fit_details', 'cfg', '-v7.3');
    writetable(T_results, out_csv_path, 'QuoteStrings', 'all');

    print_group_summary(T_group_summary, summary_stats);

    batch_res = struct( ...
        'T_results',       T_results, ...
        'T_group_summary', T_group_summary, ...
        'summary_stats',   summary_stats, ...
        'fit_details',     fit_details, ...
        'cfg',             cfg);
end

% =========================================================================
% LOCAL HELPERS
% =========================================================================
function [items, total_found] = collect_group_files(root_dir, group_name, max_count)
    cats = dir(root_dir);
    cats = cats([cats.isdir] & ~ismember({cats.name}, {'.', '..'}));
    [~, ord] = sort({cats.name});
    cats = cats(ord);

    cat_buckets = {};
    total_found = 0;

    for c = 1:numel(cats)
        cname = cats(c).name;
        gdir  = fullfile(cats(c).folder, cname, group_name);
        if ~exist(gdir, 'dir'), continue; end

        mats = dir(fullfile(gdir, '*_ion.mat'));
        if isempty(mats), continue; end

        [~, ford] = sort({mats.name});
        mats = mats(ford);

        [seas_s, ut_s] = split_category_name(cname);
        n_m = numel(mats);
        total_found = total_found + n_m;

        sub = repmat(empty_item_scalar(), n_m, 1);
        for k = 1:n_m
            bname = erase(mats(k).name, '_ion.mat');
            sub(k).session_id   = string(bname);
            sub(k).source_group = string(group_name);
            sub(k).category     = string(cname);
            sub(k).season       = string(seas_s);
            sub(k).ut_slot      = string(ut_s);
            sub(k).mat_path     = string(fullfile(mats(k).folder, mats(k).name));
        end
        cat_buckets{end+1, 1} = sub; %#ok<AGROW>
    end

    if isempty(cat_buckets)
        items = repmat(empty_item_scalar(), 0, 1);
        return;
    end

    if ~isfinite(max_count) || max_count >= total_found
        items = vertcat(cat_buckets{:});
        return;
    end

    % Deterministic stratified round-robin sampling across categories
    n_b    = numel(cat_buckets);
    quotas = zeros(n_b, 1);
    rem_q  = max(0, round(max_count));
    while rem_q > 0
        progressed = false;
        for b = 1:n_b
            if rem_q <= 0, break; end
            if quotas(b) < numel(cat_buckets{b})
                quotas(b) = quotas(b) + 1;
                rem_q = rem_q - 1;
                progressed = true;
            end
        end
        if ~progressed, break; end
    end

    picked_chunks = {};
    for b = 1:n_b
        q = quotas(b);
        if q <= 0, continue; end
        n_avail = numel(cat_buckets{b});
        if q >= n_avail
            idx_pick = 1:n_avail;
        else
            idx_pick = round(linspace(1, n_avail, q));
        end
        picked_chunks{end+1, 1} = cat_buckets{b}(idx_pick); %#ok<AGROW>
    end
    items = vertcat(picked_chunks{:});
end

function s = empty_item_scalar()
    s = struct('session_id', "", 'source_group', "", 'category', "", ...
               'season', "", 'ut_slot', "", 'mat_path', "");
end

function [seas_s, ut_s] = split_category_name(cname)
    tok = regexp(cname, '^([A-Za-z]+)_(UT\d+_\d+)$', 'tokens', 'once');
    if ~isempty(tok)
        seas_s = tok{1};
        ut_s   = tok{2};
    else
        seas_s = cname;
        ut_s   = '';
    end
end

function [f_ob, R_ob, info] = extract_oblique_lower_ray(S, cfg)
    f_raw = [];
    R_raw = [];
    src_used = 'none';

    if isfield(S, 'scaled_oblique') && isstruct(S.scaled_oblique)
        so = S.scaled_oblique;
        switch lower(cfg.trace_source)
            case 'cadi'
                if isfield(so, 'f_ob_cadi_mhz') && ~isempty(so.f_ob_cadi_mhz)
                    f_raw = double(so.f_ob_cadi_mhz(:)');
                    R_raw = double(so.R_ob_cadi_km(:)');
                    src_used = 'scaled_oblique.cadi';
                end
            case 'clicks'
                if isfield(so, 'f_ob_clicks_mhz') && ~isempty(so.f_ob_clicks_mhz)
                    f_raw = double(so.f_ob_clicks_mhz(:)');
                    R_raw = double(so.R_ob_clicks_km(:)');
                    src_used = 'scaled_oblique.clicks';
                end
            otherwise
                if isfield(so, 'f_ob_mhz') && ~isempty(so.f_ob_mhz)
                    f_raw = double(so.f_ob_mhz(:)');
                    R_raw = double(so.R_ob_km(:)');
                    src_used = 'scaled_oblique.dense';
                end
        end
    end

    % Fallback for legacy manual *_ion.mat without scaled_oblique
    if isempty(f_raw)
        fv = []; hv = [];
        if isfield(S, 'eff_vertical') && isstruct(S.eff_vertical) && ...
                isfield(S.eff_vertical, 'f_vert_mhz') && ~isempty(S.eff_vertical.f_vert_mhz)
            fv = double(S.eff_vertical.f_vert_mhz(:)');
            hv = double(S.eff_vertical.h_vert_km(:)');
            src_used = 'eff_vertical->oblique';
        elseif isfield(S, 'manual_f_clicks') && ~isempty(S.manual_f_clicks)
            fv = double(S.manual_f_clicks(:)');
            hv = double(S.manual_h_clicks(:)');
            src_used = 'manual_clicks->oblique';
        end
        if ~isempty(fv)
            D_map = cfg.D_km; k_map = 1.08;
            if isfield(S, 'config') && isstruct(S.config)
                if isfield(S.config, 'D_km') && ~isempty(S.config.D_km), D_map = S.config.D_km; end
                if isfield(S.config, 'k_corr') && ~isempty(S.config.k_corr), k_map = S.config.k_corr; end
            end
            [f_raw, R_raw] = map_vert_to_oblique_spherical(fv, hv, D_map, cfg.R_E, k_map, cfg.is_half_path);
        end
    end

    n_raw = numel(f_raw);

    % Remove NaNs, non-physical frequencies (>30 MHz catches any pre-fix terminator), and sub-horizon ranges
    r_min_phys = 0.5 * cfg.D_km + 1.0;
    if ~cfg.is_half_path, r_min_phys = cfg.D_km + 2.0; end
    valid = isfinite(f_raw) & isfinite(R_raw) & (f_raw >= cfg.f_min_F2) & (f_raw <= 30.0) & (R_raw > r_min_phys);
    f_v = f_raw(valid);
    R_v = R_raw(valid);

    % Truncate at MUF nose (maximum f_ob) so only the lower-ray branch enters QP-ART fitting
    n_upper = 0;
    if numel(f_v) >= 2
        [~, idx_nose] = max(f_v);
        n_upper = numel(f_v) - idx_nose;
        f_v = f_v(1:idx_nose);
        R_v = R_v(1:idx_nose);
    end

    % Deduplicate any identical oblique frequencies while sorting ascending
    if ~isempty(f_v)
        [f_ob, u_idx] = unique(f_v, 'sorted');
        R_ob = R_v(u_idx);
    else
        f_ob = [];
        R_ob = [];
    end

    info = struct('source_used', src_used, 'n_raw', n_raw, 'n_upper_trimmed', n_upper);
end

function [f_ob, p_ob] = map_vert_to_oblique_spherical(f_vert, h_vert, D_km, R_E, k_corr, is_half_path)
    nan_m    = isnan(f_vert) | isnan(h_vert) | (h_vert < 50.0);
    theta    = D_km / (2.0 * R_E);
    r_v      = R_E + h_vert;
    L_half   = sqrt(R_E^2 + r_v.^2 - 2.0 .* R_E .* r_v .* cos(theta));
    sin_phi0 = (R_E * sin(theta)) ./ L_half;
    cos_eff  = sqrt(max(1e-4, 1.0 - (k_corr .* sin_phi0).^2));
    f_ob     = f_vert ./ cos_eff;
    if is_half_path, p_ob = L_half; else, p_ob = 2.0 .* L_half; end
    f_ob(nan_m) = NaN;
    p_ob(nan_m) = NaN;
end

function [fo_p, hm_p, sh_p] = extract_polan_reference(S)
    fo_p = NaN; hm_p = NaN; sh_p = NaN;
    if isfield(S, 'real_profile') && isstruct(S.real_profile)
        rp = S.real_profile;
        if isfield(rp, 'foF2')    && ~isempty(rp.foF2),    fo_p = double(rp.foF2(1));    end
        if isfield(rp, 'hmF2')    && ~isempty(rp.hmF2),    hm_p = double(rp.hmF2(1));    end
        if isfield(rp, 'H_scale') && ~isempty(rp.H_scale), sh_p = double(rp.H_scale(1)); end
    end
end

function T_sum = build_group_summary_table(T)
    groups = ["raw"; "raw_bad"; "ALL"];
    n_g = numel(groups);

    Group        = groups;
    Scheduled    = zeros(n_g, 1);
    OK           = zeros(n_g, 1);
    Skipped      = zeros(n_g, 1);
    Errors       = zeros(n_g, 1);
    Med_RMSE_km  = nan(n_g, 1);
    Mean_RMSE_km = nan(n_g, 1);
    Med_MAE_km   = nan(n_g, 1);
    Med_foF2     = nan(n_g, 1);
    Med_hmF2     = nan(n_g, 1);
    Med_ymF2     = nan(n_g, 1);
    Hit_ym_LB    = zeros(n_g, 1);
    Hit_AnyBound = zeros(n_g, 1);
    Med_dfo_Pol  = nan(n_g, 1);
    Med_dhm_Pol  = nan(n_g, 1);

    for g = 1:n_g
        if groups(g) == "ALL"
            m_g = true(height(T), 1);
        else
            m_g = (T.source_group == groups(g));
        end
        m_ok = m_g & (T.status == "OK");

        Scheduled(g) = sum(m_g);
        OK(g)        = sum(m_ok);
        Skipped(g)   = sum(m_g & startsWith(T.status, "SKIP"));
        Errors(g)    = sum(m_g & (T.status == "ERROR"));

        if any(m_ok)
            Med_RMSE_km(g)  = median(T.RMSE_R_km(m_ok), 'omitnan');
            Mean_RMSE_km(g) = mean(T.RMSE_R_km(m_ok), 'omitnan');
            Med_MAE_km(g)   = median(T.MAE_R_km(m_ok), 'omitnan');
            Med_foF2(g)     = median(T.foF2_qp(m_ok), 'omitnan');
            Med_hmF2(g)     = median(T.hmF2_qp(m_ok), 'omitnan');
            Med_ymF2(g)     = median(T.ymF2_qp(m_ok), 'omitnan');
            Hit_ym_LB(g)    = sum(T.hit_ym_lb(m_ok));
            Hit_AnyBound(g) = sum(T.any_bound_hit(m_ok));
            Med_dfo_Pol(g)  = median(T.dfoF2_qp_polan(m_ok), 'omitnan');
            Med_dhm_Pol(g)  = median(T.dhmF2_qp_polan(m_ok), 'omitnan');
        end
    end

    T_sum = table(Group, Scheduled, OK, Skipped, Errors, ...
                  Med_RMSE_km, Mean_RMSE_km, Med_MAE_km, ...
                  Med_foF2, Med_hmF2, Med_ymF2, Hit_ym_LB, Hit_AnyBound, ...
                  Med_dfo_Pol, Med_dhm_Pol);
end

function print_group_summary(T_sum, s)
    fprintf('\n==================================================================================================================\n');
    fprintf('  STEP 5A SUMMARY (Total Elapsed: %.1f s | Saved: %s)\n', s.elapsed_sec, s.out_csv_path);
    fprintf('==================================================================================================================\n');
    fprintf('%-8s | %4s %3s %4s %3s | %8s %9s %7s | %6s %6s %6s | %5s %5s | %7s %7s\n', ...
            'Group', 'Plan', 'OK', 'Skip', 'Err', 'MedRMSE', 'MeanRMSE', 'MedMAE', ...
            'Medfo', 'Medhm', 'Medym', 'ymLB', 'AnyBd', 'Med_dfo', 'Med_dhm');
    fprintf('------------------------------------------------------------------------------------------------------------------\n');
    for k = 1:height(T_sum)
        fprintf('%-8s | %4d %3d %4d %3d | %8.2f %9.2f %7.2f | %6.2f %6.1f %6.1f | %5d %5d | %+7.2f %+7.1f\n', ...
                char(T_sum.Group(k)), T_sum.Scheduled(k), T_sum.OK(k), T_sum.Skipped(k), T_sum.Errors(k), ...
                T_sum.Med_RMSE_km(k), T_sum.Mean_RMSE_km(k), T_sum.Med_MAE_km(k), ...
                T_sum.Med_foF2(k), T_sum.Med_hmF2(k), T_sum.Med_ymF2(k), ...
                T_sum.Hit_ym_LB(k), T_sum.Hit_AnyBound(k), T_sum.Med_dfo_Pol(k), T_sum.Med_dhm_Pol(k));
    end
    fprintf('==================================================================================================================\n');
end

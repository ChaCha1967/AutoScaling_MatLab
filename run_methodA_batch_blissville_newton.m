function summary_stats = run_methodA_batch_blissville_newton(opts)
% RUN_METHODA_BATCH_BLISSVILLE_NEWTON Resumable high-throughput batch runner
% for Method A ("Warp-First, Trace-Second") oblique ionogram processing on
% the Blissville, NB - Newton, MA dataset (~15,800 raw .mat files).
%
% Usage:
%   summary_stats = run_methodA_batch_blissville_newton()          % full batch
%   summary_stats = run_methodA_batch_blissville_newton(opts)      % custom opts
%
% Example (2-file smoke test):
%   opts = struct('max_files', 2);
%   summary_stats = run_methodA_batch_blissville_newton(opts);
%
% Key Features:
%   - Scans daily subfolders under opts.input_root while strictly excluding
%     opts.output_root ('done') and non-raw files (*_ion.mat, *_pol.mat, cadi_unet_*).
%   - Mirrors YYYY-MM-DD subfolders under opts.output_root, writing identical
%     Method A *_ion.mat structs and 2x2 diagnostic *_ion.png figures.
%   - Safe resume: skips files whose *_ion.mat (and *_ion.png when save_png=true)
%     already exist and are non-empty.
%   - Precomputes constant spherical warp maps and reuses a single invisible
%     figure ('Visible','off') to avoid UI focus stealing and minimize overhead.
%   - Per-file try/catch error isolation with dedicated error log + diary log.

    if nargin < 1 || isempty(opts)
        opts = struct();
    end

    % =====================================================================
    % 1. DEFAULT CONFIGURATION (Blissville-Newton Method A Baseline)
    % =====================================================================
    cfg = struct();
    cfg.input_root      = 'N:\Data_Blissville-Boston\Matlab_data_not_done';
    cfg.output_root     = 'N:\Data_Blissville-Boston\Matlab_data_not_done\done';
    cfg.model_path      = '';  % Auto-resolved below if empty
    cfg.resume          = true;
    cfg.save_png        = true;
    cfg.png_dpi         = 150;
    cfg.use_fixed_clim  = true;
    cfg.fixed_clim_vals = [0, 30];
    cfg.filter_params   = [];
    cfg.pool_params     = [4, 2, 1.0];
    cfg.h_max_km        = 450.0;
    cfg.D_km            = 520.0;
    cfg.mode_str        = 'spherical';
    cfg.k_corr          = 1.08;
    cfg.is_half_path    = true;
    cfg.prob_thr        = 0.50;
    cfg.polan_params    = [1.43, 70.5, 0.0, 0.0, 10.0, -10]; % Blissville-Newton midpoint
    cfg.max_files       = Inf;
    cfg.day_filter      = {};
    cfg.progress_every  = 25;
    cfg.fig_reset_every = 500; % Periodic invisible-figure reset for 15k+ runs
    cfg.enable_diary    = true;

    opt_fields = fieldnames(opts);
    for i = 1:numel(opt_fields)
        fn = opt_fields{i};
        cfg.(fn) = opts.(fn);
    end

    % =====================================================================
    % 2. VALIDATE PATHS, DEPENDENCIES, AND LOGGING
    % =====================================================================
    if ~exist(cfg.input_root, 'dir')
        error('run_methodA_batch_blissville_newton:InputNotFound', ...
              'Input root directory not found: %s', cfg.input_root);
    end
    if ~exist(cfg.output_root, 'dir')
        mkdir(cfg.output_root);
    end
    if exist('polan_fortran_exact', 'file') ~= 2
        error('run_methodA_batch_blissville_newton:PolanNotFound', ...
              'polan_fortran_exact.m was not found on the MATLAB path.');
    end

    model_path = resolve_model_path(cfg.model_path, cfg.input_root);

    timestamp_str = char(datetime('now', 'Format', 'yyyyMMdd_HHmmss'));
    log_filepath  = fullfile(cfg.output_root, sprintf('methodA_batch_%s.log', timestamp_str));
    err_filepath  = fullfile(cfg.output_root, sprintf('methodA_batch_errors_%s.log', timestamp_str));

    if cfg.enable_diary
        diary off;
        diary(log_filepath);
        diary on;
        cleanup_diary = onCleanup(@() diary('off'));
    end

    t_pipeline_start = tic;

    win_h_bins  = max(1, round(cfg.pool_params(1)));
    win_f_bins  = 1;
    alpha_blend = 1.0;
    if numel(cfg.pool_params) >= 2, win_f_bins  = max(1, round(cfg.pool_params(2))); end
    if numel(cfg.pool_params) >= 3, alpha_blend = min(1.0, max(0.0, double(cfg.pool_params(3)))); end

    fprintf('====================================================================================\n');
    fprintf('  METHOD A RESUMABLE BATCH RUNNER — BLISSVILLE-NEWTON OBLIQUE IONOGRAMS\n');
    fprintf('====================================================================================\n');
    fprintf('[INIT] Start Time   : %s\n', char(datetime('now', 'Format', 'yyyy-MM-dd HH:mm:ss')));
    fprintf('[INIT] Input Root   : %s\n', cfg.input_root);
    fprintf('[INIT] Output Root  : %s\n', cfg.output_root);
    fprintf('[INIT] Model Weights: %s\n', model_path);
    fprintf('[INIT] Geometry     : D = %.1f km (%s, k = %.2f, is_half_path = %d)\n', ...
            cfg.D_km, cfg.mode_str, cfg.k_corr, cfg.is_half_path);
    fprintf('[INIT] Tensor Config: Pool=[%d,%d,%.2f], h_max=%.1f km, clim=[%.1f,%.1f], thr=%.2f\n', ...
            win_h_bins, win_f_bins, alpha_blend, cfg.h_max_km, ...
            cfg.fixed_clim_vals(1), cfg.fixed_clim_vals(2), cfg.prob_thr);
    fprintf('[INIT] POLAN Params : [fb=%.2f, dip=%.1f, start=%.1f, amode=%.1f, valley=%.1f, list=%d]\n', ...
            cfg.polan_params(1), cfg.polan_params(2), cfg.polan_params(3), ...
            cfg.polan_params(4), cfg.polan_params(5), cfg.polan_params(6));
    fprintf('[INIT] Resume=%d | SavePNG=%d (%d dpi) | MaxFiles=%g\n', ...
            cfg.resume, cfg.save_png, cfg.png_dpi, cfg.max_files);
    if cfg.enable_diary
        fprintf('[INIT] Log File     : %s\n', log_filepath);
    end

    use_gpu = canUseGPU();
    if use_gpu
        gpu_dev = gpuDevice();
        fprintf('[INIT] Device       : GPU (%s)\n', gpu_dev.Name);
    else
        fprintf('[INIT] Device       : CPU\n');
    end

    % =====================================================================
    % 3. LOAD U-NET MODEL & PRECOMPUTE CONSTANT CADI WARP LOOKUP MAPS
    % =====================================================================
    fprintf('[INIT] Loading 1-channel U-Net... ');
    t_load = tic;
    model_data = load(model_path, 'trainedNet');
    trainedNet = model_data.trainedNet;
    clear model_data;
    fprintf('Done (%.2f s).\n', toc(t_load));

    f_grid_cadi = get_standard_cadi_f_grid();
    h_grid_cadi = (0 : 3 : 573)';
    warp_maps   = precompute_warp_maps(f_grid_cadi, h_grid_cadi, cfg.D_km, cfg.mode_str, cfg.k_corr, cfg.is_half_path);
    has_bwarea  = (exist('bwareaopen', 'file') == 2);

    % =====================================================================
    % 4. SCAN INPUT SUBFOLDERS (STRICTLY EXCLUDING OUTPUT 'done' FOLDER)
    % =====================================================================
    fprintf('[SCAN] Scanning daily folders under %s... ', cfg.input_root);
    t_scan = tic;
    [file_list, day_list] = collect_raw_oblique_files(cfg.input_root, cfg.output_root, cfg.day_filter);
    total_found = numel(file_list);
    if isfinite(cfg.max_files) && cfg.max_files < total_found
        file_list = file_list(1:cfg.max_files);
        day_list  = day_list(1:cfg.max_files);
    end
    num_files   = numel(file_list);
    unique_days = unique(day_list, 'stable');
    fprintf('Done (%.2f s). Found %d raw files (scheduled %d across %d day folders).\n', ...
            toc(t_scan), total_found, num_files, numel(unique_days));
    fprintf('====================================================================================\n');

    if num_files == 0
        summary_stats = struct('total_files', 0, 'processed_files', 0, ...
            'skipped_files', 0, 'failed_files', 0, 'elapsed_sec', toc(t_pipeline_start), ...
            'model_path', model_path, 'log_file', log_filepath, 'error_log', err_filepath, ...
            'failed_list', {{}});
        return;
    end

    % =====================================================================
    % 5. MAIN RESUMABLE PROCESSING LOOP
    % =====================================================================
    processed_count = 0;
    skipped_count   = 0;
    failed_count    = 0;
    failed_list     = {};
    current_day     = '';

    fig_state   = [];
    png_counter = 0;
    cleanup_fig = onCleanup(@() safe_close_fig(fig_state));

    t_work_start  = tic;
    work_sec_sum  = 0.0;

    for idx = 1:num_files
        in_filepath = file_list{idx};
        day_name    = day_list{idx};
        [~, base_name, ~] = fileparts(in_filepath);

        if ~strcmp(day_name, current_day)
            current_day = day_name;
            n_day_files = sum(strcmp(day_list, day_name));
            out_day_dir = fullfile(cfg.output_root, day_name);
            if ~exist(out_day_dir, 'dir')
                mkdir(out_day_dir);
            end
            fprintf('\n>>> Day %s (%d files) -> %s\n', day_name, n_day_files, out_day_dir);
        else
            out_day_dir = fullfile(cfg.output_root, day_name);
        end

        out_mat_path = fullfile(out_day_dir, sprintf('%s_ion.mat', base_name));
        out_png_path = fullfile(out_day_dir, sprintf('%s_ion.png', base_name));

        % Safe resume check
        if cfg.resume && is_complete_output(out_mat_path, out_png_path, cfg.save_png)
            skipped_count = skipped_count + 1;
            if idx == 1 || idx == num_files || mod(idx, cfg.progress_every) == 0
                fprintf('[%5d/%5d | %5.1f%% | SKIP] %s/%s (done=%d, skip=%d, fail=%d)\n', ...
                        idx, num_files, 100.0 * idx / num_files, day_name, base_name, ...
                        processed_count, skipped_count, failed_count);
            end
            continue;
        end

        t_file = tic;
        try
            % 1. Load & standardize raw oblique ionogram
            raw_data = load(in_filepath);
            if ~all(isfield(raw_data, {'freq', 'hght', 'pwr'}))
                error('run_methodA_batch_blissville_newton:MissingFields', ...
                      'Missing required fields (freq, hght, pwr).');
            end

            raw_freq_vec = double(raw_data.freq(:)');
            if max(raw_freq_vec) > 1e4
                freq_mhz = raw_freq_vec / 1e6;
            else
                freq_mhz = raw_freq_vec;
            end
            hght_km = double(raw_data.hght(:));
            pwr_raw = double(raw_data.pwr);

            if size(pwr_raw, 1) ~= numel(hght_km) || size(pwr_raw, 2) ~= numel(freq_mhz)
                if size(pwr_raw, 1) == numel(freq_mhz) && size(pwr_raw, 2) == numel(hght_km)
                    pwr_raw = pwr_raw.';
                else
                    error('run_methodA_batch_blissville_newton:DimensionMismatch', ...
                          'pwr [%dx%d] does not match hght (%d) x freq (%d).', ...
                          size(pwr_raw, 1), size(pwr_raw, 2), numel(hght_km), numel(freq_mhz));
                end
            end

            % Guard monotonicity for fast interp2
            if any(diff(freq_mhz) <= 0)
                [freq_mhz, s_f] = unique(freq_mhz, 'sorted');
                pwr_raw = pwr_raw(:, s_f);
            end
            if any(diff(hght_km) <= 0)
                [hght_km, s_h] = unique(hght_km, 'sorted');
                pwr_raw = pwr_raw(s_h, :);
            end

            tok = regexp(base_name, '(\d{4})(\d{2})(\d{2})_(\d{2})(\d{2})(\d{2})', 'tokens', 'once');
            if ~isempty(tok)
                ut_time_str = sprintf('%s-%s-%s %s:%s:%s UT', tok{1}, tok{2}, tok{3}, tok{4}, tok{5}, tok{6});
            else
                ut_time_str = base_name;
            end

            pwr_cleaned = max(0.0, pwr_raw);

            % 2. Fast pure warp onto standard 192x96 CADI grid (precomputed maps)
            fill_val = min(pwr_cleaned(:));
            img_vert_raw = interp2(freq_mhz, hght_km, pwr_cleaned, ...
                                   warp_maps.f_ob_map, warp_maps.p_ob_map, 'linear', fill_val);
            if ~isempty(warp_maps.non_phys)
                img_vert_raw(warp_maps.non_phys) = fill_val;
            end

            % 3. Enhance, normalize & apply hard height cutoff
            if isempty(cfg.filter_params)
                img_vert_enh = img_vert_raw;
            else
                col_noise    = prctile(img_vert_raw, cfg.filter_params(1), 1);
                img_vert_enh = img_vert_raw - col_noise;
                img_vert_enh(img_vert_enh < cfg.filter_params(2)) = 0.0;
                img_vert_enh = max(0.0, img_vert_enh);
            end

            if (win_h_bins <= 1 && win_f_bins <= 1) || alpha_blend <= 0.0
                img_vert_enhanced = img_vert_enh;
            else
                img_vert_max = img_vert_enh;
                if win_h_bins > 1, img_vert_max = movmax(img_vert_max, win_h_bins, 1); end
                if win_f_bins > 1, img_vert_max = movmax(img_vert_max, win_f_bins, 2); end
                img_vert_enhanced = (1.0 - alpha_blend) .* img_vert_enh + alpha_blend .* img_vert_max;
            end

            if cfg.use_fixed_clim
                min_db = double(cfg.fixed_clim_vals(1));
                max_db = double(cfg.fixed_clim_vals(2));
            else
                min_db = min(img_vert_enhanced(:));
                max_db = max(img_vert_enhanced(:));
            end
            denom_db = max(1e-6, max_db - min_db);

            X_norm = min(1.0, max(0.0, (img_vert_enhanced - min_db) ./ denom_db));
            if ~isempty(cfg.h_max_km) && cfg.h_max_km > 0
                X_norm(h_grid_cadi > cfg.h_max_km, :) = 0.0;
            end

            % 4. 1-Channel U-Net inference
            dlX = dlarray(single(reshape(X_norm, [numel(h_grid_cadi), numel(f_grid_cadi), 1, 1])), 'SSCB');
            if use_gpu
                dlX = gpuArray(dlX);
            end
            dlY_prob  = predict(trainedNet, dlX);
            unet_prob = double(gather(extractdata(dlY_prob)));
            unet_mask = (unet_prob >= cfg.prob_thr);
            unet_mask(h_grid_cadi < 75.0, :) = false;
            if has_bwarea
                unet_mask = bwareaopen(unet_mask, 4);
            end

            % 5. 1D vertical trace extraction & forward-map to oblique
            [f_vert_tr, h_vert_tr] = extract_vertical_trace_basic(unet_prob, unet_mask, f_grid_cadi, h_grid_cadi);
            [f_ob_tr, R_ob_tr, phi0_deg] = vertical_to_oblique_1d( ...
                f_vert_tr, h_vert_tr, cfg.D_km, cfg.mode_str, cfg.k_corr, cfg.is_half_path);

            % 6. POLAN true-height inversion
            real_profile = run_polan_fortran_wrapper(f_vert_tr, h_vert_tr, cfg.polan_params);

            % 7. Assemble identical Method A ion_data schema & save *_ion.mat
            auto_params = build_auto_params(f_ob_tr, R_ob_tr, f_vert_tr, h_vert_tr, real_profile);

            ion_data = struct();
            ion_data.source_file     = [base_name, '.mat'];
            ion_data.ut_timestamp    = ut_time_str;
            ion_data.processing_date = char(datetime('now', 'Format', 'yyyy-MM-dd HH:mm:ss'));

            ion_data.freq            = raw_data.freq;
            ion_data.freq_mhz        = freq_mhz;
            ion_data.hght            = hght_km';
            ion_data.pwr             = pwr_raw;
            ion_data.pwr_cleaned     = pwr_cleaned;

            ion_data.f_grid_cadi     = f_grid_cadi;
            ion_data.h_grid_cadi     = h_grid_cadi;
            ion_data.X_tensor_1ch    = single(X_norm);
            ion_data.unet_prob       = single(unet_prob);
            ion_data.unet_mask       = unet_mask;

            ion_data.eff_vertical = struct( ...
                'img_vert_raw',      img_vert_raw, ...
                'img_vert_enhanced', img_vert_enhanced, ...
                'f_vert_mhz',        f_vert_tr, ...
                'h_vert_km',         h_vert_tr, ...
                'phi0_deg',          phi0_deg);

            ion_data.scaled_oblique = struct( ...
                'f_ob_mhz', f_ob_tr, ...
                'R_ob_km',  R_ob_tr);

            ion_data.auto_scaled_params = auto_params;
            ion_data.real_profile       = real_profile;

            ion_data.config = struct( ...
                'method',          'Method A Baseline (Pure Equivalent Vertical)', ...
                'use_fixed_clim',  cfg.use_fixed_clim, ...
                'fixed_clim_vals', cfg.fixed_clim_vals, ...
                'filter_params',   cfg.filter_params, ...
                'pool_params',     [win_h_bins, win_f_bins, alpha_blend], ...
                'h_max_km',        cfg.h_max_km, ...
                'D_km',            cfg.D_km, ...
                'mode_str',        cfg.mode_str, ...
                'k_corr',          cfg.k_corr, ...
                'is_half_path',    cfg.is_half_path, ...
                'prob_thr',        cfg.prob_thr, ...
                'polan_params',    cfg.polan_params);

            save(out_mat_path, '-struct', 'ion_data', '-v7.3');

            % 8. Headless 2x2 diagnostic PNG export (reused invisible figure)
            if cfg.save_png
                if cfg.fig_reset_every > 0 && png_counter > 0 && mod(png_counter, cfg.fig_reset_every) == 0
                    safe_close_fig(fig_state);
                    fig_state = [];
                end
                fig_state = export_methodA_png_fast(ion_data, [min_db, max_db], fig_state, out_png_path, cfg.png_dpi);
                png_counter = png_counter + 1;
            end

            t_file_sec      = toc(t_file);
            processed_count = processed_count + 1;
            work_sec_sum    = work_sec_sum + t_file_sec;

            if idx == 1 || idx == num_files || num_files <= 20 || mod(idx, cfg.progress_every) == 0
                avg_sec  = work_sec_sum / max(1, processed_count);
                rem_est  = max(0, num_files - idx);
                eta_str  = format_seconds_hms(avg_sec * rem_est);
                fprintf('[%5d/%5d | %5.1f%% | ETA:%s] %s/%s (%.2fs) | POLAN:%s | foF2=%.2f hmF2=%.1f | done=%d skip=%d fail=%d\n', ...
                        idx, num_files, 100.0 * idx / num_files, eta_str, day_name, base_name, ...
                        t_file_sec, real_profile.status, auto_params.foF2_MHz, auto_params.hmF2_km, ...
                        processed_count, skipped_count, failed_count);
            end

        catch ME
            failed_count = failed_count + 1;
            err_entry = sprintf('[%s] %s | %s: %s', ...
                char(datetime('now', 'Format', 'yyyy-MM-dd HH:mm:ss')), ...
                in_filepath, ME.identifier, ME.message);
            failed_list{end+1, 1} = err_entry; %#ok<AGROW>
            append_error_log(err_filepath, err_entry);
            fprintf('[%5d/%5d | FAIL] %s/%s -> %s: %s\n', ...
                    idx, num_files, day_name, base_name, ME.identifier, ME.message);
        end
    end

    safe_close_fig(fig_state);

    total_elapsed_sec = toc(t_pipeline_start);
    work_elapsed_sec  = toc(t_work_start);
    avg_proc_sec      = work_sec_sum / max(1, processed_count);

    summary_stats = struct( ...
        'total_files',     num_files, ...
        'processed_files', processed_count, ...
        'skipped_files',   skipped_count, ...
        'failed_files',    failed_count, ...
        'elapsed_sec',     total_elapsed_sec, ...
        'avg_sec_per_new', avg_proc_sec, ...
        'model_path',      model_path, ...
        'log_file',        log_filepath, ...
        'error_log',       err_filepath, ...
        'failed_list',     {failed_list});

    fprintf('\n====================================================================================\n');
    fprintf('  METHOD A BATCH RUN COMPLETE\n');
    fprintf('  Scheduled: %d | Processed: %d | Resumed/Skipped: %d | Failed: %d\n', ...
            num_files, processed_count, skipped_count, failed_count);
    fprintf('  Total Wall Time: %s | Loop Time: %s | Avg/New File: %.2f s\n', ...
            format_seconds_hms(total_elapsed_sec), format_seconds_hms(work_elapsed_sec), avg_proc_sec);
    if failed_count > 0
        fprintf('  Error Log: %s\n', err_filepath);
    end
    fprintf('====================================================================================\n');
end

% =========================================================================
% LOCAL HELPERS
% =========================================================================
function model_path = resolve_model_path(user_path, input_root)
    parent_dir = fileparts(input_root);
    candidates = { ...
        user_path, ...
        fullfile(parent_dir, 'cadi_unet_1ch_mixed.mat'), ...
        'N:\Data_Blissville-Boston\cadi_unet_1ch_mixed.mat', ...
        'N:\cadi_proc\cadi_unet_1ch_mixed.mat', ...
        fullfile(input_root, 'cadi_unet_1ch_mixed.mat'), ...
        fullfile(pwd, 'cadi_unet_1ch_mixed.mat') ...
    };
    for k = 1:numel(candidates)
        p = candidates{k};
        if ~isempty(p) && exist(p, 'file') == 2
            model_path = p;
            return;
        end
    end
    error('run_methodA_batch_blissville_newton:ModelNotFound', ...
          'Trained model cadi_unet_1ch_mixed.mat not found in expected paths.');
end

function [file_list, day_list] = collect_raw_oblique_files(input_root, output_root, day_filter)
    out_norm = lower(char(java.io.File(output_root).getCanonicalPath()));
    entries  = dir(input_root);
    is_sub   = [entries.isdir] & ~ismember({entries.name}, {'.', '..'});
    subdirs  = entries(is_sub);

    % Sort day folders chronologically
    [~, s_idx] = sort({subdirs.name});
    subdirs = subdirs(s_idx);

    file_chunks = {};
    day_chunks  = {};

    for d = 1:numel(subdirs)
        dname = subdirs(d).name;
        dfull = fullfile(subdirs(d).folder, dname);
        dnorm = lower(char(java.io.File(dfull).getCanonicalPath()));

        % Strictly exclude output_root ('done') and anything inside it
        if strcmpi(dname, 'done') || strcmp(dnorm, out_norm) || startsWith(dnorm, [out_norm, filesep])
            continue;
        end
        if ~isempty(day_filter) && ~any(strcmp(day_filter, dname))
            continue;
        end

        mats = dir(fullfile(dfull, '*.mat'));
        if isempty(mats), continue; end

        names = {mats.name};
        is_excl = endsWith(names, {'_ion.mat', '_pol.mat'}, 'IgnoreCase', true) | ...
                  startsWith(names, 'cadi_unet_', 'IgnoreCase', true) | ...
                  [mats.isdir];
        mats = mats(~is_excl);
        if isempty(mats), continue; end

        [~, f_ord] = sort({mats.name});
        mats = mats(f_ord);

        n_m = numel(mats);
        f_col = cell(n_m, 1);
        d_col = repmat({dname}, n_m, 1);
        for k = 1:n_m
            f_col{k} = fullfile(mats(k).folder, mats(k).name);
        end
        file_chunks{end+1, 1} = f_col; %#ok<AGROW>
        day_chunks{end+1, 1}  = d_col; %#ok<AGROW>
    end

    if isempty(file_chunks)
        file_list = {};
        day_list  = {};
    else
        file_list = vertcat(file_chunks{:});
        day_list  = vertcat(day_chunks{:});
    end
end

function ok = is_complete_output(out_mat_path, out_png_path, save_png)
    ok = false;
    if exist(out_mat_path, 'file') ~= 2
        return;
    end
    dm = dir(out_mat_path);
    if isempty(dm) || dm(1).bytes <= 0
        return;
    end
    if save_png
        if exist(out_png_path, 'file') ~= 2
            return;
        end
        dp = dir(out_png_path);
        if isempty(dp) || dp(1).bytes <= 0
            return;
        end
    end
    ok = true;
end

function warp_maps = precompute_warp_maps(f_vert_grid, h_vert_grid, D_km, mode_str, k_corr, is_half_path)
    R_E = 6371.2;
    [F_V, H_V] = meshgrid(double(f_vert_grid(:)'), double(h_vert_grid(:)));
    if strcmpi(mode_str, 'flat')
        L_half   = sqrt((0.5 * D_km)^2 + H_V.^2);
        cos_phi0 = H_V ./ max(1e-4, L_half);
        f_ob_map = F_V ./ max(1e-4, cos_phi0);
        non_phys = [];
    else
        theta    = D_km / (2.0 * R_E);
        r_v      = R_E + H_V;
        L_half   = sqrt(R_E^2 + r_v.^2 - 2.0 .* R_E .* r_v .* cos(theta));
        sin_phi0 = (R_E * sin(theta)) ./ L_half;
        cos_eff  = sqrt(max(1e-4, 1.0 - (k_corr .* sin_phi0).^2));
        f_ob_map = F_V ./ cos_eff;
        non_phys = (k_corr .* sin_phi0) >= 0.995;
    end
    if is_half_path
        p_ob_map = L_half;
    else
        p_ob_map = 2.0 .* L_half;
    end
    warp_maps = struct('f_ob_map', f_ob_map, 'p_ob_map', p_ob_map, 'non_phys', non_phys);
end

function [f_vert_tr, h_vert_tr] = extract_vertical_trace_basic(unet_prob, unet_mask, f_grid_cadi, h_grid_cadi)
    num_f  = numel(f_grid_cadi);
    f_list = [];
    h_list = [];
    for c = 1:num_f
        col_mask = unet_mask(:, c);
        if ~any(col_mask), continue; end
        rows    = find(col_mask);
        gap_idx = find(diff(rows) > 5, 1, 'first');
        if ~isempty(gap_idx)
            rows = rows(1:gap_idx);
        end
        weights = unet_prob(rows, c);
        if sum(weights) > 0
            h_val = sum(h_grid_cadi(rows) .* weights) / sum(weights);
        else
            h_val = mean(h_grid_cadi(rows));
        end
        f_list(end+1, 1) = f_grid_cadi(c); %#ok<AGROW>
        h_list(end+1, 1) = h_val;          %#ok<AGROW>
    end
    f_vert_tr = f_list(:)';
    h_vert_tr = h_list(:)';
    if numel(h_vert_tr) >= 5
        h_vert_tr = movmedian(h_vert_tr, 3);
    end
end

function [f_ob, p_ob, phi0_deg] = vertical_to_oblique_1d(f_vert, h_vert, D_km, mode_str, k_corr, is_half_path)
    if isempty(f_vert)
        f_ob = []; p_ob = []; phi0_deg = []; return;
    end
    R_E = 6371.2;
    fv  = double(f_vert(:)');
    hv  = double(h_vert(:)');
    if strcmpi(mode_str, 'flat')
        L_half   = sqrt((0.5 * D_km)^2 + hv.^2);
        cos_phi0 = hv ./ max(1e-4, L_half);
        sin_phi0 = (0.5 * D_km) ./ max(1e-4, L_half);
        f_ob     = fv ./ max(1e-4, cos_phi0);
        phi0_deg = asind(min(1.0, max(0.0, sin_phi0)));
    else
        theta    = D_km / (2.0 * R_E);
        r_v      = R_E + hv;
        L_half   = sqrt(R_E^2 + r_v.^2 - 2.0 .* R_E .* r_v .* cos(theta));
        sin_phi0 = (R_E * sin(theta)) ./ L_half;
        cos_eff  = sqrt(max(1e-4, 1.0 - (k_corr .* sin_phi0).^2));
        f_ob     = fv ./ cos_eff;
        phi0_deg = asind(min(1.0, max(0.0, sin_phi0)));
    end
    if is_half_path, p_ob = L_half; else, p_ob = 2.0 .* L_half; end
end

function real_profile = run_polan_fortran_wrapper(f_vert, h_vert, polan_params)
    real_profile = struct('N_out', 0, 'QQ', [], 'f_virt', double(f_vert(:)), 'h_virt', double(h_vert(:)), ...
        'f_real', [], 'h_real', [], 'foF2', NaN, 'hmF2', NaN, 'f_topside', [], 'h_topside', [], ...
        'dev_f', NaN, 'dev_h', NaN, 'TEC', NaN, 'H_scale', NaN, 'status', 'INSUFFICIENT_POINTS', ...
        'f_real_all', [], 'h_real_all', [], 'Ne_cm3', [], 'FV_raw', [], 'HT_raw', []);
    if numel(f_vert) < 4, return; end
    fv_in = double(f_vert(:));
    ht_in = double(h_vert(:));
    keep_mask = [true; diff(fv_in) > 1e-4];
    fv_in = fv_in(keep_mask);
    ht_in = ht_in(keep_mask);
    if numel(fv_in) < 4, return; end
    [outStruct, FV, HT, ~, ~] = polan_fortran_exact( ...
        fv_in, ht_in, polan_params(1), polan_params(2), polan_params(3), ...
        polan_params(4), polan_params(5), polan_params(6));
    real_profile        = outStruct;
    real_profile.FV_raw = FV;
    real_profile.HT_raw = HT;
end

function auto_params = build_auto_params(f_ob_tr, R_ob_tr, f_vert_tr, h_vert_tr, real_profile)
    auto_params = struct();
    if ~isempty(f_ob_tr)
        auto_params.MOF_oblique_MHz  = max(f_ob_tr);
        auto_params.h_min_oblique_km = min(R_ob_tr);
    else
        auto_params.MOF_oblique_MHz  = NaN;
        auto_params.h_min_oblique_km = NaN;
    end
    if ~isempty(f_vert_tr)
        auto_params.foF2_virt_max_MHz = max(f_vert_tr);
        auto_params.hpF_min_km        = min(h_vert_tr);
    else
        auto_params.foF2_virt_max_MHz = NaN;
        auto_params.hpF_min_km        = NaN;
    end
    if ~isempty(real_profile.foF2) && ~isnan(real_profile.foF2) && real_profile.foF2 > 0
        auto_params.foF2_MHz   = real_profile.foF2;
        auto_params.hmF2_km    = real_profile.hmF2;
        auto_params.ScaleHt_km = real_profile.H_scale;
        auto_params.TEC        = real_profile.TEC;
        auto_params.NmF2_el_m3 = 1.24e10 * (real_profile.foF2 ^ 2);
    else
        auto_params.foF2_MHz   = auto_params.foF2_virt_max_MHz;
        auto_params.hmF2_km    = NaN;
        auto_params.ScaleHt_km = NaN;
        auto_params.TEC        = NaN;
        auto_params.NmF2_el_m3 = NaN;
    end
end

function fig_state = export_methodA_png_fast(ion_data, clim_range, fig_state, out_png_path, png_dpi)
    if isempty(fig_state) || ~isvalid(fig_state.fig)
        fig_state = init_invisible_methodA_figure(ion_data, clim_range);
    end

    pool = ion_data.config.pool_params;
    if isempty(ion_data.config.h_max_km)
        sg_str = sprintf('Method A Baseline | %s | D = %.0f km, Pool = [%d, %d]', ...
                         ion_data.ut_timestamp, ion_data.config.D_km, pool(1), pool(2));
    else
        sg_str = sprintf('Method A Baseline | %s | D = %.0f km, Pool = [%d, %d], Cut > %.0f km', ...
                         ion_data.ut_timestamp, ion_data.config.D_km, pool(1), pool(2), ion_data.config.h_max_km);
    end
    fig_state.tl_title.String = sg_str;

    % Tile 1: Tensor [0, 1] + U-Net vertical trace
    set(fig_state.h1, 'CData', double(ion_data.X_tensor_1ch));
    set_xy(fig_state.l1_w, ion_data.eff_vertical.f_vert_mhz, ion_data.eff_vertical.h_vert_km);
    set_xy(fig_state.l1_m, ion_data.eff_vertical.f_vert_mhz, ion_data.eff_vertical.h_vert_km);

    % Tile 2: Sigmoid probability
    set(fig_state.h2, 'CData', double(ion_data.unet_prob));

    % Tile 3: Native oblique ionogram (update grid if freq/hght changed)
    need_grid = ~isequal(ion_data.freq_mhz, fig_state.last_freq) || ...
                ~isequal(ion_data.hght, fig_state.last_hght);
    if need_grid
        [F_OB, H_OB] = meshgrid(ion_data.freq_mhz, ion_data.hght);
        set(fig_state.h3, 'XData', F_OB, 'YData', H_OB, 'CData', ion_data.pwr_cleaned);
        xlim(fig_state.ax3, [min(ion_data.freq_mhz), max(ion_data.freq_mhz)]);
        ylim(fig_state.ax3, [min(ion_data.hght), max(ion_data.hght)]);
        f_ticks_cand = [1, 1.5, 2, 3, 4, 5, 7, 10, 15, 20];
        ft = f_ticks_cand(f_ticks_cand >= min(ion_data.freq_mhz) & f_ticks_cand <= max(ion_data.freq_mhz));
        if ~isempty(ft)
            xticks(fig_state.ax3, ft);
            xticklabels(fig_state.ax3, arrayfun(@(x) sprintf('%g', x), ft, 'UniformOutput', false));
        end
        fig_state.last_freq = ion_data.freq_mhz;
        fig_state.last_hght = ion_data.hght;
    else
        set(fig_state.h3, 'CData', ion_data.pwr_cleaned);
    end
    clim(fig_state.ax3, clim_range);
    set_xy(fig_state.l3_w, ion_data.scaled_oblique.f_ob_mhz, ion_data.scaled_oblique.R_ob_km);
    set_xy(fig_state.l3_k, ion_data.scaled_oblique.f_ob_mhz, ion_data.scaled_oblique.R_ob_km);

    % Tile 4: Raw equivalent vertical + POLAN real height
    set(fig_state.h4, 'CData', ion_data.eff_vertical.img_vert_raw);
    clim(fig_state.ax4, clim_range);
    set_xy(fig_state.l4_v, ion_data.eff_vertical.f_vert_mhz, ion_data.eff_vertical.h_vert_km);
    set_xy(fig_state.l4_r, ion_data.real_profile.f_real_all, ion_data.real_profile.h_real_all);
    if ~isnan(ion_data.real_profile.foF2) && ~isnan(ion_data.real_profile.hmF2)
        set(fig_state.l4_p, 'XData', ion_data.real_profile.foF2, 'YData', ion_data.real_profile.hmF2);
    else
        set(fig_state.l4_p, 'XData', NaN, 'YData', NaN);
    end
    fig_state.t4.String = sprintf('4. Raw Equiv. Vertical & POLAN (foF2=%.2f MHz, hmF2=%.0f km, SH=%.0f km)', ...
        ion_data.auto_scaled_params.foF2_MHz, ion_data.auto_scaled_params.hmF2_km, ion_data.auto_scaled_params.ScaleHt_km);

    exportgraphics(fig_state.fig, out_png_path, 'Resolution', png_dpi);
end

function fig_state = init_invisible_methodA_figure(ion_data, clim_range)
    fig = figure('Name', 'Method A Batch Diagnostic', 'Color', 'w', ...
                 'Units', 'pixels', 'Position', [50, 50, 1200, 900], ...
                 'Visible', 'off', 'IntegerHandle', 'off', 'HandleVisibility', 'off');
    tl = tiledlayout(fig, 2, 2, 'TileSpacing', 'compact', 'Padding', 'compact');
    tl_title = title(tl, '', 'FontSize', 11, 'FontWeight', 'bold');

    [F_CADI, H_CADI] = meshgrid(ion_data.f_grid_cadi, ion_data.h_grid_cadi);
    [F_OB, H_OB]     = meshgrid(ion_data.freq_mhz, ion_data.hght);

    % Tile 1
    ax1 = nexttile(tl, 1);
    h1  = pcolor(ax1, F_CADI, H_CADI, double(ion_data.X_tensor_1ch));
    set(h1, 'EdgeColor', 'none', 'HandleVisibility', 'off'); hold(ax1, 'on');
    l1_w = plot(ax1, NaN, NaN, 'w-', 'LineWidth', 2.5);
    l1_m = plot(ax1, NaN, NaN, 'm-', 'LineWidth', 1.5);
    if ~isempty(ion_data.config.h_max_km)
        yline(ax1, ion_data.config.h_max_km, 'r--', 'LineWidth', 1.5, 'HandleVisibility', 'off');
        t1_str = sprintf('1. Tensor [0, 1] (Cut > %.0f km) + Trace', ion_data.config.h_max_km);
    else
        t1_str = '1. Tensor [0, 1] + U-Net Trace';
    end
    format_diag_axes(ax1, ion_data.f_grid_cadi, ion_data.h_grid_cadi, [0, 1]);
    ylabel(ax1, 'Equiv. Virtual Height, km', 'FontWeight', 'bold');
    title(ax1, t1_str, 'FontWeight', 'bold');

    % Tile 2
    ax2 = nexttile(tl, 2);
    h2  = pcolor(ax2, F_CADI, H_CADI, double(ion_data.unet_prob));
    set(h2, 'EdgeColor', 'none', 'HandleVisibility', 'off'); hold(ax2, 'on');
    if ~isempty(ion_data.config.h_max_km)
        yline(ax2, ion_data.config.h_max_km, 'r--', 'LineWidth', 1.5, 'HandleVisibility', 'off');
    end
    format_diag_axes(ax2, ion_data.f_grid_cadi, ion_data.h_grid_cadi, [0, 1]);
    ylabel(ax2, 'Equiv. Virtual Height, km', 'FontWeight', 'bold');
    title(ax2, '2. 1-Channel U-Net Sigmoid Probability', 'FontWeight', 'bold');

    % Tile 3
    ax3 = nexttile(tl, 3);
    h3  = pcolor(ax3, F_OB, H_OB, ion_data.pwr_cleaned);
    set(h3, 'EdgeColor', 'none', 'HandleVisibility', 'off'); hold(ax3, 'on');
    l3_w = plot(ax3, NaN, NaN, 'w-', 'LineWidth', 2.5);
    l3_k = plot(ax3, NaN, NaN, 'k--', 'LineWidth', 1.5);
    format_diag_axes(ax3, ion_data.freq_mhz, ion_data.hght, clim_range);
    xlabel(ax3, 'Oblique Frequency, MHz', 'FontWeight', 'bold');
    ylabel(ax3, 'Slant Distance R'', km', 'FontWeight', 'bold');
    title(ax3, '3. Native Oblique Ionogram + Mapped Trace', 'FontWeight', 'bold');

    % Tile 4
    ax4 = nexttile(tl, 4);
    h4  = pcolor(ax4, F_CADI, H_CADI, ion_data.eff_vertical.img_vert_raw);
    set(h4, 'EdgeColor', 'none', 'HandleVisibility', 'off'); hold(ax4, 'on');
    l4_v = plot(ax4, NaN, NaN, 'w-', 'LineWidth', 2.5, 'DisplayName', 'Virtual h''(f_v)');
    l4_r = plot(ax4, NaN, NaN, 'g-', 'LineWidth', 2.2, 'DisplayName', 'POLAN Real N(h)');
    l4_p = plot(ax4, NaN, NaN, 'ro', 'MarkerSize', 7, 'MarkerFaceColor', 'y', 'DisplayName', 'Peak (foF2, hmF2)');
    format_diag_axes(ax4, ion_data.f_grid_cadi, ion_data.h_grid_cadi, clim_range);
    xlabel(ax4, 'Equivalent Vertical / Plasma Frequency, MHz', 'FontWeight', 'bold');
    ylabel(ax4, 'Height, km', 'FontWeight', 'bold');
    t4 = title(ax4, '4. Raw Equiv. Vertical & POLAN', 'FontWeight', 'bold');
    legend(ax4, [l4_v, l4_r, l4_p], 'Location', 'northwest', 'TextColor', 'w', 'Color', [0.15 0.15 0.15]);

    fig_state = struct( ...
        'fig', fig, 'tl_title', tl_title, ...
        'ax1', ax1, 'h1', h1, 'l1_w', l1_w, 'l1_m', l1_m, ...
        'ax2', ax2, 'h2', h2, ...
        'ax3', ax3, 'h3', h3, 'l3_w', l3_w, 'l3_k', l3_k, ...
        'ax4', ax4, 'h4', h4, 'l4_v', l4_v, 'l4_r', l4_r, 'l4_p', l4_p, 't4', t4, ...
        'last_freq', ion_data.freq_mhz, 'last_hght', ion_data.hght);
end

function set_xy(h_line, x, y)
    if isempty(x) || isempty(y)
        set(h_line, 'XData', NaN, 'YData', NaN);
    else
        set(h_line, 'XData', x, 'YData', y);
    end
end

function format_diag_axes(ax, f_vec, h_vec, clim_range)
    f_ticks_cand = [1, 1.5, 2, 3, 4, 5, 7, 10, 15, 20];
    set(ax, 'XScale', 'log', 'YDir', 'normal', 'TickDir', 'out', ...
            'FontSize', 9.5, 'LineWidth', 1.0, 'Box', 'on', 'Layer', 'top');
    xlim(ax, [min(f_vec), max(f_vec)]);
    ylim(ax, [min(h_vec), max(h_vec)]);
    pbaspect(ax, [1 1 1]);
    f_ticks = f_ticks_cand(f_ticks_cand >= min(f_vec) & f_ticks_cand <= max(f_vec));
    if ~isempty(f_ticks)
        xticks(ax, f_ticks);
        xticklabels(ax, arrayfun(@(x) sprintf('%g', x), f_ticks, 'UniformOutput', false));
    end
    grid(ax, 'on');
    colormap(ax, jet(256));
    clim(ax, clim_range);
    colorbar(ax);
end

function safe_close_fig(fig_state)
    if ~isempty(fig_state) && isstruct(fig_state) && isfield(fig_state, 'fig') && isvalid(fig_state.fig)
        delete(fig_state.fig);
    end
end

function append_error_log(err_filepath, line_str)
    fid = fopen(err_filepath, 'a');
    if fid ~= -1
        fprintf(fid, '%s\n', line_str);
        fclose(fid);
    end
end

function str = format_seconds_hms(sec)
    if isnan(sec) || isinf(sec) || sec < 0, str = '--:--:--'; return; end
    hrs  = floor(sec / 3600);
    mins = floor(mod(sec, 3600) / 60);
    secs = round(mod(sec, 60));
    if secs == 60, secs = 0; mins = mins + 1; end
    if mins == 60, mins = 0; hrs  = hrs + 1;  end
    str = sprintf('%02d:%02d:%02d', hrs, mins, secs);
end

function f_grid_cadi = get_standard_cadi_f_grid()
    f_grid_cadi = [1.500000000000000, 1.560000000000000, 1.583260000000000, 1.626610000000000, 1.671140000000000, 1.716890000000000, 1.763900000000000, 1.812190000000000, 1.861810000000000, 1.912780000000000, 1.965150000000000, 2.018000000000000, 2.074230000000000, 2.131020000000000, 2.200000000000000, 2.249300000000000, 2.310890000000000, 2.374150000000000, 2.439160000000000, 2.510000000000000, 2.574540000000000, 2.645030000000000, 2.717450000000000, 2.791850000000000, 2.868280000000000, 2.946810000000000, 3.027490000000000, 3.110380000000000, 3.195540000000000, 3.283030000000000, 3.372910000000000, 3.465260000000000, 3.560130000000000, 3.657600000000000, 3.757740000000000, 3.860620000000000, 3.966320000000000, 4.074910000000000, 4.187000000000000, 4.301090000000000, 4.418850000000000, 4.539830000000000, 4.664120000000000, 4.791820000000000, 4.933000000000000, 5.057800000000000, 5.201000000000000, 5.338540000000000, 5.484700000000000, 5.634860000000000, 5.789140000000000, 5.947630000000000, 6.110470000000000, 6.278000000000000, 6.449640000000000, 6.626220000000000, 6.813000000000000, 6.994020000000000, 7.185510000000000, 7.382230000000000, 7.584350000000000, 7.792000000000000, 8.005330000000001, 8.224500000000001, 8.449680000000001, 8.681010000000001, 8.918690000000000, 9.162870000000000, 9.393730000000000, 10.208299999999999, 10.487800000000000, 10.774900000000001, 11.069900000000001, 11.372999999999999, 11.584400000000000, 12.114300000000000, 12.332900000000000, 12.670600000000000, 13.017500000000000, 13.500000000000000, 13.840000000000000, 14.116199999999999, 14.502700000000001, 14.890000000000001, 15.826800000000000, 16.157399999999999, 16.599699999999999, 17.054200000000002, 17.421099999999999, 18.000800000000002, 18.493700000000000, 19.030000000000001, 19.557191940715825, 20.098988786442458, 20.655795139818718, 21.228026812272187];
end

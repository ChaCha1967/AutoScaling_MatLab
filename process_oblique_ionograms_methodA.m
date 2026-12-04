function summary_stats = process_oblique_ionograms_methodA( ...
    root_data_dir, output_root_dir, use_fixed_clim, fixed_clim_vals, ...
    filter_params, pool_params, h_max_km, ...
    D_km, mode_str, k_corr, is_half_path, prob_thr, polan_params, do_plot, save_png)
% PROCESS_OBLIQUE_IONOGRAMS_METHODA Modified Method A ("Warp-First, Trace-Second")
% batch processing pipeline for oblique ionograms (Blissville - Boston, D = 520 km).
%
% MODIFIED BASELINE:
%   - Warps raw oblique directly to Equivalent Vertical without filtering (img_vert_raw).
%   - Tile 4 shows the pure unfiltered Equivalent Vertical ionogram in dB.
%   - Pooling (broadening) and filtering are applied on the Equivalent Vertical grid.
%   - The resulting matrix is normalized into a [0, 1] tensor.
%   - Tensor values above h_max_km are hard-zeroed to mask out 2F reflections.
%   - Tile 1 displays the actual 1-channel Tensor [0, 1] fed to the U-Net.

    t_pipeline_start = tic;

    % =====================================================================
    % 1. HANDLE DEFAULT INPUT ARGUMENTS
    % =====================================================================
    if nargin < 1 || isempty(root_data_dir)
        root_data_dir = uigetdir(pwd, 'Select Root Data Folder (Matlab_data)');
        if isequal(root_data_dir, 0)
            error('process_oblique_ionograms_methodA:Cancelled', 'Directory selection cancelled.');
        end
    end
    if nargin < 2, output_root_dir = ''; end
    if nargin < 3 || isempty(use_fixed_clim),  use_fixed_clim  = true;        end
    if nargin < 4 || isempty(fixed_clim_vals), fixed_clim_vals = [0, 30];     end
    if nargin < 5,                             filter_params   = [];          end
    if nargin < 6 || isempty(pool_params),     pool_params     = [4, 2, 1.0]; end
    if nargin < 7 || isempty(h_max_km),        h_max_km        = [];          end
    if nargin < 8 || isempty(D_km),            D_km            = 520.0;       end
    if nargin < 9 || isempty(mode_str),        mode_str        = 'spherical'; end
    if nargin < 10 || isempty(k_corr),         k_corr          = 1.08;        end
    if nargin < 11 || isempty(is_half_path),   is_half_path    = true;        end
    if nargin < 12 || isempty(prob_thr),       prob_thr        = 0.50;        end
    if nargin < 13 || isempty(polan_params)
        polan_params = [1.40, 80.0, 0.0, 0.0, 10.0, -10];
    end
    if nargin < 14 || isempty(do_plot),        do_plot         = false;       end
    if nargin < 15 || isempty(save_png),       save_png        = false;       end

    if exist('polan_fortran_exact', 'file') ~= 2
        error('process_oblique_ionograms_methodA:PolanNotFound', ...
              'Function polan_fortran_exact.m was not found in the current working directory or MATLAB path.');
    end

    % Parse pre-warp pooling parameters
    win_h_bins  = max(1, round(pool_params(1)));
    win_f_bins  = 1;
    alpha_blend = 1.0;
    if numel(pool_params) >= 2, win_f_bins  = max(1, round(pool_params(2))); end
    if numel(pool_params) >= 3, alpha_blend = min(1.0, max(0.0, double(pool_params(3)))); end

    % =====================================================================
    % 2. INITIALIZATION & MODEL LOADING
    % =====================================================================
    fprintf('====================================================================================\n');
    fprintf('   METHOD A PIPELINE (PURE WARP -> POOL -> TENSOR CUTOFF)                           \n');
    fprintf('====================================================================================\n');
    fprintf('[INIT] Root Data Dir    : %s\n', root_data_dir);
    fprintf('[INIT] Path Geometry    : D = %.1f km (%s, k = %.2f)\n', D_km, mode_str, k_corr);
    fprintf('[INIT] Tensor Broadening: [H=%d, F=%d, alpha=%.2f]\n', win_h_bins, win_f_bins, alpha_blend);
    if isempty(h_max_km)
        fprintf('[INIT] Tensor Height Cut: None\n');
    else
        fprintf('[INIT] Tensor Height Cut: > %.1f km (Zeroed)\n', h_max_km);
    end
    if isempty(filter_params)
        fprintf('[INIT] Oblique Cleaning : Raw zero-clamping only (max(0, pwr))\n');
    else
        fprintf('[INIT] Oblique Cleaning : Column Prctile=%.0f%%, Margin=%.1f dB\n', ...
                filter_params(1), filter_params(2));
    end
    if use_fixed_clim
        fprintf('[INIT] dB Normalization : Fixed [%.1f, %.1f] dB -> [0, 1]\n', fixed_clim_vals(1), fixed_clim_vals(2));
    end

    use_gpu = canUseGPU();
    if use_gpu
        gpu_dev = gpuDevice();
        fprintf('[INIT] Execution Device : GPU (%s)\n', gpu_dev.Name);
    else
        fprintf('[INIT] Execution Device : CPU (GPU not available)\n');
    end
    drawnow;

    model_path = fullfile(root_data_dir, 'cadi_unet_1ch_mixed.mat');
    if ~exist(model_path, 'file')
        if exist(fullfile(pwd, 'cadi_unet_1ch_mixed.mat'), 'file')
            model_path = fullfile(pwd, 'cadi_unet_1ch_mixed.mat');
        else
            error('process_oblique_ionograms_methodA:ModelNotFound', ...
                  'Trained model cadi_unet_1ch_mixed.mat not found in %s or current directory.', root_data_dir);
        end
    end

    fprintf('[INIT] Loading 1-Channel U-Net model (%s)... ', model_path);
    drawnow;
    t_load_net = tic;
    model_data = load(model_path, 'trainedNet');
    trainedNet = model_data.trainedNet;
    fprintf('Done (%.2f s).\n', toc(t_load_net));

    % =====================================================================
    % 3. DEFINE STANDARD CADI GRIDS (192 x 96) & SCAN DIRECTORY
    % =====================================================================
    f_grid_cadi = get_standard_cadi_f_grid(); 
    h_grid_cadi = (0 : 3 : 573)';             

    fprintf('[SCAN] Scanning directory tree for raw oblique *.mat files... ');
    drawnow;
    t_scan = tic;
    [file_list, folder_list] = collect_oblique_mat_files(root_data_dir);
    num_files   = numel(file_list);
    unique_dirs = unique(folder_list, 'stable');
    fprintf('Done (%.2f s).\n', toc(t_scan));

    if num_files == 0
        warning('No raw oblique files found.');
        summary_stats = struct('total_files', 0, 'processed_files', 0, 'failed_files', 0, 'elapsed_sec', toc(t_pipeline_start));
        return;
    end

    fprintf('[SCAN] Found %d raw ionogram file(s) across %d folder(s).\n', num_files, numel(unique_dirs));
    fprintf('====================================================================================\n');
    drawnow;

    processed_count = 0;
    failed_count    = 0;
    current_folder_printed = '';
    t_loop_start = tic;
    fig_diag = [];

    % =====================================================================
    % 4. MAIN PROCESSING LOOP
    % =====================================================================
    for idx = 1:num_files
        t_file_start = tic;
        in_filepath = file_list{idx};
        [in_folder, base_name, ~] = fileparts(in_filepath);

        if ~strcmp(in_folder, current_folder_printed)
            current_folder_printed = in_folder;
            [~, folder_name_only] = fileparts(in_folder);
            files_in_this_folder  = sum(strcmp(folder_list, in_folder));
            fprintf('\n>>> Folder: %s (%d files) | Path: %s\n', folder_name_only, files_in_this_folder, in_folder);
        end

        if isempty(output_root_dir)
            out_folder = in_folder;
        else
            rel_path = erase(in_folder, root_data_dir);
            rel_path = regexprep(rel_path, '^[\\/]+', '');
            out_folder = fullfile(output_root_dir, rel_path);
            if ~exist(out_folder, 'dir')
                mkdir(out_folder);
            end
        end

        out_filename = sprintf('%s_ion.mat', base_name);
        out_filepath = fullfile(out_folder, out_filename);

        pct_done = (idx - 1) / num_files * 100.0;
        if idx > 1
            elapsed_loop = toc(t_loop_start);
            avg_time_per_file = elapsed_loop / (idx - 1);
            eta_sec = avg_time_per_file * (num_files - idx + 1);
            eta_str = format_seconds_hms(eta_sec);
        else
            eta_str = 'calc...';
        end

        fprintf('[%4d/%4d | %5.1f%% | ETA: %s] %s: ', idx, num_files, pct_done, eta_str, base_name);
        drawnow('limitrate');

        try
            % -------------------------------------------------------------
            % STAGE 1: Load & Clean Raw Oblique Matrix
            % -------------------------------------------------------------
            fprintf('1.Load '); drawnow('limitrate');

            raw_data = load(in_filepath);
            if ~all(isfield(raw_data, {'freq', 'hght', 'pwr'}))
                fprintf('-> [SKIPPED]\n'); failed_count = failed_count + 1; continue;
            end

            raw_freq_vec = double(raw_data.freq(:)');
            if max(raw_freq_vec) > 1e4, freq_mhz = raw_freq_vec / 1e6; else, freq_mhz = raw_freq_vec; end
            hght_km = double(raw_data.hght(:));
            pwr_raw = double(raw_data.pwr);

            if size(pwr_raw, 1) ~= numel(hght_km) || size(pwr_raw, 2) ~= numel(freq_mhz)
                if size(pwr_raw, 1) == numel(freq_mhz) && size(pwr_raw, 2) == numel(hght_km)
                    pwr_raw = pwr_raw.';
                else
                    error('Dimension mismatch.');
                end
            end

            tok = regexp(base_name, '(\d{4})(\d{2})(\d{2})_(\d{2})(\d{2})(\d{2})', 'tokens', 'once');
            if ~isempty(tok), ut_time_str = sprintf('%s-%s-%s %s:%s:%s UT', tok{1}, tok{2}, tok{3}, tok{4}, tok{5}, tok{6}); else, ut_time_str = base_name; end

            pwr_cleaned = max(0.0, pwr_raw);

            % -------------------------------------------------------------
            % STAGE 2: PURE Warp to Equivalent Vertical on CADI Grid
            % -------------------------------------------------------------
            fprintf('-> 2.Warp2D '); drawnow('limitrate');

            img_vert_raw = cadi_warp_oblique_core( ...
                pwr_cleaned, freq_mhz, hght_km, f_grid_cadi, h_grid_cadi, ...
                D_km, mode_str, k_corr, is_half_path);

            % -------------------------------------------------------------
            % STAGE 3: Enhance & Normalize Tensor
            % -------------------------------------------------------------
            fprintf('-> 3.Tensor '); drawnow('limitrate');
            
            % 3.1 Filtering (Optional)
            if isempty(filter_params)
                img_vert_enh = img_vert_raw;
            else
                noise_prctile   = filter_params(1);
                noise_margin_db = filter_params(2);
                col_noise       = prctile(img_vert_raw, noise_prctile, 1);
                img_vert_enh    = img_vert_raw - col_noise;
                img_vert_enh(img_vert_enh < noise_margin_db) = 0.0;
                img_vert_enh    = max(0.0, img_vert_enh);
            end

            % 3.2 Broadening (Pooling) on the Equivalent Vertical Grid
            if (win_h_bins <= 1 && win_f_bins <= 1) || alpha_blend <= 0.0
                img_vert_enhanced = img_vert_enh;
            else
                img_vert_max = img_vert_enh;
                if win_h_bins > 1, img_vert_max = movmax(img_vert_max, win_h_bins, 1); end
                if win_f_bins > 1, img_vert_max = movmax(img_vert_max, win_f_bins, 2); end
                img_vert_enhanced = (1.0 - alpha_blend) .* img_vert_enh + alpha_blend .* img_vert_max;
            end

            % 3.3 Normalization
            if use_fixed_clim
                min_db = double(fixed_clim_vals(1));
                max_db = double(fixed_clim_vals(2));
            else
                min_db = min(img_vert_enhanced(:));
                max_db = max(img_vert_enhanced(:));
            end
            denom_db = max(1e-6, max_db - min_db);

            X_norm = (img_vert_enhanced - min_db) ./ denom_db;
            X_norm = min(1.0, max(0.0, X_norm));

            % 3.4 Hard height cutoff for tensor values
            if ~isempty(h_max_km) && h_max_km > 0
                X_norm(h_grid_cadi > h_max_km, :) = 0.0;
            end

            % -------------------------------------------------------------
            % STAGE 4: Run 1-Channel U-Net Inference
            % -------------------------------------------------------------
            fprintf('-> 4.U-Net '); drawnow('limitrate');

            dlX = dlarray(single(reshape(X_norm, [numel(h_grid_cadi), numel(f_grid_cadi), 1, 1])), 'SSCB');
            if use_gpu
                dlX = gpuArray(dlX);
            end

            dlY_prob  = predict(trainedNet, dlX);
            unet_prob = double(gather(extractdata(dlY_prob)));
            unet_mask = (unet_prob >= prob_thr);
            
            unet_mask(h_grid_cadi < 75.0, :) = false;
            if exist('bwareaopen', 'file') == 2
                unet_mask = bwareaopen(unet_mask, 4);
            end

            % -------------------------------------------------------------
            % STAGE 5: Extract 1D Vertical Trace & Forward-Map to Oblique
            % -------------------------------------------------------------
            fprintf('-> 5.Trace1D '); drawnow('limitrate');

            [f_vert_tr, h_vert_tr] = extract_vertical_trace_basic(unet_prob, unet_mask, f_grid_cadi, h_grid_cadi);
            [f_ob_tr, R_ob_tr, phi0_deg] = vertical_to_oblique_1d(f_vert_tr, h_vert_tr, D_km, mode_str, k_corr, is_half_path);

            % -------------------------------------------------------------
            % STAGE 6: True-Height Inversion via polan_fortran_exact.m
            % -------------------------------------------------------------
            fprintf('-> 6.POLAN '); drawnow('limitrate');

            real_profile = run_polan_fortran_wrapper(f_vert_tr, h_vert_tr, polan_params);

            % -------------------------------------------------------------
            % STAGE 7: Save Output File
            % -------------------------------------------------------------
            fprintf('-> 7.Save '); drawnow('limitrate');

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
                'use_fixed_clim',  use_fixed_clim, ...
                'fixed_clim_vals', fixed_clim_vals, ...
                'filter_params',   filter_params, ...
                'pool_params',     [win_h_bins, win_f_bins, alpha_blend], ...
                'h_max_km',        h_max_km, ...
                'D_km',            D_km, ...
                'mode_str',        mode_str, ...
                'k_corr',          k_corr, ...
                'is_half_path',    is_half_path, ...
                'prob_thr',        prob_thr, ...
                'polan_params',    polan_params);

            save(out_filepath, '-struct', 'ion_data', '-v7.3');
            processed_count = processed_count + 1;
            t_file_sec = toc(t_file_start);

            fprintf('| OK (%.2fs) | POLAN:%s | MOF=%.2f | foF2=%.2f MHz | hmF2=%.1f km | SH=%.1f km', ...
                    t_file_sec, real_profile.status, auto_params.MOF_oblique_MHz, ...
                    auto_params.foF2_MHz, auto_params.hmF2_km, auto_params.ScaleHt_km);
            drawnow('limitrate');

            if do_plot || save_png
                fig_diag = plot_methodA_baseline_diagnostic(ion_data, [min_db, max_db], fig_diag, do_plot, save_png, out_filepath);
                drawnow;
            end
            fprintf('\n');

        catch ME
            fprintf('-> [FAILED: %s]\n', ME.message);
            failed_count = failed_count + 1;
            drawnow;
        end
    end

    if ~isempty(fig_diag) && isvalid(fig_diag) && ~do_plot
        close(fig_diag);
    end

    total_elapsed_sec = toc(t_pipeline_start);
    summary_stats = struct('total_files', num_files, 'processed_files', processed_count, 'failed_files', failed_count, 'elapsed_sec', total_elapsed_sec);

    fprintf('\n====================================================================================\n');
    fprintf('   METHOD A BASELINE BATCH PROCESSING COMPLETE!                                     \n');
    fprintf('   Total Files : %d | Processed : %d | Failed/Skipped : %d\n', num_files, processed_count, failed_count);
    fprintf('   Total Time  : %s (Avg: %.2f s/file)\n', format_seconds_hms(total_elapsed_sec), total_elapsed_sec / max(1, num_files));
    fprintf('====================================================================================\n');
end

% =========================================================================
% HELPER FUNCTIONS
% =========================================================================
function [f_vert_tr, h_vert_tr] = extract_vertical_trace_basic(unet_prob, unet_mask, f_grid_cadi, h_grid_cadi)
    num_f   = numel(f_grid_cadi);
    f_list  = [];
    h_list  = [];
    for c = 1:num_f
        col_mask = unet_mask(:, c);
        if ~any(col_mask), continue; end
        rows = find(col_mask);
        diff_r  = diff(rows);
        gap_idx = find(diff_r > 5, 1, 'first');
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
    fb        = polan_params(1);
    dip       = polan_params(2);
    start_val = polan_params(3);
    amode     = polan_params(4);
    valley    = polan_params(5);
    list_flag = polan_params(6);
    fv_in = double(f_vert(:));
    ht_in = double(h_vert(:));
    keep_mask = [true; diff(fv_in) > 1e-4];
    fv_in = fv_in(keep_mask);
    ht_in = ht_in(keep_mask);
    if numel(fv_in) < 4, return; end
    [outStruct, FV, HT, ~, ~] = polan_fortran_exact(fv_in, ht_in, fb, dip, start_val, amode, valley, list_flag);
    real_profile        = outStruct;
    real_profile.FV_raw = FV;
    real_profile.HT_raw = HT;
end

function img_vert = cadi_warp_oblique_core(img_ob, f_ob_vec, p_ob_vec, f_vert_grid, h_vert_grid, D_km, mode_str, k_corr, is_half_path)
    if exist('cadi_warp_oblique_matrix', 'file') == 2
        img_vert = cadi_warp_oblique_matrix(img_ob, f_ob_vec, p_ob_vec, f_vert_grid, h_vert_grid, D_km, mode_str, k_corr, is_half_path);
        return;
    end
    R_E = 6371.2;
    [F_V, H_V] = meshgrid(double(f_vert_grid(:)'), double(h_vert_grid(:)));
    if strcmpi(mode_str, 'flat')
        L_half   = sqrt((0.5 * D_km)^2 + H_V.^2);
        cos_phi0 = H_V ./ max(1e-4, L_half);
        f_ob_map = F_V ./ max(1e-4, cos_phi0);
    else
        theta    = D_km / (2.0 * R_E);
        r_v      = R_E + H_V;
        L_half   = sqrt(R_E^2 + r_v.^2 - 2.0 .* R_E .* r_v .* cos(theta));
        sin_phi0 = (R_E * sin(theta)) ./ L_half;
        cos_eff  = sqrt(max(1e-4, 1.0 - (k_corr .* sin_phi0).^2));
        f_ob_map = F_V ./ cos_eff;
    end
    if is_half_path, p_ob_map = L_half; else, p_ob_map = 2.0 .* L_half; end
    [F_OB_GRID, P_OB_GRID] = meshgrid(double(f_ob_vec(:)'), double(p_ob_vec(:)));
    fill_val = min(double(img_ob(:)));
    img_vert = interp2(F_OB_GRID, P_OB_GRID, double(img_ob), f_ob_map, p_ob_map, 'linear', fill_val);
    if ~strcmpi(mode_str, 'flat')
        img_vert((k_corr .* sin_phi0) >= 0.995) = fill_val;
    end
end

function [file_list, folder_list] = collect_oblique_mat_files(root_data_dir)
    all_mat = dir(fullfile(root_data_dir, '**', '*.mat'));
    is_excluded = endsWith({all_mat.name}, {'_ion.mat', '_pol.mat'}, 'IgnoreCase', true) | startsWith({all_mat.name}, 'cadi_unet_', 'IgnoreCase', true);
    valid_mat = all_mat(~is_excluded);
    file_list   = cell(numel(valid_mat), 1);
    folder_list = cell(numel(valid_mat), 1);
    for k = 1:numel(valid_mat)
        file_list{k}   = fullfile(valid_mat(k).folder, valid_mat(k).name);
        folder_list{k} = valid_mat(k).folder;
    end
end

function str = format_seconds_hms(sec)
    if isnan(sec) || isinf(sec) || sec < 0, str = '--:--:--'; return; end
    hrs  = floor(sec / 3600); mins = floor(mod(sec, 3600) / 60); secs = round(mod(sec, 60));
    if secs == 60, secs = 0; mins = mins + 1; end
    if mins == 60, mins = 0; hrs  = hrs + 1;  end
    str = sprintf('%02d:%02d:%02d', hrs, mins, secs);
end

function f_grid_cadi = get_standard_cadi_f_grid()
    f_grid_cadi = [1.500000000000000, 1.560000000000000, 1.583260000000000, 1.626610000000000, 1.671140000000000, 1.716890000000000, 1.763900000000000, 1.812190000000000, 1.861810000000000, 1.912780000000000, 1.965150000000000, 2.018000000000000, 2.074230000000000, 2.131020000000000, 2.200000000000000, 2.249300000000000, 2.310890000000000, 2.374150000000000, 2.439160000000000, 2.510000000000000, 2.574540000000000, 2.645030000000000, 2.717450000000000, 2.791850000000000, 2.868280000000000, 2.946810000000000, 3.027490000000000, 3.110380000000000, 3.195540000000000, 3.283030000000000, 3.372910000000000, 3.465260000000000, 3.560130000000000, 3.657600000000000, 3.757740000000000, 3.860620000000000, 3.966320000000000, 4.074910000000000, 4.187000000000000, 4.301090000000000, 4.418850000000000, 4.539830000000000, 4.664120000000000, 4.791820000000000, 4.933000000000000, 5.057800000000000, 5.201000000000000, 5.338540000000000, 5.484700000000000, 5.634860000000000, 5.789140000000000, 5.947630000000000, 6.110470000000000, 6.278000000000000, 6.449640000000000, 6.626220000000000, 6.813000000000000, 6.994020000000000, 7.185510000000000, 7.382230000000000, 7.584350000000000, 7.792000000000000, 8.005330000000001, 8.224500000000001, 8.449680000000001, 8.681010000000001, 8.918690000000000, 9.162870000000000, 9.393730000000000, 10.208299999999999, 10.487800000000000, 10.774900000000001, 11.069900000000001, 11.372999999999999, 11.584400000000000, 12.114300000000000, 12.332900000000000, 12.670600000000000, 13.017500000000000, 13.500000000000000, 13.840000000000000, 14.116199999999999, 14.502700000000001, 14.890000000000001, 15.826800000000000, 16.157399999999999, 16.599699999999999, 17.054200000000002, 17.421099999999999, 18.000800000000002, 18.493700000000000, 19.030000000000001, 19.557191940715825, 20.098988786442458, 20.655795139818718, 21.228026812272187];
end

function fig = plot_methodA_baseline_diagnostic(ion_data, clim_range, fig, do_plot, save_png, out_mat_path)
    if nargin < 4 || isempty(do_plot), do_plot = false; end
    if nargin < 5 || isempty(save_png), save_png = false; end
    if nargin < 6 || isempty(out_mat_path), out_mat_path = ''; end
    vis_mode = 'off'; if do_plot, vis_mode = 'on'; end
    if isempty(fig) || ~isvalid(fig)
        fig = figure('Name', sprintf('Method A Baseline Diagnostic: %s', ion_data.source_file), ...
                     'Color', 'w', 'Units', 'normalized', 'OuterPosition', [0.18, 0.05, 0.62, 0.88], 'Visible', vis_mode);
    else
        clf(fig); set(fig, 'Name', sprintf('Method A Baseline Diagnostic: %s', ion_data.source_file), 'Visible', vis_mode);
    end
    tl = tiledlayout(fig, 2, 2, 'TileSpacing', 'compact', 'Padding', 'compact');
    pool = ion_data.config.pool_params;
    
    if isempty(ion_data.config.h_max_km)
        title_str = sprintf('Method A Baseline | %s | D = %.0f km, Pool = [%d, %d]', ion_data.ut_timestamp, ion_data.config.D_km, pool(1), pool(2));
    else
        title_str = sprintf('Method A Baseline | %s | D = %.0f km, Pool = [%d, %d], Cut > %.0f km', ion_data.ut_timestamp, ion_data.config.D_km, pool(1), pool(2), ion_data.config.h_max_km);
    end
    title(tl, title_str, 'FontSize', 11, 'FontWeight', 'bold');
    
    [F_OB, H_OB] = meshgrid(ion_data.freq_mhz, ion_data.hght);
    [F_CADI, H_CADI] = meshgrid(ion_data.f_grid_cadi, ion_data.h_grid_cadi);

    % Tile 1: TENSOR values [0, 1]
    ax1 = nexttile(tl, 1);
    h1 = pcolor(ax1, F_CADI, H_CADI, double(ion_data.X_tensor_1ch));
    set(h1, 'EdgeColor', 'none', 'HandleVisibility', 'off'); hold(ax1, 'on');
    if ~isempty(ion_data.eff_vertical.f_vert_mhz)
        plot(ax1, ion_data.eff_vertical.f_vert_mhz, ion_data.eff_vertical.h_vert_km, 'w-', 'LineWidth', 2.5);
        plot(ax1, ion_data.eff_vertical.f_vert_mhz, ion_data.eff_vertical.h_vert_km, 'm-', 'LineWidth', 1.5);
    end
    if ~isempty(ion_data.config.h_max_km)
        yline(ax1, ion_data.config.h_max_km, 'r--', 'LineWidth', 1.5, 'HandleVisibility', 'off');
    end
    format_diag_axes(ax1, ion_data.f_grid_cadi, ion_data.h_grid_cadi, [0, 1]);
    ylabel(ax1, 'Equiv. Virtual Height, km', 'FontWeight', 'bold'); 
    
    if isempty(ion_data.config.h_max_km)
        title(ax1, '1. Tensor [0, 1] + U-Net Trace', 'FontWeight', 'bold');
    else
        title(ax1, sprintf('1. Tensor [0, 1] (Cut > %.0f km) + Trace', ion_data.config.h_max_km), 'FontWeight', 'bold');
    end

    % Tile 2: Probability Map
    ax2 = nexttile(tl, 2);
    h2 = pcolor(ax2, F_CADI, H_CADI, double(ion_data.unet_prob));
    set(h2, 'EdgeColor', 'none', 'HandleVisibility', 'off'); hold(ax2, 'on');
    if ~isempty(ion_data.config.h_max_km)
        yline(ax2, ion_data.config.h_max_km, 'r--', 'LineWidth', 1.5, 'HandleVisibility', 'off');
    end
    format_diag_axes(ax2, ion_data.f_grid_cadi, ion_data.h_grid_cadi, [0, 1]);
    ylabel(ax2, 'Equiv. Virtual Height, km', 'FontWeight', 'bold'); 
    title(ax2, '2. 1-Channel U-Net Sigmoid Probability', 'FontWeight', 'bold');

    % Tile 3: Oblique Raw + Trace
    ax3 = nexttile(tl, 3);
    h3 = pcolor(ax3, F_OB, H_OB, ion_data.pwr_cleaned);
    set(h3, 'EdgeColor', 'none', 'HandleVisibility', 'off'); hold(ax3, 'on');
    if ~isempty(ion_data.scaled_oblique.f_ob_mhz)
        plot(ax3, ion_data.scaled_oblique.f_ob_mhz, ion_data.scaled_oblique.R_ob_km, 'w-', 'LineWidth', 2.5);
        plot(ax3, ion_data.scaled_oblique.f_ob_mhz, ion_data.scaled_oblique.R_ob_km, 'k--', 'LineWidth', 1.5);
    end
    format_diag_axes(ax3, ion_data.freq_mhz, ion_data.hght, clim_range);
    xlabel(ax3, 'Oblique Frequency, MHz', 'FontWeight', 'bold'); 
    ylabel(ax3, 'Slant Distance R'', km', 'FontWeight', 'bold'); 
    title(ax3, '3. Native Oblique Ionogram + Mapped Trace', 'FontWeight', 'bold');

    % Tile 4: Pure Equivalent Vertical raw matrix + POLAN
    ax4 = nexttile(tl, 4);
    h4 = pcolor(ax4, F_CADI, H_CADI, ion_data.eff_vertical.img_vert_raw);
    set(h4, 'EdgeColor', 'none', 'HandleVisibility', 'off'); hold(ax4, 'on');
    has_legend_items = false;
    if ~isempty(ion_data.eff_vertical.f_vert_mhz)
        plot(ax4, ion_data.eff_vertical.f_vert_mhz, ion_data.eff_vertical.h_vert_km, 'w-', 'LineWidth', 2.5, 'DisplayName', 'Virtual h''(f_v)');
        has_legend_items = true;
    end
    if ~isempty(ion_data.real_profile.f_real_all)
        plot(ax4, ion_data.real_profile.f_real_all, ion_data.real_profile.h_real_all, 'g-', 'LineWidth', 2.2, 'DisplayName', 'POLAN Real N(h)');
        has_legend_items = true;
    end
    if ~isnan(ion_data.real_profile.foF2) && ~isnan(ion_data.real_profile.hmF2)
        plot(ax4, ion_data.real_profile.foF2, ion_data.real_profile.hmF2, 'ro', 'MarkerSize', 7, 'MarkerFaceColor', 'y', 'DisplayName', 'Peak (foF2, hmF2)');
        has_legend_items = true;
    end
    format_diag_axes(ax4, ion_data.f_grid_cadi, ion_data.h_grid_cadi, clim_range);
    xlabel(ax4, 'Equivalent Vertical / Plasma Frequency, MHz', 'FontWeight', 'bold'); 
    ylabel(ax4, 'Height, km', 'FontWeight', 'bold');
    title(ax4, sprintf('4. Raw Equiv. Vertical & POLAN (foF2=%.2f MHz, hmF2=%.0f km, SH=%.0f km)', ion_data.auto_scaled_params.foF2_MHz, ion_data.auto_scaled_params.hmF2_km, ion_data.auto_scaled_params.ScaleHt_km), 'FontWeight', 'bold');
    if has_legend_items, legend(ax4, 'Location', 'northwest', 'TextColor', 'w', 'Color', [0.15 0.15 0.15]); end

    if save_png && ~isempty(out_mat_path)
        [out_dir, out_name, ~] = fileparts(out_mat_path);
        exportgraphics(fig, fullfile(out_dir, sprintf('%s.png', out_name)), 'Resolution', 150);
        fprintf(' [PNG]');
    end
end

function format_diag_axes(ax, f_vec, h_vec, clim_range)
    f_ticks_cand = [1, 1.5, 2, 3, 4, 5, 7, 10, 15, 20];
    set(ax, 'XScale', 'log', 'YDir', 'normal', 'TickDir', 'out', 'FontSize', 9.5, 'LineWidth', 1.0, 'Box', 'on', 'Layer', 'top');
    xlim(ax, [min(f_vec), max(f_vec)]); ylim(ax, [min(h_vec), max(h_vec)]); pbaspect(ax, [1 1 1]);
    f_ticks = f_ticks_cand(f_ticks_cand >= min(f_vec) & f_ticks_cand <= max(f_vec));
    if ~isempty(f_ticks), xticks(ax, f_ticks); xticklabels(ax, arrayfun(@(x) sprintf('%g', x), f_ticks, 'UniformOutput', false)); end
    grid(ax, 'on'); colormap(ax, jet(256)); clim(ax, clim_range); colorbar(ax);
end
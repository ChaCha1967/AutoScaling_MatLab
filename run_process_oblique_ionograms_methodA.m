% RUN_PROCESS_OBLIQUE_METHODA Wrapper script to execute the pure baseline Method A
% ("Warp-First, Trace-Second") oblique ionogram processing pipeline.
%
% Automatically records all console output via MATLAB's diary mechanism
% into a timestamped log file inside the root target directory.

clear; clc;

root_data_dir   = 'N:\Data_Blissville-Boston\Matlab_data';
output_root_dir = '';

if ~exist(root_data_dir, 'dir')
    selected_dir = uigetdir(pwd, 'Select Root Data Folder (Matlab_data)');
    if isequal(selected_dir, 0)
        error('run_process_oblique_methodA:Cancelled', 'Directory selection cancelled by user.');
    end
    root_data_dir = selected_dir;
end

% Initialize diary logging in the root of root_data_dir
diary off;
timestamp_str = char(datetime('now', 'Format', 'yyyyMMdd_HHmmss'));
log_filename  = sprintf('process_oblique_methodA_%s.log', timestamp_str);
log_filepath  = fullfile(root_data_dir, log_filename);

diary(log_filepath);
diary on;
cleanup_diary = onCleanup(@() diary('off'));

fprintf('====================================================================================\n');
fprintf('[LOG] Console logging (diary) initialized.\n');
fprintf('[LOG] Log File Path : %s\n', log_filepath);
fprintf('[LOG] Start Time    : %s\n', char(datetime('now', 'Format', 'yyyy-MM-dd HH:mm:ss')));
fprintf('====================================================================================\n\n');

% POLAN parameters: [fb, dip, start_val, amode, valley, list_flag]
polan_params = [1.43, 70.5, 0.0, 0.0, 10.0, -10];

% =========================================================================
% EXECUTION FLAGS & CUTOFF
% =========================================================================
h_max_km           = 450.0; % Hard height cutoff for tensor (e.g. 450 km to block 2F layer)
do_diagnostic_plot = true;  % Set true to watch live plots on screen
save_png_files     = true;  % Set true to export *_ion.png files alongside *_ion.mat

try
    summary_stats = process_oblique_ionograms_methodA( ...
        root_data_dir, ...
        output_root_dir, ...
        true, ...               % use_fixed_clim
        [0, 30], ...            % fixed_clim_vals
        [], ...                 % filter_params: [] = raw zero-clamping
        [4, 2, 1.0], ...        % pool_params: [win_h_bins, win_f_bins, alpha_blend]
        h_max_km, ...           % h_max_km
        520.0, ...              % D_km
        'spherical', ...        % mode_str
        1.08, ...               % k_corr
        true, ...               % is_half_path
        0.50, ...               % prob_thr
        polan_params, ...       % polan_params
        do_diagnostic_plot, ... % do_plot
        save_png_files);        % save_png

catch ME
    fprintf('\n[CRITICAL ERROR] Pipeline execution terminated with error:\n');
    fprintf('  Identifier : %s\n', ME.identifier);
    fprintf('  Message    : %s\n', ME.message);
    for k = 1:numel(ME.stack)
        fprintf('  In %s (line %d)\n', ME.stack(k).name, ME.stack(k).line);
    end
end

fprintf('\n====================================================================================\n');
fprintf('[LOG] Finish Time   : %s\n', char(datetime('now', 'Format', 'yyyy-MM-dd HH:mm:ss')));
fprintf('[LOG] Closing diary : %s\n', log_filepath);
fprintf('====================================================================================\n');

diary off;
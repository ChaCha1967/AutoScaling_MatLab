% =========================================================================
% MASTER MULTI-MODEL EXECUTION SCRIPT FOR CADI PROCESSING PIPELINE
% =========================================================================
% Sets up paths, station parameters, time windows, and executes the CADI 
% pipeline for the baseline model (Stages 1-5) and additional models (Stages 3-4).

% clear; clc; close all;

% 1. Define base directories and station parameters
inBaseDir  = 'N:/cadi/';
outBaseDir = 'N:/cadi_proc/';
sStation   = 'RB'; 

% % 2. Define target time range [YYYY, MM, DD, hh, mm, ss]
% startDT = [2012, 01, 01, 00, 00, 00];
% endDT   = [2012, 12, 31, 23, 55, 00];
% 2. Define target years to process sequentially (full years)
yearsToRun = 2012:2013;
% For partial-year runs, use single year and adjust startDT/endDT inside the loop

% 3. Define neural network models to process
models = struct();

% --- 5 RAW/NOISY COMBINATIONS (Appended): Stage 3-4 only ---
models(1).path      = 'N:/cadi_proc/cadi_unet_1ch_mixed.mat';
models(1).netID     = '_1ch_mixed_raw';
models(1).runStages = [3, 4];

models(2).path      = 'N:/cadi_proc/cadi_unet_1ch_noisy_only.mat';
models(2).netID     = '_1ch_noisy_only';
models(2).runStages = [3, 4];

models(3).path      = 'N:/cadi_proc/cadi_unet_3ch_mixed.mat';
models(3).netID     = '_3ch_mixed_raw';
models(3).runStages = [3, 4];

models(4).path      = 'N:/cadi_proc/cadi_unet_3ch_noisy_only.mat';
models(4).netID     = '_3ch_noisy_only';
models(4).runStages = [3, 4];

models(5).path      = 'N:/cadi_proc/cadi_unet_3ch_noisy_only_center.mat';
models(5).netID     = '_3ch_noisy_only_center';
models(5).runStages = [3, 4];

% --- PREVIOUS BASELINE/FILTERED MODELS (commented out) ---
% models(1).path      = 'N:/cadi_proc/cadi_unet_6ch_combined.mat';
% models(1).netID     = '';
% models(1).runStages = [2, 3, 4];
% models(2).path      = 'N:/cadi_proc/cadi_unet_1ch_mixed.mat';
% models(2).netID     = '_1ch_mixed';
% models(2).runStages = [3, 4];
% models(3).path      = 'N:/cadi_proc/cadi_unet_3ch_filtered.mat';
% models(3).netID     = '_3ch_filtered';
% models(3).runStages = [3, 4];
% models(4).path      = 'N:/cadi_proc/cadi_unet_3ch_mixed.mat';
% models(4).netID     = '_3ch_mixed';
% models(4).runStages = [3, 4];

% 4. Master execution loop
for yIdx = 1:numel(yearsToRun)
    targetYear = yearsToRun(yIdx);
    startDT = [targetYear, 01, 01, 00, 00, 00];
    endDT   = [targetYear, 12, 31, 23, 59, 59];

    fprintf('\n############################################################\n');
    fprintf(' PROCESSING YEAR %d (%d / %d) FOR STATION %s\n', ...
        targetYear, yIdx, numel(yearsToRun), sStation);
    fprintf('############################################################\n');

    for m = 1:length(models)

        currentModel = models(m);
        fprintf('\n************************************************************\n');
        fprintf(' YEAR %d | INITIATING PIPELINE FOR MODEL %d / %d: %s\n', ...
            targetYear, m, length(models), currentModel.netID);
        fprintf(' Model Path: %s\n', currentModel.path);
        fprintf('************************************************************\n');

        stageOpts = struct();
        stageOpts.enableLog   = true;
        stageOpts.logFileName = sprintf('cadi_pipeline_%s.log', sStation);
        stageOpts.logAppend   = true;
        stageOpts.netID       = currentModel.netID; % Propagate suffix

        % Stage 3 configurations
        stageOpts.stage3 = struct(...
            'model_path', currentModel.path, ...
            'edge_choice', 'center', ...
            'overwrite', false ... % false for skipping existing data
            );

        % Stage 4 configurations
        stageOpts.stage4 = struct(...
            'overwrite', false ... % false for skipping existing data
            );

        % Stage 5 configurations (only relevant if runStages includes 5)
        if ismember(5, currentModel.runStages)
            stageOpts.stage5 = struct(...
                'plotVariant', 'new', ...
                'visible',     'off', ...
                'overwrite',   true,  ...
                'suffix',      '_ion_avt.png' ...
                );
        end

        % Execute Pipeline for current model
        pipelineReport = cadi_run_pipeline(inBaseDir, outBaseDir, sStation, startDT, endDT, currentModel.runStages, stageOpts);

        % Close down loops cleanly
        fprintf('Year %d | Completed execution for network ID [%s].\n\n', targetYear, currentModel.netID);
    end
end

fprintf('MASTER SCRIPT EXECUTION FINISHED.\n');
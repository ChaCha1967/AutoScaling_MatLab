% % [trainedNet, trainInfo, splitData] = cadi_train_unet('N:\cadi_synced_out');
% 
% % Starting the training of a 3-channel network on filtered data
% dataset_dir = 'N:\cadi_synced_out';
% model_out   = 'N:\cadi_synced_out\3ch_mixed';
% strategy    = '3ch_mixed';
% 

% [trainedNet, trainInfo, splitData] = cadi_train_unet(dataset_dir, model_out, strategy);% Launch training of the 3-channel U-Net strictly on unfiltered noisy data (*o.mat)
clear; clc;

dataset_dir = 'N:\cadi_synced_out';
% strategy    = '3ch_noisy_only';
% model_out   = fullfile(dataset_dir, 'cadi_unet_3ch_noisy_only.mat');
strategy    = '1ch_noisy_only';
model_out   = fullfile(dataset_dir, 'cadi_unet_1ch_noisy_only.mat');

% Setup automated diary logging
diaryFile = fullfile(dataset_dir, 'Train_1ch_noisy_only.log');
diary(diaryFile);
diary on;

[trainedNet, trainInfo, splitData] = cadi_train_unet(dataset_dir, model_out, strategy);

fprintf('Training complete. Check training mat and log files in %s\n', dataset_dir);

run_cadi_evaluate_model_profile;

diary off;

run_cadi_run_pipeline;
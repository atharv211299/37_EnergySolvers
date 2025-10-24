% Load and Parse the Excel Sheet
data = readtable('CAISO_history.xlsx');  % <-- Replace with actual filename
data.Date = datetime(data.Date, 'InputFormat', 'dd-MMM-yy');
data.Month = month(data.Date);
data.Year = year(data.Date);

% Classify Peak / Off-Peak
data.IsPeak = ismember(data.HE, 7:22) & ~ismember(weekday(data.Date), [1 7]); % Mon-Sat HE 7-22

% Grouping Monthly Generation
genByMonth = groupsummary(data, {'Year','Month','IsPeak'}, 'sum', 'Gen');

% Weighted Avg Prices
data.MerchantBusbar = data.Gen .* data.Busbar;
data.MerchantHub = data.Gen .* data.Hub;
data.DABusbar = data.Gen .* data.DABusbar;
data.DAHub = data.Gen .* data.DAHub;

% Aggregation per month
monthlySummary = groupsummary(data, {'Year','Month','IsPeak'}, 'sum', ...
    {'MerchantBusbar','MerchantHub','DABusbar','DAHub','Gen'});

% Average Prices
monthlySummary.AvgBusbar = monthlySummary.sum_MerchantBusbar ./ monthlySummary.sum_Gen;
monthlySummary.AvgHub = monthlySummary.sum_MerchantHub ./ monthlySummary.sum_Gen;
monthlySummary.AvgDABusbar = monthlySummary.sum_DABusbar ./ monthlySummary.sum_Gen;
monthlySummary.AvgDAHub = monthlySummary.sum_DAHub ./ monthlySummary.sum_Gen;

% Basis Calculation
monthlySummary.RT_Basis = monthlySummary.AvgHub - monthlySummary.AvgBusbar;
monthlySummary.DA_Basis = monthlySummary.AvgDAHub - monthlySummary.AvgDABusbar;

% Bootstrapping for Risk Adjustment
fixedPrice_RT_Busbar = zeros(height(monthlySummary), 1);
fixedPriceRT_RT_Hub = zeros(height(monthlySummary), 1);
fixedPrice_DA_Busbar = zeros(height(monthlySummary), 1);
fixedPriceRT_DA_Hub = zeros(height(monthlySummary), 1);
confidence = 0.75;

for i = 1:height(monthlySummary)
    subset = data(data.Month == monthlySummary.Month(i) & ...
                  data.Year == monthlySummary.Year(i), :);
    
    % Bootstrap merchant revenue
    nBoot = 1000;
    revenues = zeros(nBoot,1);
    for j = 1:nBoot
        sampleIdx = randsample(height(subset), height(subset), true);
        sample = subset(sampleIdx, :);
        revenues_RT_Busbar(j) = sum(sample.Gen .* sample.Busbar) / sum(sample.Gen);  % Weighted RT Busbar
        revenues_RT_Hub(j) = sum(sample.Gen .* sample.Hub) / sum(sample.Gen);  % Weighted RT Hub
        revenues_DA_Busbar(j) = sum(sample.Gen .* sample.DABusbar) / sum(sample.Gen);  % Weighted DA Busbar
        revenues_DA_Hub(j) = sum(sample.Gen .* sample.DAHub) / sum(sample.Gen);  % Weighted DA Hub
    end
    fixedPrice_RT_Busbar(i) = prctile(revenues_RT_Busbar, 25); % P75 means 25th percentile of bad outcomes
    fixedPrice_RT_Hub(i) = prctile(revenues_RT_Hub, 25); 
    fixedPrice_DA_Busbar(i) = prctile(revenues_DA_Busbar, 25); 
    fixedPrice_DA_Hub(i) = prctile(revenues_DA_Hub, 25); 
end

monthlySummary.FixedPrice_RT_Busbar_P75 = fixedPrice_RT_Busbar;
monthlySummary.FixedPrice_RT_Hub_P75 = fixedPrice_RT_Busbar;
monthlySummary.FixedPrice_DA_Busbar_P75 = fixedPrice_RT_Busbar;
monthlySummary.FixedPrice_DA_Hub_P75 = fixedPrice_RT_Busbar;


% Save as Excel file
writetable(monthlySummary, 'monthlySummary.xlsx');
disp('Saved monthlySummary.xlsx');

% Create labels for X-axis
monthlySummary.Label = strcat(string(monthlySummary.Year), "-", ...
                              sprintfc('%02d', monthlySummary.Month));

% ==================== PLOTS ====================

% 1. Monthly Generation (Peak vs Off-Peak)
figure;
peakGen = monthlySummary(monthlySummary.IsPeak == true, :);
offpeakGen = monthlySummary(monthlySummary.IsPeak == false, :);

if isequal(peakGen.Label, offpeakGen.Label)
    bar(categorical(peakGen.Label), [peakGen.sum_Gen offpeakGen.sum_Gen]);
    xlabel('Year-Month');
    ylabel('Generation (MWh)');
    legend('Peak', 'Off-Peak');
    title('Monthly Generation (Peak vs Off-Peak)');
    xtickangle(45);
    grid on;
else
    warning('Mismatch between peak and off-peak dates. Cannot plot generation comparison.');
end

% 2. Weighted Average Prices Over Time (Peak)
figure;
plot(categorical(peakGen.Label), peakGen.AvgBusbar, '-o', 'DisplayName', 'RT Busbar'); hold on;
plot(categorical(peakGen.Label), peakGen.AvgDABusbar, '-x', 'DisplayName', 'DA Busbar');
plot(categorical(peakGen.Label), peakGen.AvgHub, '-s', 'DisplayName', 'RT Hub');
plot(categorical(peakGen.Label), peakGen.AvgDAHub, '-d', 'DisplayName', 'DA Hub');
xlabel('Year-Month');
ylabel('Weighted Avg Price ($/MWh)');
title('Weighted Average Prices (Peak Hours)');
legend show;
xtickangle(45);
grid on;

% 3. Fixed Price RT_Busbar P75 Over Time
figure;
plot(categorical(monthlySummary.Label), monthlySummary.FixedPrice_RT_Busbar_P75, '-o');
xlabel('Year-Month');
ylabel('Fixed Price RT-Busbar (P75) [$]');
title('Risk-Adjusted Fixed Price - RT-Busbar (25th Percentile)');
xtickangle(45);
grid on;

% 3. Fixed Price RT_Hub P75 Over Time
figure;
plot(categorical(monthlySummary.Label), monthlySummary.FixedPrice_RT_Hub_P75, '-o');
xlabel('Year-Month');
ylabel('Fixed Price RT-Hub (P75) [$]');
title('Risk-Adjusted Fixed Price - RT-Hub (25th Percentile)');
xtickangle(45);
grid on;

% 3. Fixed Price DA_Busbar P75 Over Time
figure;
plot(categorical(monthlySummary.Label), monthlySummary.FixedPrice_DA_Busbar_P75, '-o');
xlabel('Year-Month');
ylabel('Fixed Price DA-Busbar (P75) [$]');
title('Risk-Adjusted Fixed Price - DA-Busbar (25th Percentile)');
xtickangle(45);
grid on;

% 3. Fixed Price DA_Hub P75 Over Time
figure;
plot(categorical(monthlySummary.Label), monthlySummary.FixedPrice_DA_Hub_P75, '-o');
xlabel('Year-Month');
ylabel('Fixed Price DA-Hub (P75) [$]');
title('Risk-Adjusted Fixed Price - DA-Hub (25th Percentile)');
xtickangle(45);
grid on;


% ---------- Load Forward Price ----------
fwdTbl = readtable('CAISO_forward.xlsx');  % Example structure: Month | Peak | Off_Peak
fwdTbl.MonthDate = datetime(fwdTbl.Month, 'InputFormat', 'MMM-yy');
fwdTbl.Year = year(fwdTbl.MonthDate);
fwdTbl.MonthNum = month(fwdTbl.MonthDate);

% Forward prices expected as numeric (remove $ if needed)
fwdTbl.Peak = str2double(erase(string(fwdTbl.Peak), '$'));
fwdTbl.OffPeak = str2double(erase(string(fwdTbl.OffPeak), '$'));


% Initialize cell containers for each valuation type
valuationCells = struct();
labels = {'RT_Busbar', 'RT_Hub', 'DA_Busbar', 'DA_Hub'};
p75Fields = {'FixedPrice_RT_Busbar_P75', 'FixedPrice_RT_Hub_P75', ...
             'FixedPrice_DA_Busbar_P75', 'FixedPrice_DA_Hub_P75'};

% Preallocate each field as empty cell array
for k = 1:numel(labels)
    valuationCells.(labels{k}) = {};
end

% Main loop
for i = 1:height(fwdTbl)
    for isPeak = [true false]
        if isPeak
            fwdPrice = fwdTbl.Peak(i);
            tag = 'Peak';
        else
            fwdPrice = fwdTbl.OffPeak(i);
            tag = 'Off-Peak';
        end

        % Match with historical monthly summary
        genMatch = monthlySummary(monthlySummary.Month == fwdTbl.MonthNum(i) & ...
                                  monthlySummary.IsPeak == isPeak, :);
        avgGen = mean(genMatch.sum_Gen);
        avgBasis = mean(genMatch.RT_Basis);  % Assume basis same across RT/DA

        for k = 1:numel(labels)
            field = labels{k};
            p75Field = p75Fields{k};

            % Historical P75 value
            avgP75 = mean(genMatch.(p75Field));

            % Adjusted forward price
            adjForward = fwdPrice - avgBasis;

            % Hedge recommendation
            hedge = adjForward >= avgP75;
            hedgeStr = '❌ No';
            if hedge
                hedgeStr = '✅ Yes';
            end

            % Append row (with comma-separated list assignment)
            valuationCells.(field){end+1, 1} = datestr(fwdTbl.MonthDate(i), 'mmm-yyyy');
            valuationCells.(field){end, 2} = tag;
            valuationCells.(field){end, 3} = round(avgGen, 2);
            valuationCells.(field){end, 4} = round(avgP75, 2);
            valuationCells.(field){end, 5} = round(fwdPrice, 2);
            valuationCells.(field){end, 6} = round(avgBasis, 2);
            valuationCells.(field){end, 7} = round(adjForward, 2);
            valuationCells.(field){end, 8} = hedgeStr;
        end
    end
end

% Convert cell arrays to tables
valuationTable_RT_Busbar = cell2table(valuationCells.RT_Busbar, ...
    'VariableNames', {'Month','Period','ExpectedGen_MWh','P75Price','ForwardPrice','Basis','AdjForward','RecommendHedge'});

valuationTable_RT_Hub = cell2table(valuationCells.RT_Hub, ...
    'VariableNames', {'Month','Period','ExpectedGen_MWh','P75Price','ForwardPrice','Basis','AdjForward','RecommendHedge'});

valuationTable_DA_Busbar = cell2table(valuationCells.DA_Busbar, ...
    'VariableNames', {'Month','Period','ExpectedGen_MWh','P75Price','ForwardPrice','Basis','AdjForward','RecommendHedge'});

valuationTable_DA_Hub = cell2table(valuationCells.DA_Hub, ...
    'VariableNames', {'Month','Period','ExpectedGen_MWh','P75Price','ForwardPrice','Basis','AdjForward','RecommendHedge'});

% Write to Excel file with four sheets
outputFile = 'Valuation_2026_2030_All.xlsx';
writetable(valuationTable_RT_Busbar, outputFile, 'Sheet', 'RT_Busbar');
writetable(valuationTable_RT_Hub, outputFile, 'Sheet', 'RT_Hub');
writetable(valuationTable_DA_Busbar, outputFile, 'Sheet', 'DA_Busbar');
writetable(valuationTable_DA_Hub, outputFile, 'Sheet', 'DA_Hub');

disp(['✅ Saved valuation results to: ', outputFile]);

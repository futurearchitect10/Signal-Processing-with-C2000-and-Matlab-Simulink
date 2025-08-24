%Original

clc; clear;

PORT = "COM5";           % use the port you see in PuTTY
BAUD = 115200;
TIMEOUT_S = 3.0;
VREF = 3.00;             % for voltage display, changed to 3.0V as per your specified max value.
DISPLAY_INTERVAL_MS = 1; % Milliseconds between each display update. Changed to a low value to see the sinusoidal signal.
FILTER_SIZE = 1;         % Number of readings to average for smoothing. Changed to 1 to remove smoothing.
PEAK_DETECTION_WINDOW_SAMPLES = 2; % Number of samples to use for peak-to-peak detection




disp("Opening " + PORT + " @ " + BAUD + " …");
sp = serialport(PORT, BAUD, "Timeout", TIMEOUT_S);

% ---- essential handshakes ----
% Many bridges gate TX until DTR is asserted. PuTTY does this automatically.
try
    setDTR(sp, true);      % assert DTR
catch,  end
try
    setRTS(sp, true);      % (often harmless/needed)
catch,  end

% optional: ensure no flow control
try, configureCallback(sp, "off"); end %#ok
try, sp.FlowControl = "none";    catch, end
try, sp.StopBits    = 1;         catch, end
try, sp.Parity      = "none";    catch, end
try, sp.DataBits    = 8;         catch, end

pause(0.2);            % let the bridge settle after DTR/RTS change
configureTerminator(sp, "CR/LF");   % your firmware sends \r\n
flush(sp);
pause(0.1);

fprintf("Bytes available after open: %d\n", sp.NumBytesAvailable);

% --- PLOTTING SETUP ---
hFig = figure('Name', 'Real-Time ADC Value Plot', 'NumberTitle', 'off');
hAxes = gca;
title(hAxes, 'Real-Time ADC Data (Volt)');
xlabel(hAxes, 'Time (seconds)');
ylabel(hAxes, 'Voltage (Volt)'); % Changed y-axis label to "Voltaj (Volt)"
grid(hAxes, 'on');

% Set more precise intervals for x and y axes
hAxes.XTick = 0:1:100;   % 1-second intervals for the x-axis
hAxes.YTick = 0:0.1:4;  % 0.1-volt intervals for the y-axis
set(hAxes, 'XTickMode', 'manual');
set(hAxes, 'YTickMode', 'manual');


hLine = animatedline(hAxes);
xlim(hAxes, [0, 30]); % Set initial x-axis limit for a 30-second window
% y-ekseni sınırını dinamik olarak ayarlayarak sinyali daha iyi görünür hale getirir
ylim(hAxes, [0.2, 1.4]); 
startTime = tic;

ok = false;
line_count = 0;
display_timer = tic;
data_buffer = [];
plot_data_x = [];
plot_data_y = [];
peak_buffer = []; % New buffer for peak detection

% --- DATA LOGGING SETUP ---
logFileName = ['log_', datestr(now, 'yyyy-mm-dd_HH-MM-SS'), '.csv'];
logFileID = fopen(logFileName, 'w');
fprintf(logFileID, 'Time,ADC_Value,Voltage,Peak_to_Peak_Voltage\n');

try
    while true
        raw = readline(sp);
        s = strtrim(string(raw));
        
        if strlength(s) > 0
            v = str2double(s);
            if isfinite(v)
                data_buffer = [data_buffer, v];
                if length(data_buffer) > FILTER_SIZE
                    data_buffer = data_buffer(2:end);
                end
                
                % Add reading to the peak detection buffer
                peak_buffer = [peak_buffer, v];
                if length(peak_buffer) > PEAK_DETECTION_WINDOW_SAMPLES
                    peak_buffer = peak_buffer(2:end);
                end
            end
        end

        if toc(display_timer) * 1000 >= DISPLAY_INTERVAL_MS
            if ~isempty(data_buffer)
                line_count = line_count + 1;
                
                v_filtered = mean(data_buffer);
                volt = v_filtered * (VREF / 4095);
                
                % Calculate peak-to-peak voltage from the peak buffer
                if ~isempty(peak_buffer)
                    max_peak_adc = max(peak_buffer);
                    min_peak_adc = min(peak_buffer);
                    peak_to_peak_voltage = (max_peak_adc - min_peak_adc) * (VREF / 4095);
                else
                    peak_to_peak_voltage = 0;
                end

                received_time = datetime('now', 'Format', 'yyyy-MM-dd HH:mm:ss.SSSSSS');
                
                fprintf("LINE[%02d]: ADC=%4d, Volt=%.6f, P-P Volt=%.6f (Time: %s)\n", ...
                        line_count, round(v_filtered), volt, peak_to_peak_voltage, received_time);
                ok = true;
                
                % PLOT UPDATE
                currentTime = toc(startTime);
                addpoints(hLine, currentTime, volt); % Added 'volt' instead of ADC value
                
                plot_data_x = [plot_data_x, currentTime];
                plot_data_y = [plot_data_y, volt]; % Changed to 'volt'
                
                if currentTime > 30
                    xlim(hAxes, [currentTime-30, currentTime]);
                end
                
                if ~isempty(plot_data_y)
                    minY = min(plot_data_y);
                    maxY = max(plot_data_y);
                    ylim(hAxes, [minY-0.05, maxY+0.05]); % Adjusted y-axis for voltage
                end
                
                drawnow limitrate;
                
                % DATA LOGGING
                fprintf(logFileID, '%.6f,%.2f,%.6f,%.6f\n', currentTime, v_filtered, volt, peak_to_peak_voltage);
            end
            
            display_timer = tic;
        end
    end
catch ME
    fprintf(2, "LINE[%02d] timeout/error: %s\n", line_count, ME.message);
    try setDTR(sp, false); setRTS(sp, false); pause(0.1); setDTR(sp, true); setRTS(sp, true); pause(0.1); catch, end
end

delete(sp);
if ~ok
    disp("No lines received. If PuTTY works, ensure it is CLOSED before running this.");
end

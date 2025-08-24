function adc_reader_matlab()
% Binary reader for frames: [AA 55 | VER | SEQ | N | 10×ID | 10×uint16 LE | CRC_L CRC_H]

PORT   = "COM5";
BAUD   = 115200;
MAX_CH = 10;
VREF   = 3.00;
RES    = 4095.0;
FRAME_LEN  = 2 + 1 + 1 + 1 + MAX_CH + 2*MAX_CH + 2;  % 36
CSV_NAME   = ['adc_' datestr(now,'yyyy-mm-dd_HH-MM-SS') '.csv'];
PLOT_WINDOW = 1000;

s = serialport(PORT, BAUD, "Timeout", 1);
flush(s);

fid = fopen(CSV_NAME,'w');
assert(fid>0,'Cannot open CSV.');
cleanupObj = onCleanup(@() cleanup(s,fid)); %#ok<NASGU>

% ---- IMPORTANT: keep buf a row vector ----
buf = zeros(1,0,'uint8');   % row, not column

labels = [];
n_active_prev = [];
seq_prev = [];

fig = figure('Name','ADCA live','Color','w');
ax  = axes('Parent',fig); hold(ax,'on'); grid(ax,'on');
ylim(ax,[0 RES]); xlabel(ax,'sample'); ylabel(ax,'counts');
title(ax,'ADCA channels (counts)');
lines = gobjects(0);
dataBuf = nan(MAX_CH, PLOT_WINDOW);
wptr = 0;

fprintf('Logging to %s\n', CSV_NAME);
headerWritten = false;
t0 = tic;

while ishandle(fig)
    n = s.NumBytesAvailable;
    if n==0, pause(0.001); continue; end

    % ---- READ & APPEND (shape-safe) ----
    chunk = read(s, n, 'uint8');        % may be column or row
    if ~isempty(chunk)
        buf = [buf, reshape(chunk,1,[])];  % force row before concat
    end

    if numel(buf) > 8192, buf = buf(end-4095:end); end

    % hunt sync
    while numel(buf) >= 2 && ~(buf(1)==170 && buf(2)==85)
        buf(1) = [];
    end

    % process frames
    while numel(buf) >= FRAME_LEN && buf(1)==170 && buf(2)==85
        fr = buf(1:FRAME_LEN);  buf(1:FRAME_LEN) = [];

        ver = fr(3); seq = fr(4); n_active = min(fr(5), MAX_CH);
        ids   = fr(6 : 5+MAX_CH);
        samp  = fr(5+MAX_CH+1 : 5+MAX_CH+2*MAX_CH);
        rxcrc = uint16(fr(end-1)) + bitshift(uint16(fr(end)),8);
        if crc16_ccitt(fr(3:end-2)) ~= rxcrc, continue; end

        if ~headerWritten || isempty(n_active_prev) || n_active~=n_active_prev
            labels = strings(1,n_active);
            for i=1:n_active, labels(i) = "ADCA" + string(ids(i)); end
            hdr = ["t_s"]; for i=1:n_active, hdr=[hdr, labels(i)+"_counts", labels(i)+"_V"]; end %#ok<AGROW>
            if ~headerWritten
                fprintf(fid, "%s\n", strjoin(hdr, ','));
                headerWritten = true;
            else
                fclose(fid);
                CSV_NAME = ['adc_' datestr(now,'yyyy-mm-dd_HH-MM-SS') '.csv'];
                fid = fopen(CSV_NAME,'w'); fprintf(fid, "%s\n", strjoin(hdr, ','));
                fprintf('N changed; logging to new file: %s\n', CSV_NAME);
            end
            cla(ax); hold(ax,'on'); grid(ax,'on');
            ylim(ax,[0 RES]); xlabel(ax,'sample'); ylabel(ax,'counts');
            title(ax, sprintf('ADCA channels (counts) — N=%d', n_active));
            lines = gobjects(1,n_active);
            for i=1:n_active, lines(i)=plot(ax,nan,nan,'LineWidth',1.25); end
            legend(ax, cellstr(labels), 'Location','northeastoutside');
            dataBuf(:,:) = nan; wptr = 0;
            n_active_prev = n_active;
        end

        % unpack first N (LE)
        counts = zeros(1,n_active);
        for i=1:n_active
            lo = samp(2*i-1); hi = samp(2*i);
            counts(i) = uint16(lo) + bitshift(uint16(hi),8);
        end
        volts = (double(counts)/RES)*VREF;

        % CSV
        t_s = toc(t0);
        row = sprintf('%.6f', t_s);
        for i=1:n_active, row = sprintf('%s,%u,%.6f', row, counts(i), volts(i)); end
        fprintf(fid, "%s\n", row);

        % plot
        wptr = mod(wptr, PLOT_WINDOW) + 1;
        dataBuf(1:n_active, wptr) = counts;
        if wptr == PLOT_WINDOW, x = 1:PLOT_WINDOW; else, x = [wptr:PLOT_WINDOW, 1:wptr-1]; end
        for i=1:n_active
            y = dataBuf(i, x);
            set(lines(i),'XData',1:numel(y),'YData',y);
        end
        drawnow limitrate;

        seq_prev = seq; %#ok<NASGU>
    end
end
end

% ---------- helpers ----------
function crc = crc16_ccitt(bytes)
crc = uint16(65535);
for i=1:numel(bytes)
    crc = bitxor(crc, bitshift(uint16(bytes(i)),8));
    for b=1:8
        if bitand(crc, uint16(32768))
            crc = bitxor(bitshift(crc,1), uint16(4129));
        else
            crc = bitshift(crc,1);
        end
        crc = bitand(crc, uint16(65535));
    end
end
end

function cleanup(s,fid)
try, fclose(fid); catch, end
try, delete(s);  catch, end
fprintf('Closed serial and CSV.\n');
end

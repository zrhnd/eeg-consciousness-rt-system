classdef GUI_Monitoring_Replay2024b < matlab.apps.AppBase
% GUI_MONITORING_REPLAY2024B  Pemutar ulang rekaman Muse 2 untuk pengujian.
%   Alur pemrosesan sama dengan GUI_Monitoring_2024badaptive. Stream LSL
%   diganti berkas rekaman: timer 0,2 detik menyuapkan sampel sesuai cap
%   waktunya. Setiap siklus menjalankan pra_pemrosesan_cepat, segmentasi,
%   lalu klasifikasi TCN 8 detik.
%   Segmentasi dapat dipilih:
%     - Adaptive (CTXSEG): w = 0,5 detik, alpha = 0,1, batas dicek tiap 0,25 detik
%     - Sliding Window 8 s: jendela 8 detik terakhir, langkah 8 detik
%   Data uji: Subjek 1-5 (sadar, 10 menit pertama) dan seluruh rekaman
%   pasien RS (acuan Sadar < menit 5 dan >= menit 74,5, Tidak Sadar di
%   antaranya). Pilihan "Open File..." memuat rekaman Muse 2 lain (CSV
%   berisi kolom waktu dan AF7). Tab Reference mengatur label acuan data
%   terpilih: selalu Sadar, selalu Tidak Sadar, atau interval Tidak Sadar
%   (di luar interval Sadar). Kotak centang Follow Real-Time Session aktif
%   untuk raw.csv hasil GUI real-time yang disertai filtered.csv dan
%   klasifikasi.csv: CTXSEG diulang pada setiap siklus timer yang tercatat,
%   dan jendela sliding window berakhir pada kelipatan 8 detik waktu GUI
%   real-time. Koreksi noise 8 detik selalu dihitung; kotak
%   centang hanya memilih hasil yang ditampilkan. Hasil tiap data disimpan ke
%   hasil_gui_replay\<metode>_<data>.csv dan ringkasan_<metode>.csv; data lain
%   atau data uji dengan acuan yang diubah disimpan ke hasil_gui_replay\data_lain.

    % Komponen antarmuka
    properties (Access = public)
        UIFigure                     matlab.ui.Figure
        DataDropDown                 matlab.ui.control.DropDown
        DataDropDownLabel            matlab.ui.control.Label
        SegmentasiDropDown           matlab.ui.control.DropDown
        SegmentasiDropDownLabel      matlab.ui.control.Label
        KecepatanDropDown            matlab.ui.control.DropDown
        KecepatanLabel               matlab.ui.control.Label
        KoreksiCheckBox              matlab.ui.control.CheckBox
        PilihFileRekamanPanel        matlab.ui.container.Panel
        klasifikasicsvCheckBox       matlab.ui.control.CheckBox
        filteredcsvCheckBox          matlab.ui.control.CheckBox
        rawdatacsvCheckBox           matlab.ui.control.CheckBox
        Panel                        matlab.ui.container.Panel
        DetikLabel                   matlab.ui.control.Label
        DurasiEditField              matlab.ui.control.EditField
        DurasiKlasifikasiLabel       matlab.ui.control.Label
        SkorSadarEditField           matlab.ui.control.NumericEditField
        SkorSadarEditFieldLabel      matlab.ui.control.Label
        MulaiPerekamanButton         matlab.ui.control.StateButton
        MulaiKlasifikasiButton       matlab.ui.control.StateButton
        LabelKesadaran               matlab.ui.control.Label
        TabGroup                     matlab.ui.container.TabGroup
        StatistikProsesTab           matlab.ui.container.Tab
        PercentageLabel              matlab.ui.control.Label
        LatencySegment               matlab.ui.control.NumericEditField
        LatencySegmentLabel          matlab.ui.control.Label
        HzLabel                      matlab.ui.control.Label
        LajuSamplingEditField        matlab.ui.control.NumericEditField
        LajuSamplingEditFieldLabel   matlab.ui.control.Label
        DetikLabel_2                 matlab.ui.control.Label
        PanjangWindowEditField       matlab.ui.control.NumericEditField
        PanjangWindowEditFieldLabel  matlab.ui.control.Label
        msLabel_11                   matlab.ui.control.Label
        Latency                      matlab.ui.control.NumericEditField
        LatencyLabel                 matlab.ui.control.Label
        TabUji                       matlab.ui.container.Tab
        UjiField                     matlab.ui.control.EditField
        TabHasil                     matlab.ui.container.Tab
        HasilField                   matlab.ui.control.EditField
        TabMetrik                    matlab.ui.container.Tab
        MetrikField                  matlab.ui.control.EditField
        TabAcuan                     matlab.ui.container.Tab
        AcuanDropDown                matlab.ui.control.DropDown
        AcuanIntervalLabel           matlab.ui.control.Label
        AcuanIntervalField           matlab.ui.control.EditField
        KeteranganAcuanLabel         matlab.ui.control.Label
        SesiCheckBox                 matlab.ui.control.CheckBox
        KoneksiElektrodaLamp         matlab.ui.control.Lamp
        StatusbluemuseLabel          matlab.ui.control.Label
        TombolJeda                   matlab.ui.control.StateButton
        LabelJudul                   matlab.ui.control.Label
        LogoTeknikKomputer           matlab.ui.control.Image
        Image2                       matlab.ui.control.Image
        Image                        matlab.ui.control.Image
        SkorKesadaran                matlab.ui.control.UIAxes
        SinyalEEG                    matlab.ui.control.UIAxes
    end

    properties (Access = private)
        % -- Model TCN 8 detik (MinLength 1025 sampel) --
        Net = []
        MIN_LEN_TCN = 1025
        AMBANG_SADAR = 0.5

        % -- Parameter siklus, sama dengan GUI_Monitoring_2024badaptive --
        KONTEKS_MIN_S = 5               % detik konteks mentah minimum
        KONTEKS_MAKS_S = 60             % detik konteks mentah yang dipertahankan
        CEK_S = 0.25                    % detik: jeda pemeriksaan batas segmen
        MAKS_SEG_S = 60                 % detik: segmen dipaksa ditutup
        BATAS_TERPUTUS_S = 3            % detik tanpa data: buffer diulang
        ALPHA_CTXSEG = 0.1
        JENDELA_S = 8                   % sliding window: panjang jendela (detik)
        LANGKAH_S = 8                   % sliding window: langkah (detik), segmen tidak tumpang tindih
        KOREKSI_S = 8                   % koreksi noise: lama perpindahan maksimum (detik)
        HALAMAN_MENIT = 15

        % -- Data rekaman yang diputar --
        Data                            % daftar data uji (daftarData) dan data lain yang dibuka
        JumlahBawaan = 0                % jumlah data uji bawaan
        AcuanBawaan = {}                % acuan awal setiap data uji bawaan
        PilihanSebelum = 'Choose Data...'
        IdxData = 0                     % indeks data yang sedang diputar
        Antrian = []                    % data berikutnya pada mode semua data
        PilihanDimuat = ''              % pilihan dropdown saat data dimuat
        T = zeros(1, 0)                 % cap waktu sampel (detik sejak sampel pertama)
        X = zeros(1, 0)                 % AF7 mentah (uV)
        Ticks = zeros(1, 0)             % waktu detak timer (detik sinyal)
        NTick = 0
        P = 1                           % indeks sampel berikutnya yang disuapkan
        Metode = 1                      % 1 = CTXSEG, 2 = sliding window
        Kecepatan = 1                   % detak per callback timer (Inf = maksimum)
        Selesai = true
        Pesan = ''
        Sesi = []                       % keadaan pengulangan sesi GUI real-time (muatSesi)
        SesiDimuat = false              % pilihan Follow Real-Time Session saat data dimuat

        % -- Keadaan siklus (sama dengan GUI 2024b) --
        TimerAkuisisi
        BufferMentah = zeros(1, 0)
        IdxBersihBelum = 1
        JumlahSampelDiterima = 0
        LajuSampling = 0
        TMulai = 0                      % detik sinyal awal penghitungan laju sampling
        TData = 0                       % detik sinyal saat data terakhir diterima
        WaktuTerakhirKlasifikasi = -Inf
        WaktuTerakhirKualitas = -Inf
        WaktuSinyalTerakhir = 0
        Kualitas = ""
        ElektrodaLepas = false
        BatasWaktuList = []
        UjiTerakhir = [NaN NaN NaN]
        UjiNormal = [NaN NaN NaN]
        TahanSampai = -Inf

        % -- Hasil keputusan: [detik batas sadar skor pra seg tcn e2e panjang tunda acuan lepas] --
        Hasil = zeros(0, 12)
        Y = zeros(0, 1)                 % label setelah koreksi noise
        K = false(0, 1)                 % true = label dikoreksi

        % -- Grafik --
        GarisEeg = []
        GarisBatas = []
        GarisSadar = []
        GarisTidak = []
        GarisLepas = []
        GarisKoreksi = []
        XLimOtomatis = []
        MenitTerakhir = -Inf

        % -- Perekaman --
        FolderSesi = ''
        FidRaw = -1
        FidFiltered = -1
        FidKlasifikasi = -1
        DetikFilteredTertulis = 0
    end

    methods (Access = private)

        function D = daftarData(~)
            % Lima subjek sadar (10 menit pertama) dan seluruh rekaman pasien RS
            folder = fullfile(fileparts(mfilename('fullpath')), '..', 'data', 'rekaman');
            D = struct( ...
              'nama',    {'Subjek 1', 'Subjek 2', 'Subjek 3', 'Subjek 4', 'Subjek 5', 'Pasien RS'}, ...
              'tag',     {'subjek1', 'subjek2', 'subjek3', 'subjek4', 'subjek5', 'pasien_rs'}, ...
              'kondisi', {'Sadar', 'Sadar', 'Sadar', 'Sadar', 'Sadar', 'Tidak Sadar'}, ...
              'berkas',  {fullfile(folder, 'sadar', 'data_muse_anas_sadar.csv'), ...
                          fullfile(folder, 'sadar', 'data_muse_andan_sadar.csv'), ...
                          fullfile(folder, 'sadar', 'data_muse_muhfi_sadar.csv'), ...
                          fullfile(folder, 'sadar', 'data_muse_nida_sadar_sadar.csv'), ...
                          fullfile(folder, 'sadar', 'data_muse_shandy_sadar.csv'), ...
                          fullfile(folder, 'perekaman_2026-11-26_09-44-49', 'raw.csv')}, ...
              'durasi',  {600, 600, 600, 600, 600, Inf}, ...
              'acuan',   {zeros(0, 2), zeros(0, 2), zeros(0, 2), zeros(0, 2), zeros(0, 2), [5 74.5] * 60});
            % acuan: interval Tidak Sadar [mulai akhir] dalam detik, satu baris per
            % interval; di luar interval berlabel Sadar
        end


        function a = acuanData(app, detik)
            % Label acuan: 1 = Sadar, 0 = Tidak Sadar (di dalam interval acuan)
            b = app.Data(app.IdxData).acuan;
            a = ones(size(detik));
            for r = 1:size(b, 1)
                a(detik >= b(r, 1) & detik < b(r, 2)) = 0;
            end
        end


        function zona = zonaAcuan(app, durM)
            % Latar grafik hasil klasifikasi: [mulai akhir sadar] dalam menit
            b = sortrows(app.Data(app.IdxData).acuan) / 60;
            zona = zeros(0, 3);  kiri = 0;
            for r = 1:size(b, 1)
                s = max(b(r, 1), kiri);  e = min(b(r, 2), durM);
                if s > kiri, zona(end+1, :) = [kiri s 1]; end           %#ok<AGROW>
                if e > s, zona(end+1, :) = [s e 0];  kiri = e; end      %#ok<AGROW>
            end
            if kiri < durM, zona(end+1, :) = [kiri durM 1]; end
        end


        function [t, x] = bacaRekaman(~, berkas)
            % Kolom waktu: judul memuat detik/time/waktu (angka atau tanggal);
            % kolom AF7: judul memuat AF7 (RAW_AF7 diutamakan). Tanpa judul yang
            % dikenali, kolom 1 = waktu dan kolom 2 = AF7.
            opsi = detectImportOptions(berkas, 'VariableNamingRule', 'preserve');
            R = readtable(berkas, opsi);
            nama = lower(string(R.Properties.VariableNames));
            iX = find(contains(nama, 'raw_af7'), 1);
            if isempty(iX), iX = find(contains(nama, 'af7'), 1); end
            if isempty(iX), iX = 2; end
            iT = find(contains(nama, ["detik", "time", "waktu"]), 1);
            if isempty(iT), iT = 1; end
            t = R{:, iT};  x = R{:, iX};
            if iscell(t) || isstring(t), t = datetime(t); end
            if isdatetime(t), t = seconds(t - t(find(~isnat(t), 1))); end
            t = double(t(:));  x = double(x(:));
            ok = isfinite(t) & isfinite(x);
            t = t(ok);  x = x(ok);
            if isempty(t), error('No time and AF7 data found in %s', berkas); end
            t = t - t(1);
        end


        function ada = adaSesi(~, berkas)
            % true jika berkas adalah raw.csv GUI real-time yang disertai
            % filtered.csv dan klasifikasi.csv pada folder yang sama
            [folder, nama] = fileparts(berkas);
            ada = strcmpi(nama, 'raw') && isfile(fullfile(folder, 'filtered.csv')) ...
                && isfile(fullfile(folder, 'klasifikasi.csv'));
        end


        function S = muatSesi(~, berkas)
            % Waktu siklus timer GUI real-time yang menghasilkan keputusan
            % (klasifikasi.csv) dan sinyal bersih yang ditulis sampai batas
            % segmen terakhir setiap siklus (filtered.csv). Batas segmen pada
            % filtered.csv menentukan potongan sinyal bersih setiap siklus.
            folder = fileparts(berkas);
            fid = fopen(berkas);  fgetl(fid);  t0 = sscanf(fgetl(fid), '%f,', 1);  fclose(fid);
            KL = readtable(fullfile(folder, 'klasifikasi.csv'));
            F = readmatrix(fullfile(folder, 'filtered.csv'));
            [siklus, ~, g] = unique(KL.detik, 'stable');
            [~, tEnd, selesai] = segmentasi_adaptif(F(:, 2).', 128);
            batas = round(tEnd(selesai) * 128);
            if numel(batas) ~= height(KL)
                error('Segment boundaries in filtered.csv do not match klasifikasi.csv');
            end
            S.siklus = siklus - t0;                      % detik sejak sampel pertama raw.csv
            S.akhir = batas(accumarray(g, (1:height(KL))', [], @max));   % batas terakhir setiap siklus
            S.bersih = F(:, 2).';
            S.j = 1;                                     % siklus berikutnya
            S.akhirJendela = (ceil(t0 / 8) + 1) * 8 - t0;   % jendela sliding pertama yang terekam penuh
        end


        function b = bacaInterval(~, teks)
            % "5-74.5; 80-end" -> [5 74.5; 80 Inf] (menit); koma desimal diterima
            b = zeros(0, 2);
            for bagian = strtrim(split(string(teks), ';'))'
                if bagian == "", continue, end
                ujung = strtrim(split(replace(bagian, ',', '.'), '-'));
                if numel(ujung) ~= 2, continue, end
                mulai = str2double(ujung(1));
                if any(lower(ujung(2)) == ["end", ""]), akhir = Inf; else, akhir = str2double(ujung(2)); end
                if isfinite(mulai) && mulai >= 0 && akhir > mulai
                    b(end+1, :) = [mulai akhir];                %#ok<AGROW>
                end
            end
        end


        function teks = teksInterval(~, b)
            % [300 4470; 4800 Inf] (detik) -> "5-74.5; 80-end"
            teks = strings(1, size(b, 1));
            for r = 1:size(b, 1)
                if isinf(b(r, 2)), akhir = "end"; else, akhir = string(b(r, 2) / 60); end
                teks(r) = string(b(r, 1) / 60) + "-" + akhir;
            end
            teks = char(strjoin(teks, '; '));
        end


        function k = dataTerpilih(app)
            % Indeks data pada menu Data (0 = belum memilih, > jumlah data = semua data)
            k = find(strcmp(app.DataDropDown.Items, app.DataDropDown.Value)) - 1;
        end


        function tampilkanAcuan(app)
            % Mengisi tab Reference dengan acuan data yang dipilih
            k = dataTerpilih(app);
            app.AcuanIntervalField.Value = '';
            if k < 1
                app.KeteranganAcuanLabel.Text = 'Select data first.';
            elseif k > numel(app.Data)
                app.KeteranganAcuanLabel.Text = 'Each data uses its default reference.';
            else
                b = app.Data(k).acuan;
                if isempty(b)
                    app.AcuanDropDown.Value = 'Always Conscious';
                elseif isequal(b, [0 Inf])
                    app.AcuanDropDown.Value = 'Always Unconscious';
                else
                    app.AcuanDropDown.Value = 'Unconscious Intervals';
                    app.AcuanIntervalField.Value = teksInterval(app, b);
                end
            end
            aturAktifAcuan(app);
        end


        function aturAktifAcuan(app)
            % Tabel interval hanya aktif pada pilihan Unconscious Intervals
            k = dataTerpilih(app);
            aktif = k >= 1 && k <= numel(app.Data);
            interval = aktif && strcmp(app.AcuanDropDown.Value, 'Unconscious Intervals');
            status = {'off', 'on'};
            app.AcuanDropDown.Enable = status{aktif + 1};
            app.AcuanIntervalField.Enable = status{interval + 1};
            if aktif
                sesi = adaSesi(app, app.Data(k).berkas);
            else
                sesi = k > numel(app.Data) && any(arrayfun(@(d) adaSesi(app, d.berkas), app.Data(1:app.JumlahBawaan)));
            end
            app.SesiCheckBox.Enable = status{(sesi && logical(app.DataDropDown.Enable)) + 1};
            if aktif && interval
                app.KeteranganAcuanLabel.Text = 'Example: 5-74.5; 80-end. Outside the intervals: Conscious.';
            elseif aktif
                app.KeteranganAcuanLabel.Text = '';
            end
        end


        function terapkanAcuan(app)
            % Menyimpan acuan dari tab Reference ke data terpilih; jika data itu
            % sedang dimuat, label acuan setiap keputusan dihitung ulang
            k = dataTerpilih(app);
            if k < 1 || k > numel(app.Data), return, end
            switch app.AcuanDropDown.Value
                case 'Always Conscious',   b = zeros(0, 2);
                case 'Always Unconscious', b = [0 Inf];
                otherwise
                    b = bacaInterval(app, app.AcuanIntervalField.Value) * 60;
            end
            app.Data(k).acuan = b;
            if isempty(b)
                app.Data(k).kondisi = 'Sadar';
            elseif isequal(b, [0 Inf])
                app.Data(k).kondisi = 'Tidak Sadar';
            else
                app.Data(k).kondisi = 'Sadar dan Tidak Sadar';
            end
            if k <= app.JumlahBawaan && isequal(b, app.AcuanBawaan{k})
                app.Data(k).kondisi = app.AcuanBawaan{k, 2};
            end
            aturAktifAcuan(app);
            if app.IdxData == k && ~isempty(app.T)
                if ~isempty(app.Hasil)
                    app.Hasil(:, 11) = acuanData(app, app.Hasil(:, 1));
                end
                siapkanGrafik(app);
                perbaruiTampilan(app);
            end
        end


        function muatModelTcn(app)
            if ~isempty(app.Net), return, end
            S = load(fullfile(fileparts(mfilename('fullpath')), '..', 'gui', 'model', ...
                'model_final_ctxseg_walther_wsec8_iir.mat'), 'netTerlatih');
            app.Net = S.netTerlatih;
            app.MIN_LEN_TCN = app.Net.Layers(1).MinLength;
            for k = 1:3, klasifikasi_window(zeros(app.MIN_LEN_TCN, 1, 'single'), app.Net); end   % pemanasan JIT
        end


        function berhasil = pastikanTermuat(app)
            % Memuat data terpilih bila belum dimuat (pengganti koneksi
            % BlueMuse/LSL pada GUI 2024b), lalu menjalankan timer.
            berhasil = true;
            pilihan = app.DataDropDown.Value;
            k = find(strcmp(app.DataDropDown.Items, pilihan)) - 1;
            if k < 1
                uialert(app.UIFigure, 'Select the data to replay first.', 'No data');
                berhasil = false;
                return
            end
            metode = find(strcmp(app.SegmentasiDropDown.Items, app.SegmentasiDropDown.Value));
            if app.Selesai || ~strcmp(pilihan, app.PilihanDimuat) || metode ~= app.Metode ...
                    || app.SesiCheckBox.Value ~= app.SesiDimuat
                app.Metode = metode;
                app.SesiDimuat = app.SesiCheckBox.Value;
                if k > numel(app.Data)              % keenam data uji diputar berurutan
                    app.Antrian = 2:app.JumlahBawaan;
                    k = 1;
                else
                    app.Antrian = [];
                end
                try
                    muatModelTcn(app);
                    muatData(app, k);
                catch ME
                    app.StatusbluemuseLabel.Text = ['Failed to load: ' ME.message];
                    berhasil = false;
                    return
                end
                app.PilihanDimuat = pilihan;
            end
            if strcmp(app.TimerAkuisisi.Running, 'off')
                start(app.TimerAkuisisi);
            end
        end


        function muatData(app, k)
            % Membaca rekaman dan mengulang seluruh keadaan siklus
            d = app.Data(k);
            app.StatusbluemuseLabel.Text = ['Loading ' d.nama ' ...'];
            drawnow;
            [t, x] = bacaRekaman(app, d.berkas);
            app.T = t(t < d.durasi).';
            app.X = x(t < d.durasi).';
            % Nilai detak dihitung 0,2 + k x 0,2, sama persis dengan perulangan
            % for tick = 0.2:0.2:akhir (larik hasil operator titik dua dapat
            % berbeda pada bit terakhir)
            app.Ticks = 0.2 + (0:numel(0.2 : 0.2 : app.T(end) + 0.2) - 1) * 0.2;
            app.IdxData = k;
            app.NTick = 0;  app.P = 1;  app.Selesai = false;

            app.BufferMentah = zeros(1, 0);  app.IdxBersihBelum = 1;
            app.JumlahSampelDiterima = 0;  app.LajuSampling = 0;
            app.TMulai = 0;  app.TData = 0;  app.WaktuSinyalTerakhir = 0;
            app.WaktuTerakhirKlasifikasi = -Inf;  app.WaktuTerakhirKualitas = -Inf;
            app.Kualitas = "";  app.ElektrodaLepas = false;
            app.BatasWaktuList = [];  app.TahanSampai = -Inf;
            app.UjiTerakhir = [NaN NaN NaN];  app.UjiNormal = [NaN NaN NaN];
            app.Hasil = zeros(0, 12);  app.Y = zeros(0, 1);  app.K = false(0, 1);
            app.DetikFilteredTertulis = 0;
            app.Sesi = [];
            if app.SesiCheckBox.Value && adaSesi(app, d.berkas)
                app.Sesi = muatSesi(app, d.berkas);
            end
            siapkanGrafik(app);
            app.Pesan = sprintf('%s (%s) loaded: %.1f min', d.nama, d.kondisi, app.T(end) / 60);
            if ~isempty(app.Sesi)
                app.Pesan = sprintf('%s, following %d real-time timer cycles', app.Pesan, numel(app.Sesi.siklus));
            end
            perbaruiTampilan(app);
        end


        function siapkanGrafik(app)
            % Sinyal EEG 10 detik terakhir dengan penanda batas, dan grafik
            % hasil klasifikasi dengan latar acuan (hijau Sadar, merah Tidak Sadar)
            cla(app.SinyalEEG);  hold(app.SinyalEEG, 'on');
            app.GarisEeg = plot(app.SinyalEEG, NaN, NaN, 'Color', [0.2 0.4 0.7]);
            if app.Metode == 1, wb = [0.85 0.33 0.10]; else, wb = [0.55 0.35 0.75]; end
            app.GarisBatas = plot(app.SinyalEEG, NaN, NaN, '-', 'Color', wb, 'LineWidth', 1.5);
            hold(app.SinyalEEG, 'off');  grid(app.SinyalEEG, 'on');

            ax = app.SkorKesadaran;
            cla(ax);  hold(ax, 'on');
            zona = zonaAcuan(app, app.T(end) / 60);
            for z = 1:size(zona, 1)
                if zona(z, 3), w = [0.85 0.95 0.85]; else, w = [0.98 0.86 0.86]; end
                patch(ax, zona(z, [1 2 2 1]), [0 0 1 1], w, 'EdgeColor', 'none', 'HitTest', 'off');
            end
            yline(ax, 0.5, '--', 'Color', [0.5 0.5 0.5]);
            buat = @(muka, tepi) plot(ax, NaN, NaN, 'o', 'LineStyle', 'none', ...
                'MarkerSize', 5, 'MarkerFaceColor', muka, 'MarkerEdgeColor', tepi);
            app.GarisSadar = buat([0.20 0.65 0.30], [0.20 0.65 0.30]);
            app.GarisTidak = buat([0.85 0.30 0.20], [0.85 0.30 0.20]);
            app.GarisLepas = buat([1 1 1], [0.45 0.45 0.45]);
            app.GarisKoreksi = plot(ax, NaN, NaN, 'o', 'LineStyle', 'none', 'MarkerSize', 9, ...
                'LineWidth', 1.2, 'MarkerEdgeColor', [0.95 0.60 0.05], 'MarkerFaceColor', 'none');
            hold(ax, 'off');  ylim(ax, [0 1]);  grid(ax, 'on');
            ax.Interactions = [panInteraction('Dimensions', 'x'), zoomInteraction('Dimensions', 'x')];
            axtoolbar(ax, {'pan', 'zoomin', 'zoomout', 'restoreview'});
            app.XLimOtomatis = [];  app.MenitTerakhir = -Inf;
        end


        function polingAkuisisi(app)
            % Callback timer tiap 0,2 detik. Kecepatan 1x = satu detak sinyal
            % 0,2 detik per callback (waktu nyata); kecepatan lebih tinggi
            % menjalankan beberapa detak sekaligus dengan urutan yang sama.
            if ~isvalid(app) || ~isvalid(app.UIFigure) || app.Selesai || app.DataJeda()
                return
            end
            if ~app.MulaiKlasifikasiButton.Value && ~app.MulaiPerekamanButton.Value
                return   % pemutaran dijeda jika kedua tombol nonaktif
            end
            try
                t0 = tic;  n = 0;
                while true
                    if app.NTick >= numel(app.Ticks)
                        selesaiData(app);
                        return
                    end
                    langkahTick(app);
                    n = n + 1;
                    if n >= app.Kecepatan || (isinf(app.Kecepatan) && toc(t0) > 0.25)
                        break
                    end
                end
                perbaruiTampilan(app);
            catch ME
                stop(app.TimerAkuisisi);
                app.StatusbluemuseLabel.Text = ['Error: ' ME.message];
            end
        end


        function j = DataJeda(app)
            j = app.TombolJeda.Value;
        end


        function langkahTick(app)
            % Satu detak timer: ambil sampel dengan cap waktu <= detak (pengganti
            % pull_chunk LSL), lalu alur yang sama dengan polingAkuisisi GUI 2024b
            app.NTick = app.NTick + 1;
            tick = app.Ticks(app.NTick);
            p0 = app.P;  q = p0;
            while q <= numel(app.T) && app.T(q) <= tick, q = q + 1; end
            baru = app.X(p0:q-1);  app.P = q;
            app.WaktuSinyalTerakhir = tick;
            if isempty(baru)
                if tick - app.TData >= app.BATAS_TERPUTUS_S          % koneksi terputus
                    app.BufferMentah = zeros(1, 0);  app.IdxBersihBelum = 1;
                    app.JumlahSampelDiterima = 0;  app.TMulai = tick;
                    app.Pesan = 'Signal lost - buffer reset';
                end
                return
            end
            app.TData = tick;
            app.JumlahSampelDiterima = app.JumlahSampelDiterima + numel(baru);
            fs = app.JumlahSampelDiterima / max(tick - app.TMulai, 0.2);   % laju sampling terukur
            app.LajuSampling = fs;
            app.BufferMentah = [app.BufferMentah, baru];
            if app.FidRaw > 0
                fprintf(app.FidRaw, '%.6f,%.4f\n', [app.T(p0:q-1); baru]);
            end

            % -- Konteks mentah maksimum KONTEKS_MAKS_S --
            batasSampel = round(app.KONTEKS_MAKS_S * fs);
            if numel(app.BufferMentah) > batasSampel
                nBuang = numel(app.BufferMentah) - batasSampel;
                app.BufferMentah = app.BufferMentah(nBuang+1:end);
                app.IdxBersihBelum = max(1, app.IdxBersihBelum - round(nBuang / fs * 128));
            end

            % -- Kualitas sinyal AF7 tiap 1 detik --
            if tick - app.WaktuTerakhirKualitas >= 1
                nEval = min(round(2 * fs), numel(app.BufferMentah));
                if nEval >= round(fs)
                    app.Kualitas = kualitas_sinyal_realtime(app.BufferMentah(end-nEval+1:end), fs);
                    app.ElektrodaLepas = (app.Kualitas == "mengambang");
                end
                app.WaktuTerakhirKualitas = tick;
            end

            % -- Klasifikasi --
            if ~app.MulaiKlasifikasiButton.Value, return, end
            if ~isempty(app.Sesi)                                  % mengikuti sesi GUI real-time
                if app.Metode == 1, prosesSesiCtxseg(app, tick); else, prosesSesiSliding(app, tick); end
                return
            end
            if app.Metode == 1
                minKonteks = app.KONTEKS_MIN_S;  jeda = app.CEK_S;
            else
                minKonteks = max(app.KONTEKS_MIN_S, app.JENDELA_S);  jeda = app.LANGKAH_S - 1e-9;
            end
            if numel(app.BufferMentah) / fs < minKonteks
                app.Pesan = sprintf('Collecting filter context: %.0f / %.0f s', ...
                    numel(app.BufferMentah) / fs, minKonteks);
                return
            end
            if tick - app.WaktuTerakhirKlasifikasi < jeda, return, end
            app.WaktuTerakhirKlasifikasi = tick;
            if app.Metode == 1
                prosesCtxseg(app, fs, tick);
            else
                prosesSliding(app, fs, tick);
            end
        end


        function prosesCtxseg(app, fs, tick)
            % Sama dengan prosesKlasifikasi GUI 2024b: pra-pemrosesan seluruh
            % konteks, CTXSEG pada bagian yang belum tersegmentasi, lalu TCN
            % untuk setiap segmen yang ditutup
            t0 = tic;  bersih = pra_pemrosesan_cepat(app.BufferMentah, fs);  tPra = toc(t0) * 1000;
            i0 = min(app.IdxBersihBelum, numel(bersih));
            nBatas = segmenKlasifikasi(app, bersih, i0, tPra, tick);
            app.IdxBersihBelum = i0 + nBatas;
        end


        function nBatas = segmenKlasifikasi(app, bersih, i0, tPra, tick)
            % CTXSEG pada sinyal bersih mulai indeks i0, lalu TCN untuk setiap
            % segmen yang ditutup. nBatas = jumlah sampel sampai batas terakhir.
            sisa = bersih(i0:end);
            t0 = tic;
            [Xseg, tEnd, selesai, ujiSeg, ujiAkhir] = segmentasi_adaptif(sisa, 128);
            tSeg = toc(t0) * 1000;
            if isfinite(ujiAkhir(1)) && ujiAkhir(1) >= app.ALPHA_CTXSEG
                app.UjiNormal = ujiAkhir;
            end
            if ~any(selesai) && ~isempty(Xseg) && numel(sisa) / 128 >= app.MAKS_SEG_S
                selesai(1) = true;  tEnd(1) = app.MAKS_SEG_S;      % segmen dipaksa ditutup
                Xseg{1} = Xseg{1}(1:min(end, app.MAKS_SEG_S * 128));
            end
            for m = find(selesai(:))'
                masukan = Xseg{m};
                if numel(masukan) < app.MIN_LEN_TCN                 % 1.025 sampel terakhir di batas
                    akhir = i0 - 1 + round(tEnd(m) * 128);
                    if akhir < app.MIN_LEN_TCN, continue, end
                    masukan = skalaRobust(app, bersih(akhir - app.MIN_LEN_TCN + 1:akhir));
                end
                [label, skor, tTcn] = klasifikasi_window(masukan, app.Net, app.AMBANG_SADAR);
                sisaS = numel(sisa) / 128 - tEnd(m);
                if m <= size(ujiSeg, 1) && isfinite(ujiSeg(m, 1))
                    app.UjiTerakhir = ujiSeg(m, :);  app.TahanSampai = tick + 0.3;
                end
                tambahKeputusan(app, tick, tick - sisaS, label == "Conscious", skor, ...
                    [tPra tSeg tTcn], numel(Xseg{m}) / 128, sisaS);
            end
            nBatas = 0;
            if any(selesai)
                nBatas = min(round(tEnd(find(selesai, 1, 'last')) * 128), numel(sisa));
                if app.FidFiltered > 0
                    tt = app.DetikFilteredTertulis + (0:nBatas-1) / 128;
                    fprintf(app.FidFiltered, '%.6f,%.4f\n', [tt; sisa(1:nBatas)]);
                    app.DetikFilteredTertulis = app.DetikFilteredTertulis + nBatas / 128;
                end
            end
        end


        function prosesSesiCtxseg(app, tick)
            % Mengulang setiap siklus timer GUI real-time yang berakhir sampai
            % detak ini: buffer mentah 60 detik pada akhir siklus dibentuk
            % ulang, posisi awal segmentasi dicari dari potongan filtered.csv
            % siklus tersebut, lalu CTXSEG dan TCN seperti prosesCtxseg
            S = app.Sesi;
            while S.j <= numel(S.siklus) && S.siklus(S.j) <= tick + 1e-9
                j = S.j;  S.j = j + 1;  waktu = S.siklus(j);
                if j == 1, awal = 1; else, awal = S.akhir(j - 1) + 1; end
                potongan = S.bersih(awal:S.akhir(j));
                [~, iAkhir] = min(abs(app.T - waktu));          % sampel mentah terakhir siklus
                fs = 10 / (app.T(iAkhir) - app.T(max(1, iAkhir - 10)));   % laju sampling GUI real-time
                [bersih, i0, tPra] = cariSiklus(app, iAkhir, fs, potongan);
                if isempty(i0), continue, end                   % siklus berisi sinyal sebelum perekaman
                if iAkhir < round(app.KONTEKS_MAKS_S * fs)
                    % buffer belum 60 detik karena sinyal sebelum perekaman tidak
                    % tersimpan: bagian yang disegmentasi diambil dari filtered.csv
                    bersih = [bersih(1:i0 - 1), potongan];
                end
                segmenKlasifikasi(app, bersih, i0, tPra, waktu);
            end
            app.Sesi = S;
        end


        function [bTerbaik, i0, tPra] = cariSiklus(app, iAkhir, fs, potongan)
            % Panjang buffer setelah dipotong (60 detik x fs, +-3 sampel) dan
            % posisi potongan filtered.csv pada sinyal bersih, dipilih dari
            % selisih terkecil. i0 = indeks awal segmentasi siklus tersebut.
            c = numel(potongan);  galat = Inf;  bTerbaik = [];  i0 = [];  tPra = NaN;
            for nb = round(app.KONTEKS_MAKS_S * fs) + (-3:3)
                t0 = tic;
                b = pra_pemrosesan_cepat(app.X(max(1, iAkhir - nb + 1):iAkhir), fs);
                tb = toc(t0) * 1000;
                for p = numel(b):-1:max(c, numel(b) - 3 * 128)  % akhir potongan dekat ujung buffer
                    d = max(abs(b(p - c + 1:p) - potongan));
                    if d < galat, galat = d;  bTerbaik = b;  i0 = p - c + 1;  tPra = tb; end
                end
            end
        end


        function prosesSesiSliding(app, tick)
            % Jendela 8 detik yang berakhir pada setiap kelipatan 8 detik waktu
            % GUI real-time sejak akuisisi dimulai
            S = app.Sesi;
            nJendela = max(round(app.JENDELA_S * 128), app.MIN_LEN_TCN);
            while S.akhirJendela <= min(tick, app.T(end)) + 1e-9
                waktu = S.akhirJendela;  S.akhirJendela = waktu + app.JENDELA_S;
                i = find(app.T <= waktu + 1e-9, 1, 'last');
                fs = (i - 1) / app.T(i);
                t0 = tic;
                bersih = pra_pemrosesan_cepat(app.X(max(1, i - round(app.KONTEKS_MAKS_S * fs) + 1):i), fs);
                tPra = toc(t0) * 1000;
                t0 = tic;  masukan = skalaRobust(app, bersih(end - nJendela + 1:end));  tSeg = toc(t0) * 1000;
                [label, skor, tTcn] = klasifikasi_window(masukan, app.Net, app.AMBANG_SADAR);
                tambahKeputusan(app, waktu, waktu, label == "Conscious", skor, [tPra tSeg tTcn], nJendela / 128, 0);
            end
            app.Sesi = S;
        end


        function prosesSliding(app, fs, tick)
            % Jendela 8 detik terakhir sinyal bersih diklasifikasi setiap langkah 8 detik
            t0 = tic;  bersih = pra_pemrosesan_cepat(app.BufferMentah, fs);  tPra = toc(t0) * 1000;
            nJendela = max(round(app.JENDELA_S * 128), app.MIN_LEN_TCN);
            if numel(bersih) < nJendela, return, end
            t0 = tic;  masukan = skalaRobust(app, bersih(end - nJendela + 1:end));  tSeg = toc(t0) * 1000;
            [label, skor, tTcn] = klasifikasi_window(masukan, app.Net, app.AMBANG_SADAR);
            tambahKeputusan(app, tick, tick, label == "Conscious", skor, [tPra tSeg tTcn], nJendela / 128, 0);
            if app.FidFiltered > 0
                tt = tick - (numel(bersih) - 1:-1:0) / 128;
                baru = tt > app.DetikFilteredTertulis + 1e-9;
                fprintf(app.FidFiltered, '%.6f,%.4f\n', [tt(baru); bersih(baru)]);
                app.DetikFilteredTertulis = tick;
            end
        end


        function tambahKeputusan(app, detik, batas, sadar, skor, lat, panjang, sisaS)
            % Menyimpan satu keputusan, lalu koreksi noise: label yang berpindah
            % lalu kembali ke label semula dalam < KOREKSI_S detik dikembalikan
            % ke label semula
            e2e = sum(lat);
            app.Hasil(end+1, :) = [detik, batas, sadar, double(skor), lat, e2e, panjang, ...
                sisaS + e2e / 1000, acuanData(app, detik), app.ElektrodaLepas];
            app.Y(end+1, 1) = sadar;
            app.K(end+1, 1) = false;
            i = numel(app.Y);
            j = find(app.Y(1:i-1) == app.Y(i), 1, 'last');
            if ~isempty(j) && j < i - 1 && detik - app.Hasil(j+1, 1) < app.KOREKSI_S - 1e-6   % toleransi pembulatan
                app.Y(j+1:i-1) = app.Y(i);
                app.K(j+1:i-1) = true;
            end
            app.BatasWaktuList(end+1) = batas;
            if numel(app.BatasWaktuList) > 500
                app.BatasWaktuList = app.BatasWaktuList(end-499:end);
            end
            if app.FidKlasifikasi > 0
                if sadar, lbl = 'Conscious'; else, lbl = 'Unconscious'; end
                fprintf(app.FidKlasifikasi, '%.6f,%s,%.4f,%.2f,%.2f,%.2f,%.2f\n', ...
                    detik, lbl, skor, lat(1), lat(2), lat(3), e2e);
            end
        end


        function selesaiData(app)
            % Akhir rekaman: simpan hasil, lalu putar data berikutnya (mode
            % semua data) atau hentikan pemutaran
            perbaruiTampilan(app);
            berkas = simpanHasil(app);
            if ~isempty(app.Antrian)
                k = app.Antrian(1);  app.Antrian(1) = [];
                muatData(app, k);
                return
            end
            stop(app.TimerAkuisisi);
            app.Selesai = true;
            app.MulaiKlasifikasiButton.Value = false;
            app.MulaiKlasifikasiButton.Text = 'Start Classification';
            if app.MulaiPerekamanButton.Value
                app.MulaiPerekamanButton.Value = false;
                MulaiPerekamanButtonValueChanged(app, []);
            end
            aturPilihan(app, 'on');
            app.StatusbluemuseLabel.Text = sprintf('Finished. Results saved: %s', berkas);
        end


        function berkas = simpanHasil(app)
            % hasil_gui_replay\<metode>_<data>.csv dan ringkasan_<metode>.csv;
            % data lain, acuan yang diubah, atau rekaman sesi real-time yang
            % diputar tanpa mengikuti sesinya disimpan ke subfolder data_lain
            berkas = '';
            if isempty(app.Hasil), return, end
            folder = fullfile(fileparts(mfilename('fullpath')), 'hasil_gui_replay');
            k = app.IdxData;
            if k > app.JumlahBawaan || ~isequal(app.Data(k).acuan, app.AcuanBawaan{k, 1}) ...
                    || (adaSesi(app, app.Data(k).berkas) && isempty(app.Sesi))
                folder = fullfile(folder, 'data_lain');
            end
            if ~isfolder(folder), mkdir(folder); end
            tagMetode = {'ctxseg', 'sliding8'};
            d = app.Data(app.IdxData);
            H = array2table(app.Hasil, 'VariableNames', {'detik', 'batas_s', 'sadar', 'skor', ...
                'pra_ms', 'seg_ms', 'tcn_ms', 'e2e_ms', 'panjang_s', 'tunda_s', 'acuan', 'lepas'});
            H.sadar_koreksi = app.Y;
            H.dikoreksi = app.K;
            berkas = fullfile(folder, sprintf('%s_%s.csv', tagMetode{app.Metode}, d.tag));
            writetable(H, berkas);

            baris = table(app.IdxData, {d.nama}, {d.kondisi}, height(H), sum(H.dikoreksi), ...
                mean(H.e2e_ms), median(H.e2e_ms), max(H.e2e_ms), ...
                'VariableNames', {'no', 'data', 'kondisi', 'n', 'dikoreksi', ...
                'e2e_rata_ms', 'e2e_median_ms', 'e2e_maks_ms'});
            % metrik sebelum (tanpa akhiran) dan sesudah koreksi noise (_koreksi)
            label = {H.sadar, H.sadar_koreksi};  akhiran = {'', '_koreksi'};
            for v = 1:2
                M = hitungMetrik(app, label{v}, H.acuan);
                M.pindah = sum(diff(label{v}) ~= 0);
                f = fieldnames(M);
                for i = 1:numel(f)
                    baris.([f{i} akhiran{v}]) = M.(f{i});
                end
            end
            fRingkas = fullfile(folder, sprintf('ringkasan_%s.csv', tagMetode{app.Metode}));
            if isfile(fRingkas)
                R = readtable(fRingkas, 'TextType', 'char');
                if isequal(R.Properties.VariableNames, baris.Properties.VariableNames)
                    R(R.no == app.IdxData, :) = [];
                    baris = sortrows([R; baris], 'no');
                end                                  % format kolom lama: ringkasan dibuat ulang
            end
            writetable(baris, fRingkas);
        end


        function perbaruiTampilan(app)
            % Menggambar ulang grafik dan mengisi kotak statistik dari hasil terbaru
            if isempty(app.T) || app.IdxData < 1, return, end
            tick = app.WaktuSinyalTerakhir;
            d = app.Data(app.IdxData);
            namaMetode = app.SegmentasiDropDown.Items{app.Metode};
            if ~isempty(app.Pesan)
                app.StatusbluemuseLabel.Text = app.Pesan;  app.Pesan = '';
            else
                if isempty(app.Sesi), sesi = ''; else, sesi = ', real-time session'; end
                app.StatusbluemuseLabel.Text = sprintf('%s (%s) | %s%s: %.1f / %.1f min', ...
                    d.nama, d.kondisi, namaMetode, sesi, tick / 60, app.T(end) / 60);
            end
            switch app.Kualitas
                case "baik",       app.KoneksiElektrodaLamp.Color = [0.20 0.80 0.20];
                case "longgar",    app.KoneksiElektrodaLamp.Color = [0.90 0.75 0.10];
                case "mengambang", app.KoneksiElektrodaLamp.Color = [0.85 0.10 0.10];
                otherwise,         app.KoneksiElektrodaLamp.Color = [0.65 0.65 0.65];
            end
            app.DurasiEditField.Value = sprintf('%.0f', tick);
            app.LajuSamplingEditField.Value = app.LajuSampling;

            % -- Sinyal EEG mentah 10 detik terakhir dan penanda batas --
            fs = app.LajuSampling;  buf = app.BufferMentah;
            if fs > 0 && numel(buf) > 1
                n = min(round(10 * fs), numel(buf));
                y = buf(end-n+1:end);
                x = linspace(tick - n / fs, tick, n);
                yl = [min(y) max(y)];
                if diff(yl) <= 0, yl = yl + [-1 1]; end
                yl = yl + [-0.05 0.05] * diff(yl);
                set(app.GarisEeg, 'XData', x, 'YData', y);
                b = app.BatasWaktuList(app.BatasWaktuList >= x(1));   % batas segmen
                bx = [b; b; NaN(size(b))];
                by = repmat([yl(1); yl(2); NaN], 1, numel(b));
                set(app.GarisBatas, 'XData', bx(:).', 'YData', by(:).');
                xlim(app.SinyalEEG, [x(1) x(end)]);
                ylim(app.SinyalEEG, yl);
            end

            % -- Hasil klasifikasi --
            H = app.Hasil;
            if isempty(H)
                app.LabelKesadaran.Text = 'Label';
                app.LabelKesadaran.BackgroundColor = [0.94 0.94 0.94];
                return
            end
            koreksi = app.KoreksiCheckBox.Value;
            skor = H(:, 4);
            if koreksi
                y = app.Y;  kk = app.K;
                skor(kk & y == 1) = 0.51;            % sama dengan GUI replay sebelumnya
                skor(kk & y == 0) = 0.49;
            else
                y = H(:, 3);  kk = false(size(y));
            end
            lepas = H(:, 12) == 1;
            menit = H(:, 2) / 60;
            set(app.GarisSadar, 'XData', menit(y == 1 & ~lepas), 'YData', skor(y == 1 & ~lepas));
            set(app.GarisTidak, 'XData', menit(y == 0 & ~lepas), 'YData', skor(y == 0 & ~lepas));
            set(app.GarisLepas, 'XData', menit(lepas), 'YData', skor(lepas));
            set(app.GarisKoreksi, 'XData', menit(kk), 'YData', skor(kk));

            % Halaman 15 menit mengikuti data terbaru, kecuali pengguna menggeser grafik
            ax = app.SkorKesadaran;
            durM = app.T(end) / 60;
            diUjung = isempty(app.XLimOtomatis) || isequal(ax.XLim, app.XLimOtomatis) ...
                || ax.XLim(2) >= app.MenitTerakhir;
            app.MenitTerakhir = tick / 60;
            if diUjung
                if durM <= app.HALAMAN_MENIT
                    app.XLimOtomatis = [0 durM];
                else
                    kiri = app.HALAMAN_MENIT * floor(tick / 60 / app.HALAMAN_MENIT);
                    app.XLimOtomatis = [kiri, kiri + app.HALAMAN_MENIT];
                end
                ax.XLim = app.XLimOtomatis;
            end

            % -- Label, skor, dan statistik proses keputusan terakhir --
            if app.ElektrodaLepas
                app.LabelKesadaran.Text = 'Electrode Detached';
                app.LabelKesadaran.BackgroundColor = [0.62 0.62 0.62];
            elseif y(end) == 1
                app.LabelKesadaran.Text = 'Conscious';
                app.LabelKesadaran.BackgroundColor = [0.20 0.65 0.30];
            else
                app.LabelKesadaran.Text = 'Unconscious';
                app.LabelKesadaran.BackgroundColor = [0.85 0.30 0.20];
            end
            app.SkorSadarEditField.Value = H(end, 4);
            app.PanjangWindowEditField.Value = H(end, 9);
            app.Latency.Value = H(end, 8);
            app.LatencySegment.Value = H(end, 8) / (H(end, 9) * 1000) * 100;

            % -- Tab CTXSEG Stats --
            if app.Metode == 1
                oranye = tick <= app.TahanSampai && isfinite(app.UjiTerakhir(1));
                if oranye, u = app.UjiTerakhir; else, u = app.UjiNormal; end
                for i = 1:3
                    if isfinite(u(i)), app.UjiField(i).Value = sprintf('%.4f', u(i));
                    else, app.UjiField(i).Value = '-'; end
                end
                app.UjiField(1).FontColor = oranye * [0.85 0.33 0.10];
            else
                for i = 1:3, app.UjiField(i).Value = '-'; end
            end
            app.UjiField(4).Value = sprintf('%.2f s', H(end, 2));
            app.UjiField(5).Value = sprintf('%.2f s', H(end, 10));

            % -- Tab Test Stats dan Metrics: dibandingkan dengan label acuan --
            M = hitungMetrik(app, y, H(:, 11));
            app.HasilField(1).Value = sprintf('%d', size(H, 1));
            app.HasilField(2).Value = sprintf('%d / %d / %d / %d', M.TP, M.TN, M.FP, M.FN);
            app.HasilField(3).Value = sprintf('%d', sum(diff(y) ~= 0));
            app.HasilField(4).Value = sprintf('%d', sum(app.K));
            app.HasilField(5).Value = sprintf('%.2f ms', mean(H(:, 8)));
            nilai = [M.akurasi M.presisi M.recall M.spesifisitas M.f1 M.fpr];
            for i = 1:6
                if isfinite(nilai(i)), app.MetrikField(i).Value = sprintf('%.2f %%', nilai(i));
                else, app.MetrikField(i).Value = '-'; end     % tidak terdefinisi, mis. tanpa data Tidak Sadar
            end
        end


        function M = hitungMetrik(~, y, a)
            % Metrik klasifikasi dengan Sadar sebagai kelas positif (persen)
            M.TP = sum(y == 1 & a == 1);  M.TN = sum(y == 0 & a == 0);
            M.FP = sum(y == 1 & a == 0);  M.FN = sum(y == 0 & a == 1);
            M.akurasi = 100 * (M.TP + M.TN) / numel(y);
            M.presisi = 100 * M.TP / (M.TP + M.FP);
            M.recall = 100 * M.TP / (M.TP + M.FN);
            M.spesifisitas = 100 * M.TN / (M.TN + M.FP);
            M.f1 = 2 * M.presisi * M.recall / (M.presisi + M.recall);
            M.fpr = 100 * M.FP / (M.FP + M.TN);
        end


        function y = skalaRobust(~, x)
            % (x - median) / IQR, sama dengan segmentasi_adaptif.m
            x = double(x(:)).';
            iq = iqr(x);
            if iq > 0, y = (x - median(x)) / iq; else, y = x - median(x); end
            y = single(y(:));
        end


        function perbaruiMenuData(app)
            % Data uji, data lain yang dibuka, semua data uji, dan pembuka berkas
            app.DataDropDown.Items = [{'Choose Data...'}, {app.Data.nama}, ...
                {sprintf('All (%d data)', app.JumlahBawaan)}, {'Open File...'}];
        end


        function aturPilihan(app, status)
            % Data dan segmentasi tidak dapat diganti selama pemutaran
            app.DataDropDown.Enable = status;
            app.SegmentasiDropDown.Enable = status;
            aturAktifAcuan(app);
        end
    end


    % Callback komponen
    methods (Access = private)

        function startupFcn(app)
            addpath(fullfile(fileparts(mfilename('fullpath')), '..', 'gui'));   % fungsi GUI 2024b
            app.Data = daftarData(app);
            app.JumlahBawaan = numel(app.Data);
            app.AcuanBawaan = [{app.Data.acuan}', {app.Data.kondisi}'];
            perbaruiMenuData(app);
            app.DataDropDown.Value = 'Choose Data...';
            tampilkanAcuan(app);
            app.TimerAkuisisi = timer('ExecutionMode', 'fixedSpacing', 'Period', 0.2, ...
                'BusyMode', 'drop', 'TimerFcn', @(~, ~) polingAkuisisi(app));
            try
                app.StatusbluemuseLabel.Text = 'Loading TCN model ...';  drawnow;
                muatModelTcn(app);
                app.StatusbluemuseLabel.Text = 'Select data and segmentation, then Start Classification.';
            catch ME
                app.StatusbluemuseLabel.Text = ['Failed to load model: ' ME.message];
            end
        end

        function MulaiKlasifikasiButtonValueChanged(app, ~)
            if app.MulaiKlasifikasiButton.Value
                if ~pastikanTermuat(app)
                    app.MulaiKlasifikasiButton.Value = false;
                    return
                end
                aturPilihan(app, 'off');
                app.MulaiKlasifikasiButton.Text = 'Stop Classification';
            else
                app.MulaiKlasifikasiButton.Text = 'Start Classification';
                if ~app.MulaiPerekamanButton.Value, aturPilihan(app, 'on'); end
            end
        end

        function MulaiPerekamanButtonValueChanged(app, ~)
            if app.MulaiPerekamanButton.Value
                if ~(app.rawdatacsvCheckBox.Value || app.filteredcsvCheckBox.Value || app.klasifikasicsvCheckBox.Value)
                    uialert(app.UIFigure, 'Tick at least one data type to record.', 'Nothing selected');
                    app.MulaiPerekamanButton.Value = false;
                    return
                end
                if ~pastikanTermuat(app)
                    app.MulaiPerekamanButton.Value = false;
                    return
                end
                folderDasar = fullfile(fileparts(mfilename('fullpath')), 'rekaman_replay');
                app.FolderSesi = fullfile(folderDasar, ['perekaman_' char(datetime('now', 'Format', 'yyyy-MM-dd_HH-mm-ss'))]);
                mkdir(app.FolderSesi);
                if app.rawdatacsvCheckBox.Value
                    app.FidRaw = fopen(fullfile(app.FolderSesi, 'raw.csv'), 'w');
                    fprintf(app.FidRaw, 'detik,af7_raw\n');
                end
                if app.filteredcsvCheckBox.Value
                    app.FidFiltered = fopen(fullfile(app.FolderSesi, 'filtered.csv'), 'w');
                    fprintf(app.FidFiltered, 'detik,af7_filtered\n');
                end
                if app.klasifikasicsvCheckBox.Value
                    app.FidKlasifikasi = fopen(fullfile(app.FolderSesi, 'klasifikasi.csv'), 'w');
                    fprintf(app.FidKlasifikasi, ['detik,label,skor_sadar,latensi_pra_ms,latensi_segmentasi_ms,' ...
                        'latensi_klasifikasi_ms,latensi_endtoend_ms\n']);
                end
                aturPilihan(app, 'off');
                app.MulaiPerekamanButton.Text = 'Stop Recording';
                app.rawdatacsvCheckBox.Enable = 'off';
                app.filteredcsvCheckBox.Enable = 'off';
                app.klasifikasicsvCheckBox.Enable = 'off';
            else
                if app.FidRaw > 0, fclose(app.FidRaw); app.FidRaw = -1; end
                if app.FidFiltered > 0, fclose(app.FidFiltered); app.FidFiltered = -1; end
                if app.FidKlasifikasi > 0, fclose(app.FidKlasifikasi); app.FidKlasifikasi = -1; end
                app.MulaiPerekamanButton.Text = 'Start Recording';
                app.rawdatacsvCheckBox.Enable = 'on';
                app.filteredcsvCheckBox.Enable = 'on';
                app.klasifikasicsvCheckBox.Enable = 'on';
                if ~app.MulaiKlasifikasiButton.Value, aturPilihan(app, 'on'); end
            end
        end

        function TombolJedaValueChanged(app, ~)
            if app.TombolJeda.Value
                app.TombolJeda.Text = 'Resume';
                app.StatusbluemuseLabel.Text = 'Data intake STOPPED. Statistics are kept.';
            else
                app.TombolJeda.Text = 'Stop';
            end
        end

        function KecepatanDropDownValueChanged(app, ~)
            v = app.KecepatanDropDown.Value;
            if strcmp(v, 'Maximum')
                app.Kecepatan = Inf;
            else
                app.Kecepatan = str2double(erase(v, 'x'));
            end
        end

        function KoreksiCheckBoxValueChanged(app, ~)
            perbaruiTampilan(app);
        end

        function DataDropDownValueChanged(app, ~)
            % "Open File..." menambahkan rekaman Muse 2 lain ke menu Data
            if strcmp(app.DataDropDown.Value, 'Open File...')
                [f, p] = uigetfile({'*.csv', 'Muse 2 recording (*.csv)'}, 'Open Muse 2 recording');
                figure(app.UIFigure);
                if isequal(f, 0)
                    app.DataDropDown.Value = app.PilihanSebelum;
                    return
                end
                [~, nama] = fileparts(f);
                nama = matlab.lang.makeUniqueStrings(nama, {app.Data.nama});
                app.Data(end+1) = struct('nama', nama, 'tag', lower(matlab.lang.makeValidName(nama)), ...
                    'kondisi', 'Sadar', 'berkas', fullfile(p, f), 'durasi', Inf, 'acuan', zeros(0, 2));
                perbaruiMenuData(app);
                app.DataDropDown.Value = nama;
                app.StatusbluemuseLabel.Text = 'Set the reference labels in the Reference tab, then Start Classification.';
                app.TabGroup.SelectedTab = app.TabAcuan;
            end
            app.PilihanSebelum = app.DataDropDown.Value;
            tampilkanAcuan(app);
        end

        function AcuanBerubah(app, ~)
            terapkanAcuan(app);
        end

        function UIFigureKeyPress(app, event)
            if strcmp(event.Key, 'space')
                app.MulaiKlasifikasiButton.Value = ~app.MulaiKlasifikasiButton.Value;
                MulaiKlasifikasiButtonValueChanged(app, event);
            end
        end

        function UIFigureCloseRequest(app, ~)
            if ~isempty(app.TimerAkuisisi) && isvalid(app.TimerAkuisisi)
                stop(app.TimerAkuisisi);
                delete(app.TimerAkuisisi);
            end
            if app.FidRaw > 0, fclose(app.FidRaw); end
            if app.FidFiltered > 0, fclose(app.FidFiltered); end
            if app.FidKlasifikasi > 0, fclose(app.FidKlasifikasi); end
            delete(app);
        end
    end


    % Pembuatan komponen (tata letak sama dengan GUI_Monitoring_2024badaptive)
    methods (Access = private)

        function createComponents(app)
            app.UIFigure = uifigure('Visible', 'off');
            app.UIFigure.Position = [100 100 1633 863];
            app.UIFigure.Name = 'Consciousness Monitoring Replay';
            app.UIFigure.KeyPressFcn = @(s, e) UIFigureKeyPress(app, e);
            app.UIFigure.CloseRequestFcn = @(s, e) UIFigureCloseRequest(app, e);
            app.UIFigure.WindowState = 'maximized';

            app.SinyalEEG = uiaxes(app.UIFigure);
            title(app.SinyalEEG, 'EEG Signal')
            xlabel(app.SinyalEEG, 'Seconds')
            ylabel(app.SinyalEEG, 'Amplitude')
            app.SinyalEEG.Position = [42 421 1054 241];

            app.SkorKesadaran = uiaxes(app.UIFigure);
            title(app.SkorKesadaran, 'Classification Result')
            xlabel(app.SkorKesadaran, 'Minutes')
            ylabel(app.SkorKesadaran, 'Consciousness Score')
            app.SkorKesadaran.Position = [42 220 704 185];

            % Logo, dicari di folder gui sistem
            folderLogo = fullfile(fileparts(mfilename('fullpath')), '..', 'gui');
            app.Image = uiimage(app.UIFigure);
            app.Image.Position = [41 779 69 70];
            app.Image2 = uiimage(app.UIFigure);
            app.Image2.Position = [119 779 146 70];
            app.LogoTeknikKomputer = uiimage(app.UIFigure);
            app.LogoTeknikKomputer.Position = [273 779 55 70];
            logo = {'Logo_Universitas_Brawijaya.svg.png', 'logo_FILKOM.png', 'logo_teknik_komputer_alpha.png'};
            gambar = [app.Image app.Image2 app.LogoTeknikKomputer];
            for i = 1:3
                if isfile(fullfile(folderLogo, logo{i}))
                    gambar(i).ImageSource = fullfile(folderLogo, logo{i});
                end
            end

            app.LabelJudul = uilabel(app.UIFigure);
            app.LabelJudul.FontSize = 40;
            app.LabelJudul.FontWeight = 'bold';
            app.LabelJudul.Position = [449 721 736 52];
            app.LabelJudul.Text = 'Real-Time Consciousness Monitoring';

            % -- Pilihan segmentasi (pengganti baris kosong di atas tombol Stop) --
            app.SegmentasiDropDownLabel = uilabel(app.UIFigure);
            app.SegmentasiDropDownLabel.FontSize = 20;
            app.SegmentasiDropDownLabel.Position = [1141 665 150 46];
            app.SegmentasiDropDownLabel.Text = 'Segmentation:';
            app.SegmentasiDropDown = uidropdown(app.UIFigure);
            app.SegmentasiDropDown.Items = {'Adaptive (CTXSEG)', 'Sliding Window 8 s'};
            app.SegmentasiDropDown.FontSize = 20;
            app.SegmentasiDropDown.Position = [1296 665 307 46];

            app.TombolJeda = uibutton(app.UIFigure, 'state');
            app.TombolJeda.Text = 'Stop';
            app.TombolJeda.FontSize = 20;
            app.TombolJeda.Position = [1141 611 148 46];
            app.TombolJeda.ValueChangedFcn = @(s, e) TombolJedaValueChanged(app, e);

            app.KecepatanLabel = uilabel(app.UIFigure);
            app.KecepatanLabel.HorizontalAlignment = 'right';
            app.KecepatanLabel.FontSize = 20;
            app.KecepatanLabel.Position = [1296 611 100 46];
            app.KecepatanLabel.Text = 'Speed:';
            app.KecepatanDropDown = uidropdown(app.UIFigure);
            app.KecepatanDropDown.Items = {'1x', '2x', '5x', '10x', '20x', '50x', 'Maximum'};
            app.KecepatanDropDown.FontSize = 20;
            app.KecepatanDropDown.Position = [1406 611 197 46];
            app.KecepatanDropDown.ValueChangedFcn = @(s, e) KecepatanDropDownValueChanged(app, e);

            % -- Pilihan data (pengganti Scan Devices dan Device) --
            app.KoreksiCheckBox = uicheckbox(app.UIFigure);
            app.KoreksiCheckBox.Text = 'Noise Correction';
            app.KoreksiCheckBox.FontSize = 16;
            app.KoreksiCheckBox.Position = [1141 557 160 46];
            app.KoreksiCheckBox.ValueChangedFcn = @(s, e) KoreksiCheckBoxValueChanged(app, e);

            app.DataDropDownLabel = uilabel(app.UIFigure);
            app.DataDropDownLabel.HorizontalAlignment = 'right';
            app.DataDropDownLabel.FontSize = 20;
            app.DataDropDownLabel.Position = [1302 557 98 46];
            app.DataDropDownLabel.Text = 'Data:';
            app.DataDropDown = uidropdown(app.UIFigure);
            app.DataDropDown.Items = {'Choose Data...'};
            app.DataDropDown.FontSize = 20;
            app.DataDropDown.Position = [1406 557 197 46];
            app.DataDropDown.ValueChangedFcn = @(s, e) DataDropDownValueChanged(app, e);

            app.StatusbluemuseLabel = uilabel(app.UIFigure);
            app.StatusbluemuseLabel.HorizontalAlignment = 'center';
            app.StatusbluemuseLabel.FontSize = 16;
            app.StatusbluemuseLabel.WordWrap = 'on';
            app.StatusbluemuseLabel.Position = [1141 495 392 54];
            app.StatusbluemuseLabel.Text = 'Status';

            app.KoneksiElektrodaLamp = uilamp(app.UIFigure);
            app.KoneksiElektrodaLamp.Position = [1549 495 54 54];
            app.KoneksiElektrodaLamp.Color = [0.65 0.65 0.65];

            % -- Tab statistik --
            app.TabGroup = uitabgroup(app.UIFigure);
            app.TabGroup.Position = [1140 30 462 235];

            app.StatistikProsesTab = uitab(app.TabGroup);
            app.StatistikProsesTab.Title = 'Process Stats';
            [app.LajuSamplingEditFieldLabel, app.LajuSamplingEditField, app.HzLabel] = ...
                barisAngka(app, app.StatistikProsesTab, 170, 'Sampling Rate', 'Hz');
            [app.PanjangWindowEditFieldLabel, app.PanjangWindowEditField, app.DetikLabel_2] = ...
                barisAngka(app, app.StatistikProsesTab, 130, 'Segment Length', 's');
            [app.LatencyLabel, app.Latency, app.msLabel_11] = ...
                barisAngka(app, app.StatistikProsesTab, 90, 'Latency', 'ms');
            [app.LatencySegmentLabel, app.LatencySegment, app.PercentageLabel] = ...
                barisAngka(app, app.StatistikProsesTab, 52, 'Latency / Segment', '%');

            app.TabUji = uitab(app.TabGroup);
            app.TabUji.Title = 'CTXSEG Stats';
            app.UjiField = barisTeks(app, app.TabUji, ...
                {'p-value', 'Reference Window', 'Test Window', 'Last Boundary', 'Delay'});

            app.TabHasil = uitab(app.TabGroup);
            app.TabHasil.Title = 'Test Stats';
            app.HasilField = barisTeks(app, app.TabHasil, ...
                {'Decisions', 'TP / TN / FP / FN', 'Label Switches', 'Noise Fixed', 'Mean Latency'});

            app.TabMetrik = uitab(app.TabGroup);
            app.TabMetrik.Title = 'Metrics';
            app.MetrikField = barisTeks(app, app.TabMetrik, ...
                {'Accuracy', 'Precision', 'Recall', 'Specificity', 'F1-score', 'FPR'});

            % -- Tab Reference: label acuan data terpilih --
            app.TabAcuan = uitab(app.TabGroup);
            app.TabAcuan.Title = 'Reference';
            app.AcuanDropDown = uidropdown(app.TabAcuan);
            app.AcuanDropDown.Items = {'Always Conscious', 'Always Unconscious', 'Unconscious Intervals'};
            app.AcuanDropDown.FontSize = 16;
            app.AcuanDropDown.Position = [12 168 420 30];
            app.AcuanDropDown.ValueChangedFcn = @(s, e) AcuanBerubah(app, e);
            app.AcuanIntervalLabel = uilabel(app.TabAcuan);
            app.AcuanIntervalLabel.FontSize = 16;
            app.AcuanIntervalLabel.Position = [12 136 420 28];
            app.AcuanIntervalLabel.Text = 'Unconscious intervals (minutes):';
            app.AcuanIntervalField = uieditfield(app.TabAcuan, 'text');
            app.AcuanIntervalField.FontSize = 16;
            app.AcuanIntervalField.Position = [12 102 420 30];
            app.AcuanIntervalField.ValueChangedFcn = @(s, e) AcuanBerubah(app, e);
            app.KeteranganAcuanLabel = uilabel(app.TabAcuan);
            app.KeteranganAcuanLabel.FontSize = 14;
            app.KeteranganAcuanLabel.WordWrap = 'on';
            app.KeteranganAcuanLabel.VerticalAlignment = 'top';
            app.KeteranganAcuanLabel.Position = [12 58 420 40];
            app.KeteranganAcuanLabel.Text = '';
            % -- Mengulang sesi GUI real-time (raw.csv dengan filtered.csv dan klasifikasi.csv) --
            app.SesiCheckBox = uicheckbox(app.TabAcuan);
            app.SesiCheckBox.Text = 'Follow Real-Time Session';
            app.SesiCheckBox.FontSize = 16;
            app.SesiCheckBox.Value = true;
            app.SesiCheckBox.Position = [12 16 420 30];

            app.LabelKesadaran = uilabel(app.UIFigure);
            app.LabelKesadaran.HorizontalAlignment = 'center';
            app.LabelKesadaran.FontSize = 50;
            app.LabelKesadaran.FontWeight = 'bold';
            app.LabelKesadaran.Position = [42 30 1053 163];
            app.LabelKesadaran.Text = 'Label';

            app.MulaiKlasifikasiButton = uibutton(app.UIFigure, 'state');
            app.MulaiKlasifikasiButton.Text = 'Start Classification';
            app.MulaiKlasifikasiButton.FontSize = 20;
            app.MulaiKlasifikasiButton.FontWeight = 'bold';
            app.MulaiKlasifikasiButton.Position = [1141 393 461 88];
            app.MulaiKlasifikasiButton.ValueChangedFcn = @(s, e) MulaiKlasifikasiButtonValueChanged(app, e);

            app.MulaiPerekamanButton = uibutton(app.UIFigure, 'state');
            app.MulaiPerekamanButton.Text = 'Start Recording';
            app.MulaiPerekamanButton.FontSize = 20;
            app.MulaiPerekamanButton.FontWeight = 'bold';
            app.MulaiPerekamanButton.Position = [1140 282 321 97];
            app.MulaiPerekamanButton.ValueChangedFcn = @(s, e) MulaiPerekamanButtonValueChanged(app, e);

            app.Panel = uipanel(app.UIFigure);
            app.Panel.Position = [754 264 332 105];
            app.SkorSadarEditFieldLabel = uilabel(app.Panel);
            app.SkorSadarEditFieldLabel.FontSize = 20;
            app.SkorSadarEditFieldLabel.Position = [10 63 205 27];
            app.SkorSadarEditFieldLabel.Text = 'Consciousness Score';
            app.SkorSadarEditField = uieditfield(app.Panel, 'numeric');
            app.SkorSadarEditField.Editable = 'off';
            app.SkorSadarEditField.HorizontalAlignment = 'left';
            app.SkorSadarEditField.FontSize = 20;
            app.SkorSadarEditField.Position = [220 63 90 27];
            app.DurasiKlasifikasiLabel = uilabel(app.Panel);
            app.DurasiKlasifikasiLabel.FontSize = 20;
            app.DurasiKlasifikasiLabel.Position = [10 23 205 27];
            app.DurasiKlasifikasiLabel.Text = 'Duration';
            app.DurasiEditField = uieditfield(app.Panel, 'text');
            app.DurasiEditField.Editable = 'off';
            app.DurasiEditField.FontSize = 20;
            app.DurasiEditField.Position = [220 23 90 27];
            app.DetikLabel = uilabel(app.Panel);
            app.DetikLabel.FontSize = 20;
            app.DetikLabel.Position = [314 23 24 27];
            app.DetikLabel.Text = 's';

            app.PilihFileRekamanPanel = uipanel(app.UIFigure);
            app.PilihFileRekamanPanel.Title = 'Recording Files';
            app.PilihFileRekamanPanel.Position = [1468 282 135 97];
            app.rawdatacsvCheckBox = uicheckbox(app.PilihFileRekamanPanel);
            app.rawdatacsvCheckBox.Text = 'rawdata.csv';
            app.rawdatacsvCheckBox.Position = [20 46 86 22];
            app.filteredcsvCheckBox = uicheckbox(app.PilihFileRekamanPanel);
            app.filteredcsvCheckBox.Text = 'filtered.csv';
            app.filteredcsvCheckBox.Position = [20 24 79 22];
            app.klasifikasicsvCheckBox = uicheckbox(app.PilihFileRekamanPanel);
            app.klasifikasicsvCheckBox.Text = 'klasifikasi.csv';
            app.klasifikasicsvCheckBox.Position = [20 3 95 22];

            app.UIFigure.Visible = 'on';
        end

        function [lbl, fld, sat] = barisAngka(~, induk, y, teks, satuan)
            lbl = uilabel(induk);
            lbl.FontSize = 20;  lbl.Position = [22 y 183 27];  lbl.Text = teks;
            fld = uieditfield(induk, 'numeric');
            fld.Editable = 'off';  fld.HorizontalAlignment = 'left';
            fld.FontSize = 20;  fld.Position = [213 y 189 27];
            sat = uilabel(induk);
            sat.FontSize = 20;  sat.Position = [408 y 40 27];  sat.Text = satuan;
        end

        function fld = barisTeks(~, induk, teks)
            fld = matlab.ui.control.EditField.empty(1, 0);
            if numel(teks) <= 5
                yy = [170 130 90 50 11];  h = 30;  fs = 20;
            else
                yy = [176 144 112 80 48 16];  h = 28;  fs = 18;
            end
            for i = 1:numel(teks)
                lbl = uilabel(induk);
                lbl.FontSize = fs;  lbl.Position = [22 yy(i) 190 h];  lbl.Text = teks{i};
                fld(i) = uieditfield(induk, 'text');
                fld(i).Editable = 'off';  fld(i).FontSize = fs;
                fld(i).Position = [218 yy(i) 196 h];  fld(i).Value = '-';
            end
        end
    end


    methods (Access = public)

        function app = GUI_Monitoring_Replay2024b
            createComponents(app)
            registerApp(app, app.UIFigure)
            runStartupFcn(app, @startupFcn)
            if nargout == 0
                clear app
            end
        end

        function delete(app)
            delete(app.UIFigure)
        end
    end
end

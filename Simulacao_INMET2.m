% =========================================================================
% SIMULACAO INMET - MULTI-ESTADO x MULTI-ANO
% Metodo geometrico: Duffie & Beckman
% Versao v2: centro do intervalo INMET e Kt horario por H0
% LCOE mensal equivalente: energia do mes e 1/12 dos custos alocados ao mes
%
% Estacoes: Sao Paulo (A771) e Guanambi-BA (A426)
% Meses: Marco e Junho | Sistemas: Fixo, HSAT e HSAT hibrido
%
% CONVENCAO DE AZIMUTE DE DUFFIE & BECKMAN:
%   gamma = 0 graus   -> Sul
%   gamma < 0 graus   -> Leste do sul
%   gamma > 0 graus   -> Oeste do sul
%   gamma = +/-180    -> Norte
%
% Assim, no hemisferio sul, um painel fixo voltado ao norte usa:
%   g.azimuth_fixo = 180;
%
% Rastreador: eixo horizontal Norte-Sul (HSAT), girando Leste-Oeste.
% O angulo de rotacao e limitado mecanicamente a +/-60 graus.
%
% Observacao de unidades:
%   A radiacao global horaria do INMET, quando em kJ/m2, e dividida por 3.6.
%   O resultado numerico passa a representar a irradiancia media do intervalo
%   em W/m2. Como o intervalo e de 1 hora, os somatorios representam
%   energia especifica em kWh/kWp.
% =========================================================================
clear; clc; close all;

%% CONFIGURACAO
estados = struct( ...
    'nome', {'SAO PAULO', 'GUANAMBI-BA'}, ...
    'tag',  {'A771',      'A426'}, ...
    'lat',  {-23.72,      -14.21}, ...
    'lon',  {-46.67,      -42.75}, ... % longitude positiva a leste
    'incl_referencia', {23.5,  14.0}, ...
    'incl_comparacao', {[10.0 23.5 34.0], [0.0 14.0 24.0]} );

anos = [2023 2025];
meses_analisados = [3 6];

g.albedo = 0.20;
g.azimuth_fixo = 180;        % D&B: +/-180 graus = Norte
g.tracker_limit = 60;        % limite mecanico do HSAT, em graus
g.kt_threshold = 0.40;       % abaixo disso, hibrido fica horizontal
g.elevacoes_min_transicao = [0 10]; % analise de sensibilidade ao horizonte
g.coef_temp = -0.004;        % -0.40 %%/grauC
g.temp_ref = 25;             % grauC
g.NOCT = 45;                 % grauC
g.fator_perdas = 0.95;       % perdas agregadas: inversor/cabos/sujeira
g.meridiano_padrao = -45;    % UTC-3, longitude positiva a leste
g.potencia_modulo_wp = 175.1;
g.estilo_linha = '--';        % todas as curvas dos graficos ficam tracejadas
g.intervalo_h = 1.0;          % duracao de cada leitura de radiacao (h)
g.defasagem_centro_h = 0.85;   % radiacao INMET = hora anterior ao registro

% Parametros economicos
g.capex_fixo = 3.80;         % R$/Wp
g.capex_tracker = 4.30;      % R$/Wp
g.opex_fixo_perc = 0.010;    % fracao do CAPEX ao ano
g.opex_tracker_perc = 0.016; % fracao do CAPEX ao ano
g.vida_util = 25;            % anos
g.taxa_desconto = 0.08;      % 8 %% a.a.
g.degradacao_anual = 0.005;  % 0.5 %% a.a.

% Procura arquivos CSV na pasta atual.
arqs_csv = [dir(fullfile(pwd, '*.CSV')); dir(fullfile(pwd, '*.csv'))];
nomes_csv = unique({arqs_csv.name}, 'stable');

% Chave: ESTADO|ANO|MES
R = containers.Map('KeyType', 'char', 'ValueType', 'any');

%% LEITURA E SIMULACAO
for e = 1:numel(estados)
    est = estados(e);

    for ano = anos
        arq = localizar_csv(nomes_csv, est.tag, ano);

        if isempty(arq)
            fprintf('\n[%s %d] CSV nao encontrado. Pulei.\n', est.nome, ano);
            continue;
        end

        fprintf('\n############ %s | %d | %s ############\n', est.nome, ano, arq);
        [GHI, Tmp, doy, hlocal, mes, dia, anoCSV] = ler_inmet(arq, g);

        anos_presentes = unique(anoCSV(~isnan(anoCSV)));
        if ~ismember(ano, anos_presentes)
            fprintf('  [AVISO] Ano %d nao encontrado nos dados (achei %s). Pulei.\n', ...
                ano, mat2str(anos_presentes'));
            continue;
        end

        for m = meses_analisados
            res = tabela_faixas(GHI, Tmp, doy, hlocal, mes, dia, anoCSV, ...
                                ano, m, est, g);
            if ~isempty(res)
                R(chave_resultado(est.nome, ano, m)) = res;
            end
        end
    end
end

%% TABELA COMPARATIVA 2023 x 2025
fprintf('\n\n==================== COMPARATIVO 2023 x 2025 ====================\n');
fprintf('%-14s %-6s %-18s %12s %12s %12s %12s\n', ...
        'Estado', 'Mes', 'Metrica', 'Fixo23', 'Fixo25', 'Track23', 'Track25');

for e = 1:numel(estados)
    est = estados(e);

    for m = meses_analisados
        k23 = chave_resultado(est.nome, 2023, m);
        k25 = chave_resultado(est.nome, 2025, m);

        if isKey(R, k23) && isKey(R, k25)
            a = R(k23);
            b = R(k25);

            fprintf('%-14s %-6s %-18s %12.2f %12.2f %12.2f %12.2f\n', ...
                est.nome, nome_mes_curto(m), 'Energia (kWh/kWp)', ...
                a.tot_fixo, b.tot_fixo, a.tot_track, b.tot_track);
            fprintf('%-14s %-6s %-18s %11.1f%% %11.1f%%   (dif %.1f pts)\n', ...
                '', '', 'Tracker/Fixo', a.ganho_tracker_vs_fixo, b.ganho_tracker_vs_fixo, ...
                abs(a.ganho_tracker_vs_fixo - b.ganho_tracker_vs_fixo));
            fprintf('%-14s %-6s %-18s %11.1f%% %11.1f%%   (dif %.1f pts)\n', ...
                '', '', 'Hibrido/Tracker', a.ganho_hibrido_vs_tracker, b.ganho_hibrido_vs_tracker, ...
                abs(a.ganho_hibrido_vs_tracker - b.ganho_hibrido_vs_tracker));
            fprintf('%-14s %-6s %-18s %11.1f%% %11.1f%%   (dif %.1f pts)\n', ...
                '', '', 'Hibrido/Fixo', a.ganho_hibrido_vs_fixo, b.ganho_hibrido_vs_fixo, ...
                abs(a.ganho_hibrido_vs_fixo - b.ganho_hibrido_vs_fixo));
            fprintf('%-14s %-6s %-18s %12.1f %12.1f %12.1f %12.1f\n', ...
                '', '', 'LCOE est. (R$/MWh)', ...
                a.lcoe_f, b.lcoe_f, a.lcoe_t, b.lcoe_t);
        end
    end
end

fprintf(['\nO LCOE mensal equivalente utiliza somente a energia do mes e ' ...
         'aloca 1/12 do CAPEX e do OPEX ao periodo analisado.\n']);

%% TABELA RESUMO DE GANHOS ENERGETICOS TOTAIS
fprintf('\n\n==================== GANHOS ENERGETICOS TOTAIS ====================\n');
fprintf('%-14s %-6s %-5s %12s %12s %12s %10s %10s %10s\n', ...
        'Estado', 'Mes', 'Ano', 'Fixo', 'Tracker', 'Hibrido', ...
        'Trk/Fix', 'Hib/Trk', 'Hib/Fix');

for e = 1:numel(estados)
    est = estados(e);

    for m = meses_analisados
        for ano = anos
            k = chave_resultado(est.nome, ano, m);

            if isKey(R, k)
                r = R(k);
                fprintf('%-14s %-6s %-5d %12.2f %12.2f %12.2f %+.2f%% %+.2f%% %+.2f%%\n', ...
                    est.nome, nome_mes_curto(m), ano, ...
                    r.tot_fixo, r.tot_track, r.tot_hib, ...
                    r.ganho_tracker_vs_fixo, ...
                    r.ganho_hibrido_vs_tracker, ...
                    r.ganho_hibrido_vs_fixo);
            end
        end
    end
end

fprintf(['\nInterpretacao: valor positivo indica que o primeiro sistema da comparacao ' ...
         'gerou mais energia; valor negativo indica que gerou menos.\n']);

%% TABELA RESUMO DE VARIACAO DO LCOE POR CENARIO MENSAL
fprintf('\n\n============= VARIACAO DO LCOE POR CENARIO MENSAL =============\n');
fprintf('%-14s %-6s %-5s %11s %11s %11s %11s %11s %11s\n', ...
        'Estado', 'Mes', 'Ano', 'LCOE Fixo', 'LCOE Trk', 'LCOE Hib', ...
        'Trk/Fix', 'Hib/Trk', 'Hib/Fix');

for e = 1:numel(estados)
    est = estados(e);

    for m = meses_analisados
        for ano = anos
            k = chave_resultado(est.nome, ano, m);

            if isKey(R, k)
                r = R(k);
                fprintf('%-14s %-6s %-5d %11.1f %11.1f %11.1f %10.2f%% %10.2f%% %10.2f%%\n', ...
                    est.nome, nome_mes_curto(m), ano, ...
                    r.lcoe_f, r.lcoe_t, r.lcoe_h, ...
                    r.var_lcoe_tracker_vs_fixo, ...
                    r.var_lcoe_hibrido_vs_tracker, ...
                    r.var_lcoe_hibrido_vs_fixo);
            end
        end
    end
end

fprintf(['\nInterpretacao do custo: percentual negativo indica reducao do LCOE ' ...
         '(barateamento); percentual positivo indica aumento do LCOE (encarecimento).\n']);

%% TABELA RESUMO DE TRANSICOES
for idx_elev = 1:numel(g.elevacoes_min_transicao)
    elev_min = g.elevacoes_min_transicao(idx_elev);
    fprintf(['\n============ GANHO NAS HORAS DE TRANSICAO ' ...
             '(Kt cruza %.1f; elevacao >= %.0f deg) ============\n'], ...
            g.kt_threshold, elev_min);
    fprintf('%-14s %-6s %-5s %6s %12s %12s %12s %9s %9s %9s\n', ...
            'Estado', 'Mes', 'Ano', 'Horas', 'Fixo', 'Track', 'Hibrido', ...
            'Trk/Fix', 'Hib/Trk', 'Hib/Fix');

    for e = 1:numel(estados)
        est = estados(e);

        for m = meses_analisados
            for ano = anos
                k = chave_resultado(est.nome, ano, m);

                if isKey(R, k)
                    r = R(k);
                    gtf = ganho_percentual(r.tr_track(idx_elev), r.tr_fixo(idx_elev));
                    ght = ganho_percentual(r.tr_hib(idx_elev), r.tr_track(idx_elev));
                    ghf = ganho_percentual(r.tr_hib(idx_elev), r.tr_fixo(idx_elev));

                    fprintf('%-14s %-6s %-5d %6d %12.2f %12.2f %12.2f %8.1f%% %8.1f%% %8.1f%%\n', ...
                        est.nome, nome_mes_curto(m), ano, r.tr_n(idx_elev), ...
                        r.tr_fixo(idx_elev), r.tr_track(idx_elev), ...
                        r.tr_hib(idx_elev), gtf, ght, ghf);
                end
            end
        end
    end

    fprintf(['\nA tabela considera transicoes de Kt com ambas as amostras ' ...
             'acima de %.0f graus de elevacao solar.\n'], elev_min);
end

%% GRAFICOS COMPARATIVOS
%fprintf('\nGerando graficos comparativos...\n');
%gerar_graficos_comparativos(R, estados, anos, meses_analisados);

% ============================== FUNCOES =================================

function arq = localizar_csv(nomes_csv, tag, ano)
    arq = '';
    for k = 1:numel(nomes_csv)
        nome = upper(nomes_csv{k});
        if contains(nome, upper(tag)) && contains(nome, num2str(ano))
            arq = nomes_csv{k};
            return;
        end
    end
end

function chave = chave_resultado(nome_estado, ano, mes)
    chave = sprintf('%s|%d|%d', nome_estado, ano, mes);
end

function nome = nome_mes(m)
    switch m
        case 3
            nome = 'MARCO';
        case 6
            nome = 'JUNHO';
        otherwise
            nome = sprintf('MES %d', m);
    end
end

function nome = nome_mes_curto(m)
    switch m
        case 3
            nome = 'Mar';
        case 6
            nome = 'Jun';
        otherwise
            nome = sprintf('%02d', m);
    end
end

function ganho = ganho_percentual(valor_novo, valor_referencia)
    % Retorna a variacao percentual do primeiro valor em relacao ao segundo.
    % Exemplo: ganho_percentual(120, 100) retorna 20.
    if ~isfinite(valor_novo) || ~isfinite(valor_referencia) || valor_referencia <= 0
        ganho = NaN;
        return;
    end

    ganho = (valor_novo / valor_referencia - 1) * 100;
end

function descricao = descricao_variacao_custo(variacao)
    if ~isfinite(variacao)
        descricao = 'indefinido';
    elseif abs(variacao) < 0.005
        descricao = 'sem alteracao';
    elseif variacao < 0
        descricao = 'barateia';
    else
        descricao = 'encarece';
    end
end

function [GHI, Tmp, doy, hlocal, mes, dia, anov] = ler_inmet(arq, g)
    fid = fopen(arq, 'r', 'n', 'latin1');
    if fid < 0
        error('Nao foi possivel abrir o arquivo: %s', arq);
    end

    L = textscan(fid, '%s', 'Delimiter', '\n', 'Whitespace', '');
    fclose(fid);
    L = L{1};

    hdr = 0;
    for i = 1:min(20, numel(L))
        linha = upper(L{i});
        if contains(linha, 'DATA') && contains(linha, 'HORA')
            hdr = i;
            break;
        end
    end

    if hdr == 0
        error('Cabecalho com DATA e HORA nao encontrado em %s.', arq);
    end

    cols = strsplit(L{hdr}, ';');
    cols_up = upper(cols);

    ic_d = find(contains(cols_up, 'DATA'), 1);
    ic_h = find(contains(cols_up, 'HORA'), 1);
    ic_r = find(contains(cols_up, 'RADIACAO GLOBAL'), 1);
    if isempty(ic_r)
        ic_r = find(contains(cols_up, 'RADIACAO'), 1);
    end
    ic_t = find(contains(cols_up, 'TEMPERATURA DO AR'), 1);

    if isempty(ic_d) || isempty(ic_h) || isempty(ic_r)
        error('Colunas DATA, HORA ou RADIACAO nao encontradas em %s.', arq);
    end

    % Detecta unidade da coluna de radiacao.
    cabecalho_radiacao = cols_up{ic_r};
    if contains(cabecalho_radiacao, 'KJ')
        fator_radiacao = 1 / 3.6;  % kJ/m2 por hora -> W/m2 medio horario
    elseif contains(cabecalho_radiacao, 'W/M')
        fator_radiacao = 1;
    else
        warning(['Unidade de radiacao nao identificada em "%s". ' ...
                 'Assumido kJ/m2 por hora; aplicada divisao por 3.6.'], cols{ic_r});
        fator_radiacao = 1 / 3.6;
    end

    hora_em_utc = contains(cols_up{ic_h}, 'UTC');

    nmax = numel(L) - hdr;
    GHI = nan(nmax, 1);
    Tmp = nan(nmax, 1);
    doy = nan(nmax, 1);
    hlocal = nan(nmax, 1);
    mes = nan(nmax, 1);
    dia = nan(nmax, 1);
    anov = nan(nmax, 1);

    c = 0;
    for i = hdr + 1:numel(L)
        p = strsplit(L{i}, ';');

        if numel(p) < max([ic_d, ic_h, ic_r])
            continue;
        end

        ds = regexprep(p{ic_d}, '[^0-9]', '');
        hs = regexprep(p{ic_h}, '[^0-9]', '');

        if numel(ds) ~= 8 || numel(hs) < 2
            continue;
        end

        % Aceita DD/MM/AAAA e AAAA-MM-DD.
        if str2double(ds(1:4)) > 1900
            yy = str2double(ds(1:4));
            mm = str2double(ds(5:6));
            dd = str2double(ds(7:8));
        else
            dd = str2double(ds(1:2));
            mm = str2double(ds(3:4));
            yy = str2double(ds(5:8));
        end

        hu = str2double(hs(1:2));
        if any(isnan([yy, mm, dd, hu])) || hu < 0 || hu > 23
            continue;
        end

        try
            dt = datetime(yy, mm, dd, hu, 0, 0);
        catch
            continue;
        end

        % O INMET normalmente fornece HORA (UTC). Converte para UTC-3.
        if hora_em_utc
            dt_local = dt - hours(3);
        else
            dt_local = dt;
        end

        % A radiacao global do INMET e o acumulado da hora ANTERIOR a
        % mensagem. Para a geometria solar, usa-se o centro do intervalo.
        % Ex.: registro 12:00 local representa aproximadamente 11:00-12:00;
        % a posicao solar e avaliada em 11:30.
        dt_centro = dt_local - hours(g.defasagem_centro_h);

        c = c + 1;

        r = str2double(strrep(strtrim(p{ic_r}), ',', '.'));
        if isnan(r) || r <= -9999
            GHI(c) = NaN;
        else
            GHI(c) = max(r * fator_radiacao, 0);
        end

        if ~isempty(ic_t) && numel(p) >= ic_t
            tt = str2double(strrep(strtrim(p{ic_t}), ',', '.'));
            if isnan(tt) || tt <= -9999
                Tmp(c) = NaN;
            else
                Tmp(c) = tt;
            end
        end

        doy(c) = day(dt_centro, 'dayofyear');
        hlocal(c) = hour(dt_centro) + minute(dt_centro) / 60;
        mes(c) = month(dt_centro);
        dia(c) = day(dt_centro);
        anov(c) = year(dt_centro);
    end

    GHI = GHI(1:c);
    Tmp = Tmp(1:c);
    doy = doy(1:c);
    hlocal = hlocal(1:c);
    mes = mes(1:c);
    dia = dia(1:c);
    anov = anov(1:c);

    % Temperatura ausente: usa 20 grauC apenas para nao descartar a amostra
    % de irradiacao valida. Radiacao ausente continua NaN e e ignorada.
    Tmp(isnan(Tmp)) = 20;
end

function res = tabela_faixas(GHI_h, Tmp_h, doy_h, hlocal_h, mes_h, dia_h, ano_h, ano, m, est, g)
    sel = find(mes_h == m & ano_h == ano);
    n = numel(sel);

    if n == 0
        fprintf('[%s | %s %d] Sem dados. Pulei.\n', est.nome, nome_mes(m), ano);
        res = [];
        return;
    end

    Ef = zeros(n, 1);
    Et = zeros(n, 1);
    Eh = zeros(n, 1);
    Kt = zeros(n, 1);
    Elev = nan(n, 1);

    n_rad_ausente = nnz(~isfinite(GHI_h(sel)));
    if n_rad_ausente > 0
        fprintf(['[AVISO] %s | %s %d: %d de %d leituras sem radiacao valida (%.1f%%). ' ...
                 'Essas leituras nao entram na energia calculada.\n'], ...
                est.nome, nome_mes(m), ano, n_rad_ausente, n, 100 * n_rad_ausente / n);
    end

    angulos_fixos = est.incl_comparacao;
    Ef_angulos = zeros(n, numel(angulos_fixos));
    diaS = dia_h(sel);
    horaS = hlocal_h(sel);

    for ii = 1:n
        i = sel(ii);

        [ef, et, eh, kt, elev] = hora(GHI_h(i), Tmp_h(i), doy_h(i), hlocal_h(i), est, g, ...
                                     est.incl_referencia, g.kt_threshold);
        Ef(ii) = ef;
        Et(ii) = et;
        Eh(ii) = eh;
        Kt(ii) = kt;
        Elev(ii) = elev;

        for idx_angulo = 1:numel(angulos_fixos)
            [ef_angulo, ~, ~, ~] = hora(GHI_h(i), Tmp_h(i), doy_h(i), hlocal_h(i), ...
                                         est, g, angulos_fixos(idx_angulo), g.kt_threshold);
            Ef_angulos(ii, idx_angulo) = ef_angulo;
        end
    end

    sol = Kt > 0;
    fl = sol & Kt >= 0.65;
    fp = sol & Kt >= 0.35 & Kt < 0.65;
    fe = sol & Kt < 0.35;

    lin = @(idx) [nnz(idx), sum(Ef(idx)), sum(Et(idx)), ...
                  (sum(Et(idx)) / max(sum(Ef(idx)), eps) - 1) * 100];

    fprintf('\n=== %s | %s %d (incl %.1fº) | %d h, %d com sol ===\n', ...
        est.nome, nome_mes(m), ano, est.incl_referencia, g.azimuth_fixo, n, nnz(sol));
    fprintf('%-22s %7s %14s %14s %8s\n', ...
        'Condicao', 'Horas', 'Fixo', 'Track', 'Ganho%');

    L = lin(fl);
    fprintf('%-22s %7d %14.2f %14.2f %8.1f\n', 'CLARO (>=0.65)', L(1), L(2), L(3), L(4));
    L = lin(fp);
    fprintf('%-22s %7d %14.2f %14.2f %8.1f\n', 'Parcial', L(1), L(2), L(3), L(4));
    L = lin(fe);
    fprintf('%-22s %7d %14.2f %14.2f %8.1f\n', 'NUBLADO (<0.35)', L(1), L(2), L(3), L(4));

    Ef_t = sum(Ef);
    Et_t = sum(Et);
    Eh_t = sum(Eh);
    energia_angulos = sum(Ef_angulos, 1);

    % Ganhos energeticos: o primeiro sistema e sempre comparado com o segundo.
    ganho_tracker_vs_fixo = ganho_percentual(Et_t, Ef_t);
    ganho_hibrido_vs_tracker = ganho_percentual(Eh_t, Et_t);
    ganho_hibrido_vs_fixo = ganho_percentual(Eh_t, Ef_t);

    fprintf('--- Comparacao de inclinacoes fixas (kWh/kWp) ---\n');
    for a = 1:numel(angulos_fixos)
        fprintf('    beta = %5.1f deg: %8.3f\n', angulos_fixos(a), energia_angulos(a));
    end

    fprintf('TOTAL (kWh/kWp): Fixo %.2f | Tracker %.2f | Hibrido %.2f\n', ...
        Ef_t, Et_t, Eh_t);
    fprintf('--- GANHOS ENERGETICOS TOTAIS ---\n');
    fprintf('    Tracker vs Fixo:    %+.2f%%\n', ganho_tracker_vs_fixo);
    fprintf('    Hibrido vs Tracker: %+.2f%%\n', ganho_hibrido_vs_tracker);
    fprintf('    Hibrido vs Fixo:    %+.2f%%\n', ganho_hibrido_vs_fixo);

    % LCOE mensal equivalente: usa a energia do mes e aloca 1/12 dos custos.
    lcoe_f = calcular_lcoe_mensal(Ef_t, g.capex_fixo, g.opex_fixo_perc, ...
                                  g.vida_util, g.taxa_desconto, g.degradacao_anual);
    lcoe_t = calcular_lcoe_mensal(Et_t, g.capex_tracker, g.opex_tracker_perc, ...
                                  g.vida_util, g.taxa_desconto, g.degradacao_anual);
    lcoe_h = calcular_lcoe_mensal(Eh_t, g.capex_tracker, g.opex_tracker_perc, ...
                                  g.vida_util, g.taxa_desconto, g.degradacao_anual);

    var_lcoe_tracker_vs_fixo = ganho_percentual(lcoe_t, lcoe_f);
    var_lcoe_hibrido_vs_tracker = ganho_percentual(lcoe_h, lcoe_t);
    var_lcoe_hibrido_vs_fixo = ganho_percentual(lcoe_h, lcoe_f);

    fprintf(['LCOE mensal equivalente ' ...
             '(custos alocados em 1/12, R$/MWh): ' ...
             'Fixo %.1f | 1 eixo %.1f | Hibrido %.1f\n'], ...
        lcoe_f, lcoe_t, lcoe_h);
    fprintf('--- VARIACAO PERCENTUAL DO LCOE ---\n');
    fprintf('    Tracker vs Fixo:    %+.2f%% (%s)\n', ...
        var_lcoe_tracker_vs_fixo, descricao_variacao_custo(var_lcoe_tracker_vs_fixo));
    fprintf('    Hibrido vs Tracker: %+.2f%% (%s)\n', ...
        var_lcoe_hibrido_vs_tracker, descricao_variacao_custo(var_lcoe_hibrido_vs_tracker));
    fprintf('    Hibrido vs Fixo:    %+.2f%% (%s)\n', ...
        var_lcoe_hibrido_vs_fixo, descricao_variacao_custo(var_lcoe_hibrido_vs_fixo));

    % HORAS DE TRANSICAO: Kt cruza o limiar entre horas consecutivas.
    ktthr = g.kt_threshold;
    n_elevacoes = numel(g.elevacoes_min_transicao);
    trF = zeros(1, n_elevacoes);
    trT = zeros(1, n_elevacoes);
    trH = zeros(1, n_elevacoes);
    trN = zeros(1, n_elevacoes);
    nuvLimpo = zeros(1, n_elevacoes);
    limpoNuv = zeros(1, n_elevacoes);

    for idx_elev = 1:n_elevacoes
        elev_min = g.elevacoes_min_transicao(idx_elev);

        for ii = 2:n
            if Kt(ii) <= 0 || Kt(ii - 1) <= 0
                continue;
            end
            if ~isfinite(Elev(ii)) || ~isfinite(Elev(ii - 1)) || ...
                    Elev(ii) < elev_min || Elev(ii - 1) < elev_min
                continue;
            end
            if diaS(ii) ~= diaS(ii - 1)
                continue;
            end
            if horaS(ii) ~= horaS(ii - 1) + 1
                continue;
            end

            ladoAnt = Kt(ii - 1) < ktthr;
            ladoAtu = Kt(ii) < ktthr;

            if ladoAnt ~= ladoAtu
                trF(idx_elev) = trF(idx_elev) + Ef(ii);
                trT(idx_elev) = trT(idx_elev) + Et(ii);
                trH(idx_elev) = trH(idx_elev) + Eh(ii);
                trN(idx_elev) = trN(idx_elev) + 1;

                if ladoAnt && ~ladoAtu
                    nuvLimpo(idx_elev) = nuvLimpo(idx_elev) + 1;
                elseif ~ladoAnt && ladoAtu
                    limpoNuv(idx_elev) = limpoNuv(idx_elev) + 1;
                end
            end
        end

        gtf = ganho_percentual(trT(idx_elev), trF(idx_elev));
        ghf = ganho_percentual(trH(idx_elev), trF(idx_elev));
        ght = ganho_percentual(trH(idx_elev), trT(idx_elev));

        fprintf(['--- TRANSICAO (Kt cruza %.1f; elevacao >= %.0f deg): ' ...
                 '%d h (%d nub->limpo, %d limpo->nub) ---\n'], ...
            ktthr, elev_min, trN(idx_elev), nuvLimpo(idx_elev), ...
            limpoNuv(idx_elev));
        fprintf('    Fixo %.2f | Track %.2f (%+.1f%% vs fixo) | Hibrido %.2f (%+.1f%% vs fixo, %+.2f%% vs track)\n', ...
            trF(idx_elev), trT(idx_elev), gtf, ...
            trH(idx_elev), ghf, ght);
    end

    res.tot_fixo = Ef_t;
    res.tot_track = Et_t;
    res.tot_hib = Eh_t;
    res.ganho_tracker_vs_fixo = ganho_tracker_vs_fixo;
    res.ganho_hibrido_vs_tracker = ganho_hibrido_vs_tracker;
    res.ganho_hibrido_vs_fixo = ganho_hibrido_vs_fixo;
    res.ganho = ganho_tracker_vs_fixo; % compatibilidade com a tabela 2023 x 2025
    res.tr_n = trN;
    res.tr_fixo = trF;
    res.tr_track = trT;
    res.tr_hib = trH;
    res.tr_nub2limpo = nuvLimpo;
    res.tr_limpo2nub = limpoNuv;
    res.elevacoes_min_transicao = g.elevacoes_min_transicao;
    res.lcoe_f = lcoe_f;
    res.lcoe_t = lcoe_t;
    res.lcoe_h = lcoe_h;
    res.var_lcoe_tracker_vs_fixo = var_lcoe_tracker_vs_fixo;
    res.var_lcoe_hibrido_vs_tracker = var_lcoe_hibrido_vs_tracker;
    res.var_lcoe_hibrido_vs_fixo = var_lcoe_hibrido_vs_fixo;
    res.cobertura_radiacao = 100 * (n - n_rad_ausente) / n;
    res.energia_angulos_fixos = energia_angulos;
    res.angulos_fixos = angulos_fixos;

    gerar_graficos_diarios(Ef, Et, Eh, Ef_angulos, Kt, diaS, horaS, ...
                           angulos_fixos, est, ano, m, g);
end

function [ef, et, eh, Kt, elev] = hora(GHI, Tamb, d, hlocal, est, g, incl, ktthr)
    % Retornos em kWh/kWp por amostra horaria.
    ef = 0;
    et = 0;
    eh = 0;
    Kt = 0;
    elev = NaN;

    if ~isfinite(GHI) || GHI <= 0 || ~isfinite(d) || ~isfinite(hlocal)
        return;
    end

    % --- Geometria solar: Duffie & Beckman ---
    % Declinacao (graus).
    delta = 23.45 * sind(360 * (284 + d) / 365);

    % Equacao do tempo (minutos) e conversao de hora local padrao para
    % hora solar. Longitudes usam sinal geografico: leste positivo.
    B = 360 * (d - 81) / 364;
    EoT = 9.87 * sind(2 * B) - 7.53 * cosd(B) - 1.5 * sind(B);
    hora_solar = hlocal + (4 * (est.lon - g.meridiano_padrao) + EoT) / 60;
    omega = 15 * (hora_solar - 12);       % angulo horario, graus

    % Elevacao e zenite solar.
    elev = asind(sind(est.lat) * sind(delta) + ...
                 cosd(est.lat) * cosd(delta) * cosd(omega));
    if elev <= 0
        return;
    end
    zen = 90 - elev;

    % Azimute solar gamma_s na convencao D&B:
    %   0 = sul; negativo = leste do sul; positivo = oeste do sul.
    cos_elev = max(cosd(elev), 1e-10);
    sin_gamma_s = cosd(delta) * sind(omega) / cos_elev;
    cos_gamma_s = (sind(elev) * sind(est.lat) - sind(delta)) / ...
                  max(cosd(elev) * cosd(est.lat), 1e-10);
    gamma_s = atan2d(sin_gamma_s, cos_gamma_s);

    % Indice de claridade HORARIO. Como o GHI do INMET representa energia
    % acumulada na ultima hora, Kt deve usar H0 horario (e nao irradiancia
    % extraterrestre instantanea no final/centro da hora).
    Gon = 1367 * (1 + 0.033 * cosd(360 * d / 365));
    meia_janela_omega = 15 * g.intervalo_h / 2;
    omega1 = omega - meia_janela_omega;
    omega2 = omega + meia_janela_omega;
    omega_s = acosd(max(min(-tand(est.lat) * tand(delta), 1), -1));
    omega1 = max(omega1, -omega_s);
    omega2 = min(omega2,  omega_s);

    if omega2 <= omega1
        return;
    end

    H0 = (12 * 3600 / pi) * Gon * ( ...
         cosd(est.lat) * cosd(delta) * (sind(omega2) - sind(omega1)) + ...
         (pi / 180) * (omega2 - omega1) * sind(est.lat) * sind(delta));
    H0 = max(H0, eps);   % J/m2 no intervalo
    H = GHI * 3600 * g.intervalo_h;  % J/m2 no mesmo intervalo
    Kt = min(max(H / H0, 0), 1);

    % Decomposicao de Erbs: fracao difusa fd = DHI/GHI.
    if Kt <= 0.22
        fd = 1.0 - 0.09 * Kt;
    elseif Kt <= 0.80
        fd = 0.9511 - 0.1604 * Kt + 4.388 * Kt^2 - ...
             16.638 * Kt^3 + 12.336 * Kt^4;
    else
        fd = 0.165;
    end
    fd = min(max(fd, 0), 1);

    DHI = fd * GHI;
    DNI = (GHI - DHI) / max(cosd(zen), 0.05);
    DNI = min(max(DNI, 0), 1100);

    % --- Sistema fixo ---
    % Formula de incidencia de D&B:
    % cos(theta) = cos(theta_z)cos(beta) + sin(theta_z)sin(beta)cos(gamma_s-gamma)
    cos_theta_fixo = max(cosd(zen) * cosd(incl) + ...
                          sind(zen) * sind(incl) * cosd(gamma_s - g.azimuth_fixo), 0);
    POAf = irradiancia_poa(DNI, DHI, GHI, cos_theta_fixo, incl, g.albedo);

    % --- Rastreador de eixo horizontal Norte-Sul (HSAT) ---
    % Sistema de coordenadas: Leste, Norte, Zenith.
    % Para gamma_s D&B, o vetor solar unitario e:
    % sE = -cos(elev)*sin(gamma_s), sN = -cos(elev)*cos(gamma_s), sU = sin(elev).
    % O eixo do rastreador e Norte-Sul; portanto o normal do modulo gira
    % no plano Leste-Zenith. rho > 0 inclina o normal para Leste.
    sE = -cosd(elev) * sind(gamma_s);
    sU = sind(elev);

    rho_ideal = atan2d(sE, sU);
    rho = max(min(rho_ideal, g.tracker_limit), -g.tracker_limit);

    % Incidencia DIRETA usando o angulo real limitado a +/-60 graus.
    % Esta e a correcao essencial: nao usar a incidencia ideal quando o
    % rastreador ja atingiu seu batente mecanico.
    cos_theta_track = max(sE * sind(rho) + sU * cosd(rho), 0);
    beta_track = abs(rho);
    POAt = irradiancia_poa(DNI, DHI, GHI, cos_theta_track, beta_track, g.albedo);

    % --- Hibrido ---
    % Em Kt baixo, deixa o modulo horizontal; caso contrario segue o HSAT.
    if Kt < ktthr
        beta_hib = 0;
        cos_theta_hib = max(cosd(zen), 0);
        POAh = irradiancia_poa(DNI, DHI, GHI, cos_theta_hib, beta_hib, g.albedo);
    else
        POAh = POAt;
    end

    ef = pot(POAf, Tamb, g);
    et = pot(POAt, Tamb, g);
    eh = pot(POAh, Tamb, g);
end

function POA = irradiancia_poa(DNI, DHI, GHI, cos_theta, beta, albedo)
    % Modelo isotropico para irradiancia difusa e refletida do solo.
    POA = DNI * max(cos_theta, 0) + ...
          DHI * (1 + cosd(beta)) / 2 + ...
          GHI * albedo * (1 - cosd(beta)) / 2;
    POA = max(POA, 0);
end

function E = pot(POA, Tamb, g)
    % Energia especifica por intervalo de 1 hora (kWh/kWp).
    if ~isfinite(POA) || POA <= 0
        E = 0;
        return;
    end

    Tcel = Tamb + (POA / 800) * (g.NOCT - 20);
    E = (POA / 1000) * g.intervalo_h * ...
        (1 + (Tcel - g.temp_ref) * g.coef_temp) * g.fator_perdas;
    E = max(E, 0);
end

function lcoe = calcular_lcoe_mensal(energia_mes1, capex, opex_perc, vida_util, taxa_desc, degradacao)
    % energia_mes1 em kWh/kWp no mes analisado. Resultado em R$/MWh.
    % O CAPEX e o OPEX sao alocados igualmente entre os 12 meses do ano.
    investimento_total = capex * 1000;  % R$/kWp
    investimento_mensal_alocado = investimento_total / 12;
    opex_mensal_alocado = investimento_total * opex_perc / 12;

    numerador = investimento_mensal_alocado;
    denominador = 0;

    for t = 1:vida_util
        energia_mes_t = energia_mes1 * (1 - degradacao)^(t - 1);
        numerador = numerador + opex_mensal_alocado / (1 + taxa_desc)^t;
        denominador = denominador + energia_mes_t / (1 + taxa_desc)^t;
    end

    lcoe = (numerador / max(denominador, eps)) * 1000;
end

function gerar_graficos_diarios(Ef, Et, Eh, Ef_angulos, Kt, diaS, horaS, angulos_fixos, est, ano, m, g)
    pasta_graficos = 'graficos_diarios';
    if ~exist(pasta_graficos, 'dir')
        mkdir(pasta_graficos);
    end

    dias_do_mes = unique(diaS);
    media_kt = nan(max(dias_do_mes), 1);
    var_kt = nan(max(dias_do_mes), 1);

    for d = dias_do_mes'
        idx = find(diaS == d);
        idx_sol = idx(Kt(idx) > 0);

        % Pelo menos 6 amostras solares para classificar o perfil do dia.
        if numel(idx_sol) >= 6
            media_kt(d) = mean(Kt(idx_sol));
            var_kt(d) = std(Kt(idx_sol));
        end
    end

    validos = find(isfinite(media_kt));
    if isempty(validos)
        return;
    end

    [~, pos] = max(media_kt(validos));
    dia_limpo = validos(pos);

    [~, pos] = min(media_kt(validos));
    dia_nublado = validos(pos);

    [~, pos] = max(var_kt(validos));
    dia_intermitente = validos(pos);

    plot_e_salvar(dia_limpo, 'Solar Limpo');
    plot_e_salvar(dia_nublado, 'Solar Encoberto');
    plot_e_salvar(dia_intermitente, 'Solar Intermitente');

    % Perfil do mes inteiro. Usa dia/hora reais, portanto tolera amostras
    % ausentes sem deslocar visualmente os dados.
    fig_mes = figure('Visible', 'off', 'Position', [100, 100, 1200, 400]);
    eixo_x = diaS + horaS / 24;

    % Todas as curvas sao tracejadas, inclusive fixo, rastreador e hibrido.
    plot(eixo_x, Ef * g.potencia_modulo_wp, ...
        'LineWidth', 1.2, 'LineStyle', g.estilo_linha);
    hold on;
    plot(eixo_x, Et * g.potencia_modulo_wp, ...
        'LineWidth', 1.2, 'LineStyle', g.estilo_linha);
    plot(eixo_x, Eh * g.potencia_modulo_wp, ...
        'LineWidth', 1.0, 'LineStyle', g.estilo_linha);

    title(sprintf('Perfil de Geracao do Mes Completo (%s - %s %d)', ...
          est.nome, nome_mes(m), ano), 'FontSize', 12);
    xlabel('Dia do mes', 'FontSize', 12);
    ylabel('Potencia do modulo (W)', 'FontSize', 12);
    legend(sprintf('Fixo (%.1fº)', est.incl_referencia), ...
        'Rastreador eixo N-S', 'Rastreador hibrido', 'Location', 'northeast');
    grid on;
    xlim([1, max(diaS) + 1]);
    ylim([0, 1.15 * g.potencia_modulo_wp]);

    nm_est = strrep(est.nome, ' ', '_');
    file_mes = sprintf('%s/%s_%s_%d_Mes_Completo.png', ...
                       pasta_graficos, nm_est, nome_mes(m), ano);
    saveas(fig_mes, file_mes);
    close(fig_mes);

    function plot_e_salvar(dia_alvo, tipo_nome)
        idx = find(diaS == dia_alvo);
        if isempty(idx)
            return;
        end

        fig = figure('Visible', 'off', 'Position', [100, 100, 850, 420]);
        cores = lines(numel(angulos_fixos) + 2);

        for p = 1:numel(angulos_fixos)
            plot(horaS(idx), Ef_angulos(idx, p) * g.potencia_modulo_wp, ...
                'LineWidth', 2.0, 'LineStyle', g.estilo_linha, ...
                'Color', cores(p, :));
            hold on;
        end

        plot(horaS(idx), Et(idx) * g.potencia_modulo_wp, ...
            'LineWidth', 2.5, 'LineStyle', g.estilo_linha, ...
            'Color', cores(end - 1, :));
        plot(horaS(idx), Eh(idx) * g.potencia_modulo_wp, ...
            'LineWidth', 2.0, 'LineStyle', g.estilo_linha, ...
            'Color', cores(end, :));

        title(sprintf('Perfil Diario - %s (%s - %s %d)', ...
              strrep(tipo_nome, '_', ' '), est.nome, nome_mes(m), ano), ...
              'FontSize', 14);
        xlabel('Hora local', 'FontSize', 12);
        ylabel('Potencia do modulo (W)', 'FontSize', 12);

        legendas = arrayfun(@(a) sprintf('Fixo (%.1fº)', a), ...
                             angulos_fixos, 'UniformOutput', false);
        legendas = [legendas, {'Rastreador eixo N-S', 'Rastreador hibrido'}];
        legend(legendas, 'Location', 'northwest');
        grid on;
        xlim([5, 19]);
        ylim([0, 1.15 * g.potencia_modulo_wp]);

        nm_est = strrep(est.nome, ' ', '_');
        file_name = sprintf('%s/%s_%s_%d_%s.png', ...
            pasta_graficos, nm_est, nome_mes(m), ano, tipo_nome);
        saveas(fig, file_name);
        close(fig);
    end
end

function gerar_graficos_comparativos(R, estados, anos, meses_analisados)
    estados_plot = {estados.nome};
    n_estados = numel(estados);

    for ano = anos
        for m = meses_analisados
            lcoe_fixo = nan(1, n_estados);
            lcoe_track = nan(1, n_estados);
            lcoe_hib = nan(1, n_estados);
            ener_fixo = nan(1, n_estados);
            ener_track = nan(1, n_estados);
            ener_hib = nan(1, n_estados);

            for e = 1:n_estados
                k = chave_resultado(estados_plot{e}, ano, m);
                if isKey(R, k)
                    r = R(k);
                    lcoe_fixo(e) = r.lcoe_f;
                    lcoe_track(e) = r.lcoe_t;
                    lcoe_hib(e) = r.lcoe_h;
                    ener_fixo(e) = r.tot_fixo;
                    ener_track(e) = r.tot_track;
                    ener_hib(e) = r.tot_hib;
                end
            end

            if all(isnan(ener_fixo))
                continue;
            end

            figure('Name', sprintf('LCOE_%d_%s', ano, nome_mes(m)), ...
                   'Position', [100, 100, 800, 430]);
            bar([lcoe_fixo; lcoe_track; lcoe_hib]');
            set(gca, 'XTickLabel', estados_plot);
            title(sprintf('LCOE Mensal Equivalente - %s %d', nome_mes(m), ano));
            ylabel('R$/MWh');
            legend('Fixo', 'Rastreador', 'Hibrido', ...
                   'Location', 'southoutside', 'Orientation', 'horizontal');
            grid on;

            figure('Name', sprintf('Energia_%d_%s', ano, nome_mes(m)), ...
                   'Position', [150, 150, 800, 430]);
            bar([ener_fixo; ener_track; ener_hib]');
            set(gca, 'XTickLabel', estados_plot);
            title(sprintf('Geracao - %s %d', nome_mes(m), ano));
            ylabel('Energia especifica (kWh/kWp.mes)');
            legend('Fixo', 'Rastreador', 'Hibrido', ...
                   'Location', 'southoutside', 'Orientation', 'horizontal');
            grid on;

            % Mantem as figuras abertas para inspecao.
        end
    end
end

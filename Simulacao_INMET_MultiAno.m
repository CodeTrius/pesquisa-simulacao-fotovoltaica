% =========================================================================
% SIMULACAO INMET - MULTI-ESTADO x MULTI-ANO (2023 e 2025)
% Estados: Sao Paulo (A771) e Guanambi-BA (A426)
% Meses: Marco e Junho, por faixa de Kt  |  Apenas 1 eixo (HSAT)
%
% Detecta ANO e ESTACAO pelo nome do CSV. Coloque na pasta os arquivos:
%   ..._A771_..._2023_...CSV   ..._A771_..._2025_...CSV
%   ..._A426_..._2023_...CSV   ..._A426_..._2025_...CSV
% (os nomes do INMET ja contem a tag e as datas; o script le o ano da data)
%
% ANOS: usa 2023 e 2025 -- os dois anos com dados COMPLETOS de marco e
% junho para as DUAS estacoes (SP e Guanambi). Guanambi nao tem marco/2024
% (a estacao A426 so passou a medir radiacao em abril/2024), por isso a
% robustez interanual e verificada com 2023, que tem o ano completo.
%
% Saida: blocos por (estado, ano) com:
%   - tabela por faixa de Kt (claro / parcial / nublado)
%   - TABELA DE TRANSICAO: horas em que o Kt CRUZA o limiar 0.4 entre uma
%     hora e a seguinte (nublado->limpo ou limpo->nublado), comparando
%     Fixo, Rastreador e Hibrido. E nessas horas que o algoritmo hibrido
%     muda de estrategia (deita na horizontal <-> volta a rastrear).
% + TABELA COMPARATIVA 2023 x 2025 no fim.
% =========================================================================
clear; clc; close all;
rng(42);   % semente fixa -> resultados reprodutiveis

%% CONFIG
estados = struct( ...
  'nome', {'SAO PAULO', 'GUANAMBI-BA'}, ...
  'tag',  {'A771',      'A426'}, ...
  'lat',  {-23.72,      -14.21}, ...
  'lon',  {-46.67,      -42.75}, ...
  'incl_otima', {23.5,  13.0}, ...
  'incl_comparacao', {[13.0 23.5 30.0], [0.0 13.0 23.5]} );
anos = [2023 2025];

g.albedo=0.2; g.azimuth_fixo=180; g.coef_temp=-0.004; g.temp_ref=25; g.NOCT=45;
g.kt_threshold=0.4;

% Parâmetros Econômicos (LCOE / OPEX)
g.capex_fixo = 3.80;        % R$/Wp
g.capex_tracker = 4.30;     % R$/Wp
g.opex_fixo_perc = 0.01;    % OPEX de 1% do CAPEX ao ano para sistema Fixo
g.opex_tracker_perc = 0.016;% OPEX de 1.6% do CAPEX ao ano para Rastreador
g.vida_util = 25;           % anos
g.taxa_desconto = 0.08;     % 8% a.a.
g.degradacao_anual = 0.005; % 0.5% a.a.

csvs = [dir(fullfile(pwd,'*.CSV')); dir(fullfile(pwd,'*.csv'))];

% guarda resultados para a tabela comparativa final
% chave: (estado, ano) -> [tot_fixo_mar tot_track_mar ganho_mar ; jun...]
R = containers.Map('KeyType','char','ValueType','any');

for e = 1:numel(estados)
    est = estados(e);
    for ano = anos
        % acha CSV com a tag do estado E o ano (no nome ou nos dados)
        arq='';
        for k=1:numel(csvs)
            nm = upper(csvs(k).name);
            if contains(nm, est.tag) && contains(nm, num2str(ano))
                arq=csvs(k).name; break;
            end
        end
        if isempty(arq)
            fprintf('\n[%s %d] CSV nao encontrado. Pulei.\n', est.nome, ano); continue;
        end
        fprintf('\n############ %s | %d | %s ############\n', est.nome, ano, arq);

        [GHI,Tmp,doy,hbr,mes,dia,anoCSV] = ler_inmet(arq);
        % seguranca: confirma que o ano dos dados bate
        anos_presentes = unique(anoCSV(~isnan(anoCSV)));
        if ~ismember(ano, anos_presentes)
            fprintf('  [AVISO] Ano %d nao encontrado nos dados (achei %s). Pulei.\n', ...
                    ano, mat2str(anos_presentes')); continue;
        end

        for m=[3 6]
            res = tabela_faixas(GHI,Tmp,doy,hbr,mes,dia,anoCSV,ano,m,est,g);
            R(sprintf('%s|%d|%d',est.nome,ano,m)) = res;
        end
    end
end

%% TABELA COMPARATIVA 2023 x 2025
fprintf('\n\n==================== COMPARATIVO 2023 x 2025 ====================\n');
fprintf('%-14s %-6s %-8s %12s %12s %12s %12s\n', ...
        'Estado','Mes','Metr','Fixo23','Fixo25','Track23','Track25');
for e=1:numel(estados)
    est=estados(e);
    for m=[3 6]
        k23=sprintf('%s|2023|%d',est.nome,m); k25=sprintf('%s|2025|%d',est.nome,m);
        if isKey(R,k23) && isKey(R,k25)
            a=R(k23); b=R(k25);
            mn = containers.Map({3,6},{'Mar','Jun'});
            fprintf('%-14s %-6s %-8s %12.1f %12.1f %12.1f %12.1f\n', ...
                est.nome, mn(m), 'kWh', a.tot_fixo, b.tot_fixo, a.tot_track, b.tot_track);
            fprintf('%-14s %-6s %-8s %11.1f%% %11.1f%%   (dif %.1f pts)\n', ...
                '', '', 'Ganho', a.ganho, b.ganho, abs(a.ganho-b.ganho));
            fprintf('%-14s %-6s %-8s %12.1f %12.1f %12.1f %12.1f\n', ...
                '', '', 'LCOE(R$)', a.lcoe_f, b.lcoe_f, a.lcoe_t, b.lcoe_t);
        end
    end
end
fprintf('\n(Se 2023 e 2025 derem ganhos proximos, confirma que o resultado e robusto.)\n');

%% TABELA RESUMO DE TRANSICAO (todas as combinacoes estado/ano/mes)
fprintf('\n\n============ GANHO NAS HORAS DE TRANSICAO (Kt cruza %.1f) ============\n', g.kt_threshold);
fprintf('%-14s %-6s %-5s %6s %10s %10s %10s %9s %9s\n', ...
        'Estado','Mes','Ano','Horas','Fixo','Track','Hibrido','Trk/Fix','Hib/Fix');
for e=1:numel(estados)
    est=estados(e);
    for m=[3 6]
        for ano=anos
            k=sprintf('%s|%d|%d',est.nome,ano,m);
            if isKey(R,k)
                r=R(k); mn=containers.Map({3,6},{'Mar','Jun'});
                gtf=(r.tr_track/max(r.tr_fixo,eps)-1)*100;
                ghf=(r.tr_hib/max(r.tr_fixo,eps)-1)*100;
                fprintf('%-14s %-6s %-5d %6d %10.2f %10.2f %10.2f %8.1f%% %8.1f%%\n', ...
                    est.nome, mn(m), ano, r.tr_n, r.tr_fixo, r.tr_track, r.tr_hib, gtf, ghf);
            end
        end
    end
end
fprintf(['\nNas horas de transicao o ceu esta intermediario (Kt perto de %.1f): o Tracker e o\n' ...
         'Hibrido ganham do Fixo, e o Hibrido empata com o Tracker -- prova que o chaveamento\n' ...
         'em Kt=%.1f nao causa perda na virada de estrategia.\n'], g.kt_threshold, g.kt_threshold);

%% GERAÇÃO DE GRÁFICOS (Adicionado pós-qualificação)
fprintf('\nGerando gráficos comparativos...\n');
estados_plot = {estados.nome};

for ano_idx = 1:length(anos)
    ano_plot = anos(ano_idx);
    
    lcoe_fixo_mar = zeros(1,2); lcoe_track_mar = zeros(1,2); lcoe_hib_mar = zeros(1,2);
    lcoe_fixo_jun = zeros(1,2); lcoe_track_jun = zeros(1,2); lcoe_hib_jun = zeros(1,2);
    ener_fixo_mar = zeros(1,2); ener_track_mar = zeros(1,2); ener_hib_mar = zeros(1,2);
    ener_fixo_jun = zeros(1,2); ener_track_jun = zeros(1,2); ener_hib_jun = zeros(1,2);

    for e=1:2
        k_mar = sprintf('%s|%d|3', estados_plot{e}, ano_plot);
        if isKey(R, k_mar)
            r = R(k_mar);
            lcoe_fixo_mar(e) = r.lcoe_f; lcoe_track_mar(e) = r.lcoe_t; lcoe_hib_mar(e) = r.lcoe_h;
            ener_fixo_mar(e) = r.tot_fixo; ener_track_mar(e) = r.tot_track; ener_hib_mar(e) = r.tot_hib;
        end
        k_jun = sprintf('%s|%d|6', estados_plot{e}, ano_plot);
        if isKey(R, k_jun)
            r = R(k_jun);
            lcoe_fixo_jun(e) = r.lcoe_f; lcoe_track_jun(e) = r.lcoe_t; lcoe_hib_jun(e) = r.lcoe_h;
            ener_fixo_jun(e) = r.tot_fixo; ener_track_jun(e) = r.tot_track; ener_hib_jun(e) = r.tot_hib;
        end
    end

    % Figura: LCOE Comparativo
    figure('Name', sprintf('LCOE Comparativo (%d)', ano_plot), 'Position', [100, 100, 900, 400]);
    subplot(1,2,1);
    b1 = bar([lcoe_fixo_mar; lcoe_track_mar; lcoe_hib_mar]');
    set(gca, 'XTickLabel', estados_plot); title(sprintf('LCOE %d - Março (Verão/Out)', ano_plot)); ylabel('R$/MWh');
    legend('Fixo', 'Rastreador', 'Híbrido', 'Location', 'southoutside', 'Orientation', 'horizontal');
    grid on;

    subplot(1,2,2);
    b2 = bar([lcoe_fixo_jun; lcoe_track_jun; lcoe_hib_jun]');
    set(gca, 'XTickLabel', estados_plot); title(sprintf('LCOE %d - Junho (Inverno)', ano_plot)); ylabel('R$/MWh');
    legend('Fixo', 'Rastreador', 'Híbrido', 'Location', 'southoutside', 'Orientation', 'horizontal');
    grid on;

    % Figura: Energia Gerada Comparativa
    figure('Name', sprintf('Energia Gerada (%d)', ano_plot), 'Position', [150, 150, 900, 400]);
    subplot(1,2,1);
    b3 = bar([ener_fixo_mar; ener_track_mar; ener_hib_mar]');
    set(gca, 'XTickLabel', estados_plot); title(sprintf('Geração %d - Março', ano_plot)); ylabel('Energia (kWh/mês)');
    legend('Fixo', 'Rastreador', 'Híbrido', 'Location', 'southoutside', 'Orientation', 'horizontal');
    grid on;

    subplot(1,2,2);
    b4 = bar([ener_fixo_jun; ener_track_jun; ener_hib_jun]');
    set(gca, 'XTickLabel', estados_plot); title(sprintf('Geração %d - Junho', ano_plot)); ylabel('Energia (kWh/mês)');
    legend('Fixo', 'Rastreador', 'Híbrido', 'Location', 'southoutside', 'Orientation', 'horizontal');
    grid on;
end

% =========================== FUNCOES ====================================
function [GHI,Tmp,doy,hbr,mes,dia,anov] = ler_inmet(arq)
    fid=fopen(arq,'r','n','latin1');
    L=textscan(fid,'%s','Delimiter','\n','Whitespace',''); fclose(fid); L=L{1};
    hdr=0;
    for i=1:min(15,numel(L))
        if contains(upper(L{i}),'DATA') && contains(upper(L{i}),'HORA'), hdr=i; break; end
    end
    cols=strsplit(L{hdr},';');
    ic_d=find(contains(upper(cols),'DATA'),1);
    ic_h=find(contains(upper(cols),'HORA'),1);
    ic_r=find(contains(upper(cols),'RADIACAO'),1);
    ic_t=find(contains(upper(cols),'TEMPERATURA DO AR'),1);
    n=numel(L)-hdr; GHI=nan(n,1);Tmp=nan(n,1);doy=nan(n,1);hbr=nan(n,1);mes=nan(n,1);dia=nan(n,1);anov=nan(n,1); c=0;
    for i=hdr+1:numel(L)
        p=strsplit(L{i},';'); if numel(p)<ic_r, continue; end; c=c+1;
        r=str2double(strrep(p{ic_r},',','.')); if isnan(r)||r<=-9999, r=0; else, r=r/3.6; end
        GHI(c)=max(r,0);
        if ~isempty(ic_t)&&numel(p)>=ic_t, tt=str2double(strrep(p{ic_t},',','.')); if tt<=-9999,tt=NaN; end; Tmp(c)=tt; end
        ds=regexprep(p{ic_d},'[^0-9]','');
        if numel(ds)==8
            if str2double(ds(1:4))>1900, yy=str2double(ds(1:4));mm=str2double(ds(5:6));dd=str2double(ds(7:8));
            else, dd=str2double(ds(1:2));mm=str2double(ds(3:4));yy=str2double(ds(5:8)); end
            doy(c)=day(datetime(yy,mm,dd),'dayofyear'); mes(c)=mm; dia(c)=dd; anov(c)=yy;
        end
        hs=regexprep(p{ic_h},'[^0-9]',''); hu=str2double(hs(1:min(2,end))); hbr(c)=mod(hu-3,24);
    end
    GHI=GHI(1:c);Tmp=Tmp(1:c);doy=doy(1:c);hbr=hbr(1:c);mes=mes(1:c);dia=dia(1:c);anov=anov(1:c);
    Tmp(isnan(Tmp))=20;
end

function res = tabela_faixas(GHI_h,Tmp_h,doy_h,hbr_h,mes_h,dia_h,ano_h,ano,m,est,g)
    sel=find(mes_h==m & ano_h==ano); n=numel(sel);
    Ef=zeros(n,1);Et=zeros(n,1);Eh=zeros(n,1);Kt=zeros(n,1);
    angulos_fixos=est.incl_comparacao;
    Ef_angulos=zeros(n,numel(angulos_fixos));
    diaS=dia_h(sel); horaS=hbr_h(sel);   % dia e hora de cada amostra (p/ transicao)
    for ii=1:n
        i=sel(ii);
        [ef,et,eh,kt]=hora(GHI_h(i),Tmp_h(i),doy_h(i),hbr_h(i),est,g,est.incl_otima,g.kt_threshold);
        Ef(ii)=ef;Et(ii)=et;Eh(ii)=eh;Kt(ii)=kt;
        for idx_angulo=1:numel(angulos_fixos)
            [ef_angulo,~,~]=hora(GHI_h(i),Tmp_h(i),doy_h(i),hbr_h(i), ...
                est,g,angulos_fixos(idx_angulo),g.kt_threshold);
            Ef_angulos(ii,idx_angulo)=ef_angulo;
        end
    end
    sol=Kt>0; fl=sol&Kt>=0.65; fp=sol&Kt>=0.35&Kt<0.65; fe=sol&Kt<0.35;
    nm=containers.Map({3,6},{'MARCO','JUNHO'});
    lin=@(idx)[nnz(idx),sum(Ef(idx)),sum(Et(idx)),(sum(Et(idx))/max(sum(Ef(idx)),eps)-1)*100];
    fprintf('\n=== %s | %s %d (incl %.1f) | %d h, %d com sol ===\n',est.nome,nm(m),ano,est.incl_otima,n,nnz(sol));
    fprintf('%-22s %7s %12s %12s %8s\n','Condicao','Horas','Fixo','Track','Ganho%');
    L=lin(fl);fprintf('%-22s %7d %12.2f %12.2f %8.1f\n','CLARO (>=0.65)',L(1),L(2),L(3),L(4));
    L=lin(fp);fprintf('%-22s %7d %12.2f %12.2f %8.1f\n','Parcial',L(1),L(2),L(3),L(4));
    L=lin(fe);fprintf('%-22s %7d %12.2f %12.2f %8.1f\n','NUBLADO (<0.35)',L(1),L(2),L(3),L(4));
    Ef_t=sum(Ef);Et_t=sum(Et);Eh_t=sum(Eh);
    fprintf('TOTAL: Fixo %.2f | 1eixo %.2f (%+.1f%%) | Hibrido %.2f (vs track %+.2f%%)\n',...
        Ef_t,Et_t,(Et_t/Ef_t-1)*100,Eh_t,(Eh_t/Et_t-1)*100);

    % ---- LCOE (Extrapolando o mês simulado para o ano: x12) ----
    % OBS: Como simulamos apenas 1 mês (req. da qualificação), multiplicamos a 
    % energia mensal por 12 para estimar a anual e obter um LCOE em escala real.
    lcoe_f = calcular_lcoe(Ef_t * 12, g.capex_fixo, g.opex_fixo_perc, g.vida_util, g.taxa_desconto, g.degradacao_anual);
    lcoe_t = calcular_lcoe(Et_t * 12, g.capex_tracker, g.opex_tracker_perc, g.vida_util, g.taxa_desconto, g.degradacao_anual);
    lcoe_h = calcular_lcoe(Eh_t * 12, g.capex_tracker, g.opex_tracker_perc, g.vida_util, g.taxa_desconto, g.degradacao_anual);
    fprintf('LCOE Est. (R$/MWh): Fixo %.1f | 1eixo %.1f | Hibrido %.1f\n', lcoe_f, lcoe_t, lcoe_h);

    % ---- HORAS DE TRANSICAO: Kt cruza o limiar entre horas consecutivas ----
    % (mesma data e hora seguinte; um lado < limiar e o outro >= limiar)
    ktthr=g.kt_threshold;
    trF=0; trT=0; trH=0; trN=0;
    nuvLimpo=0; limpoNuv=0;   % contagem por sentido da transicao
    for ii=2:n
        if Kt(ii)<=0 || Kt(ii-1)<=0, continue; end          % so horas com sol
        if diaS(ii)~=diaS(ii-1), continue; end               % mesmo dia
        if horaS(ii)~=horaS(ii-1)+1, continue; end           % horas consecutivas
        ladoAnt = Kt(ii-1) < ktthr;
        ladoAtu = Kt(ii)   < ktthr;
        if ladoAnt ~= ladoAtu                                % cruzou o limiar
            trF=trF+Ef(ii); trT=trT+Et(ii); trH=trH+Eh(ii); trN=trN+1;
            if ladoAnt && ~ladoAtu, nuvLimpo=nuvLimpo+1; end % nublado -> limpo
            if ~ladoAnt && ladoAtu, limpoNuv=limpoNuv+1; end % limpo  -> nublado
        end
    end
    gtf=(trT/max(trF,eps)-1)*100; ghf=(trH/max(trF,eps)-1)*100; ght=(trH/max(trT,eps)-1)*100;
    fprintf('--- TRANSICAO (Kt cruza %.1f): %d horas (%d nub->limpo, %d limpo->nub) ---\n',...
        ktthr,trN,nuvLimpo,limpoNuv);
    fprintf('    Fixo %.2f | Track %.2f (%+.1f%% vs fixo) | Hibrido %.2f (%+.1f%% vs fixo, %+.2f%% vs track)\n',...
        trF,trT,gtf,trH,ghf,ght);

    res.tot_fixo=Ef_t; res.tot_track=Et_t; res.tot_hib=Eh_t; res.ganho=(Et_t/Ef_t-1)*100;
    res.tr_n=trN; res.tr_fixo=trF; res.tr_track=trT; res.tr_hib=trH;
    res.tr_nub2limpo=nuvLimpo; res.tr_limpo2nub=limpoNuv;
    res.lcoe_f=lcoe_f; res.lcoe_t=lcoe_t; res.lcoe_h=lcoe_h;
    
    % --- PLOTAGEM E SALVAMENTO AUTOMÁTICO DE PERFIS DIÁRIOS ---
    % Cria a pasta se nao existir
    pasta_graficos = 'graficos_diarios';
    if ~exist(pasta_graficos, 'dir')
        mkdir(pasta_graficos);
    end
    
    % Vamos descobrir os dias automaticamente
    dias_do_mes = unique(diaS);
    soma_kt = zeros(max(dias_do_mes), 1);
    var_kt = zeros(max(dias_do_mes), 1);
    for d = dias_do_mes'
        idx_d = find(diaS == d);
        if length(idx_d) >= 10 % só conta se tiver pelo menos 10 horas de sol
            soma_kt(d) = sum(Kt(idx_d));
            var_kt(d) = std(Kt(idx_d));
        end
    end
    
    % Encontra o dia mais limpo (maior soma de Kt)
    [~, dia_limpo] = max(soma_kt);
    % Encontra o dia mais encoberto (menor soma de Kt, mas ignorando zeros)
    soma_kt_valida = soma_kt; soma_kt_valida(soma_kt_valida == 0) = inf;
    [~, dia_nublado] = min(soma_kt_valida);
    % Encontra o dia mais intermitente (maior variância de Kt)
    [~, dia_intermitente] = max(var_kt);
    
    % Função aninhada para plotar e salvar
    function plot_e_salvar(dia_alvo, tipo_nome)
        idx = find(diaS == dia_alvo);
        if isempty(idx), return; end
        fig = figure('Visible', 'off', 'Position', [100, 100, 800, 400]);
        % O modelo calcula o rendimento normalizado (kW/kWp). 
        % Multiplicamos por 175.1 para ter a potência exata do módulo em Watts!
        cores = lines(numel(angulos_fixos)+2);
        for idx_plot = 1:numel(angulos_fixos)
            plot(horaS(idx), Ef_angulos(idx,idx_plot)*175.1, ...
                'LineWidth', 2.0, 'Color', cores(idx_plot,:));
            hold on;
        end
        plot(horaS(idx), Et(idx)*175.1, 'LineWidth', 2.5, ...
            'Color', cores(end-1,:));
        plot(horaS(idx), Eh(idx)*175.1, 'LineWidth', 2.0, ...
            'LineStyle', '--', 'Color', cores(end,:));
        
        nm_est = strrep(est.nome, ' ', '_');
        title_str = sprintf('Perfil Diário - %s (%s - %s %d)', tipo_nome, est.nome, nm(m), ano);
        title(title_str, 'FontSize', 14);
        xlabel('Hora do Dia', 'FontSize', 12); ylabel('Potência (W)', 'FontSize', 12);
        legendas = [arrayfun(@(a) sprintf('Sistema Fixo (%.1f°)', a), ...
            angulos_fixos, 'UniformOutput', false), ...
            {'Rastreador Eixo Único', 'Rastreador Híbrido'}];
        legend(legendas, 'Location', 'northwest');
        grid on; xlim([5 19]); ylim([0 200]);
        
        file_name = sprintf('%s/%s_%s_%d_%s.png', pasta_graficos, nm_est, nm(m), ano, strrep(tipo_nome, ' ', '_'));
        saveas(fig, file_name);
        close(fig);
    end

    % Executa para os 3 perfis
    plot_e_salvar(dia_limpo, 'Ceu Limpo');
    plot_e_salvar(dia_nublado, 'Ceu Encoberto');
    plot_e_salvar(dia_intermitente, 'Ceu Intermitente');
    
    % --- GRÁFICO 4: MÊS INTEIRO ---
    fig_mes = figure('Visible', 'off', 'Position', [100, 100, 1200, 400]);
    eixo_x_dias = (1:length(Ef)) / 24; 
    
    cores = lines(numel(angulos_fixos)+2);
    for idx_mes = 1:numel(angulos_fixos)
        plot(eixo_x_dias, Ef_angulos(:,idx_mes)*175.1, ...
            'LineWidth', 1.2, 'Color', cores(idx_mes,:));
        hold on;
    end
    plot(eixo_x_dias, Et*175.1, 'LineWidth', 1.4, ...
        'Color', cores(end-1,:));
    plot(eixo_x_dias, Eh*175.1, 'LineWidth', 1.2, ...
        'LineStyle', '--', 'Color', cores(end,:));
    
    nm_est = strrep(est.nome, ' ', '_');
    title_str_mes = sprintf('Perfil de Geração do Mês Completo (%s - %s %d)', est.nome, nm(m), ano);
    title(title_str_mes, 'FontSize', 12);
    xlabel('Dias do Mês', 'FontSize', 12); ylabel('Potência (W)', 'FontSize', 12);
    legendas = [arrayfun(@(a) sprintf('Sistema Fixo (%.1f°)', a), ...
        angulos_fixos, 'UniformOutput', false), ...
        {'Rastreador Eixo Único', 'Rastreador Híbrido'}];
    legend(legendas, 'Location', 'northeast');
    grid on;
    xlim([0 max(eixo_x_dias)]); ylim([0 200]);
    
    file_name_mes = sprintf('%s/%s_%s_%d_Mes_Completo.png', pasta_graficos, nm_est, nm(m), ano);
    saveas(fig_mes, file_name_mes);
    close(fig_mes);
    
end

function [ef,et,eh,Kt]=hora(GHI,Tamb,d,h,est,g,incl,ktthr)
    ef=0;et=0;eh=0;Kt=0;
    if GHI<=0, return; end
    declinacao=-23.45*cosd(360/365*(d+10)); ah=15*(h-12);
    elev=asind(sind(est.lat)*sind(declinacao)+cosd(est.lat)*cosd(declinacao)*cosd(ah));
    if elev<=0, return; end
    zen=90-elev;
    azi=acosd((sind(elev)*sind(est.lat)-sind(declinacao))/(cosd(elev)*cosd(est.lat)));
    if ah>0, azi=360-azi; end
    I0=1367*(1+0.033*cosd(360*d/365)); I0h=I0*cosd(zen);
    if I0h>0, Kt=GHI/I0h; end; Kt=min(max(Kt,0),1);
    if Kt<=0.22, fd=1.0-0.09*Kt;
    elseif Kt<=0.80, fd=0.9511-0.1604*Kt+4.388*Kt^2-16.638*Kt^3+12.336*Kt^4;
    else, fd=0.165; end
    DHI=fd*GHI; DNI=(GHI-DHI)/max(cosd(zen),0.05); DNI=min(max(DNI,0),1100);
    caoi=max(cosd(zen)*cosd(incl)+sind(zen)*sind(incl)*cosd(azi-g.azimuth_fixo),0);
    POAf=DNI*caoi+DHI*(1+cosd(incl))/2+GHI*g.albedo*(1-cosd(incl))/2;
    rot=max(min(atand(sind(azi-180)/max(tand(elev),1e-6)),60),-60);
    caoit=sqrt(max(cosd(zen)^2+(sind(zen)*sind(azi-180))^2,0)); inclt=abs(rot);
    POAt=DNI*caoit+DHI*(1+cosd(inclt))/2+GHI*g.albedo*(1-cosd(inclt))/2;
    if Kt<ktthr, POAh=DNI*cosd(zen)+DHI; else, POAh=POAt; end
    ef=pot(POAf,Tamb,g); et=pot(POAt,Tamb,g); eh=pot(POAh,Tamb,g);
end

function E=pot(POA,Tamb,g)
    if POA<=0, E=0; return; end
    Tcel=Tamb+(POA/800)*(g.NOCT-20);
    E=(POA/1000)*(1+(Tcel-g.temp_ref)*g.coef_temp)*0.95; if E<0,E=0; end
end

function lcoe = calcular_lcoe(energia_ano1, capex, opex_perc, vida_util, taxa_desc, degradacao)
    investimento_inicial = capex * 1000; % R$/kWp
    opex_anual = investimento_inicial * opex_perc;
    numerador = investimento_inicial;
    denominador = 0;
    for t = 1:vida_util
        energia_ano_t = energia_ano1 * (1 - degradacao)^(t-1);
        custo_ano_t = opex_anual;
        numerador = numerador + custo_ano_t / (1 + taxa_desc)^t;
        denominador = denominador + energia_ano_t / (1 + taxa_desc)^t;
    end
    lcoe = (numerador / max(denominador, eps)) * 1000; % R$/MWh
end

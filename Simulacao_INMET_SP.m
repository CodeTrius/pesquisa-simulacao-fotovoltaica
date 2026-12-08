% =========================================================================
% SIMULACAO MENSAL COM DADOS REAIS DO INMET - SAO PAULO
% MARCO e JUNHO separados, divididos por faixa de Kt (claro/parcial/nublado)
%
% USA GHI MEDIDA pelo INMET (responde "porque Kt?" do avaliador, pois o
% Kt passa a ser calculado a partir de irradiancia real, nao sintetica).
%
%   - Item 1: janela = Marco e Junho (nao 8760h)
%   - Item 2: Kt real, a partir da GHI medida
%   - Item 4: apenas rastreador de 1 eixo (HSAT)
%
% -------------------------------------------------------------------------
% COMO USAR:
%   1) Baixe em portal.inmet.gov.br/dadoshistoricos o ZIP do ano (ex 2024).
%   2) Extraia o CSV da estacao de Sao Paulo (nome contem "SP_A701" Mirante
%      de Santana, ou "SP_A771" Interlagos) para esta pasta (TCC).
%   3) Ajuste 'arquivo_inmet' abaixo com o nome exato, OU deixe a deteccao
%      automatica achar um CSV com "SP_A7" no nome.
%   4) Rode. Os blocos de MARCO e JUNHO saem no Command Window.
%
% FORMATO ESPERADO (padrao INMET estacao automatica):
%   - 8 linhas de cabecalho (metadados)
%   - separador ';' , decimal ',' , faltantes = -9999
%   - coluna de radiacao: "RADIACAO GLOBAL (Kj/m2)" em kJ/m2 por hora
%   - horario em UTC (este script subtrai 3h -> Brasilia)
% =========================================================================
clear; clc; close all;

%% 0. LOCALIZA O ARQUIVO DO INMET
arquivo_inmet = '';   % <<< se quiser, ponha o nome exato aqui entre aspas
if isempty(arquivo_inmet)
    cands = dir(fullfile(pwd,'*.CSV'));
    cands = [cands; dir(fullfile(pwd,'*.csv'))];
    for k = 1:numel(cands)
        if contains(upper(cands(k).name),'SP_A7') || contains(upper(cands(k).name),'SAO PAULO')
            arquivo_inmet = cands(k).name; break;
        end
    end
end
if isempty(arquivo_inmet) || ~isfile(arquivo_inmet)
    error(['CSV do INMET nao encontrado nesta pasta. Coloque o arquivo da ' ...
           'estacao de Sao Paulo aqui e/ou preencha a variavel arquivo_inmet.']);
end
fprintf('Lendo INMET: %s\n', arquivo_inmet);

%% 1. PARAMETROS
p.latitude=-23.55; p.longitude=-46.63; p.albedo=0.2;
p.inclinacao_fixo=23.5; p.azimuth_fixo=180; p.potencia_pico_kw=1;
p.coef_temp=-0.004; p.temp_ref=25; p.kt_threshold=0.4;

%% 2. LEITURA E LIMPEZA DO CSV INMET
% Le tudo como texto, separa por ';'
fid = fopen(arquivo_inmet,'r','n','latin1');
if fid < 0, error('Falha ao abrir CSV do INMET.'); end
linhas = textscan(fid,'%s','Delimiter','\n','Whitespace',''); fclose(fid);
linhas = linhas{1};

% Acha a linha do cabecalho das colunas (contem "Data" e "Hora")
hdr = 0;
for i=1:min(15,numel(linhas))
    if contains(upper(linhas{i}),'DATA') && contains(upper(linhas{i}),'HORA')
        hdr = i; break;
    end
end
if hdr==0, error('Cabecalho de colunas nao encontrado no CSV.'); end

cols = strsplit(linhas{hdr},';');
% indices das colunas de interesse
ic_data = find(contains(upper(cols),'DATA'),1);
ic_hora = find(contains(upper(cols),'HORA'),1);
ic_rad  = find(contains(upper(cols),'RADIACAO'),1);
ic_tmp  = find(contains(upper(cols),'TEMPERATURA DO AR') | ...
               (contains(upper(cols),'TEMP') & contains(cols,'C)')),1);
if isempty(ic_rad), error('Coluna de RADIACAO GLOBAL nao encontrada.'); end

% Parse das linhas de dados
ndados = numel(linhas)-hdr;
GHI_h=nan(ndados,1); Tmp_h=nan(ndados,1); doy=nan(ndados,1); hora_br=nan(ndados,1); mes_h=nan(ndados,1);
cnt=0;
for i = hdr+1:numel(linhas)
    p_ = strsplit(linhas{i},';','CollapseDelimiters',false);
    if numel(p_) < max([ic_rad,ic_data,ic_hora]), continue; end
    cnt=cnt+1;

    % radiacao kJ/m2 -> W/m2 (divide por 3.6)
    r = str2double(strrep(p_{ic_rad},',','.'));
    if isnan(r) || r<=-9999, r=NaN; else, r=r/3.6; end
    GHI_h(cnt)=r;

    % temperatura (se existir)
    if ~isempty(ic_tmp) && numel(p_)>=ic_tmp
        tt=str2double(strrep(p_{ic_tmp},',','.'));
        if tt<=-9999, tt=NaN; end
        Tmp_h(cnt)=tt;
    end

    % data -> dia do ano e mes
    ds = regexprep(p_{ic_data},'[^0-9]','');  % aceita YYYYMMDD ou DDMMYYYY
    if numel(ds)==8
        if str2double(ds(1:4))>1900   % YYYYMMDD
            yy=str2double(ds(1:4)); mm=str2double(ds(5:6)); dd=str2double(ds(7:8));
        else                          % DDMMYYYY
            dd=str2double(ds(1:2)); mm=str2double(ds(3:4)); yy=str2double(ds(5:8));
        end
        hs = regexprep(p_{ic_hora},'[^0-9]','');
        hu = str2double(hs(1:min(2,end)));
        if isfinite(hu) && hu>=0 && hu<=23 && mm>=1 && mm<=12 && dd>=1 && dd<=eomday(yy,mm)
            local = datetime(yy,mm,dd) + hours(hu-3);
            doy(cnt)=day(local,'dayofyear');
            mes_h(cnt)=month(local);
            hora_br(cnt)=hour(local);
        end
    end
end
GHI_h=GHI_h(1:cnt); Tmp_h=Tmp_h(1:cnt); doy=doy(1:cnt); hora_br=hora_br(1:cnt); mes_h=mes_h(1:cnt);
valid_date = isfinite(doy) & isfinite(hora_br) & isfinite(mes_h);
GHI_h(~isfinite(GHI_h))=NaN;
fprintf('Linhas lidas: %d | data/hora invalidas: %d | GHI ausente: %d | GHI positiva: %d\n', cnt, nnz(~valid_date), nnz(isnan(GHI_h)), nnz(GHI_h>0));
% Preserva a premissa anterior de imputacao, agora com lacunas contabilizadas.
GHI_h(isnan(GHI_h))=0; GHI_h(GHI_h<0)=0;

%% 3. LOOP POR MES (3 e 6), SEPARADOS
nome_mes = containers.Map({3,6},{'MARCO','JUNHO'});
for m = [3 6]
    sel = find(mes_h==m);
    if isempty(sel)
        fprintf('\n[AVISO] Nenhum dado para o mes %d no arquivo.\n', m); continue;
    end
    GHI=GHI_h(sel); Tmp=Tmp_h(sel); D=doy(sel); H=hora_br(sel); N=numel(sel);
    Tmp(isnan(Tmp))=20;  % fallback se faltar temperatura

    E_fixo=zeros(N,1); E_track=zeros(N,1); E_hib=zeros(N,1); Kt=zeros(N,1);
    for i=1:N
        d=D(i); h=H(i);
        declinacao=-23.45*cosd(360/365*(d+10));
        ah=15*(h-12);
        elev=asind(sind(p.latitude)*sind(declinacao)+cosd(p.latitude)*cosd(declinacao)*cosd(ah));
        if elev<=0 || GHI(i)<=0, continue; end
        zen=90-elev;
        azi=acosd((sind(elev)*sind(p.latitude)-sind(declinacao))/(cosd(elev)*cosd(p.latitude)));
        if ah>0, azi=360-azi; end

        I0=1367*(1+0.033*cosd(360*d/365)); I0h=I0*cosd(zen);
        if I0h>0, Kt(i)=GHI(i)/I0h; end
        Kt(i)=min(max(Kt(i),0),1);

        if Kt(i)<=0.22, fd=1.0-0.09*Kt(i);
        elseif Kt(i)<=0.80, fd=0.9511-0.1604*Kt(i)+4.388*Kt(i)^2-16.638*Kt(i)^3+12.336*Kt(i)^4;
        else, fd=0.165; end
        DHI=fd*GHI(i); DNI=(GHI(i)-DHI)/max(cosd(zen),0.05); DNI=min(max(DNI,0),1100);

        caoi=max(cosd(zen)*cosd(p.inclinacao_fixo)+sind(zen)*sind(p.inclinacao_fixo)*cosd(azi-p.azimuth_fixo),0);
        POA_fixo=DNI*caoi+DHI*(1+cosd(p.inclinacao_fixo))/2+GHI(i)*p.albedo*(1-cosd(p.inclinacao_fixo))/2;

        rot=max(min(atand(sind(azi-180)/max(tand(elev),1e-6)),60),-60);
        caoi_t=sqrt(max(cosd(zen)^2+(sind(zen)*sind(azi-180))^2,0)); incl_t=abs(rot);
        POA_track=DNI*caoi_t+DHI*(1+cosd(incl_t))/2+GHI(i)*p.albedo*(1-cosd(incl_t))/2;

        if Kt(i)<p.kt_threshold, POA_hib=DNI*cosd(zen)+DHI; else, POA_hib=POA_track; end

        E_fixo(i)=pot(p,POA_fixo,Tmp(i));
        E_track(i)=pot(p,POA_track,Tmp(i));
        E_hib(i)=pot(p,POA_hib,Tmp(i));
    end

    sol=Kt>0;
    fl=sol&Kt>=0.65; fp=sol&Kt>=0.35&Kt<0.65; fe=sol&Kt<0.35;
    linha=@(idx)[nnz(idx),sum(E_fixo(idx)),sum(E_track(idx)),(sum(E_track(idx))/max(sum(E_fixo(idx)),eps)-1)*100];

    fprintf('\n=====================================================================\n');
    fprintf('  MES: %s  (Sao Paulo, INMET)  |  %d horas | %d com sol\n',nome_mes(m),N,nnz(sol));
    fprintf('=====================================================================\n');
    fprintf('%-24s %7s %14s %16s %9s\n','Condicao de Ceu','Horas','Fixo(kWh/kWp)','Track(kWh/kWp)','Ganho%');
    fprintf('---------------------------------------------------------------------\n');
    L=linha(fl);fprintf('%-24s %7d %14.2f %16.2f %9.1f\n','CLARO (Kt>=0.65)',L(1),L(2),L(3),L(4));
    L=linha(fp);fprintf('%-24s %7d %14.2f %16.2f %9.1f\n','Parcial (0.35-0.65)',L(1),L(2),L(3),L(4));
    L=linha(fe);fprintf('%-24s %7d %14.2f %16.2f %9.1f\n','NUBLADO (Kt<0.35)',L(1),L(2),L(3),L(4));
    fprintf('---------------------------------------------------------------------\n');
    Ef=sum(E_fixo);Et=sum(E_track);Eh=sum(E_hib);
    fprintf('TOTAL %s (kWh/kWp): Fixo %.2f | 1 eixo %.2f (%+.1f%%) | Hibrido %.2f (vs track %+.2f%%)\n',...
            nome_mes(m),Ef,Et,(Et/Ef-1)*100,Eh,(Eh/Et-1)*100);
end
fprintf('\n(Concluido. Copie os blocos MARCO e JUNHO.)\n');

%% FUNCAO DE POTENCIA
function E = pot(p,POA,Tamb)
    if POA<=0, E=0; return; end
    Tcel=Tamb+(POA/800)*(45-20);
    E=p.potencia_pico_kw*(POA/1000)*(1+(Tcel-p.temp_ref)*p.coef_temp)*0.95;
    if E<0, E=0; end
end

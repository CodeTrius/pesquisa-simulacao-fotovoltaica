%% =====================================================================
%  VARREDURA AUTOMATICA DE ESTACOES DO NORDESTE - INMET
%  TCC Kirlian Kitzinger d'Avila - IFSP
%
%  Objetivo: testar TODAS as estacoes do Nordeste presentes em 2024 E 2025,
%  rankeando-as como candidatas a "segundo estado" para comparacao com SP.
%
%  Criterios avaliados por estacao:
%    1. Qualidade do sensor  (radiacao meio-dia mar/jun; descarta defeituosos)
%    2. Completude           (horas validas de radiacao em mar e jun)
%    3. Ganho do tracker 1eixo (simulacao mensal, % sobre o fixo)
%    4. Robustez interanual  (|ganho2025 - ganho2024|)
%    5. Forca do contraste   (fracao de horas de ceu claro)
%
%  Saida: tabela ordenada no console + arquivo CSV "ranking_estacoes_NE.csv"
%
%  COMO USAR: coloque este .m na pasta TCC e rode. Ele le as subpastas
%  2024\ e 2025\ automaticamente. Demora alguns minutos (varias estacoes).
%% =====================================================================

clc; clear; close all;
rng(42);   % reprodutibilidade

pasta2024 = fullfile(pwd, '2024');
pasta2025 = fullfile(pwd, '2025');

% ---- Parametros fisicos (iguais aos das simulacoes principais) ----
albedo  = 0.20;     % refletancia do solo
azfix   = 180;      % painel fixo voltado ao Norte (Hemisferio Sul)
coefT   = -0.004;   % coef. de temperatura (-0,4%/C)
Tref    = 25;       % temperatura de referencia (C)
NOCT    = 45;       % NOCT (C)
ktThr   = 0.40;     % limiar do hibrido (nao usado no ranking, mas mantido)

% Limiares de classificacao de ceu
kt_claro   = 0.65;
kt_nublado = 0.35;

% Limiar de sensor bom: radiacao media ao meio-dia (kJ/m2)
% Bons sensores marcam ~2500-3600 kJ/m2; defeituosos (ex.: Crateus) ~1000.
SENSOR_OK_KJ = 2300;

%% ---- Localiza arquivos do Nordeste nas duas pastas ----
arq24 = dir(fullfile(pasta2024, 'INMET_NE_*.CSV'));
arq25 = dir(fullfile(pasta2025, 'INMET_NE_*.CSV'));

fprintf('Encontradas %d estacoes NE em 2024 e %d em 2025.\n', numel(arq24), numel(arq25));

% Mapeia codigo WMO -> arquivo, para casar os dois anos
map24 = containers.Map('KeyType','char','ValueType','char');
for k = 1:numel(arq24)
    cod = extrai_codigo(arq24(k).name);
    if ~isempty(cod), map24(cod) = fullfile(pasta2024, arq24(k).name); end
end

resultados = {};  % acumula structs

for k = 1:numel(arq25)
    nome25 = arq25(k).name;
    cod = extrai_codigo(nome25);
    if isempty(cod), continue; end
    if ~isKey(map24, cod), continue; end   % precisa existir nos DOIS anos

    arquivo25 = fullfile(pasta2025, nome25);
    arquivo24 = map24(cod);

    [nomeEst, lat] = le_cabecalho(arquivo25);
    if isnan(lat), continue; end

    % Inclinacao otima aproximada = |latitude| (regra pratica)
    incl = abs(lat);

    % Processa os dois anos
    try
        S25 = processa_estacao(arquivo25, lat, incl, albedo, azfix, coefT, Tref, NOCT, kt_claro, kt_nublado);
        S24 = processa_estacao(arquivo24, lat, incl, albedo, azfix, coefT, Tref, NOCT, kt_claro, kt_nublado);
    catch ME
        fprintf('  [pulei %s: %s]\n', cod, ME.message);
        continue;
    end

    % Sensor bom? Avalia pela radiacao meio-dia de 2025 (mar ou jun)
    sensorKJ = max(S25.radMeioMar, S25.radMeioJun);
    sensorOK = sensorKJ >= SENSOR_OK_KJ;

    % Completude minima (>=300 h validas em mar e jun de 2025)
    completo = (S25.hMar >= 300) && (S25.hJun >= 300);

    % Robustez interanual (so se 2024 tambem tem o mes)
    robMar = NaN; robJun = NaN;
    if S24.hMar >= 300, robMar = abs(S25.ganhoMar - S24.ganhoMar); end
    if S24.hJun >= 300, robJun = abs(S25.ganhoJun - S24.ganhoJun); end

    % Score: prioriza sensor bom + completo + ganho alto + fracao de ceu claro
    fracClaro = (S25.nClaroMar + S25.nClaroJun) / max(S25.hMar + S25.hJun, 1);
    ganhoMedio = mean([S25.ganhoMar, S25.ganhoJun], 'omitnan');

    score = 0;
    if sensorOK, score = score + 40; end
    if completo, score = score + 20; end
    score = score + min(ganhoMedio, 35);      % ate 35 pts pelo ganho
    score = score + 25*fracClaro;             % ate 25 pts pelo ceu claro
    if ~isnan(robMar) && robMar < 3, score = score + 5; end
    if ~isnan(robJun) && robJun < 3, score = score + 5; end

    R.cod        = cod;
    R.nome       = nomeEst;
    R.uf         = extrai_uf(nome25);
    R.lat        = lat;
    R.incl       = incl;
    R.sensorKJ   = sensorKJ;
    R.sensorOK   = sensorOK;
    R.hMar       = S25.hMar;
    R.hJun       = S25.hJun;
    R.ganhoMar   = S25.ganhoMar;
    R.ganhoJun   = S25.ganhoJun;
    R.ganho24Mar = S24.ganhoMar;
    R.ganho24Jun = S24.ganhoJun;
    R.robMar     = robMar;
    R.robJun     = robJun;
    R.fracClaro  = fracClaro;
    R.score      = score;
    resultados{end+1} = R; %#ok<SAGROW>

    fprintf('  %s %-28s sensor=%5.0f kJ %s | ganho mar=%+5.1f%% jun=%+5.1f%% | score=%.1f\n', ...
        cod, nomeEst, sensorKJ, ternario(sensorOK,'OK ','RUIM'), ...
        S25.ganhoMar, S25.ganhoJun, score);
end

%% ---- Monta tabela e ordena por score ----
n = numel(resultados);
if n == 0
    error('Nenhuma estacao processada. Confira se as pastas 2024\\ e 2025\\ existem na pasta TCC.');
end

cod=strings(n,1); nome=strings(n,1); uf=strings(n,1);
lat=zeros(n,1); sensorKJ=zeros(n,1); sensorOK=false(n,1);
hMar=zeros(n,1); hJun=zeros(n,1);
gMar=zeros(n,1); gJun=zeros(n,1); g24Mar=zeros(n,1); g24Jun=zeros(n,1);
robMar=zeros(n,1); robJun=zeros(n,1); fracClaro=zeros(n,1); score=zeros(n,1);
for i=1:n
    R=resultados{i};
    cod(i)=R.cod; nome(i)=string(R.nome); uf(i)=string(R.uf);
    lat(i)=R.lat; sensorKJ(i)=R.sensorKJ; sensorOK(i)=R.sensorOK;
    hMar(i)=R.hMar; hJun(i)=R.hJun;
    gMar(i)=R.ganhoMar; gJun(i)=R.ganhoJun; g24Mar(i)=R.ganho24Mar; g24Jun(i)=R.ganho24Jun;
    robMar(i)=R.robMar; robJun(i)=R.robJun; fracClaro(i)=R.fracClaro; score(i)=R.score;
end

T = table(cod,nome,uf,lat,sensorKJ,sensorOK,hMar,hJun,gMar,gJun,g24Mar,g24Jun,robMar,robJun,fracClaro,score);
T = sortrows(T,'score','descend');

fprintf('\n========================= RANKING (top 15) =========================\n');
disp(T(1:min(15,height(T)), {'cod','nome','uf','lat','sensorKJ','sensorOK','gMar','gJun','fracClaro','score'}));

writetable(T, 'ranking_estacoes_NE.csv');
fprintf('\nRanking completo salvo em: ranking_estacoes_NE.csv\n');
fprintf('SP (Interlagos A771) de referencia: ganho mar +21%%, jun +13%%.\n');
fprintf('Quanto MAIOR a fracClaro e o ganho, mais o tracker se justifica (melhor contraste com SP).\n');

%% =====================================================================
%  FUNCOES AUXILIARES
%% =====================================================================
function cod = extrai_codigo(nome)
    % pega o token Axxx ou Bxxx ou Fxxx do nome do arquivo
    tok = regexp(nome, '_([A-F]\d{3})_', 'tokens', 'once');
    if isempty(tok), cod=''; else, cod=tok{1}; end
end

function uf = extrai_uf(nome)
    tok = regexp(nome, '^INMET_[A-Z]+_([A-Z]{2})_', 'tokens', 'once');
    if isempty(tok), uf=''; else, uf=tok{1}; end
end

function [nomeEst, lat] = le_cabecalho(arquivo)
    nomeEst = ''; lat = NaN;
    fid = fopen(arquivo,'r','n','latin1');
    if fid<0, return; end
    for i=1:8
        L = fgetl(fid);
        if ~ischar(L), break; end
        if startsWith(L,'ESTACAO')
            p=strsplit(L,';'); if numel(p)>=2, nomeEst=strtrim(p{2}); end
        elseif startsWith(L,'LATITUDE')
            p=strsplit(L,';'); if numel(p)>=2, lat=str2double(strrep(strtrim(p{2}),',','.')); end
        end
    end
    fclose(fid);
end

function S = processa_estacao(arquivo, lat, incl, albedo, azfix, coefT, Tref, NOCT, kt_claro, kt_nublado)
    % Le CSV INMET e simula fixo vs 1-eixo para marco e junho.
    fid = fopen(arquivo,'r','n','latin1');
    raw = textscan(fid, '%s', 'Delimiter','\n', 'HeaderLines', 8);
    fclose(fid);
    linhas = raw{1};
    if isempty(linhas), error('vazio'); end
    cab = strsplit(linhas{1}, ';');
    ic_r = find(contains(upper(cab),'RADIACAO'), 1);
    ic_t = find(contains(upper(cab),'TEMPERATURA DO AR'), 1);
    if isempty(ic_r), error('sem coluna radiacao'); end

    EfMar=0; EtMar=0; EfJun=0; EtJun=0;
    hMar=0; hJun=0; nClaroMar=0; nClaroJun=0;
    radMeioMar=[]; radMeioJun=[];

    for i=2:numel(linhas)
        p = strsplit(linhas{i}, ';', 'CollapseDelimiters', false);
        if numel(p) < ic_r, continue; end
        ds = regexprep(p{1}, '[^0-9]', '');
        if numel(ds)~=8, continue; end
        mm = str2double(ds(5:6));
        if mm~=3 && mm~=6, continue; end
        yy = str2double(ds(1:4)); dd = str2double(ds(7:8));
        hs = regexprep(p{2}, '[^0-9]', '');
        if isempty(hs), continue; end
        hu = str2double(hs(1:2));        % hora UTC
        hb = mod(hu-3, 24);              % hora Brasilia

        rad = str2double(strrep(strtrim(p{ic_r}),',','.'));
        if isnan(rad) || rad <= -9999, rad = 0; end
        GHI = max(rad/3.6, 0);           % kJ/m2 -> W/m2
        if GHI <= 0, continue; end

        if ~isempty(ic_t)
            Tamb = str2double(strrep(strtrim(p{ic_t}),',','.'));
            if isnan(Tamb) || Tamb<=-9999, Tamb = 20; end
        else
            Tamb = 20;
        end

        doy = dia_do_ano(yy,mm,dd);
        decl = -23.45*cosd(360/365*(doy+10));
        ah = 15*(hb-12);
        sinEl = sind(lat)*sind(decl)+cosd(lat)*cosd(decl)*cosd(ah);
        el = asind(max(min(sinEl,1),-1));
        if el <= 0, continue; end
        zen = 90 - el;

        cosArg = (sind(el)*sind(lat)-sind(decl))/(cosd(el)*cosd(lat));
        azi = acosd(max(min(cosArg,1),-1));
        if ah > 0, azi = 360 - azi; end

        I0 = 1367*(1+0.033*cosd(360*doy/365));
        I0h = I0*cosd(zen);
        Kt = 0; if I0h>0, Kt = min(max(GHI/I0h,0),1); end

        % Fracao difusa (Erbs)
        if Kt <= 0.22
            fd = 1 - 0.09*Kt;
        elseif Kt <= 0.80
            fd = 0.9511 - 0.1604*Kt + 4.388*Kt^2 - 16.638*Kt^3 + 12.336*Kt^4;
        else
            fd = 0.165;
        end
        DHI = fd*GHI;
        DNI = min(max((GHI-DHI)/max(cosd(zen),0.05),0),1100);

        % POA fixo
        caoi = max(cosd(zen)*cosd(incl)+sind(zen)*sind(incl)*cosd(azi-azfix),0);
        POAf = DNI*caoi + DHI*(1+cosd(incl))/2 + GHI*albedo*(1-cosd(incl))/2;

        % POA 1 eixo N-S (rotacao limitada a +-60)
        rot = atand( sind(azi-180) / max(tand(el),1e-6) );
        rot = max(min(rot,60),-60);
        inclt = abs(rot);
        caoit = sqrt(max(cosd(zen)^2 + (sind(zen)*sind(azi-180))^2, 0));
        POAt = DNI*caoit + DHI*(1+cosd(inclt))/2 + GHI*albedo*(1-cosd(inclt))/2;

        ef = potencia(POAf,Tamb,NOCT,Tref,coefT);
        et = potencia(POAt,Tamb,NOCT,Tref,coefT);

        if mm==3
            EfMar=EfMar+ef; EtMar=EtMar+et; hMar=hMar+1;
            if Kt>=kt_claro, nClaroMar=nClaroMar+1; end
            if hb>=11 && hb<=13, radMeioMar(end+1)=rad; end %#ok<AGROW>
        else
            EfJun=EfJun+ef; EtJun=EtJun+et; hJun=hJun+1;
            if Kt>=kt_claro, nClaroJun=nClaroJun+1; end
            if hb>=11 && hb<=13, radMeioJun(end+1)=rad; end %#ok<AGROW>
        end
    end

    S.hMar = hMar; S.hJun = hJun;
    S.nClaroMar = nClaroMar; S.nClaroJun = nClaroJun;
    S.ganhoMar = NaN; if EfMar>0, S.ganhoMar = (EtMar/EfMar-1)*100; end
    S.ganhoJun = NaN; if EfJun>0, S.ganhoJun = (EtJun/EfJun-1)*100; end
    S.radMeioMar = mean(radMeioMar,'omitnan'); if isnan(S.radMeioMar), S.radMeioMar=0; end
    S.radMeioJun = mean(radMeioJun,'omitnan'); if isnan(S.radMeioJun), S.radMeioJun=0; end
end

function P = potencia(POA,Tamb,NOCT,Tref,coefT)
    if POA<=0, P=0; return; end
    Tcel = Tamb + (POA/800)*(NOCT-20);
    P = max((POA/1000)*(1+(Tcel-Tref)*coefT)*0.95, 0);
end

function d = dia_do_ano(yy,mm,dd)
    cum = [0 31 59 90 120 151 181 212 243 273 304 334];
    bissexto = (mod(yy,4)==0 && mod(yy,100)~=0) || mod(yy,400)==0;
    d = cum(mm) + dd;
    if bissexto && mm>2, d = d + 1; end
end

function s = ternario(cond, a, b)
    if cond, s=a; else, s=b; end
end

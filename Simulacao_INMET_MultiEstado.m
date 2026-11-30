% =========================================================================
% SIMULACAO INMET - MULTI-ESTADO + ANALISE DE SENSIBILIDADE
% Estados: Sao Paulo (A771) e Guanambi-BA (A426)
% Meses: Marco e Junho, separados por faixa de Kt
%
% Responde ao avaliador:
%   - Item 1: janela mensal (Mar/Jun), nao 8760h
%   - Item 2: Kt real do INMET (sol medido = "gemeo digital")
%   - Item 4: apenas 1 eixo (HSAT)
%   - Item 8: comparacao SP (nublado, sudeste) x BA (semiarido, ensolarado)
%
% VARIACOES (analise de sensibilidade):
%   A) Limiar de Kt do hibrido: 0.30 / 0.40 / 0.50
%   B) Inclinacao do painel fixo: varre de 0 a 30 graus
%   C) Comparacao entre anos: rode trocando o CSV (2024 vs 2025)
%
% COMO USAR:
%   - Coloque os CSVs do INMET na pasta. O script acha SP (A771) e BA (A426)
%     automaticamente pelo nome. Rode. Cada estado gera seus blocos.
% =========================================================================
clear; clc; close all;

%% CONFIG DE ESTADOS (lat/long para o calculo solar)
estados = struct( ...
  'nome', {'SAO PAULO', 'GUANAMBI-BA'}, ...
  'tag',  {'A771',      'A426'}, ...
  'lat',  {-23.72,      -14.21}, ...
  'lon',  {-46.67,      -42.75}, ...
  'incl_otima', {23.5,  13.0} );   % inclinacao ~ latitude

% Parametros gerais
g.albedo=0.2; g.azimuth_fixo=180; g.coef_temp=-0.004; g.temp_ref=25; g.NOCT=45;
g.kt_thresholds = [0.30 0.40 0.50];     % VARIACAO A
g.inclinacoes   = [0 10 13 20 23.5 30]; % VARIACAO B

%% LOCALIZA CSVs
csvs = [dir(fullfile(pwd,'*.CSV')); dir(fullfile(pwd,'*.csv'))];

for e = 1:numel(estados)
    est = estados(e);
    arq='';
    for k=1:numel(csvs)
        if contains(upper(csvs(k).name), est.tag)
            arq=csvs(k).name; break;
        end
    end
    if isempty(arq)
        fprintf('\n[%s] CSV (%s) nao encontrado na pasta. Pulei.\n', est.nome, est.tag);
        continue;
    end
    fprintf('\n################ ESTADO: %s (%s) ################\n', est.nome, arq);

    [GHI_h,Tmp_h,doy_h,hbr_h,mes_h] = ler_inmet(arq);

    % ----- VARIACAO B: varredura de inclinacao -----
    fprintf('\n--- VARIACAO B: inclinacao do fixo (energia mensal kWh/kWp) ---\n');
    fprintf('%-6s', 'Incl');
    for m=[3 6], fprintf('%12s', sprintf('Fixo-%d',m)); end
    fprintf('\n');
    for inc = g.inclinacoes
        fprintf('%-6.1f', inc);
        for m=[3 6]
            E = energia_mes(GHI_h,Tmp_h,doy_h,hbr_h,mes_h,m,est,g,inc,'fixo',0.4);
            fprintf('%12.2f', E);
        end
        fprintf('\n');
    end

    % ----- VARIACAO A: limiar de Kt do hibrido -----
    fprintf('\n--- VARIACAO A: limiar Kt do hibrido (ganho%% vs tracker) ---\n');
    fprintf('%-8s %12s %12s\n','Limiar','Mar Hib%','Jun Hib%');
    for kt = g.kt_thresholds
        Etr_m = energia_mes(GHI_h,Tmp_h,doy_h,hbr_h,mes_h,3,est,g,est.incl_otima,'track',kt);
        Ehi_m = energia_mes(GHI_h,Tmp_h,doy_h,hbr_h,mes_h,3,est,g,est.incl_otima,'hibrido',kt);
        Etr_j = energia_mes(GHI_h,Tmp_h,doy_h,hbr_h,mes_h,6,est,g,est.incl_otima,'track',kt);
        Ehi_j = energia_mes(GHI_h,Tmp_h,doy_h,hbr_h,mes_h,6,est,g,est.incl_otima,'hibrido',kt);
        fprintf('%-8.2f %12.2f %12.2f\n', kt, (Ehi_m/Etr_m-1)*100, (Ehi_j/Etr_j-1)*100);
    end

    % ----- TABELA PRINCIPAL por faixa de Kt -----
    for m=[3 6]
        tabela_faixas(GHI_h,Tmp_h,doy_h,hbr_h,mes_h,m,est,g);
    end
end

fprintf('\n(Concluido. Para comparar ANOS, troque o CSV pelo de outro ano e rode de novo.)\n');

% =========================== FUNCOES ====================================
function [GHI,Tmp,doy,hbr,mes] = ler_inmet(arq)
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
    n=numel(L)-hdr; GHI=nan(n,1);Tmp=nan(n,1);doy=nan(n,1);hbr=nan(n,1);mes=nan(n,1); c=0;
    for i=hdr+1:numel(L)
        p=strsplit(L{i},';'); if numel(p)<ic_r, continue; end; c=c+1;
        r=str2double(strrep(p{ic_r},',','.')); if isnan(r)||r<=-9999, r=0; else, r=r/3.6; end
        GHI(c)=max(r,0);
        if ~isempty(ic_t)&&numel(p)>=ic_t, tt=str2double(strrep(p{ic_t},',','.')); if tt<=-9999,tt=NaN; end; Tmp(c)=tt; end
        ds=regexprep(p{ic_d},'[^0-9]','');
        if numel(ds)==8
            if str2double(ds(1:4))>1900, yy=str2double(ds(1:4));mm=str2double(ds(5:6));dd=str2double(ds(7:8));
            else, dd=str2double(ds(1:2));mm=str2double(ds(3:4));yy=str2double(ds(5:8)); end
            doy(c)=day(datetime(yy,mm,dd),'dayofyear'); mes(c)=mm;
        end
        hs=regexprep(p{ic_h},'[^0-9]',''); hu=str2double(hs(1:min(2,end))); hbr(c)=mod(hu-3,24);
    end
    GHI=GHI(1:c);Tmp=Tmp(1:c);doy=doy(1:c);hbr=hbr(1:c);mes=mes(1:c);
    Tmp(isnan(Tmp))=20;
end

function E = energia_mes(GHI_h,Tmp_h,doy_h,hbr_h,mes_h,m,est,g,incl,modo,ktthr)
    sel=find(mes_h==m); E=0;
    for ii=1:numel(sel)
        i=sel(ii);
        [ef,et,eh]=hora(GHI_h(i),Tmp_h(i),doy_h(i),hbr_h(i),est,g,incl,ktthr);
        switch modo
            case 'fixo', E=E+ef;
            case 'track', E=E+et;
            case 'hibrido', E=E+eh;
        end
    end
end

function tabela_faixas(GHI_h,Tmp_h,doy_h,hbr_h,mes_h,m,est,g)
    sel=find(mes_h==m); n=numel(sel);
    Ef=zeros(n,1);Et=zeros(n,1);Eh=zeros(n,1);Kt=zeros(n,1);
    for ii=1:n
        i=sel(ii);
        [ef,et,eh,kt]=hora(GHI_h(i),Tmp_h(i),doy_h(i),hbr_h(i),est,g,est.incl_otima,0.4);
        Ef(ii)=ef;Et(ii)=et;Eh(ii)=eh;Kt(ii)=kt;
    end
    sol=Kt>0; fl=sol&Kt>=0.65; fp=sol&Kt>=0.35&Kt<0.65; fe=sol&Kt<0.35;
    nm=containers.Map({3,6},{'MARCO','JUNHO'});
    lin=@(idx)[nnz(idx),sum(Ef(idx)),sum(Et(idx)),(sum(Et(idx))/max(sum(Ef(idx)),eps)-1)*100];
    fprintf('\n=== %s | %s (incl %.1f) | %d h, %d com sol ===\n',est.nome,nm(m),est.incl_otima,n,nnz(sol));
    fprintf('%-22s %7s %12s %12s %8s\n','Condicao','Horas','Fixo','Track','Ganho%');
    L=lin(fl);fprintf('%-22s %7d %12.2f %12.2f %8.1f\n','CLARO (>=0.65)',L(1),L(2),L(3),L(4));
    L=lin(fp);fprintf('%-22s %7d %12.2f %12.2f %8.1f\n','Parcial',L(1),L(2),L(3),L(4));
    L=lin(fe);fprintf('%-22s %7d %12.2f %12.2f %8.1f\n','NUBLADO (<0.35)',L(1),L(2),L(3),L(4));
    fprintf('TOTAL: Fixo %.2f | 1eixo %.2f (%+.1f%%) | Hibrido %.2f (vs track %+.2f%%)\n',...
        sum(Ef),sum(Et),(sum(Et)/sum(Ef)-1)*100,sum(Eh),(sum(Eh)/sum(Et)-1)*100);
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

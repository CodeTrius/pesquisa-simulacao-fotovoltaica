% =========================================================================
% SIMULACAO MENSAL POR CONDICAO DE CEU - SAO PAULO
% MARCO e JUNHO processados SEPARADAMENTE, cada um dividido por faixa de Kt
%
% Responde ao avaliador:
%   - Item 1: janela reduzida a meses (Marco e Junho), nao 8760h
%   - Item 4: apenas rastreador de 1 eixo (HSAT). Sem 2 eixos.
%   - Item 2 ("porque Kt?"): Kt calculado hora a hora, usado para
%     classificar o ceu (claro/parcial/encoberto) e acionar o hibrido.
%
% DEFINICOES (conforme combinado):
%   - Cada cenario = MES INTEIRO (soma de energia do periodo)
%   - "Claro"    = horas com Kt >= 0.65
%   - "Nublado"  = horas com Kt <  0.35  (encoberto)
%   - "Parcial"  = 0.35 <= Kt < 0.65     (mostrado tambem, para completar)
%
% Resultado: para CADA mes, uma tabela por faixa de Kt + totais do mes.
%
% CALIBRACAO (opcional, INMET):
%   Ajuste cal.ghi_max e cal.nebulos por mes com dados reais de SP.
%   Marco = mais claro; Junho = inverno paulistano, mais nublado.
% =========================================================================
clear; clc; close all;
rng(123);

%% 1. PARAMETROS
p.latitude = -23.55;       % Sao Paulo
p.longitude = -46.63;
p.albedo = 0.2;
p.inclinacao_fixo = 23.5;
p.azimuth_fixo = 180;
p.potencia_pico_kw = 1;    % normalizado 1 kWp
p.coef_temp = -0.004;
p.temp_ref = 25;
p.kt_threshold = 0.4;      % limiar do hibrido

meses = [3 6];             % Marco e Junho (processados separadamente)
nome_mes = containers.Map({3,6}, {'MARCO','JUNHO'});

% Calibracao mensal (ajuste com INMET se desejar)
cal.ghi_max  = containers.Map({3,6}, {950, 780});   % W/m2 pico
cal.nebulos  = containers.Map({3,6}, {0.35, 0.55}); % fracao difusa media

dias_por_mes = [31 28 31 30 31 30 31 31 30 31 30 31];
inicio_dia   = cumsum([1 dias_por_mes(1:end-1)]);

%% 2. LOOP PRINCIPAL: UM MES POR VEZ
for m = meses
    % --- monta as horas SO deste mes ---
    d0 = inicio_dia(m);
    dias = d0:(d0 + dias_por_mes(m) - 1);
    horas_idx = []; hora_dia = [];
    for d = dias
        horas_idx = [horas_idx, repmat(d,1,24)];
        hora_dia  = [hora_dia, 0:23];
    end
    N = numel(horas_idx);

    % --- gera GHI e Temp deste mes ---
    GHI = zeros(N,1); TempAmb = zeros(N,1);
    for i = 1:N
        h = hora_dia(i); d = horas_idx(i);
        fator_dia = sind(180*(h-6)/12);
        if fator_dia > 0
            GHI(i) = cal.ghi_max(m) * fator_dia;
            GHI(i) = GHI(i) * (1 - cal.nebulos(m)*rand());
        end
        if GHI(i) < 0, GHI(i) = 0; end
        TempAmb(i) = 25 - 5*cosd(360/365*(d-180)) - 4*cosd(360*(h-14)/24);
    end

    % --- simulacao hora a hora ---
    E_fixo = zeros(N,1); E_track = zeros(N,1); E_hib = zeros(N,1); Kt = zeros(N,1);
    for i = 1:N
        d = horas_idx(i); h = hora_dia(i);
        declinacao = -23.45*cosd(360/365*(d+10));
        ah = 15*(h-12);
        elev = asind(sind(p.latitude)*sind(declinacao) + ...
                     cosd(p.latitude)*cosd(declinacao)*cosd(ah));
        if elev <= 0, continue; end
        zen = 90 - elev;
        azi = acosd((sind(elev)*sind(p.latitude) - sind(declinacao)) / ...
                    (cosd(elev)*cosd(p.latitude)));
        if ah > 0, azi = 360 - azi; end

        I0  = 1367*(1 + 0.033*cosd(360*d/365));
        I0h = I0*cosd(zen);
        if I0h > 0, Kt(i) = GHI(i)/I0h; end
        Kt(i) = min(max(Kt(i),0),1);

        if Kt(i) > 0
            if Kt(i) <= 0.22
                fd = 1.0 - 0.09*Kt(i);
            elseif Kt(i) <= 0.80
                fd = 0.9511 - 0.1604*Kt(i) + 4.388*Kt(i)^2 - 16.638*Kt(i)^3 + 12.336*Kt(i)^4;
            else
                fd = 0.165;
            end
            DHI = fd*GHI(i);
            DNI = (GHI(i)-DHI)/max(cosd(zen),0.05);
            DNI = min(max(DNI,0), 1100);
        else
            DHI = 0; DNI = 0;
        end

        % Fixo
        caoi = cosd(zen)*cosd(p.inclinacao_fixo) + ...
               sind(zen)*sind(p.inclinacao_fixo)*cosd(azi-p.azimuth_fixo);
        caoi = max(caoi,0);
        POA_fixo = DNI*caoi + DHI*(1+cosd(p.inclinacao_fixo))/2 + ...
                   GHI(i)*p.albedo*(1-cosd(p.inclinacao_fixo))/2;

        % Rastreador 1 eixo horizontal (HSAT)
        rot = atand(sind(azi-180)/max(tand(elev),1e-6));
        rot = max(min(rot,60),-60);
        caoi_t = sqrt(max(cosd(zen)^2 + (sind(zen)*sind(azi-180))^2,0));
        incl_t = abs(rot);
        POA_track = DNI*caoi_t + DHI*(1+cosd(incl_t))/2 + ...
                    GHI(i)*p.albedo*(1-cosd(incl_t))/2;

        % Hibrido
        if Kt(i) < p.kt_threshold
            POA_hib = DNI*cosd(zen) + DHI;
        else
            POA_hib = POA_track;
        end

        E_fixo(i)  = pot(p, POA_fixo,  TempAmb(i));
        E_track(i) = pot(p, POA_track, TempAmb(i));
        E_hib(i)   = pot(p, POA_hib,   TempAmb(i));
    end

    % --- agregacao por faixa de Kt (so horas com sol) ---
    sol = Kt > 0;
    fx.limpo = sol & Kt>=0.65;
    fx.parc  = sol & Kt>=0.35 & Kt<0.65;
    fx.enc   = sol & Kt<0.35;

    linha = @(idx) [nnz(idx), sum(E_fixo(idx)), sum(E_track(idx)), ...
                    (sum(E_track(idx))/max(sum(E_fixo(idx)),eps)-1)*100];

    fprintf('\n=====================================================================\n');
    fprintf('  MES: %s  (Sao Paulo)  |  %d horas no mes\n', nome_mes(m), N);
    fprintf('=====================================================================\n');
    fprintf('%-24s %7s %14s %16s %9s\n','Condicao de Ceu','Horas','Fixo(kWh/kWp)','Track(kWh/kWp)','Ganho%');
    fprintf('---------------------------------------------------------------------\n');
    L = linha(fx.limpo); fprintf('%-24s %7d %14.2f %16.2f %9.1f\n','CLARO (Kt>=0.65)',L(1),L(2),L(3),L(4));
    L = linha(fx.parc);  fprintf('%-24s %7d %14.2f %16.2f %9.1f\n','Parcial (0.35-0.65)',L(1),L(2),L(3),L(4));
    L = linha(fx.enc);   fprintf('%-24s %7d %14.2f %16.2f %9.1f\n','NUBLADO (Kt<0.35)',L(1),L(2),L(3),L(4));
    fprintf('---------------------------------------------------------------------\n');

    Ef = sum(E_fixo); Et = sum(E_track); Eh = sum(E_hib);
    fprintf('TOTAL DO MES %s (kWh/kWp):\n', nome_mes(m));
    fprintf('   Fixo:              %.2f\n', Ef);
    fprintf('   Rastreador 1 eixo: %.2f   (ganho vs fixo: %+.1f%%)\n', Et, (Et/Ef-1)*100);
    fprintf('   Hibrido:           %.2f   (vs fixo: %+.1f%% | vs track: %+.2f%%)\n', ...
            Eh, (Eh/Ef-1)*100, (Eh/Et-1)*100);
end

fprintf('\n(Concluido. Copie os 2 blocos - MARCO e JUNHO - para montar as tabelas.)\n');

%% FUNCAO DE POTENCIA
function E = pot(p, POA, Tamb)
    if POA <= 0, E = 0; return; end
    Tcel = Tamb + (POA/800)*(45-20);
    fator = 1 + (Tcel - p.temp_ref)*p.coef_temp;
    E = p.potencia_pico_kw * (POA/1000) * fator * 0.95;
    if E < 0, E = 0; end
end

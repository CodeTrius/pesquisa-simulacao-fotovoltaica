% Dados de entrada
N = 25; % anos
r = 0.08; % taxa de desconto
d = 0.005; % degradação

% Parâmetros do sistema FIXO
CAPEX_fixo = 3800; % R$/kWp
OPEX_fixo = 0.01 * CAPEX_fixo;
E1_fixo = 1650; % kWh/kWp

% Inicialização
numerador = CAPEX_fixo;
denominador = 0;

for t = 1:N
    Et = E1_fixo * (1 - d)^(t-1);
    Ct = OPEX_fixo;
    numerador = numerador + Ct / (1 + r)^t;
    denominador = denominador + Et / (1 + r)^t;
end

LCOE_fixo = numerador / denominador;
fprintf('LCOE Sistema Fixo: R$ %.2f /kWh\n', LCOE_fixo);

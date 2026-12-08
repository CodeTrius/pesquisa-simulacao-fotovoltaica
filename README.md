# Simulação fotovoltaica com dados do INMET

Os scripts MATLAB comparam a irradiação em uma superfície fixa e em uma superfície com rastreamento solar. Os CSVs das estações estão nas pastas [2024](2024/) e [2025](2025/).

## Primeiro exemplo: São Paulo

Use [Simulacao_INMET_SP.m](Simulacao_INMET_SP.m) com a estação [Mirante de Santana, A701, em 2024](2024/INMET_SE_SP_A701_SAO%20PAULO%20-%20MIRANTE_01-01-2024_A_31-12-2024.CSV). A partir da raiz do projeto, no MATLAB:

~~~matlab
dirTrabalho = tempname;
mkdir(dirTrabalho);
copyfile('Simulacao_INMET_SP.m', dirTrabalho);
copyfile(fullfile('2024', 'INMET_SE_SP_A701*.CSV'), dirTrabalho);
cd(dirTrabalho);
Simulacao_INMET_SP
~~~

O script detecta o CSV na pasta de trabalho e compara março e junho no console. Consulte o cabeçalho do script para as unidades de radiação e o ajuste do horário.

No ensaio com a A701 em 2024, o script calculou 130,69 kWh/kWp no plano fixo e 162,76 kWh/kWp no rastreador de um eixo em março. Em junho, os valores foram 123,32 e 127,43 kWh/kWp, respectivamente.

## Limites da reprodução do exemplo A701

Na implementação atual de `Simulacao_INMET_SP.m`, valores ausentes ou negativos de GHI são substituídos por zero; temperaturas ausentes recebem 20 °C. São premissas de processamento, não medições. O deslocamento UTC−3 é aplicado à hora com módulo 24, mas o mês e o dia do ano permanecem os da data UTC original; portanto, os registros próximos da meia-noite devem ser conferidos antes de interpretar a série como calendário local. O contador de radiação válida exibido no console conta apenas valores positivos, não distingue noites válidas de lacunas.

Os valores de março e junho acima são resultados registrados da implementação original. Não foram recalculados nesta revisão. Para uma nova publicação científica, quantifique as lacunas, compare os resultados com e sem imputação e valide a convenção temporal usando os registros originais da estação. Preserve os CSVs e os resultados anteriores para comparação.

## Comparação entre estações

Execute [Varredura_Estacoes_NE.m](Varredura_Estacoes_NE.m) na raiz, onde ele encontra os diretórios dos dois anos. A varredura cruza os códigos das estações e grava [ranking_estacoes_NE.csv](ranking_estacoes_NE.csv). O arquivo publicado permite consultar o resultado antes de refazer o cálculo.

[Figura do estudo: energia por condição de céu](fig1_energia_por_ceu.png)

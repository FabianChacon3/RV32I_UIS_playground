# Auditoría de rutas críticas de temporización

## 1. Alcance y método

Se estudió la implementación del pipeline RV32I UIS con IMEM y DMEM síncronas de 64 KiB cada una, incluyendo las excepciones e interrupciones de modo máquina. La configuración base utiliza `EARLY_BRANCH=0`. La variante con `EARLY_BRANCH=1` permite valorar el efecto de resolver saltos en D. Como contexto se incluyeron el monociclo con BRAM e Ibex de tres etapas, ya caracterizados sobre el mismo dispositivo.

El análisis utiliza informes de Vivado 2024.2 posteriores al ruteo, sobre el Artix-7 XC7A35T en encapsulado CPG236, grado de velocidad -1 (`xc7a35tcpg236-1`). El reloj objetivo tiene un período de 15 ns (66,67 MHz). Las entradas y salidas tienen retardos de 0 a 2 ns respecto al reloj. Las implementaciones se analizaron en los corners lento y rápido. El informe `report_timing_summary -check_timing_verbose` de ambas variantes del pipeline registra cero puntos internos sin restricciones, cero registros sin reloj y cero puertos sin retardo de entrada o salida.

Las cifras proceden de cuatro archivos originales de Vivado, comprobados contra sus manifiestos SHA-256. Se extrajeron las diez rutas globales y las diez rutas internas peor clasificadas por cada configuración. Las dos listas pueden contener las mismas rutas. Se preparó además una repetición del ruteo del pipeline base con informes independientes según el bloque de destino, para observar las rutas que pueden convertirse en limitantes cuando se corrija el camino principal.

- [Rutas extraídas de los informes originales](Resultados/rutas_archivadas.csv)
- [Pipeline base](../optimizacion/Resultados/pipeline_bram/informes.zip)
- [Pipeline anticipado](../saltos/Resultados/sintesis_bram/informes.zip)
- [Monociclo con BRAM](../optimizacion/Resultados/mono_bram/informes.zip)
- [Ibex de tres etapas](../optimizacion/Resultados/ibex3_sistema/informes.zip)

## 2. Estado de temporización

| Configuración | WNS global (ns) | TNS (ns) | Endpoints setup en violación | WHS (ns) | Frecuencia interna estimada (MHz) |
| --- | ---: | ---: | ---: | ---: | ---: |
| Pipeline base | -1,027 | -74,959 | 213 | +0,029 | 62,395 |
| Pipeline anticipado | -1,095 | -108,989 | 225 | +0,068 | 62,131 |
| Monociclo BRAM | -8,073 | -1.409,526 | 672 | +0,076 | 51,682 |
| Ibex 3 etapas | -0,665 | -34,473 | 161 | -0,040 | 63,837 |

WNS expresa el menor margen de setup y TNS la suma de los márgenes negativos de los endpoints afectados. WHS expresa el menor margen de hold. El pipeline cumple hold en ambas variantes, pero todavía requiere reducir el camino dominante para alcanzar los 15 ns. El monociclo tiene un WNS interno de -4,349 ns y su peor ruta global termina en una salida. El WHS negativo de Ibex limita la comparación de frecuencia como indicador aislado de setup.

La frecuencia interna se estima con 1.000 dividido por el período objetivo menos el WNS interno. Las cifras constituyen estimaciones de implementación FPGA. La placa, los estándares eléctricos y la asignación física de pines se definirán cuando exista un montaje de hardware.

## 3. Localización del camino dominante

### 3.1 Pipeline base

El peor camino parte de `instrM_reg[9]/C` y llega a `imem/my_ram3/synchronous.collision_reg/D`. El bit 9 de la instrucción en M pertenece a `rdM`. Su valor participa en la selección del operando reenviado a E.

| Parámetro de la ruta | Resultado |
| --- | ---: |
| Slack | -1,027 ns |
| Retardo de datos | 15,915 ns |
| Retardo de lógica | 5,545 ns |
| Retardo de interconexión | 10,370 ns |
| Fracción de interconexión | 65,16 % |
| Niveles de lógica | 28 |

El informe `reg_to_reg.rpt` muestra el siguiente recorrido mediante los nombres de señales de la netlist:

```mermaid
flowchart LR
    M["M: rdM"] --> H["Hazard Unit y mux de forwarding"]
    H --> B["srcBreg / alu.B"]
    B --> ALU["Sumador/restador y selección de ALU"]
    ALU --> Z["Zero"]
    Z --> TR["Decisión de salto, excepción y prioridad"]
    TR --> RA["Selección de PC / IMEM.RA"]
    RA --> COL["Comparación de colisión y registro"]
    RA --> RAM["Entrada de dirección BRAM"]
```

El retardo se puede descomponer utilizando las marcas acumuladas del informe. El flanco llega al registro de origen a 4,547 ns, el dato llega a la entrada B de la ALU a 8,860 ns y la señal Zero a 15,284 ns. La dirección de lectura llega a IMEM a 18,847 ns y el registro de colisión recibe el dato a 20,461 ns.

| Tramo consecutivo | Retardo aproximado (ns) |
| --- | ---: |
| Flanco de M hasta la entrada B de ALU | 4,313 |
| Entrada B de ALU hasta Zero | 6,424 |
| Zero hasta IMEM.RA | 3,563 |
| IMEM.RA hasta el registro de colisión | 1,614 |
| Total | 15,914 |

Los tramos incluyen la lógica y las interconexiones entre puntos observados. Su suma difiere 0,001 ns del total por redondeo. No representan un presupuesto independiente para cada módulo.

Las otras nueve peores rutas internas parten del mismo registro y terminan en entradas de dirección BRAM de IMEM. Sus márgenes oscilan entre -0,752 y -0,634 ns. Todas las diez atraviesan la señal Zero de la ALU y las interconexiones representan en promedio un 71,44 % del retardo. La coincidencia de origen y recorrido acota el problema a una familia de caminos, repetida por la distribución del PC a varios bancos y pines de IMEM.

### 3.2 Variante con salto anticipado

Las diez peores rutas internas parten de `instrW_reg[11]/C`, también un bit del registro destino. Las diez atraviesan Zero y `earlyRedirectD`. Nueve terminan en entradas de la BRAM de instrucciones y una en el registro de colisión.

| Parámetro de la ruta principal | Resultado |
| --- | ---: |
| Slack | -1,095 ns |
| Retardo de datos | 15,429 ns |
| Retardo de lógica | 3,664 ns |
| Retardo de interconexión | 11,765 ns |
| Niveles de lógica | 20 |
| Fracción de interconexión | 76,25 % |

La comparación muestra un menor número de niveles, pero mayor retardo de conexión y un WNS ligeramente inferior. El camino pasa por la decisión antigua de E antes de habilitar la redirección de D, debido a la prioridad de excepciones y saltos más antiguos. Por tanto, la anticipación de D conserva la dependencia de la ruta de E.

![Descomposición de los retardos de las peores rutas internas](Resultados/retardo_interno.png)

La mejora del CPI agregado de 1,221 a 1,210 tampoco compensa el aumento de área del 16,31 % para una configuración generalista. La referencia para optimizaciones siguientes será el pipeline base.

## 4. Diagnóstico en el RTL

### 4.1 Condición de salto dependiente de la ALU completa

En [alu_top.v](../../core/monociclo/alu_top.v) se comparte el sumador/restador de 33 bits entre las operaciones aritméticas y las comparaciones. El resultado atraviesa una selección de ocho operaciones, y luego Zero se obtiene mediante una reducción de todos los bits de Result. En [RV32I_Pipe.v](../../core/pipeline/RV32I_Pipe.v), `transferE = jumpE || (branchE && !zeroE) || mretE` utiliza ese Zero para calcular la transferencia de control. La comparación de branches soporta seis condiciones y utiliza solamente un bit del resultado de la ALU.

La implementación actual economiza lógica aritmética, a costa de encadenar la selección de operandos, la resta, la selección de resultado y la reducción de Zero antes de decidir el PC. El camino observado atraviesa siete primitives CARRY4 en el recorrido hacia Zero. La condición de branch es una señal con función propia que puede calcularse con los operandos reenviados, evitando parte de esta cadena.

### 4.2 Reenvío de operandos entre etapas

[Hazard_Unit.v](../../core/pipeline/Hazard_Unit.v) compara el índice de destino de M y W con los dos índices fuente de E. La prioridad se materializa mediante selectores codificados y los multiplexores `srcA` y `srcBreg`. La ruta comienza antes de esos multiplexores y recorre hasta 4,313 ns desde el flanco de M hasta la entrada B, incluyendo clock-to-Q.

La lógica debe preservar el valor más reciente de M sobre W, la supresión de escrituras a x0 y la burbuja load-use. Es candidata a simplificación si una comparación de branch directa deja el reenvío como limitante.

### 4.3 Prioridad de excepciones y selección del PC

En el pipeline, `faultM` tiene prioridad sobre `trapE` y ambas sobre las transferencias tomadas. `targetE` selecciona el valor relativo, el resultado de JALR o el PC de retorno de MRET. `exceptionE` valida la alineación del destino. Después se selecciona `fetchAddress`, que alimenta las direcciones de BRAM en el mismo ciclo porque la lectura de IMEM es síncrona.

La ruta de la condición de branch hasta IMEM ocupa aproximadamente 3,563 ns en el camino base observado. La ruta incluye control de excepciones y selección del siguiente PC. El objetivo de una optimización es reducir el número de decisiones encadenadas, manteniendo la prioridad y el descarte preciso de instrucciones.

El informe contiene nombres jerárquicos como `csrs/alu_i_102` y `csrs/imem_i_124` debido a la reconstrucción jerárquica de Vivado. Las señales y primitivas del recorrido identifican la función implementada. La aparición de esos nombres, por sí sola, es insuficiente para atribuir el retraso a la lectura o escritura de los registros CSR.

### 4.4 Comparación de colisión de IMEM

[My_memory.v](../../core/monociclo/My_memory.v) registra `collision <= WE && A == RA` para devolver el dato recién escrito cuando ambas direcciones coinciden. [Instruction_memory.v](../../core/monociclo/Instruction_memory.v) instancia cuatro bancos de bytes con la misma dirección de palabra. La comparación de colisión queda al final de una ruta que ya contiene el cálculo completo del PC.

El uso desde el pipeline ofrece una oportunidad específica. Durante la carga sin reset, `fetchAddress = pcF + 4` y la dirección de escritura es `pcF`. Durante reset, la dirección de lectura es cero. Se puede estudiar una detección de colisión basada directamente en estos estados del cargador, conservando la semántica del módulo de memoria genérico. La equivalencia debe incluir la coincidencia de reset y escritura, la validez y alineación de las direcciones y la transición desde carga hasta ejecución.

Esta optimización afecta al último tramo de la peor ruta, de 1,614 ns en la implementación base, y posiblemente a la utilización de lógica de IMEM. Los nueve caminos hacia las entradas de dirección BRAM seguirían limitando setup si se modifica únicamente la comparación de colisión. En la netlist original, el siguiente margen sería -0,752 ns. Es una estimación de prioridad, pendiente de una implementación nueva.


### 4.5 Acceso de datos y excepciones de memoria

La validación de la huella completa de un acceso utiliza el sumador de 33 bits `lastByteM` para detectar el último byte. La lógica de región comprueba límites de RAM y de MMIO, genera `faultM` y su dirección de excepción, y restringe los efectos de `storeEnable`. Este control llega también a la selección de PC por la prioridad de M.

En [Data_memory.v](../../core/monociclo/Data_memory.v), las direcciones de los cuatro bancos se calculan con incrementos para admitir accesos desalineados. La dirección de lectura viene desde `aluE` cuando se usa BRAM, y la memoria realiza reenvío por banco si hay un store simultáneo. Estas operaciones pueden dominar otros grupos de destino una vez acortada la ruta de fetch. Simplificar la validación de límites mediante comparación de bits altos y condiciones sobre los bits bajos es una alternativa a evaluar, preservando los accesos desalineados, los límites de RAM, la ventana MMIO y el desbordamiento de 32 bits.

## 5. Referencia cruzada con monociclo e Ibex

La ruta interna más lenta del monociclo BRAM parte de la salida de una BRAM de instrucciones y regresa al registro de colisión de IMEM. Atraviesa la decodificación, la lectura del banco de registros, la ALU, Zero y el cálculo del PC. Su retardo es 19,244 ns. El pipeline acorta la parte asociada al fetch inicial al intercalar registros de etapas y reduce el retardo de esta familia a 15,915 ns, aunque el reenvío añade decisiones sobre los operandos.

En Ibex de tres etapas, las diez rutas internas encontradas terminan igualmente en pines de dirección de IMEM. Su peor camino tiene WNS de -0,665 ns. La ubicación de los extremos indica una limitación de redirección de fetch en esta configuración, aun con distinta microarquitectura. Para UIS, el análisis a nivel de señal identifica específicamente el paso por Zero y la comparación adicional de colisión como candidatos.

La crítica global del monociclo acaba en `RESULT[27]`, por lo que acelerar el fetch por sí solo puede dejar la salida como limitante en ese core. El período de entrada/salida de la caracterización se mantiene para comparar ambas versiones en condiciones equivalentes.

## 6. Extracción por grupos de destino en Vivado

La nueva implementación del pipeline base reprodujo exactamente el WNS de -1,027 ns, el TNS de -74,959 ns, los 213 endpoints con violación y el WHS de +0,029 ns de la referencia archivada. Se ejecutaron `report_timing` y `get_timing_paths` seleccionando los pines de entrada de cada grupo de celdas secuenciales. Se solicitaron hasta cinco rutas a endpoints distintos por grupo, considerando las entradas D, CE, R y los pines de memoria pertinentes. Los grupos se definen por los nombres de celdas de la netlist y pueden solaparse.

| Grupo de destino | Peor slack (ns) | Retardo (ns) | Destino de la peor ruta |
| --- | ---: | ---: | --- |
| Lógica de IMEM | -1,027 | 15,915 | `collision_reg/D` |
| BRAM de IMEM | -0,752 | 15,099 | `ADDRBWRADDR[5]` |
| Lógica de DMEM | +0,376 | 14,597 | `forward_mask_reg[0]/D` |
| Registros de M | +0,468 | 13,965 | `trapValueM_reg[18]/R` |
| Registros de D | +0,674 | 14,050 | `instrD_reg[22]/CE` |
| PC de fetch | +0,704 | 13,951 | `pcF_reg[12]/CE` |
| BRAM de DMEM | +0,963 | 13,209 | `bank0_reg_3/ADDRBWRADDR[14]` |
| Registros de E | +1,545 | 13,343 | `validE_reg/D` |
| Registros de W | +5,362 | 9,539 | `resultW_reg[16]/D` |
| Registros CSR | +7,059 | 7,602 | `mcause_reg[25]/CE` |
| Banco de registros | +8,029 | 6,376 | `RAMA/WE` |

[Informe de Vivado completo y rutas por grupo](Resultados/vivado_base.zip) · [Tabla de rutas detalladas](Resultados/rutas_por_grupo.csv)

Los caminos de los grupos M, D, PC y E vuelven a pasar por Zero y la lógica de excepciones. Una optimización de la condición de branch puede mejorar también esos márgenes. En particular, la entrada R de `trapValueM` recibe el control de captura de excepción; el camino observado tiene +0,468 ns de margen. La entrada D de `validE` tiene +1,545 ns y las rutas desde D hacia los registros de operandos en E superan +8 ns de margen.

El camino de DMEM que podría convertirse en el siguiente limitante parte igualmente de `instrM_reg[9]/C`, atraviesa el reenvío y la ALU, llega a `dmem/RA[0]`, pasa por la generación de `ra0[9]` y termina en el registro de máscara de reenvío. Tiene 26 niveles, 12 CARRY4, 5,935 ns de lógica y 8,662 ns de interconexión. El margen de +0,376 ns corresponde aproximadamente a un período mínimo de 14,624 ns para ese camino en el ruteo actual, equivalente a 68,38 MHz. Es el siguiente grupo con menor margen positivo, por lo cual merece una segunda revisión tras acortar IMEM. Una alternativa es exponer la dirección aritmética de las cargas y stores antes del multiplexor general de la ALU y revisar la generación de direcciones de banco y la máscara de colisión. La admisión de accesos desalineados es parte del contrato de memoria.

La salida de la BRAM de datos hacia W dispone de +5,362 ns, y el banco de registros dispone de +8,029 ns en su peor entrada medida. Las escrituras de CSR tienen +7,059 ns. Estos datos sitúan la optimización de sus rutas de destino por detrás del control de fetch y del acceso de lectura a DMEM.

### Comprobaciones de metodología y distribución física

`report_methodology` registró 33 advertencias. TIMING-16 corresponde precisamente al camino de -1,027 ns desde M hasta la colisión de IMEM. Ambas etapas utilizan `core_clk`, el requisito es 15 ns y el skew del camino es -0,107 ns. La profundidad de lógica y la cantidad de interconexión explican el interés de una modificación arquitectónica. El informe de interacción de relojes confirma un único par core_clk a core_clk, clasificado como Clean y Timed. La evaluación de QoR obtuvo 2 sobre 5 debido a WNS y TNS, mientras utilización, reloj, congestión y restricciones obtuvieron 5. Esto orienta el trabajo hacia el retardo combinacional y su implementación física.

Las 32 advertencias SYNTH-6 señalan que Vivado no fusionó un registro de salida adicional en los bloques BRAM de IMEM y DMEM. Activar ese registro podría favorecer una ruta que nace en una BRAM, pero añade latencia si se conserva el resto de la organización actual. La ruta que limita el pipeline nace en un registro M y termina en IMEM. El margen de +5,362 ns de la lectura de DMEM hacia W indica una prioridad menor para las advertencias SYNTH-6 en el objetivo de 66,67 MHz.

El informe de fanout identifica una señal derivada de `resultSrcE` con 535 cargas, el reset con 160, `mretE` con 115 y cada bit de `rdW` con 98. También registra 97 cargas para `aluControlE[0]`. Estos valores orientan la revisión de la distribución de las señales de control. La optimización física deberá valorarse contra los informes de camino, porque el fanout por sí solo es insuficiente para identificar una violación.

### Orden recomendado antes de ampliar la ISA

| Prioridad | Candidato | Evidencia y criterio |
| --- | --- | --- |
| 1 | Condición de branch en E, antes de la selección general de ALU | Las diez peores rutas de IMEM pasan por Zero; beneficia asimismo el PC, D y el control de excepciones. |
| 2 | Detección de colisión de IMEM especializada para el cargador | El peor endpoint termina en esta comparación; el resto de los caminos hacia BRAM exige conservar el trabajo de prioridad 1. |
| 3 | Dirección de lectura y máscara de reenvío de DMEM | Es el siguiente grupo con menor margen, +0,376 ns. Se comparte parte del camino aritmético de E. |
| 4 | Reenvío, selección del PC y validación de excepciones | Revisar las rutas dominantes posteriores a las tres primeras intervenciones. |
| 5 | Registro de salida BRAM, CSR y banco de registros | Los destinos medidos disponen de varios nanosegundos de margen. Una intervención se justifica si pasan a limitar la frecuencia. |

## 7. Plan de optimización y criterio de aceptación

### Primera intervención: condición de branch en E

Implementar y comparar dos variantes RTL. La primera expone una señal de condición de branch antes del multiplexor de resultado y la reducción Zero, reutilizando la información de comparación de la ALU. La segunda calcula BEQ, BNE, BLT, BGE, BLTU y BGEU directamente sobre los operandos reenviados de E. La primera busca economía de área, mientras la segunda busca una ruta combinacional más corta. La resolución del destino continúa en E.

La equivalencia funcional debe cubrir las seis condiciones para operandos arbitrarios, incluidas las diferencias de signo, y comprobar que la instrucción se descarta ante una excepción o interrupción prioritaria. El objetivo es mejorar el WNS y reducir los niveles de la ruta dominante conservando el CPI. Los resultados de síntesis y ruteo determinarán si se justifica la lógica adicional.

### Segunda intervención: colisión de IMEM

Evaluar una detección especializada para el protocolo de carga del pipeline frente al comparador genérico A == RA. Demostrar equivalencia de lectura y escritura sobre la memoria real y verificar la secuencia de reset y carga, las direcciones límite y los datos escritos en el mismo flanco. Repetir el análisis de caminos hacia las BRAM de instrucciones.

### Tercera intervención: dirección y reenvío de DMEM

Evaluar el acceso directo al resultado de la suma para direcciones de memoria y revisar los incrementos de banco y comparaciones de colisión que alimentan la máscara de reenvío. La verificación debe cubrir cargas y stores alejados y contiguos, cruces de palabra, coincidencia de lectura y escritura y los límites de RAM y MMIO.

### Cuarta intervención: decisión y reenvío de control

Si la ruta vuelve a terminar en IMEM, inspeccionar la contribución de la selección del PC, la detección de destino desalineado y el reenvío de operandos. Evaluar un selector de operandos con habilitaciones exclusivas y una lógica de alineación de destino local, especialmente para JALR. Las decisiones de excepciones en E y M deberán conservar la prioridad original. Comparar las soluciones de forma independiente para determinar qué cambio aporta la mejora.

### Verificación de cada intervención

| Prueba | Resultado que se exige |
| --- | --- |
| Equivalencia formal de la función modificada | Demostración sobre el dominio de entradas |
| Propiedades de control, seguimiento y retiro | Mantener el paso de las tareas afectadas |
| Excepciones, memoria e IRQ | Aprobar los 39 escenarios dirigidos |
| Comparación diferencial con Spike | Coincidencia de los 66 programas y sus retiros |
| Medición de CPI | Conservar el CPI base o justificar una diferencia con la medición de rendimiento |
| Implementación con idéntico dispositivo y restricciones | Comparar WNS, TNS, WHS, LUT, registros y BRAM |

El objetivo inicial es cerrar setup a 15 ns, conservar hold positivo y mantener el equilibrio entre rendimiento y recursos que ya se alcanzó en el pipeline base. Una vez superado el objetivo, se puede repetir la implementación a un período menor y verificarlo explícitamente. La relación frecuencia/CPI permite evaluar el rendimiento de cada alternativa.

La comparación del retardo de interconexión, que domina las rutas actuales, amerita repetir la implementación con estrategias físicas alternativas cuando el RTL esté estabilizado. Es útil confirmar la consistencia de la mejora entre implementaciones, dado que los resultados actuales corresponden a una ejecución por configuración.



## 8. Reproducción

La extracción utiliza los mismos comandos de síntesis, emplazamiento y ruteo de la caracterización anterior. El checkpoint queda en la carpeta local de trabajo, excluida por Git. Desde la raíz del repositorio:

```powershell
$target = Join-Path (Get-Location) 'tests/pipeline/build/temporizacion_base'
vivado -mode batch -nojournal -nolog -source tests/temporizacion/extraer.tcl -tclargs $target
vivado -mode batch -nojournal -nolog -source tests/temporizacion/complemento.tcl -tclargs $target
python tests/temporizacion/archivar.py
python tests/temporizacion/analizar.py
```

Los informes originales de Vivado se conservan en los ZIP enlazados. [Manifiesto de fuentes y evidencia de la repetición](Resultados/base_repetido_fuentes.json).

La extracción anterior corresponde al RTL anterior a la intervención. Para reproducir exactamente esa campaña, se dispone de [las fuentes sustituidas archivadas](Resultados/rtl_previo.zip), cuyos hashes permiten comprobar la versión analizada. Las siguientes secciones documentan las intervenciones realizadas.

## 9. Intervenciones implementadas

Se incorporaron tres parámetros de configuración al pipeline, con selección explícita en los ensayos de Vivado. Los parámetros de memoria y el período objetivo son los mismos de la referencia. Cada implementación ejecutó síntesis, emplazamiento, optimización física y ruteo completos.

### 9.1 Condición de branch

Se añadió a la ALU la salida `Compare`, que expone el resultado de la comparación antes del multiplexor general. Con `BRANCH_FAST=1`, E utiliza directamente esta señal. Se implementó otra alternativa, `BRANCH_FAST=2`, que evalúa las seis condiciones de branches RV32I mediante los operandos reenviados `srcA` y `srcBreg`. La función de comparación se reutiliza para la resolución anticipada opcional en D.

Las dos alternativas conservan la lógica de destino, las prioridades de excepción y el número de burbujas. La ALU conserva su resultado y Zero para las demás operaciones. La propiedad formal comprueba que la condición empleada coincide con la condición anterior para cada branch válido.

La comparación compartida redujo de 28 a 24 niveles el peor camino y dejó un WNS de -0,338 ns. El comparador directo redujo el camino a 18 niveles, cerró setup a 15 ns y redujo el área de 1.514 a 1.502 LUT. Se eligió este último como base de las intervenciones siguientes.

### 9.2 Colisión de IMEM

La memoria genérica mantiene la comparación de direcciones de lectura y escritura. Con `FAST_IMEM=1`, las instancias de IMEM del pipeline reciben la indicación de coincidencia calculada a partir de reset y PC de carga. Durante la carga ordinaria, el PC de lectura es el siguiente al PC de escritura. Durante reset, la coincidencia se produce cuando la escritura afecta a la palabra cero. La indicación conserva la habilitación de escritura y la comprobación de dirección válida de la memoria.

La propiedad formal comprueba la equivalencia de esa indicación y la prueba de IMEM real verifica la lectura de las palabras escritas. La implementación resultante desplazó el peor endpoint del registro de colisión a una entrada de dirección BRAM. El WNS pasó de +0,094 a +0,157 ns y el peor camino se redujo de 18 a 14 niveles de lógica.

### 9.3 Dirección de lectura de DMEM

Se añadió la salida `AddressSum` de la ALU para utilizar el resultado aritmético antes de su multiplexor general. Con `FAST_DMEM=1`, la dirección de lectura síncrona de DMEM recibe esta suma. La dirección de escritura en M, la generación de direcciones de banco y el reenvío de datos escritos conservan su función. Una propiedad formal verifica que la dirección de lectura coincide con el resultado normal de ALU en las instrucciones válidas de carga y almacenamiento.

El cambio evita parte de la selección de resultado que antes alimentaba el cálculo de las direcciones de banco. En el diseño integrado el WNS ascendió a +0,832 ns. El camino dominante volvió a estar en IMEM, por la selección y validación del destino. Como setup y hold quedaron cerrados al objetivo y el área se mantuvo, se seleccionaron los tres cambios como configuración predeterminada.

### 9.4 Resultado de implementación

| Configuración | LUT | WNS (ns) | TNS (ns) | WHS (ns) | Endpoints setup en violación | Frecuencia estimada (MHz) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Base | 1.514 | -1,027 | -74,959 | +0,029 | 213 | 62,395 |
| Comparación ALU | 1.500 | -0,338 | -1,813 | +0,054 | 18 | 65,198 |
| Comparador directo | 1.502 | +0,094 | 0 | +0,073 | 0 | 67,087 |
| Directo e IMEM | 1.504 | +0,157 | 0 | +0,058 | 0 | 67,372 |
| Directo, IMEM y DMEM | 1.506 | +0,832 | 0 | +0,056 | 0 | 70,582 |

La frecuencia interna estimada mejora un 13,12 % y el área disminuye un 0,53 % respecto a la referencia. Se conservaron los 855 registros y los 32 bloques BRAM de 36 Kib. La reducción del peor retardo de datos fue de 15,915 ns a 13,492 ns. El CPI agregado se conserva en 1,221, de modo que el rendimiento estimado para el conjunto de 66 programas pasa de 51,10 a 57,81 MIPS.

El objetivo comprobado mediante análisis estático es 66,67 MHz, correspondiente al período de 15 ns. Los 70,582 MHz son una estimación obtenida a partir del margen positivo de setup de ese ruteo. La implementación física a 70,582 MHz requeriría repetir el flujo con ese período y confirmar nuevamente setup y hold.

![Comparación de área, frecuencia y setup de cada intervención](Resultados/comparacion_optimizaciones.png)

[Tabla de resultados](Resultados/comparacion_optimizaciones.csv) · [Comparación ALU](Resultados/comparacion_alu/informes.zip) · [Comparador directo](Resultados/comparador_directo/informes.zip) · [IMEM](Resultados/imem/informes.zip) · [Implementación seleccionada](Resultados/dmem/informes.zip)

La peor ruta posterior a la optimización parte de `instrM_reg[11]/C` y termina en `imem/my_ram0/my_mem_reg_2/ADDRBWRADDR[3]`. Tiene 14 niveles de lógica, 2,685 ns de lógica y 10,807 ns de interconexión. El recorrido observado pasa por los multiplexores de reenvío, la salida de la ALU que participa en la validación del destino, el control de excepción y la selección de dirección de IMEM. Es una ruta candidata para una reducción del período en el futuro. El objetivo inicial de temporización ya está satisfecho.

### 9.5 Regresión funcional y formal

| Campaña | Alcance | Resultado |
| --- | --- | --- |
| Comparación con Spike, BRAM | 66 programas, 22.057 retiros por configuración de salto | PASS |
| Comparación con Spike, memoria asíncrona | Mismos 66 programas y retiros | PASS |
| Excepciones, memoria e interrupciones | 39 escenarios dirigidos | PASS |
| Equivalencia ALU, control, retiro, IMEM y DMEM real, eventos de máquina | 8 demostraciones por inducción | PASS |
| Comparación compartida de ALU | Demostración de las propiedades de control y equivalencia de branch | PASS |
| Comprobación ISA con riscv-formal | 41 comprobaciones acotadas y 37 casos de cobertura, ciclo 16 | PASS |
| Monociclo y cargador | 418 comprobaciones dirigidas y 84 ejecuciones de 42 programas | PASS |
| Monociclo y cargador contra Spike | 12.234 retiros por top | PASS |
| Interfaz pública | 4 elaboraciones del wrapper, memoria de 12 y 16 bits | PASS |

La campaña ISA usa RVFI y memoria abstracta de instrucciones coherente por dirección. Sus comprobaciones están acotadas al ciclo 16, con profundidad 17. Las demostraciones de IMEM y DMEM reales y las simulaciones con BRAM complementan ese alcance.

Las configuraciones de resolución anticipada deshabilitada y habilitada conservaron respectivamente los 26.932 y 26.678 ciclos de la campaña de saltos, tanto con BRAM como con memoria asíncrona. Se comprobó la coincidencia de cada retiro con la referencia arquitectónica.

- [Trazas con BRAM](Resultados/simulacion_optima/evidencias.zip) · [Trazas asíncronas](Resultados/simulacion_asincrona/evidencias.zip)
- [Pruebas dirigidas y capturas](Resultados/dirigidas_optima/evidencias.zip)
- [Demostraciones formales](Resultados/formal_optima/evidencias.zip) · [Equivalencia del comparador compartido](Resultados/formal_comparacion_alu/evidencias.zip)
- [Campaña ISA, 78 comprobaciones](Resultados/isa_optima/isa.json) · [Configuraciones, logs y trazas](Resultados/isa_optima/isa.zip)
- [Regresión del monociclo y cargador](Resultados/monociclo/evidencias.zip) · [Elaboración de la interfaz pública](Resultados/wrapper/resultados_wrapper.json)

### 9.6 Configuración seleccionada

Los dos tops del pipeline utilizan ahora por defecto `BRANCH_FAST=2`, `FAST_IMEM=1` y `FAST_DMEM=1`. Se conservan los otros valores para reproducir las alternativas. El parámetro `EARLY_BRANCH` permanece en 0, conforme a la evaluación anterior de coste de la anticipación en D. La configuración de memoria síncrona se selecciona mediante `SYNC_MEM=1`.

Las implementaciones y las pruebas se realizaron con los parámetros explícitos antes de elegir sus valores predeterminados. El archivo [fuentes de los candidatos](Resultados/rtl_candidatos.zip) permite verificar los hashes de estos ensayos. La versión final del pipeline difiere de la fuente ensayada en los valores iniciales de los tres parámetros y la corrección de un comentario, y se verificó su propagación a través del wrapper.

### 9.7 Reproducción de las intervenciones

```powershell
python tests/caracterizacion/sintesis.py --top RV32I_Pipe_IRQ --mode integrated --bits 16 --sync-memory --branch-fast 1 --output tests/temporizacion/Resultados/comparacion_alu
python tests/caracterizacion/sintesis.py --top RV32I_Pipe_IRQ --mode integrated --bits 16 --sync-memory --branch-fast 2 --output tests/temporizacion/Resultados/comparador_directo
python tests/caracterizacion/sintesis.py --top RV32I_Pipe_IRQ --mode integrated --bits 16 --sync-memory --branch-fast 2 --fast-imem --output tests/temporizacion/Resultados/imem
python tests/caracterizacion/sintesis.py --top RV32I_Pipe_IRQ --mode integrated --bits 16 --sync-memory --branch-fast 2 --fast-imem --fast-dmem --output tests/temporizacion/Resultados/dmem
python tests/temporizacion/comparar.py
python tests/saltos/run.py --branch-fast 2 --fast-imem --fast-dmem --output tests/temporizacion/Resultados/simulacion_optima
python tests/saltos/run.py --async-memory --branch-fast 2 --fast-imem --fast-dmem --output tests/temporizacion/Resultados/simulacion_asincrona
python tests/optimizacion/dirigidas.py --sync-memory --branch-fast 2 --fast-imem --fast-dmem --output tests/temporizacion/Resultados/dirigidas_optima
python tests/pipeline/formal/run.py --branch-fast 2 --fast-imem --fast-dmem --only pipeline pipeline_early pipeline_imem_sync pipeline_dmem_sync instruction rvfi_retire machine_events alu_equiv --output tests/temporizacion/Resultados/formal_optima
python tests/pipeline/formal/run.py --branch-fast 1 --only pipeline --output tests/temporizacion/Resultados/formal_comparacion_alu
python tests/pipeline/formal/isa.py --coherent-imem --depth 16 --jobs 4 --branch-fast 2 --fast-imem --fast-dmem --output tests/temporizacion/Resultados/isa_optima
python tests/temporizacion/verificar.py
```

# Evaluación de resolución anticipada de saltos

## 1. Diagnóstico

La versión del pipeline con memorias BRAM dedica dos ciclos adicionales a cada transferencia de control tomada. La decisión se produce en E, cuando dos instrucciones más jóvenes ya ocupan F y D. En el microbenchmark de branches tomados, el CPI de UIS era 3, frente a 2 en Ibex de tres etapas. En el informe de [optimización de área](../optimizacion/REPORTE.md) se identificó esta diferencia como una oportunidad para mejorar el rendimiento.

La ruta normal de ejecución depende del reenvío desde M y W. Resolver en D una comparación que todavía necesita un resultado de E o M exigiría añadir rutas de reenvío y extender el camino combinacional. Antes de considerar un predictor de saltos se evaluó una resolución determinista en D con los operandos ya disponibles.

## 2. Modificación

El parámetro `EARLY_BRANCH` permite habilitar la variante en los dos módulos superiores del pipeline. Conserva el valor predeterminado 0. Con el valor 1 se anticipan las instrucciones JAL y los branches tomados que tienen sus operandos disponibles en D, incluido el bypass desde W:

- Se comprueba que E y M no tengan una escritura pendiente a los registros fuente del branch.
- Se verifica la legalidad de la instrucción, el acceso a IMEM y la alineación del destino.
- Se redirige F al destino y se invalida la lectura secuencial, mientras el salto avanza a E.
- E sigue evaluando la instrucción y las excepciones. El indicador de resolución anticipada evita repetir la redirección. Una excepción, interrupción o fallo más antiguo conserva su prioridad.
- JALR, MRET y los branches con dependencias pendientes siguen la ruta habitual.

## 3. Verificación funcional

Se utilizaron exactamente los 66 ELF de la caracterización anterior. Se ejecutaron ambas configuraciones en XSim con las dos variantes de memoria y se cotejaron los registros de retiro con las trazas archivadas de Spike. Las comprobaciones por ciclo verificaron el avance de las instrucciones, el cálculo del destino y el descarte de la lectura secuencial.

| Configuración | Programas | Instrucciones retiradas | Ciclos |
| --- | ---: | ---: | ---: |
| Base | 66 | 22.057 | 26.932 |
| Anticipada | 66 | 22.057 | 26.678 |

El ahorro fue de 254 ciclos (0,943 %) tanto con BRAM como con memoria asíncrona. Cada uno corresponde a una redirección anticipada. Las 1.610 redirecciones restantes se resolvieron en E.

| Microbenchmark | CPI base | CPI anticipado | CPI Ibex 3 etapas |
| --- | ---: | ---: | ---: |
| ALU independiente | 1,000 | 1,000 | 1,000 |
| ALU dependiente | 1,000 | 1,000 | 1,000 |
| Cargas independientes | 1,000 | 1,000 | 1,000 |
| Carga con consumidor inmediato | 1,500 | 1,500 | 1,500 |
| Branch no tomado | 1,000 | 1,000 | 1,000 |
| Branch tomado | 3,000 | 2,000 | 2,000 |
| JALR dependiente | 1,667 | 1,667 | 1,333 |

El CPI de Ibex se toma de la caracterización previa y corresponde a los mismos fragmentos de programa. Las pruebas dirigidas con BRAM aprobaron los 18 escenarios de excepciones y los 21 escenarios de memoria e interrupciones. Entre ellos hay branches y JAL desalineados, prioridad de fallos de memoria sobre excepciones e IRQ, y descarte de instrucciones posteriores a un salto.

- [Resultados BRAM](Resultados/bram/programas.csv) · [Trazas y logs](Resultados/bram/evidencias.zip)
- [Resultados asíncronos](Resultados/asincrona/programas.csv) · [Trazas y logs](Resultados/asincrona/evidencias.zip)
- [Excepciones](Resultados/dirigidas_sync/excepciones.csv) · [Memoria e IRQ](Resultados/dirigidas_sync/memoria_irq.csv) · [Evidencias y formas de onda](Resultados/dirigidas_sync/evidencias.zip)

## 4. Verificación formal

Se comprobó por inducción que una instrucción anticipada válida que no recibe una trampa en E tiene el mismo destino que el cálculo normal en E. Se verificó además el descarte de F y el avance del salto, las prioridades de trap y fallo, el seguimiento de una instrucción y sus efectos arquitectónicos, así como la correspondencia entre el PC y la dirección de lectura de IMEM síncrona. Las tareas de cobertura alcanzaron JAL y branches anticipados, además de una interrupción o un fallo más antiguo que cancela una instrucción anticipada.

| Tarea | Método | Resultado |
| --- | --- | --- |
| Control y destino anticipado | Inducción, profundidad 12 | PASS |
| Casos alcanzables, incluidos fallos e IRQ | Cobertura, profundidad 24 | PASS |
| Fetch con IMEM síncrona real | Inducción, profundidad 12 | PASS |
| Seguimiento de instrucciones y escrituras | Inducción, profundidad 12 | PASS |
| Consistencia de los eventos de retiro | Inducción, profundidad 12 | PASS |

[Resultados consolidados](Resultados/formal_final/resultados.csv) · [Propiedades, logs y trazas formales](Resultados/formal_final/evidencias.zip)

Los modelos de memoria son abstractos en las pruebas de control y retiro, y se utiliza la memoria de instrucciones real en la tarea de IMEM. Los resultados de la campaña ISA formal anterior pertenecen a la configuración base; la variante anticipada se verificó con estas propiedades específicas y la comparación con Spike.

## 5. Área y temporización

Se empleó Vivado 2024.2 sobre el mismo XC7A35T, con 64 KiB por memoria y un período objetivo de 15 ns. La referencia corresponde a la implementación de la fase de optimización anterior. El ruteo de la variante anticipada completó las 2.669 redes sin errores de conexión.

| Métrica posterior al ruteo | Base | Anticipada |
| --- | ---: | ---: |
| LUT | 1.514 | 1.761 |
| Registros | 855 | 856 |
| BRAM de 36 Kib | 32 | 32 |
| WNS de setup (ns) | -1,027 | -1,095 |
| WHS de hold (ns) | 0,029 | 0,068 |
| Frecuencia interna estimada (MHz) | 62,395 | 62,131 |
| CPI agregado | 1,221 | 1,210 |
| Rendimiento agregado estimado (MIPS) | 51,101 | 51,369 |
| Rendimiento estimado en branches tomados (MIPS) | 20,798 | 31,066 |

El ruteo cumple hold en ambas variantes. El objetivo de setup de 66,67 MHz queda pendiente en ambas. La estimación de frecuencia se obtiene de 1000 dividido por el período objetivo menos el WNS interno. El rendimiento combina esa frecuencia con el CPI obtenido mediante simulación. Se trata de una estimación a partir de una implementación por configuración, sin medición en FPGA.

La lógica adicional ocupa 247 LUT (+16,31 %). El peor camino de setup de la variante va desde `instrW_reg[11]` hasta una entrada de dirección de BRAM de IMEM. La ruta atraviesa el reenvío a E, la ALU y su señal Zero, la lógica de excepciones, la habilitación de la redirección anticipada y el multiplexor del PC. Contiene 20 niveles de lógica y 15,429 ns de propagación, de los cuales 11,765 ns (76,25 %) corresponden a interconexiones. Esto identifica una dependencia larga entre ejecución, control de excepciones y fetch.

[Comparación numérica](Resultados/comparacion.csv) · [Informes completos de Vivado](Resultados/sintesis_bram/informes.zip) · [Referencia de síntesis y ruteo](../optimizacion/Resultados/pipeline_bram/informes.zip)

## 6. Decisión de diseño

La resolución anticipada reduce de dos a un ciclo la penalización de los saltos que cumplen las condiciones de disponibilidad de operandos. Esto iguala el CPI de Ibex de tres etapas en el microbenchmark de branches tomados. En la carga total de programas se benefició el 13,63 % de las transferencias tomadas. El rendimiento agregado estimado aumentó un 0,52 %, con un incremento del 16,31 % en LUT.

Por este motivo se conserva `EARLY_BRANCH=0` como configuración predeterminada. La opción anticipada está disponible para estudiar cargas de trabajo con mayor densidad de saltos sin dependencias. El siguiente problema de rendimiento está en el camino de selección del PC a IMEM y en las dependencias de JALR y branches. Reducir esas rutas requiere evaluar de nuevo área, CPI y frecuencia en conjunto.

## 7. Reproducción

Desde la raíz del repositorio, con Vivado y GCC RISC-V instalados y las imágenes EDA locales disponibles:

```powershell
python tests/saltos/run.py
python tests/saltos/run.py --async-memory
python tests/optimizacion/dirigidas.py --sync-memory --early-branch
python tests/pipeline/formal/run.py --only pipeline_early pipeline_early_cover pipeline_imem_early_sync instruction_early rvfi_retire_early --output tests/saltos/Resultados/formal_final
python tests/caracterizacion/sintesis.py --top RV32I_Pipe_IRQ --mode integrated --bits 16 --sync-memory --early-branch --output tests/saltos/Resultados/sintesis_bram
```

La [instantánea de referencia](Resultados/referencia.zip) conserva las fuentes modificadas respecto a la campaña anterior. Su correspondencia con los hashes previos se comprobó con `python tests/optimizacion/resumir.py --historical`.

La evaluación posterior de temporización desarrolló una condición de branch directa en E y optimizó las rutas de IMEM y DMEM. [Auditoría y resultados de la optimización](../temporizacion/REPORTE.md).

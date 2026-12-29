# Optimización

El trabajo de optimización busca reducir los recursos utilizados y mejorar la frecuencia de ejecución. Cada intervención se comparó con la referencia mediante Vivado y las pruebas funcionales del proyecto.

## 1. Reducción de recursos

La implementación inicial con memoria de lectura combinacional ocupaba muchos recursos. Con 1 KiB de memoria por espacio, el pipeline utilizaba 46.283 LUT.

Se reorganizó DMEM en cuatro bancos de bytes y se añadió un modo de lectura síncrona compatible con las memorias internas BRAM de una FPGA. El pipeline de 1 KiB asíncrono bajó a 1.620 LUT. En la configuración de 64 KiB por memoria, el pipeline con BRAM se pudo emplazar y rutear con 1.514 LUT y 32 bloques BRAM de 36 Kib.

También se compartieron recursos aritméticos de la ALU y se redujo el estado transportado para los eventos e interrupciones. El registro de eventos se compactó de seis a cuatro bits por etapa. Las correcciones mantuvieron la lectura y la escritura de memoria por bytes y los accesos desalineados admitidos.

[Tabla histórica de área](../tests/optimizacion/Resultados/area.csv) · [Comparación original de recursos](../tests/optimizacion/Resultados/comparacion_ibex.png) · [Informes completos](historico/informes_documentacion.zip)

## 2. Evaluación de saltos anticipados

El pipeline normal resuelve un salto tomado en E. Se experimentó con una segunda configuración que anticipa JAL y algunos saltos condicionales en D, si los operandos ya están disponibles.

| Medición | Salto en E | Salto anticipado disponible |
| --- | ---: | ---: |
| CPI del microbenchmark de salto tomado | 3,00 | 2,00 |
| CPI agregado | 1,221 | 1,210 |
| LUT, implementación de la campaña de saltos | 1.514 | 1.761 |
| Frecuencia interna estimada | 62,395 MHz | 62,131 MHz |

La alternativa redujo 254 ciclos en los 66 programas, pero el rendimiento agregado estimado aumentó un 0,52 % con un coste del 16,31 % en LUT. Por ello EARLY_BRANCH se mantiene en 0 como valor predeterminado. El parámetro sigue disponible para experimentar con aplicaciones donde los saltos independientes sean frecuentes.

[Resultados de los programas](../tests/saltos/Resultados/bram/programas.csv) · [Medición física](../tests/saltos/Resultados/comparacion.csv)

## 3. Ruta crítica y mejoras de temporización

La ruta crítica es el camino de señales que limita el tiempo entre dos flancos de reloj. Se revisaron 80 rutas de los informes archivados y 51 rutas adicionales por grupo de destino en una nueva implementación de referencia.

El objetivo fue un período de 15 ns, equivalente a 66,67 MHz. En la referencia del pipeline, las diez peores rutas internas atravesaban el reenvío, la ALU, la señal Zero y el control del PC hasta IMEM. El registro de colisión de IMEM era el peor destino.

![Figura 5. Ruta crítica antes y después](diagramas/ruta_critica.png)

[Editable en draw.io](diagramas/ruta_critica.drawio) · [Rutas extraídas](../tests/temporizacion/Resultados/rutas_archivadas.csv) · [Rutas por grupo](../tests/temporizacion/Resultados/rutas_por_grupo.csv) · [Informes de Vivado](../tests/temporizacion/Resultados/vivado_base.zip)

Se evaluaron tres intervenciones consecutivas.

**Comparador de saltos.** Se probó reutilizar la comparación interna de la ALU y, posteriormente, comparar directamente los operandos reenviados en E. El comparador directo eliminó parte de la dependencia del multiplexor general de la ALU y de Zero.

**Colisión de IMEM.** La memoria de instrucciones identifica la coincidencia de lectura y escritura a partir del estado del cargador. Se eliminó de la ruta lenta la comparación genérica que dependía del destino completo.

**Dirección de DMEM.** La memoria recibe el resultado aritmético de la suma para solicitar su lectura síncrona, antes de pasar por el multiplexor general de resultados de la ALU.

## 4. Resultados de implementación

| Variante | LUT | Margen de setup (ns) | Frecuencia interna estimada (MHz) |
| --- | ---: | ---: | ---: |
| Referencia | 1.514 | -1,027 | 62,395 |
| Comparación reutilizada de ALU | 1.500 | -0,338 | 65,198 |
| Comparador directo | 1.502 | +0,094 | 67,087 |
| Comparador directo + IMEM | 1.504 | +0,157 | 67,372 |
| Comparador directo + IMEM + DMEM | 1.506 | +0,832 | 70,582 |

![Comparación de las intervenciones](../tests/temporizacion/Resultados/comparacion_optimizaciones.png)

[Datos completos](../tests/temporizacion/Resultados/comparacion_optimizaciones.csv) · [Referencia](../tests/optimizacion/Resultados/pipeline_bram/informes.zip) · [Comparación ALU](../tests/temporizacion/Resultados/comparacion_alu/informes.zip) · [Comparador directo](../tests/temporizacion/Resultados/comparador_directo/informes.zip) · [IMEM](../tests/temporizacion/Resultados/imem/informes.zip) · [Implementación seleccionada](../tests/temporizacion/Resultados/dmem/informes.zip)

La configuración seleccionada cumple setup y hold a 15 ns. Su margen mínimo de hold es +0,056 ns y no quedan endpoints con violaciones de setup ni de hold. Frente a la referencia, la frecuencia estimada mejora un 13,12 %, el área disminuye un 0,53 % y se mantienen 855 registros y 32 BRAM. El peor camino pasa de 28 a 14 niveles de lógica, y el CPI de los programas permanece en 1,221.

Las pruebas de equivalencia y las simulaciones de esta configuración se presentan en [Verificación](VERIFICACION.md).

La frecuencia estimada se calcula a partir del período objetivo y del margen interno de setup del ruteo. El objetivo efectivamente comprobado es 66,67 MHz. Alcanzar 70,582 MHz como frecuencia de reloj exige repetir la implementación con ese período y verificar las restricciones. Esta caracterización utiliza Vivado 2024.2 y el Artix-7 XC7A35T-1CPG236. La prueba física permanece pendiente.

## 5. Comparación con Ibex

Se ejecutaron los mismos fragmentos de programas en UIS e Ibex, y las implementaciones integradas se compararon sobre el mismo dispositivo con memorias de 64 KiB por espacio. Ibex utiliza una arquitectura distinta. Sus resultados sirven como referencia para estudiar las diferencias en área y ciclos.

| Sistema integrado con BRAM | LUT | Registros | Frecuencia interna estimada (MHz) |
| --- | ---: | ---: | ---: |
| UIS monociclo | 844 | 121 | 51,682 |
| UIS pipeline optimizado | 1.506 | 855 | 70,582 |
| Ibex de tres etapas | 2.189 | 861 | 63,837 |

El monociclo tiene una ruta global a la salida con estimación de 43,341 MHz. La frecuencia de la tabla corresponde a sus rutas internas. La implementación de Ibex de tres etapas registró un margen de hold de -0,040 ns. La comparación de frecuencia es una estimación de setup.

| Patrón | UIS pipeline | Ibex 3 etapas |
| --- | ---: | ---: |
| ALU independiente o dependiente | 1,00 | 1,00 |
| Cargas independientes | 1,00 | 1,00 |
| Carga con consumidor | 1,50 | 1,50 |
| Salto condicional no tomado | 1,00 | 1,00 |
| Salto condicional tomado | 3,00 | 2,00 |
| JALR dependiente | 1,67 | 1,33 |

Los valores representan ciclos por instrucción retirada (CPI). El pipeline UIS tiene un rendimiento agregado estimado de 57,81 MIPS para los 66 programas, frente a 51,10 MIPS de su propia referencia anterior. El mayor margen de mejora microarquitectónica frente a Ibex se mantiene en los saltos tomados y JALR.

[Resultados de Ibex](../tests/optimizacion/Resultados/ibex_microbenchmarks.csv) · [Ruteo de Ibex](../tests/optimizacion/Resultados/ibex3_sistema/informes.zip) · [Ruteo del monociclo](../tests/optimizacion/Resultados/mono_bram/informes.zip) · [Comparación arquitectónica](../tests/pipeline/formal/Resultados/fase5/simulacion/resultados_ibex.csv)

[Inicio](../README.md) · [Arquitectura](ARQUITECTURA.md) · [Verificación](VERIFICACION.md) · [Reproducción](REPRODUCCION.md)

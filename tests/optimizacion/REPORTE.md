# Optimización de recursos y comparación con Ibex

## 1. Diagnóstico de la referencia

La caracterización inicial mostró que el principal problema de implementación de los cores UIS estaba en la memoria compartida de datos. Con 256 B por memoria, DMEM consumía 10.355 LUT y 2.048 flip-flops. El pipeline de 1 KiB requería 46.283 LUT en total, superaba la capacidad del Artix-7 y era rechazado por el emplazador.

El informe de Vivado identificó varias escrituras por direcciones variables en una misma matriz de palabras. Para conservar los accesos desalineados, el RTL generaba cuatro escrituras de byte y cuatro lecturas independientes. Vivado descomponía la matriz en registros y multiplexores. El crecimiento de la memoria dominaba el área del sistema.

En la lógica aislada, la ALU utilizaba 342 LUT. El desplazador enumeraba las 32 posiciones de desplazamiento y la resta calculaba primero el complemento a dos de B. Las comparaciones de branch y SLT empleaban lógica adicional. Los CSR del pipeline utilizaban 676 LUT y 129 flip-flops, con reenvío independiente de valores de 32 bits para varios registros.

Se conservó la versión exacta de RTL y los bancos de prueba de referencia en [referencia.zip](Resultados/referencia.zip). Las mediciones iniciales y sus limitaciones se describen en la [caracterización anterior](../caracterizacion/REPORTE.md).

## 2. Cambios de RTL

### 2.1 Memoria de datos

Se distribuye la memoria en cuatro bancos de 8 bits según el desplazamiento del byte dentro de la palabra de 32 bits. Cada banco tiene una escritura por flanco. Un acceso desalineado selecciona la palabra actual o la siguiente según el banco. La lógica rota los datos y la máscara de escritura y reconstruye la palabra de lectura en orden little-endian.

Los accesos de byte, media palabra y palabra conservan los límites de memoria y las reglas de extensión de signo. Las escrituras que exceden el mapa se cancelan en su totalidad. Para el modo de lectura síncrona, un reenvío registrado por banco garantiza que una lectura simultánea de los bytes escritos reciba el valor nuevo.

### 2.2 Memoria de instrucciones y configuración BRAM

IMEM conserva cuatro bancos de bytes y ofrece un modo de lectura síncrona. En el pipeline, la dirección de lectura se anticipa al siguiente valor de PC, respetando la prioridad de Reset, carga, traps, saltos y pausas. DMEM recibe la dirección calculada en E antes de que la instrucción alcance M. Así, la respuesta síncrona coincide con la etapa de acceso a memoria y el CPI se conserva.

El monociclo conserva la configuración original de una instrucción por ciclo. La configuración opcional de DMEM síncrona retiene el PC durante el primer ciclo de una carga y permite escribir el registro destino en el siguiente. Las demás instrucciones conservan un ciclo. Reset y el modo de carga cancelan las operaciones pendientes.

| Top | Parámetros | Comportamiento |
| --- | --- | --- |
| `RV32I`, `RV32_loader` | `SYNC_IMEM=0`, `SYNC_DMEM=0` | Memorias asíncronas por bancos, CPI 1 |
| `RV32I`, `RV32_loader` | `SYNC_IMEM=1`, `SYNC_DMEM=0` | IMEM síncrona y DMEM asíncrona |
| `RV32I`, `RV32_loader` | `SYNC_IMEM=1`, `SYNC_DMEM=1` | IMEM y DMEM BRAM, dos ciclos por carga |
| `RV32I_Pipe_IRQ`, `RV32I_Pipe` | `SYNC_MEM=0` | Memorias asíncronas por bancos |
| `RV32I_Pipe_IRQ`, `RV32I_Pipe` | `SYNC_MEM=1` | Memorias BRAM, acceso anticipado y reenvío por banco |

Los modos asíncronos continúan siendo los valores predeterminados. Los puertos públicos de ambos diseños se conservan. Los bancos de prueba leen y escriben palabras mediante las funciones de simulación de DMEM, de modo que la verificación observa el contenido real de los bancos.

### 2.3 ALU

La suma, resta y comparación utilizan un sumador común con selección del complemento de B y acarreo inicial. Las comparaciones signed y unsigned extraen sus condiciones del resultado y acarreo de la resta. El desplazamiento utiliza una única estructura de desplazamiento a la derecha y una inversión del orden de bits para los desplazamientos a la izquierda.

La equivalencia de la ALU optimizada y la referencia se demostró formalmente con entradas y controles libres, incluyendo los valores de control que no seleccionan una instrucción legal.

### 2.4 CSR

Se conserva el estado arquitectónico de los siete CSR implementados y el reenvío con prioridad de M sobre W. Una primera variante seleccionaba el CSR almacenado antes de un multiplexor de reenvío general, pero su área aumentó a 750 LUT. Se descartó después de sintetizarla.

La variante definitiva reutiliza las salidas de estado, habilitación de interrupciones, vector de trap y PC de retorno. Los dos CSR de información del trap, `mcause` y `mtval`, comparten una ruta de lectura y reenvío. Se verificó nuevamente el comportamiento ante escrituras consecutivas, traps e interrupciones. [Mediciones de las variantes preliminares](Resultados/diagnostico_sintesis.zip)

## 3. Resultados de recursos

Todas las síntesis UIS de esta comparación utilizan Vivado 2024.2, el dispositivo `xc7a35tcpg236-1` y un objetivo de reloj de 15 ns. Los puertos tienen los mismos retardos de entrada y salida que la caracterización inicial. La síntesis aislada excluye las dos memorias locales y conserva el banco de registros.

| Componente | LUT iniciales | LUT optimizadas | Reducción |
| --- | ---: | ---: | ---: |
| Monociclo aislado | 652 | 543 | 16,7 % |
| Pipeline aislado | 1.431 | 1.248 | 12,8 % |
| ALU | 342 | 234 | 31,6 % |
| CSR del pipeline | 676 | 604 | 10,7 % |
| DMEM asíncrona de 256 B, pipeline | 10.355 | 158 | 98,5 % |

| Sistema | Capacidad por memoria | LUT iniciales | LUT optimizadas | Flip-flops optimizados |
| --- | ---: | ---: | ---: | ---: |
| Monociclo asíncrono | 256 B | 11.045 | 738 | 32 |
| Pipeline asíncrono | 256 B | 11.777 | 1.446 | 781 |
| Pipeline asíncrono | 1 KiB | 46.283 | 1.620 | 781 |

La RAM distribuida se infiere en los bancos de datos asíncronos. En el pipeline de 1 KiB el costo de DMEM pasa de 44.715 a 261 LUT, de las cuales 128 son LUTRAM. El sistema completo reduce sus LUT un 96,5 % para esa capacidad.

| Sistema con 64 KiB de IMEM y 64 KiB de DMEM | LUT tras síntesis | Flip-flops | BRAM36 |
| --- | ---: | ---: | ---: |
| Monociclo con cargas en dos ciclos | 764 | 107 | 32 |
| Pipeline con acceso anticipado | 1.571 | 855 | 32 |

Cada memoria ocupa 16 bloques RAMB36E1. El total equivale al 64 % de los 50 bloques del dispositivo. En la versión anterior, 1 KiB del pipeline superaba incluso el presupuesto de LUT. La versión BRAM implementa el mapa nominal completo de 64 KiB por memoria.

## 4. Regresión funcional y formal

Se reutilizaron los 66 ELF de la campaña anterior. Los mismos ejecutables se cargaron en los dos tops del monociclo y en el pipeline, y se comparó cada retiro con la traza de Spike archivada. Las tres configuraciones de memoria evaluadas completaron los 66 programas y coincidieron en 22.057 retiros por top y configuración.

| Campaña | Resultado |
| --- | --- |
| RV32I, RV32_loader y pipeline con memorias asíncronas | 198 ejecuciones correctas |
| Monociclo con IMEM síncrona y pipeline BRAM | 198 ejecuciones correctas |
| Ambos sistemas con IMEM y DMEM BRAM | 198 ejecuciones correctas |
| Regresión unitaria monociclo | 418 de 418 comprobaciones |
| Puerto de carga y Reset | 27 de 27 comprobaciones |
| Cancelación de carga pendiente en monociclo BRAM | 16 de 16 comprobaciones |
| Auditoría de riesgos del pipeline | 68 de 68 comprobaciones |
| Excepciones síncronas, comparadas con Spike | 18 de 18 en cada modo de memoria |
| Memoria e interrupciones, comparadas con Spike y el contrato | 21 de 21 en cada modo de memoria |
| Propiedades formales de control y memoria | 20 por inducción, 19 objetivos de alcanzabilidad y una BMC de 24 ciclos |
| Controles negativos deliberados | 17 de 17 detectados |
| Semántica RV32I mediante riscv-formal | 41 de 41 comprobaciones acotadas y 37 de 37 coberturas |

Las nuevas propiedades formales comprueban un byte simbólico en cualquier dirección del mapa, las escrituras que cruzan palabras, el orden de lectura, la extensión de signo y la coherencia del acceso síncrono. También se comprueba la integración de IMEM y DMEM síncronas con el pipeline. Las propiedades anteriores de control, retiro RVFI y eventos de máquina se repitieron sobre el RTL optimizado.

En la primera ejecución, la prueba de IMEM síncrona completó la inducción y alcanzó el límite de tiempo al comprobar el quinto estado del caso base. La repetición con profundidad cuatro completó el caso base y la inducción. El conjunto definitivo contiene 57 tareas con el resultado previsto, 40 pruebas y objetivos PASS y 17 mutaciones detectadas. Entre ellas se alteraron deliberadamente el reenvío de interrupciones, la rotación de los datos de escritura y el reenvío de una colisión de lectura y escritura en DMEM. Las tres modificaciones produjeron contraejemplos.

Se repitió además la campaña ISA con IMEM coherente por dirección y DMEM abstracta. Las 41 comprobaciones de semántica y coherencia RVFI pasaron en el ciclo 16, con 17 estados incluida la inicialización. Las 37 coberturas de instrucción encontraron una ejecución y la revisión independiente de sus trazas comprobó 61 relecturas coherentes. Las propiedades de las dos memorias reales, incluidos sus modos síncronos, se comprobaron en las tareas independientes e integradas de control. Los resultados ISA son acotados a la profundidad indicada. [Registro de relecturas](Resultados/isa/relecturas.csv)

[Regresión asíncrona](Resultados/simulacion_async/rendimiento.json) · [Regresión BRAM](Resultados/simulacion_bram/rendimiento.json) · [Pruebas unitarias y ondas](Resultados/unitarias.zip) · [Dirigidas asíncronas](Resultados/dirigidas_async/) · [Dirigidas síncronas](Resultados/dirigidas_sync/) · [57 resultados formales](Resultados/formal_consolidado.csv) · [Evidencias de optimización](Resultados/formal/evidencias.zip) · [Regresión formal](Resultados/formal_regresion/evidencias.zip) · [Comprobaciones ISA](Resultados/isa/isa.json) · [Trazas ISA](Resultados/isa/isa.zip) · [Diagnóstico inicial de IMEM](Resultados/diagnostico_formal.zip)

El ejecutor original de riscv-tests también se probó en una carpeta separada con la exportación de trazas habilitada. Sus 84 trazas arquitectónicas mantuvieron la estructura esperada por el comparador de Spike y coincidieron en 24.468 retiros. Se comprobó el wrapper de seis puertos con ambos parámetros de memoria y con mapas de 12 y 16 bits. Las tres entradas de interrupción permanecen conectadas a cero. [Flujo original](Resultados/flujo_riscv.zip) · [Elaboración del wrapper](Resultados/wrapper/resultados_wrapper.json)

## 5. Comparación con Ibex

La configuración de referencia utiliza la versión de Ibex empleada en la verificación diferencial anterior, con dos etapas y con tres etapas mediante una etapa de escritura adicional. En ambos casos se selecciona el banco de registros FPGA, RV32I sin M ni B, sin caché, predictor, PMP ni lógica de seguridad, y con una ALU de destino de branch. Ibex conserva su soporte de instrucciones comprimidas y las capacidades internas de máquina y depuración de esa versión.

Se utilizó el mismo dispositivo, reloj objetivo y herramienta de síntesis que para UIS. La lógica aislada excluye las memorias de instrucciones y datos de los tres procesadores. La interfaz de Ibex utiliza peticiones y respuestas de memoria, mientras que UIS utiliza el acceso local anticipado. La comparación del sistema integrado utiliza 64 KiB de IMEM y 64 KiB de DMEM y la referencia Ibex de tres etapas.

Durante la adaptación de las fuentes de Ibex, sv2v convirtió una expresión de reducción usada para silenciar avisos en una inicialización no constante que Vivado rechazó. Se conservó la expresión mediante una asignación continua. Se detectó también que sv2v aplanaba la matriz del banco de registros FPGA en un vector, provocando el mapeo a 992 flip-flops. Se sustituyó exclusivamente ese módulo convertido por el SystemVerilog nativo de la fuente fijada. La síntesis posterior infirió 48 LUTRAM para el banco de registros.

| Core aislado | LUT | Flip-flops | LUTRAM |
| --- | ---: | ---: | ---: |
| Monociclo UIS optimizado | 543 | 32 | 48 |
| Pipeline UIS optimizado | 1.248 | 781 | 48 |
| Ibex 2 etapas, banco FPGA | 2.062 | 754 | 48 |
| Ibex 3 etapas, banco FPGA | 2.027 | 828 | 48 |

La referencia Ibex contiene más lógica de decodificación y manejo de recursos de máquina. El área aislada del pipeline UIS es aproximadamente un 38 % menor que la de Ibex de tres etapas en estas configuraciones. La cifra permite dimensionar la implementación, teniendo en cuenta sus funcionalidades diferentes.

Se volvieron a ejecutar los 66 ELF en Verilator con ambas configuraciones de Ibex y el banco de registros FPGA. La comparación contra Spike fue correcta en las 132 ejecuciones, con 22.057 instrucciones por configuración.

[Fuentes preparadas y originales del banco FPGA](Resultados/ibex_fuentes.zip) · [Ibex 2 etapas](Resultados/ibex2_fpga/informes.zip) · [Ibex 3 etapas](Resultados/ibex3_fpga/informes.zip) · [Regresión Ibex](Resultados/ibex_programas.csv) · [Trazas de Verilator](Resultados/ibex_rendimiento.zip)

### 5.1 Implementación física con memorias de 64 KiB

Se implementaron los dos sistemas UIS de 64 KiB por memoria y un sistema Ibex de tres etapas con las mismas capacidades, puerto de carga y periférico de salida. La memoria de referencia Ibex responde un ciclo después de aceptar una petición. Una prueba de integración cargó un programa por el puerto público, inició Ibex desde 0x80 y observó la escritura de 42 en la salida del periférico después de siete ciclos de ejecución. La campaña de 66 programas de Ibex utiliza el banco de pruebas de la interfaz de memoria con esa misma latencia.

| Recurso y temporización tras ruteo | Monociclo BRAM | Pipeline BRAM | Ibex 3 etapas BRAM |
| --- | ---: | ---: | ---: |
| LUT | 844 | 1.514 | 2.189 |
| Flip-flops | 121 | 855 | 861 |
| BRAM36 | 32 | 32 | 32 |
| Redes ruteadas | 1.221 | 2.428 | 3.302 |
| Errores de ruteo | 0 | 0 | 0 |
| WNS global a 15 ns | −8,073 ns | −1,027 ns | −0,665 ns |
| WHS global | +0,076 ns | +0,029 ns | −0,040 ns |
| Endpoints con violaciones de hold | 0 | 0 | 22 |
| Periodo interno estimado | 19,349 ns | 16,027 ns | 15,665 ns |
| **Frecuencia interna estimada** | **51,68 MHz** | **62,40 MHz** | **63,84 MHz** |
| Frecuencia global estimada | 43,34 MHz | 62,40 MHz | 63,84 MHz |

La frecuencia se calcula a partir de la ruta crítica entre registros y BRAM mediante `1000 / (15 − WNS_interno)`, en MHz. Los tres sistemas completaron el ruteo y presentaron cero registros sin reloj y cero endpoints internos sin restricciones de temporización. Todos presentan violaciones de setup al objetivo de 66,667 MHz. La referencia Ibex presenta además 22 endpoints de hold con WHS de −0,040 ns. Las cifras de frecuencia son estimaciones del límite de setup de la implementación ruteada. Queda pendiente el cierre temporal y la asignación de pines y estándares eléctricos de una placa real.

En UIS, la ruta crítica del pipeline se extiende desde el registro de instrucción de M hasta la detección de colisión de lectura y escritura en IMEM. La ruta interna del monociclo incluye la salida de BRAM de instrucciones y regresa a la entrada de control de IMEM al calcular el siguiente PC. En Ibex, la ruta crítica conecta el registro de instrucción de decodificación con la dirección de lectura de la BRAM de instrucciones.

Con idéntica capacidad de memoria, el pipeline UIS utiliza un 30,8 % menos LUT que el sistema Ibex evaluado. Su frecuencia interna estimada es un 2,3 % menor. La comparación refleja la diferencia de funcionalidades y microarquitectura entre los diseños completos.

[Informe físico monociclo](Resultados/mono_bram/informes.zip) · [Informe físico pipeline](Resultados/pipeline_bram/informes.zip) · [Informe físico Ibex](Resultados/ibex3_sistema/informes.zip) · [Área consolidada](Resultados/area.csv) · [Temporización consolidada](Resultados/temporizacion.csv)

### 5.2 CPI y rendimiento

Los microbenchmarks repiten 64 veces cada patrón y miden la distancia entre retiros de dos marcas. La ventana excluye el arranque, el llenado inicial y el epílogo. Los tres diseños usan memorias síncronas, con distinto mecanismo de solicitud y recepción de datos. El monociclo BRAM utiliza un ciclo de espera por carga. En la ventana que empieza al retirar la primera carga, la espera anterior a ese retiro queda fuera del cálculo.

| Patrón | Monociclo BRAM | Pipeline BRAM | Ibex 2 etapas | Ibex 3 etapas |
| --- | ---: | ---: | ---: | ---: |
| ALU independiente | 1,000 | 1,000 | 1,000 | 1,000 |
| ALU dependiente | 1,000 | 1,000 | 1,000 | 1,000 |
| Carga independiente | 1,492 | 1,000 | 1,492 | 1,000 |
| Carga y consumidor inmediato | 1,492 | 1,500 | 1,492 | 1,500 |
| Branch no tomado | 1,000 | 1,000 | 1,000 | 1,000 |
| Branch tomado | 1,000 | 3,000 | 2,000 | 2,000 |
| JALR dependiente | 1,000 | 1,667 | 1,333 | 1,333 |

En los programas completos, el monociclo asíncrono mantiene 22.057 ciclos para 22.057 instrucciones. Su variante BRAM utiliza 25.082 ciclos, con CPI de 1,137 por los 3.025 ciclos adicionales de carga. El pipeline mantiene los 26.932 ciclos de la referencia, con CPI de 1,221. Esto confirma que la anticipación de accesos en el pipeline conserva la temporalidad de las operaciones evaluadas.

La estimación de MIPS combina el CPI medido con la frecuencia interna de setup del sistema ruteado. Por ejemplo, el pipeline UIS obtiene 62,40 MIPS en la secuencia de ALU y el sistema Ibex de tres etapas 63,84 MIPS. En branches tomados, las estimaciones son 20,80 y 31,92 MIPS respectivamente. La estimación de Ibex conserva la limitación de hold indicada. Para los sistemas UIS con BRAM, el conjunto de 66 programas alcanza aproximadamente 45,45 MIPS en el monociclo y 51,10 MIPS en el pipeline.

![Comparación de área y CPI](Resultados/comparacion_ibex.png)

[CPI de Ibex](Resultados/ibex_microbenchmarks.csv) · [Rendimiento estimado por patrón](Resultados/rendimiento_comparado.csv)

## 6. Conclusión

La reorganización de las memorias eliminó la expansión de DMEM en flip-flops. Las dos versiones UIS se pudieron emplazar y rutear con el mapa nominal de memoria, y las simulaciones y demostraciones confirmaron las propiedades evaluadas después de optimizar la lógica. La síntesis aislada y la comparación de memoria de 256 B y 1 KiB muestran el efecto independiente de cada cambio.

El pipeline UIS presenta una frecuencia estimada cercana a la de Ibex y ocupa menos LUT bajo estas configuraciones. Su mayor diferencia de rendimiento está en el control de flujo. Los saltos tomados penalizan dos ciclos en UIS y uno en la configuración de Ibex probada. La reducción de ese costo, manteniendo el retiro preciso de instrucciones, sería un objetivo de microarquitectura medible si se continúa el desarrollo.

## 7. Reproducción

Los scripts utilizan las herramientas instaladas de XSim, Vivado 2024.2 y GCC RISC-V. Las pruebas formales y la referencia Ibex utilizan las imágenes EDA locales fijadas en los ejecutores. Los resultados históricos se mantuvieron separados de la campaña optimizada.

```powershell
python tests/caracterizacion/rendimiento.py --output tests/optimizacion/Resultados/simulacion_async
python tests/caracterizacion/rendimiento.py --sync-memory --output tests/optimizacion/Resultados/simulacion_sync
python tests/caracterizacion/rendimiento.py --sync-memory --block-mono --output tests/optimizacion/Resultados/simulacion_bram
python tests/optimizacion/unitarias.py
python tests/optimizacion/dirigidas.py
python tests/optimizacion/dirigidas.py --sync-memory
python tests/pipeline/formal/run.py --only alu_equiv ram ram_cover ram_sync ram_sync_cover imem imem_cover imem_sync imem_sync_cover csr csr_cover csr_instructions machine_events pipeline pipeline_dmem pipeline_dmem_sync pipeline_imem pipeline_imem_sync rvfi_retire rvfi_traps instruction irq_latency mut_ram_bank mut_ram_sync_collision mut_irq_csr_bypass --output tests/optimizacion/Resultados/formal
$restantes = (Import-Csv tests/optimizacion/Resultados/formal_regresion/resultados.csv).tarea
python tests/pipeline/formal/run.py --only @restantes --output tests/optimizacion/Resultados/formal_regresion
python tests/pipeline/formal/isa.py --coherent-imem --depth 16 --jobs 6 --output tests/optimizacion/Resultados/isa
python tests/pipeline/formal/wrapper.py --output tests/optimizacion/Resultados/wrapper
python tests/riscv/run.py --trace --output tests/pipeline/build/opt_riscv_normal
```

La reproducción de síntesis mantiene las mismas restricciones del informe inicial.

```powershell
python tests/caracterizacion/sintesis.py --top RV32I --mode isolated --bits 16 --output tests/optimizacion/Resultados/mono_aislado_final
python tests/caracterizacion/sintesis.py --top RV32I_Pipe_IRQ --mode isolated --bits 16 --output tests/optimizacion/Resultados/pipeline_aislado_final
python tests/caracterizacion/sintesis.py --top RV32I --mode integrated --bits 8 --synth-only --output tests/optimizacion/Resultados/mono_async_256
python tests/caracterizacion/sintesis.py --top RV32I_Pipe_IRQ --mode integrated --bits 8 --synth-only --output tests/optimizacion/Resultados/pipeline_async_256
python tests/caracterizacion/sintesis.py --top RV32I_Pipe_IRQ --mode integrated --bits 10 --synth-only --output tests/optimizacion/Resultados/pipeline_async_1024
python tests/caracterizacion/sintesis.py --top RV32I --mode integrated --bits 16 --sync-memory --block-mono --output tests/optimizacion/Resultados/mono_bram
python tests/caracterizacion/sintesis.py --top RV32I_Pipe_IRQ --mode integrated --bits 16 --sync-memory --output tests/optimizacion/Resultados/pipeline_bram
```

Para repetir la comparación con Ibex, se pueden recuperar las fuentes ya preparadas de [ibex_fuentes.zip](Resultados/ibex_fuentes.zip). La preparación desde las fuentes originales se describe en [ibex_preparar.sh](ibex_preparar.sh), que usa la copia fijada de Ibex y las herramientas FuseSoC y Edalize de la campaña anterior. El ejecutor de rendimiento requiere esas fuentes locales.

```powershell
python -m zipfile -e tests/optimizacion/Resultados/ibex_fuentes.zip tests/pipeline/build/ibex_opt_sintesis
python tests/optimizacion/ibex_sintesis.py
python tests/optimizacion/ibex_sistema.py
python tests/optimizacion/ibex_rendimiento.py
python tests/optimizacion/resumir.py --historical
```

Al generar los manifiestos de rendimiento e implementación de Ibex se corrigió un error de cálculo del SHA-256 de rutas. Las simulaciones, los archivos de resultados y los informes de Vivado ya estaban archivados. Los ejecutores verificaron nuevamente las 132 trazas y la ejecución y el ruteo del sistema antes de recuperar los manifiestos.

El archivo [rtl_verificado.zip](Resultados/rtl_verificado.zip) conserva los bytes exactos de cuatro fuentes ensayadas cuyos finales de línea se restauraron al formato CRLF original. El consolidado coteja sus hashes y la equivalencia del contenido por línea. La [referencia anterior](Resultados/referencia.zip) permite reproducir el cierre histórico de la fase 5 sin confundirlo con la verificación optimizada.

La evaluación posterior de saltos introdujo una nueva configuración opcional. El argumento `--historical` del consolidado verifica la evidencia de esta fase contra las fuentes originales, archivadas con sus hashes en [la referencia de saltos](../saltos/Resultados/referencia.zip).

La fase de temporización posterior conserva también una [instantánea de las fuentes anteriores a su intervención](../temporizacion/Resultados/rtl_previo.zip). El consolidado histórico utiliza estas fuentes al comprobar los manifiestos de la presente campaña.

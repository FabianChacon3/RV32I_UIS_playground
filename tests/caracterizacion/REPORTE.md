# Caracterización microarquitectónica de los cores RV32I

## 1. Objetivo y alcance

Se comparan el monociclo `RV32I` y el pipeline `RV32I_Pipe_IRQ` de cinco etapas mediante los mismos programas, el mismo dispositivo FPGA y las mismas condiciones de análisis temporal. El propósito es determinar el costo en recursos de la segmentación, el efecto de los riesgos en los ciclos de ejecución y el rendimiento que puede esperarse de cada implementación.

El pipeline incluye CSR, excepciones precisas, interrupciones y periféricos. El monociclo ejecuta el subconjunto común RV32I sin el mecanismo de traps. La diferencia de área incorpora esas capacidades adicionales. Los pines de interrupción permanecen inactivos durante la comparación de instrucciones.

Se utilizaron XSim y Vivado 2024.2, la herramienta RISC-V GCC/binutils instalada con Vitis y las referencias de Spike conservadas en la [campaña de verificación formal](../pipeline/formal/Resultados/fase5/simulacion). Los programas se cargaron en las memorias reales de ambos cores, con lectura combinacional y escritura síncrona.

## 2. Comparación funcional y CPI

Se recuperaron los 66 ELF utilizados en la campaña de verificación del pipeline. Se comprobó su SHA-256 y se ejecutaron nuevamente en XSim con el RTL vigente y los bancos de prueba del repositorio. Las trazas de `RV32I`, `RV32_loader` y `RV32I_Pipe_IRQ` coincidieron con las referencias de Spike archivadas, incluyendo PC, instrucción, siguiente PC, escritura de registros y operaciones de memoria. Cada programa alcanzó la escritura PASS en `tohost`.

| Grupo | Programas | Instrucciones por core | Ciclos monociclo | Ciclos pipeline | CPI pipeline |
| --- | ---: | ---: | ---: | ---: | ---: |
| riscv-tests | 42 | 12.234 | 12.234 | 13.664 | 1,117 |
| Riesgos dirigidos | 1 | 48 | 48 | 60 | 1,250 |
| Programas por semilla | 16 | 8.972 | 8.972 | 12.057 | 1,344 |
| Microbenchmarks completos | 7 | 803 | 803 | 1.151 | 1,433 |
| **Total** | **66** | **22.057** | **22.057** | **26.932** | **1,221** |

El CPI se obtiene dividiendo los ciclos de ejecución por las instrucciones retiradas. Para los programas completos, la medida incluye el llenado inicial del pipeline de cuatro ciclos y termina al retirar la escritura de PASS. Quedan fuera los ciclos de carga y Reset. El monociclo retira una instrucción por flanco durante la ejecución, por lo que su CPI es 1 en los 66 programas.

El pipeline emplea 4.875 ciclos adicionales. El banco comprobó, en cada programa, la identidad `ciclos = retiros + 4 + pausas + 2 × redirecciones`. En el conjunto completo se cuentan 264 ciclos de llenado, 883 pausas por dependencia de carga y 1.864 redirecciones, que ocasionan 3.728 ciclos adicionales.

| Patrón | Instrucciones de la ventana | Ciclos monociclo | Ciclos pipeline | CPI pipeline |
| --- | ---: | ---: | ---: | ---: |
| ALU independiente | 64 | 64 | 64 | 1,000 |
| ALU con dependencia RAW | 64 | 64 | 64 | 1,000 |
| Carga independiente | 128 | 128 | 128 | 1,000 |
| Carga y consumidor inmediato | 128 | 128 | 192 | 1,500 |
| Branch no tomado | 64 | 64 | 64 | 1,000 |
| Branch tomado | 64 | 64 | 192 | 3,000 |
| JALR dependiente | 192 | 192 | 320 | 1,667 |

Cada patrón se repite 64 veces. Se mide la diferencia de ciclos entre los retiros de `measure_begin` y `measure_end`, dividida por la diferencia en número de retiros. Se excluyen de esta ventana el llenado inicial y las instrucciones de comprobación final. La pausa en una etapa anterior al retiro de la marca puede quedar fuera del contador de eventos de la ventana, aunque su efecto aparezca en la distancia entre retiros. El balance de ciclos y eventos se comprueba sobre el programa completo.

El reenvío del pipeline resuelve las dependencias entre operaciones de ALU sin introducir pausas. La dependencia inmediata de una carga añade un ciclo y el salto tomado añade dos debido a la invalidación de las instrucciones más jóvenes. Estos costos explican el aumento del CPI en los programas por semilla y en los microbenchmarks de control de flujo.

[Resultados por programa](Resultados/programas.csv) · [Ventanas de microbenchmarks](Resultados/microbenchmarks.csv) · [Trazas de XSim](Resultados/rendimiento.zip) · [Identidad de fuentes y ELF](Resultados/rendimiento.json)

## 3. Diagnóstico de recursos y síntesis

Se sintetizaron ambos tops con Vivado 2024.2 para el Artix-7 `xc7a35tcpg236-1`, empleado en la medición anterior de la unidad de interrupciones. Se intentó utilizar el Zynq de la placa documentada en las restricciones heredadas, pero esa parte no está instalada en Vivado. Los resultados corresponden al Artix-7 disponible. El reloj objetivo es de 15 ns (66,667 MHz). Las restricciones de entrada y salida establecen un retardo máximo de 2 ns y mínimo de 0 ns. La implementación física utiliza asignación automática de pines sin el XDC de una placa concreta. [Diagnóstico de disponibilidad del dispositivo](Resultados/diagnostico_parte.zip)

### 3.1 Lógica del procesador

Con `MEM_ADDR_BITS=16`, se mantuvieron IMEM y DMEM como cajas negras durante la síntesis fuera de contexto. El banco de registros se sintetizó en ambos diseños y las interfaces de memoria permanecieron conectadas. Esto permite cuantificar la lógica del core conservando su mapa normal de 64 KiB por memoria.

| Recurso | Monociclo | Pipeline |
| --- | ---: | ---: |
| LUT totales | 652 | 1.431 |
| LUT como lógica | 604 | 1.383 |
| LUT como memoria | 48 | 48 |
| Flip-flops | 32 | 781 |
| BRAM | 0 | 0 |
| DSP | 0 | 0 |

El pipeline utiliza 2,19 veces las LUT del monociclo y 749 flip-flops adicionales. En el informe jerárquico, la ALU utiliza 342 LUT en ambos diseños y el banco de registros utiliza 113 LUT, de las cuales 48 se mapean como memoria distribuida. El procesador segmentado requiere registros entre etapas, lógica de reenvío y control de riesgos. El módulo `Machine_CSRS` representa 676 LUT y 129 flip-flops, de modo que una parte importante del incremento en lógica procede de la gestión de excepciones e interrupciones.

[Informe del monociclo](Resultados/RV32I_isolated_16/informes.zip) · [Informe del pipeline](Resultados/RV32I_Pipe_IRQ_isolated_16/informes.zip)

### 3.2 Memorias reales

La síntesis integrada usa las memorias originales de `core/monociclo` con un parámetro común de capacidad. Vivado emitió `Synth 8-4767` para `Data_memory`, identificando varias escrituras mediante direcciones diferentes en el mismo proceso. El mapeo convierte la matriz `my_mem` de DMEM en flip-flops. La memoria de instrucciones sí se reconoce como RAM distribuida.

La RAM de datos admite escrituras de byte, media palabra y palabra, incluidos accesos desalineados que cruzan palabras. La implementación actual expresa las escrituras de sus cuatro bytes con índices variables. El simulador RTL ha verificado este comportamiento, pero la síntesis no obtiene una RAM con los puertos correspondientes.

Si se mantiene este mapeo, 64 KiB de DMEM requerirían al menos 524.288 bits de almacenamiento en flip-flops. El Artix-7 seleccionado dispone de 41.600 registros de slice. El tamaño lógico de memoria validado en simulación requiere una arquitectura de memoria distinta para su integración en este dispositivo. La caracterización de temporización se realiza con las memorias reducidas, manteniendo la misma lógica RTL y el mismo parámetro en ambos diseños.

| Capacidad por memoria | Diseño | LUT tras síntesis | Flip-flops | LUT de DMEM | Flip-flops de DMEM | Resultado de implementación |
| --- | --- | ---: | ---: | ---: | ---: | --- |
| 256 B | Monociclo | 11.045 | 2.080 | 10.355 | 2.048 | Ruteado |
| 256 B | Pipeline | 11.777 | 2.829 | 10.355 | 2.048 | Ruteado |
| 1 KiB | Monociclo | — | — | — | — | Límite de 900 s durante síntesis |
| 1 KiB | Pipeline | 46.283 | 8.973 | 44.715 | 8.192 | Rechazado por utilización |

Con 256 B, la DMEM representa el 93,75 % de las LUT sintetizadas del monociclo y el 87,93 % del pipeline. El incremento de capacidad a 1 KiB en el pipeline llevó la utilización total a 46.283 LUT, el 222,51 % de la capacidad del dispositivo. Después de `opt_design`, el emplazador rechazó el diseño con el diagnóstico `DRC UTLZ-1`. Requería 46.076 LUT de lógica y disponía de 20.800. La síntesis del monociclo de 1 KiB alcanzó el límite de 900 segundos durante la optimización temporal, por lo que no se obtuvo un recuento final para ese caso.

La causa principal del costo de integración es la implementación de DMEM compartida por los dos diseños. El mapa de 64 KiB se conserva en la versión validada a nivel RTL. La síntesis de la lógica aislada y la implementación de 256 B permiten comparar los procesadores sin modificar el RTL de producción. Se archivaron los informes completos de cada intento y se corrigió el ejecutor para finalizar el árbol de procesos de Vivado y conservar el resultado cuando vence el tiempo asignado.

[Área por etapa y por módulo](Resultados/area.csv) · [Intentos de síntesis](Resultados/intentos_sintesis.csv) · [Diagnóstico del monociclo de 1 KiB](Resultados/RV32I_integrated_10/informes.zip) · [Diagnóstico del pipeline de 1 KiB](Resultados/RV32I_Pipe_IRQ_integrated_10/informes.zip)

## 4. Temporización después del ruteo

Para la configuración común de 256 B por memoria se ejecutaron síntesis, optimización, emplazamiento, optimización física y ruteo. Se completaron todas las conexiones requeridas, con cero errores de ruteo en los dos diseños. `check_timing` registró cero registros sin reloj, cero endpoints internos sin restricción y cero puertos sin los retardos asignados. Ambos diseños superaron la comprobación de hold con el objetivo de 15 ns y presentaron violaciones de setup.

| Métrica | Monociclo | Pipeline |
| --- | ---: | ---: |
| LUT tras ruteo | 11.936 | 11.611 |
| Flip-flops tras ruteo | 2.085 | 2.829 |
| Redes ruteadas | 11.433 | 12.658 |
| WNS global (ns) | −14,361 | −0,842 |
| TNS global (ns) | −21.138,977 | −70,188 |
| Endpoints con violaciones de setup | 4.233 | 133 |
| WHS global (ns) | +0,068 | +0,062 |
| WNS entre registros (ns) | −8,170 | −0,842 |
| Periodo estimado entre registros (ns) | 23,170 | 15,842 |
| **Frecuencia estimada entre registros (MHz)** | **43,159** | **63,123** |
| Frecuencia estimada con restricciones de E/S (MHz) | 34,059 | 63,123 |

La frecuencia estimada se obtiene del análisis estático de la red ruteada, mediante `T_estimado = T_objetivo − WNS` y `f_estimada = 1000 / T_estimado`, con el periodo en ns y la frecuencia en MHz. Se presentan el resultado entre registros, relevante para la ejecución interna del core, y el resultado global, que incorpora los retardos de entrada y salida especificados. La estimación representa el límite de setup observado en esta implementación y estas restricciones. Quedó pendiente repetir el cierre temporal con una frecuencia relajada y las restricciones eléctricas y de pines de una placa real. Los informes DRC contienen avisos de estándares y asignación de pines (`NSTD-1`, `UCIO-1`, `CFGBVS-1`) y de colocación de LUT en slice. No se generó bitstream ni se realizó una medición en FPGA.

### 4.1 Caminos críticos

En el monociclo, el peor camino entre registros parte de `PC_reg[4]` y llega a `DataMem/my_mem_reg[37][13]/D`. El fetch, la lectura de operandos, el cálculo de dirección y el almacenamiento pueden pertenecer al mismo ciclo. La ruta global más larga termina en la salida combinacional `RESULT[31]`, que también requiere satisfacer el retardo de salida. Por ello, la estimación global de reloj es menor que la estimación interna.

En el pipeline, la ruta más lenta parte de `instrW_reg[9]`, un bit del registro destino en W, y llega a `fetchFaultD_reg/CE`. El informe identifica la lógica de selección de operandos, el cálculo en la ALU, la condición de salto y la habilitación de la etapa D. Tiene 24 niveles lógicos y un retardo de datos de 15,676 ns, compuesto por 5,461 ns de lógica y 10,215 ns de interconexión. La ruta muestra el costo temporal del reenvío y del control de redirección entre etapas. La reducción del camino crítico interno respecto del monociclo es del 31,63 %, equivalente a una frecuencia estimada 46,25 % mayor.

[Implementación del monociclo](Resultados/RV32I_integrated_8/informes.zip) · [Implementación del pipeline](Resultados/RV32I_Pipe_IRQ_integrated_8/informes.zip) · [Datos de temporización](Resultados/temporizacion.csv)

## 5. Rendimiento efectivo estimado

Se compilaron siete programas compactos con ocho repeticiones de cada patrón y datos dentro de la memoria de 256 B. Los mismos programas también se ejecutaron con 1 KiB. Se compararon las trazas de los dos cores, se comprobó la escritura PASS y el banco exigió que las ventanas produjeran los ciclos previstos por el patrón. En ambos tamaños se obtuvieron los mismos CPI que en los microbenchmarks con memorias de 64 KiB.

La estimación de rendimiento para la configuración ruteada de 256 B combina el CPI de esos programas con la frecuencia entre registros. Se emplea `MIPS = frecuencia en MHz / CPI`. Las cifras son estimaciones de rendimiento interno que se corresponden con el tamaño de memoria de la implementación física. Se conservan en el CSV los valores que incluirían las restricciones de E/S.

| Patrón | CPI monociclo | CPI pipeline | MIPS monociclo | MIPS pipeline | Aceleración pipeline |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| ALU independiente | 1,000 | 1,000 | 43,159 | 63,123 | 1,463× |
| ALU RAW | 1,000 | 1,000 | 43,159 | 63,123 | 1,463× |
| Carga independiente | 1,000 | 1,000 | 43,159 | 63,123 | 1,463× |
| Carga con dependencia | 1,000 | 1,500 | 43,159 | 42,082 | 0,975× |
| Branch no tomado | 1,000 | 1,000 | 43,159 | 63,123 | 1,463× |
| Branch tomado | 1,000 | 3,000 | 43,159 | 21,041 | 0,488× |
| JALR dependiente | 1,000 | 1,667 | 43,159 | 37,874 | 0,878× |

![Comparación de recursos, CPI y aceleración estimada](Resultados/comparacion.png)

La ganancia de frecuencia se convierte en un aumento de rendimiento cuando las instrucciones se retiran a razón de una por ciclo. Las pausas de carga consumen casi toda esa ganancia y los saltos tomados reducen el rendimiento del pipeline en estos patrones. La aceleración depende de la mezcla de instrucciones. En particular, para los 66 programas de 64 KiB el pipeline necesita una relación de frecuencias superior a 1,221 para superar al monociclo. Para los 42 riscv-tests, el umbral es 1,117. El rendimiento absoluto de esos 66 programas depende de la implementación física de las memorias de 64 KiB y sus rutas críticas.

[Trazas compactas de 256 B](Resultados/compacto_8.zip) · [Trazas compactas de 1 KiB](Resultados/compacto_10.zip) · [CPI compacto](Resultados/compacto_8.csv) · [Rendimiento estimado](Resultados/rendimiento_estimado.csv) · [Umbrales por grupo](Resultados/cpi_agregado.csv)

## 6. Conclusión

La comparación confirma que la segmentación aumenta la frecuencia interna estimada, a cambio de registros adicionales, control de dependencias y penalizaciones de flujo. El beneficio es medible en las secuencias de ALU y cargas independientes. Los saltos tomados y el consumidor de una carga muestran los casos en que el CPI limita la aceleración.

La principal limitación física encontrada es la inferencia de DMEM. Con la implementación actual, los recursos necesarios crecen rápidamente incluso al pasar de 256 B a 1 KiB. Para llevar el sistema a FPGA, la mejora prioritaria sería una organización de memoria que permita inferir RAM distribuida o BRAM con un número de puertos realizable. Si se elige lectura síncrona con BRAM, será necesario adaptar la temporización de acceso y volver a verificar las pausas, dependencias y excepciones de memoria. La ruta de redirección del pipeline es un objetivo adicional para optimizar la frecuencia una vez resuelto el soporte de memoria.

El desarrollo funcional de los dos cores puede cerrarse con el alcance validado y estas restricciones físicas documentadas. La implementación en FPGA del mapa nominal permanece pendiente. La ampliación de ISA y el predictor de saltos podrán evaluarse en función de un objetivo de rendimiento y de una memoria que pueda implementarse en el dispositivo elegido.

## 7. Reproducción

Desde la raíz de `LABS`, con Python, XSim, Vivado 2024.2, matplotlib, psutil y GCC/binutils de Vitis en la ruta configurada:

```powershell
python tests/caracterizacion/rendimiento.py
python tests/caracterizacion/compacto.py --bits 8
python tests/caracterizacion/compacto.py --bits 10
python tests/caracterizacion/sintesis.py --top RV32I --mode isolated --bits 16
python tests/caracterizacion/sintesis.py --top RV32I_Pipe_IRQ --mode isolated --bits 16
python tests/caracterizacion/sintesis.py --top RV32I --mode integrated --bits 8
python tests/caracterizacion/sintesis.py --top RV32I_Pipe_IRQ --mode integrated --bits 8
python tests/caracterizacion/resumir.py
```

Para repetir el diagnóstico de capacidad se utilizan los dos últimos comandos de síntesis con `--bits 10`. El límite predeterminado es de 900 segundos y se puede modificar con `--timeout`. El rechazo de implementación o el vencimiento del límite se registran como resultados fallidos. Cada ejecución conserva los informes de Vivado y un manifiesto con SHA-256 de las fuentes y del archivo de evidencias. La versión del ejecutor usada durante la campaña está archivada en [flujo de síntesis inicial](Resultados/flujo_sintesis_inicial.zip). El programa `resumir.py` comprueba las identidades de las fuentes, el estado del ruteo y las restricciones temporales antes de producir las tablas y la gráfica.

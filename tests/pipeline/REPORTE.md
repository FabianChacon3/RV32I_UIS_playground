# Verificación del pipeline RV32I

XSim 2024.2 y Spike coincidieron en las **12.282 instrucciones retiradas** por el pipeline en **43 programas**. La carga por puertos y la lectura y escritura del periférico también pasaron en XSim.

## Diagnóstico y correcciones

El [banco original de diagnóstico](tb_baseline.v) reprodujo dos fallos a 240 ns. El resultado está en [baseline.log](Resultados/baseline.log).

| Caso | Resultado original | Causa y corrección |
| --- | --- | --- |
| `LUI x1,1` seguido de `ADDI x2,x1,1` | `x2=1`, esperado `0x1001` | El bypass de M siempre elegía la salida de la ALU. Ahora reenvía el resultado seleccionado y da prioridad a M sobre W. |
| `BEQ x0,x0,+8` sobre una escritura a `x3` | `x3=9`, esperado `0` | El control invertía el predicado y la ruta de salto usaba una base incorrecta para B. El salto se resuelve en E con PC más inmediato e invalida las instrucciones más jóvenes. |
| `JALR` con fuente recién producida | Riesgo detectado al revisar el RTL | Se usa el operando reenviado en E y se limpia el bit 0. |
| `LW` seguido de un consumidor | Riesgo detectado al revisar el RTL | El stall consulta los operandos que la instrucción realmente usa. La carga avanza a W y su consumidor recibe el dato por bypass. |

El control nuevo mantiene validez por etapa y usa primitivas compartidas con el monociclo. La memoria conserva direccionamiento por bytes, extensión de cargas y accesos desalineados. El banco observa el valor almacenado en el registro tras W y los bytes de un almacén tras M. La traza se emite en orden de retiro, una fila por instrucción válida.

La prueba [hazards.S](hazards.S) comprueba forwarding consecutivo, dos dependencias inmediatas tras LW, ausencia de un stall por coincidencia con bits de un inmediato, protección de x0, vaciado de un store y un ADDI, y JAL y JALR. Su corrida retiró 48 instrucciones en 60 ciclos, con dos stalls y tres redirecciones.

## Fuente upstream y compilaci?n

Se reutilizan los 42 ELF de la [suite del monociclo](../riscv/REPORTE.md), construidos desde el commit `61d7d4863db26c864aeeb84c8381b614b762085e` de riscv-tests. El ejecutor verifica sus SHA-256 antes de convertirlos en im?genes IMEM/DMEM. Los casos propios se compilan con el GCC RISC-V de Vitis 2024.2 y `-march=rv32i -mabi=ilp32`. Spike est? fijado al commit `0d00c02cba00e9cf021ee91ae4d47179021b856c`.

## Adaptaci?n del entorno de pruebas

Ambos modelos ejecutan el mismo ELF en un entorno bare-metal con entrada en cero y se?al PASS mediante un store a `0xf000`. Spike usa `RV32I_zicclsm` para permitir accesos desalineados en este mapa. El banco cuenta el retiro en W, toma el registro despu?s de escribirlo y captura los bytes escritos en M. Compara PC, instrucci?n, siguiente PC, registro y operaci?n de memoria en orden. El perif?rico se verifica por los puertos del RTL en un caso separado.

## Selecci?n, cobertura y exclusiones

El generador [stress.py](stress.py) mezcla aritm?tica, cargas, almacenes y branches con 80 bloques por semilla. Var?a registros, valores, offsets y secuencias. Cada programa incluye accesos alineados y desalineados, saltos hacia atr?s, un acceso en el extremo superior v?lido de DMEM y un barrido final de la zona de datos para observar efectos colaterales. Los fuentes y ELF generados quedan en el ZIP de evidencias.

| Grupo observado en el banco | Categor?as y eventos |
| --- | --- |
| Load-use | ALU 304, direcci?n de store 64, dato de store 313, branch 123 y JALR 16 |
| Forwarding | M?rs1 4.895, M?rs2 2.931, W?rs1 2.304, W?rs2 658 y prioridad de M 1.168 |
| Control y cancelaci?n | Branch no tomado 1.717, tomado 1.681, salto hacia atr?s 1.410, descarte de store 157, descarte de instrucci?n con escritura 1.371 y cancelaci?n con M/W ocupados 2 |

Las comprobaciones inmediatas se evaluaron a lo largo de 25.952 ciclos observados. Incluyeron 820 pausas comprobadas y 1.798 vaciados comprobados. El banco verifica que la pausa mantiene PC e instrucci?n en F/D e inserta una burbuja, que el redirect invalida las entradas j?venes, que las instrucciones viejas avanzan y que Reset y carga bloquean los efectos pendientes. Los dos escenarios de cancelaci?n comprueban tambi?n el valor final del registro y de la palabra de RAM.

| Defecto introducido en una copia temporal | Comprobaci?n que fall? |
| --- | --- |
| Conservar D tras una redirecci?n | Vaciado tras resolver el salto |
| Anular el stall de carga | Detecci?n de load-use |
| Dar prioridad al dato m?s viejo en rs1 | Selecci?n de forwarding |

La campa?a mide categor?as funcionales definidas para este dise?o. Quedan fuera UVM, cobertura estructural y formal, `fence_i`, traps, CSRs y tiempos f?sicos de memoria. Se prueban las secuencias, registros, direcciones v?lidas y semillas seleccionados.

## Ciclos e instrucciones

| Los mismos 42 ELF RV32I | Instrucciones retiradas | Ciclos | CPI agregado |
| --- | ---: | ---: | ---: |
| Monociclo | 12.234 | 12.234 | 1,000 |
| Pipeline | 12.234 | 13.664 | 1,117 |

Los 1.430 ciclos adicionales se descomponen en 168 de llenado, 208 de `load-use` y 1.054 por 527 saltos tomados a dos ciclos cada uno. Cada programa inicia con el pipeline vacío y termina cuando se retira la escritura PASS a `tohost`. El banco comprueba la identidad `ciclos = retiros + 4 + stalls + 2 × redirecciones` por programa. Las cifras corresponden a ciclos de simulación. El tiempo de ejecución físico depende de la frecuencia alcanzable por cada diseño.

## Repetir las pruebas

El flujo usa Python, Vivado/XSim, binutils y GCC de Vitis, y la [imagen local de Spike](../spike/README.md). Si la imagen aún no existe, créala con `docker build -t rv32i-spike:0d00c02 tests/spike`. La suite reutiliza los 42 ELF archivados de la corrida del monociclo y comprueba sus hashes antes de convertirlos en imágenes de memoria. El caso dirigido se compila por separado.

```powershell
python tests/pipeline/run.py --baseline
python tests/pipeline/run.py --negative-checks
python tests/pipeline/run.py --seed 1
```

El modo `--seed` ejecuta esa semilla y el caso dirigido en un directorio propio bajo `build/`. Al repetir la semilla 16 coincidieron el fuente, los segmentos cargados del ELF y las dos trazas completas. El hash del ELF recompilado varió en la tabla de cadenas, fuera de los segmentos cargados. Usa `--toolchain` para indicar otra carpeta con los ejecutables GCC y objcopy de RISC-V. El script compara PC, instrucción, destino de control, escrituras de registros y accesos de memoria con los commits de Spike. Incluye `ma_data` con Spike configurado para accesos desalineados. La cobertura corresponde a los programas probados y excluye `fence_i`, traps y CSRs. Quedan pendientes síntesis, timing y prueba en FPGA.

## Evidencias

![Resumen de la campaña de verificación del pipeline](Capturas/verificacion_pipeline.png)

| Evidencia | Contenido |
| --- | --- |
| [resultados.csv](Resultados/resultados.csv) | Ciclos, CPI, retiros, stalls y redirecciones por programa. |
| [resumen.json](Resultados/resumen.json) | Veredicto, versión de Spike y hashes de RTL y ELF. |
| [xsim.log](Resultados/xsim.log) | Transcripción con los resultados del periférico y de cada programa. |
| [trazas.zip](Resultados/trazas.zip) | Trazas de los 59 programas, fuentes y ELF propios, y logs de los tres controles negativos. |
| [Informe original](../../docs/entregas/pipeline/Pipeline.pdf) | Documentación de la entrega previa. |

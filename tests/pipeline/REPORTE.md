# Corrección del pipeline y pruebas de riscv-tests

## Resultado

La versión corregida está en [core/pipeline](../../core/pipeline). El diagnóstico de la entrega, con el detalle por etapa y el resultado esperado frente al medido, está en la [auditoría del pipeline](../../docs/auditoria/AUDITORIA_PIPELINE.md).

| Verificación | Resultado |
| --- | --- |
| Repetición de la auditoría dirigida | 68 de 68 comprobaciones sobre el RTL corregido. En la entrega fallaron 33. |
| Programas RV32I de riscv-tests | 42 de 42 PASS. |
| Programa dirigido de riesgos | 1 de 1 PASS. |
| Programas generados por semilla | 16 de 16 PASS. |
| Comparación con Spike | 59 programas y 21.254 instrucciones retiradas. Coincidencia en los campos comparados. |
| Controles negativos | 3 fallos inyectados detectados por sus comprobaciones. |

La auditoría retrospectiva se ejecutó con el mismo banco sobre los dos RTL. La campaña con Spike se hizo sobre el diseño corregido. Ambas son simulaciones de comportamiento en XSim 2024.2 mediante bancos autocorrectivos, sin UVM.

## Qué se corrigió

| Ruta o módulo | Cambio |
| --- | --- |
| D y RegFile | Lecturas combinacionales y bypass W→D para escrituras coincidentes con la captura en E. |
| M/W→E | Selección del dato disponible para escribir. M gana si ambos productores coinciden. Los datos de una carga se reenvían desde W. |
| `Hazard_Unit.v` | Detección de load-use según opcode y fuentes usadas. Retiene F/D un ciclo e inserta una burbuja en E. |
| E y control de flujo | Predicado explícito para el branch, destino relativo al PC en B/JAL y suma con el rs1 reenviado en JALR con el bit 0 limpio. |
| Validez, Reset y carga | La redirección invalida las dos instrucciones jóvenes. Reset y carga vacían las etapas y bloquean GPR, DMEM y periférico. |
| PC y memoria | Direcciones completas, extensión por tipo de carga, escritura por bytes y decodificación de la ventana I/O sin reflejar direcciones altas. |
| Operaciones de comparación | Se usa la decodificación compartida con el monociclo, con AUIPC y comparaciones signed/unsigned. |

El [parche](../../docs/correcciones/PIPELINE.patch) muestra los cambios de `RV32I_Pipe.v` y `Hazard_Unit.v`. Las primitivas compartidas proceden del [monociclo corregido](../../core/monociclo/README.md).

## Fuente upstream y compilación

Se ejecutaron los 42 ELF RV32I archivados en la [campaña del monociclo](../riscv/REPORTE.md), provenientes de `riscv-tests/isa/rv32ui`. El ejecutor comprueba los SHA-256 de esos ELF antes de generar imágenes de memoria. Los casos propios se compilan con GCC RISC-V de Vitis 2024.2 y `-march=rv32i -mabi=ilp32`. La versión de Spike se comprueba al iniciar la comparación. [riscv-tests](https://github.com/riscv-software-src/riscv-tests) · [Flujo con Spike](../spike/README.md)

## Adaptación del entorno de pruebas

XSim y Spike ejecutan el mismo ELF desde PC cero. Una escritura a `0xf000` comunica el veredicto. Spike usa `RV32I_zicclsm` para modelar los accesos desalineados de este entorno. El banco de XSim toma el dato realmente escrito en RegFile y los bytes escritos por un store en M. La comparación por retiro cubre PC, instrucción, siguiente PC, escritura en GPR y acceso a memoria. El periférico se comprueba mediante los puertos del RTL. Los fallos de aserción o una salida FAIL a `tohost` interrumpen el ejecutor antes de la comparación con Spike. En ese caso se conserva la transcripción y la traza parcial en el directorio de ejecución.

## Selección, cobertura y exclusiones

[hazards.S](hazards.S) retira 48 instrucciones en 60 ciclos. Comprueba reenvío consecutivo, dependencias tras LW, pausas falsas, protección de x0, vaciado de un store y un ADDI, JAL y JALR. [stress.py](stress.py) genera 80 bloques por semilla, alternando aritmética, memoria y control de flujo. También prueba accesos desalineados, saltos hacia atrás, accesos al extremo superior de DMEM y un barrido final de datos.

| Grupo observado | Eventos |
| --- | --- |
| Load-use | ALU 304, dirección de store 64, dato de store 313, branch 123 y JALR 16. |
| Forwarding | M→rs1 4.895, M→rs2 2.931, W→rs1 2.304, W→rs2 658 y prioridad de M 1.168. |
| Control y cancelación | Branch no tomado 1.717, tomado 1.681, salto hacia atrás 1.410, descarte de store 157, descarte de instrucción con escritura 1.371 y cancelación con M/W ocupados 2. |

Las comprobaciones inmediatas observaron 25.952 ciclos, incluidas 820 pausas y 1.798 redirecciones. El monitor comprueba la retención de F/D y la burbuja en E, el vaciado ante una redirección, el avance de las instrucciones anteriores y el bloqueo de efectos pendientes. Los casos de Reset y carga con M/W ocupados comprueban además el contenido final del registro y la RAM.

| Defecto introducido en una copia de prueba | Comprobación que falló |
| --- | --- |
| Conservar D tras una redirección | Vaciado tras resolver el salto. |
| Anular la pausa por load-use | Detección de load-use. |
| Dar prioridad a W cuando M contiene un dato más reciente para rs1 | Selección de forwarding. |

Las 16 categorías corresponden a eventos definidos para este banco. Quedan fuera cobertura estructural, verificación formal, `fence.i`, excepciones, CSRs y temporización física. La comparación con Spike verifica efectos arquitectónicos y las comprobaciones SystemVerilog localizan transiciones de etapa.

## Ciclos e instrucciones

| Los mismos 42 ELF RV32I | Instrucciones retiradas | Ciclos | CPI agregado |
| --- | ---: | ---: | ---: |
| Monociclo | 12.234 | 12.234 | 1,000 |
| Pipeline | 12.234 | 13.664 | 1,117 |

Los 1.430 ciclos adicionales corresponden a 168 de llenado, 208 pausas load-use y 1.054 ciclos por 527 saltos tomados. El banco verifica `ciclos = retiros + 4 + stalls + 2 × redirecciones` para cada programa. Son ciclos de simulación. Para comparar tiempo de ejecución físico hace falta medir la frecuencia alcanzable de ambos diseños bajo restricciones equivalentes.

## Repetir las pruebas

La auditoría requiere Python y XSim en `PATH`. La regresión también usa el GCC y binutils de Vitis y Docker con la imagen local de Spike. Si aún no existe, se construye con `docker build -t rv32i-spike:0d00c02 tests/spike`. Usa `--toolchain` para indicar la carpeta con los ejecutables GCC y objcopy.

```powershell
python tests/pipeline/run.py --audit
python tests/pipeline/run.py --negative-checks
python tests/pipeline/run.py --seed 16
```

`--audit` repite los 24 escenarios en XSim y guarda comprobaciones, trazas por ciclo y ondas. `--negative-checks` ejecuta la campaña de 59 ELF y los tres controles negativos y actualiza `tests/pipeline/Resultados`. La repetición durante la auditoría se hizo en una copia de los archivos versionados para preservar esa evidencia. `--seed` ejecuta la semilla elegida y el caso dirigido en un directorio propio. Al repetir la semilla 16 coincidieron el ensamblador generado, los segmentos cargables del ELF y las dos trazas completas. El ELF recompilado varió en la tabla de cadenas, fuera de los segmentos ejecutados.

## Evidencias

![Resumen de la campaña de verificación del pipeline](Capturas/verificacion_pipeline.png)

| Evidencia | Contenido |
| --- | --- |
| [resultados.csv](Resultados/resultados.csv) | Ciclos, CPI, retiros, stalls y redirecciones por programa. |
| [resumen.json](Resultados/resumen.json) | Veredicto, versión de Spike y hashes de RTL y ELF. |
| [xsim.log](Resultados/xsim.log) | Transcripción de la campaña, incluido el periférico. |
| [trazas.zip](Resultados/trazas.zip) | Trazas de los 59 programas, fuentes y ELF propios, y logs de los tres controles negativos. |
| [Auditoría del pipeline](../../docs/auditoria/AUDITORIA_PIPELINE.md) | Diagnóstico, transcripciones, comprobaciones, trazas por ciclo y WDB de ambas versiones. |

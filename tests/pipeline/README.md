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

## Ciclos e instrucciones

| Los mismos 42 ELF RV32I | Instrucciones retiradas | Ciclos | CPI agregado |
| --- | ---: | ---: | ---: |
| Monociclo | 12.234 | 12.234 | 1,000 |
| Pipeline | 12.234 | 13.664 | 1,117 |

Los 1.430 ciclos adicionales se descomponen en 168 de llenado, 208 de `load-use` y 1.054 por 527 saltos tomados a dos ciclos cada uno. Cada programa inicia con el pipeline vacío y termina cuando se retira la escritura PASS a `tohost`. El banco comprueba la identidad `ciclos = retiros + 4 + stalls + 2 × redirecciones` por programa. Las cifras corresponden a ciclos de simulación. El tiempo de ejecución físico depende de la frecuencia alcanzable por cada diseño.

## Reproducir

El flujo usa Python, Vivado/XSim, binutils y GCC de Vitis, y la [imagen local de Spike](../spike/README.md). Si la imagen aún no existe, créala con `docker build -t rv32i-spike:0d00c02 tests/spike`. La suite reutiliza los 42 ELF archivados de la corrida del monociclo y comprueba sus hashes antes de convertirlos en imágenes de memoria. El caso dirigido se compila por separado.

```powershell
python tests/pipeline/run.py --baseline
python tests/pipeline/run.py
```

Usa `--toolchain` para indicar otra carpeta con los ejecutables GCC y objcopy de RISC-V. El script compara PC, instrucción, destino de control, escrituras de registros y accesos de memoria con los commits de Spike. Incluye `ma_data` con Spike configurado para accesos desalineados. La cobertura corresponde a los programas probados y excluye `fence_i`, traps y CSRs. Quedan pendientes síntesis, timing y prueba en FPGA.

| Evidencia | Contenido |
| --- | --- |
| [resultados.csv](Resultados/resultados.csv) | Ciclos, CPI, retiros, stalls y redirecciones por programa. |
| [resumen.json](Resultados/resumen.json) | Veredicto, versión de Spike y hashes de RTL y ELF. |
| [xsim.log](Resultados/xsim.log) | Transcripción con los resultados del periférico y de cada programa. |
| [trazas.zip](Resultados/trazas.zip) | Trazas de los 43 programas en RTL y Spike, y ELF del caso dirigido. |
| [Informe original](../../docs/entregas/pipeline/Pipeline.pdf) | Documentación de la entrega previa. |

# Auditoría del procesador pipeline

Fecha de la auditoría retrospectiva del 19 de diciembre de 2026. Top `RV32I_Pipe`, con el [RTL entregado](../historico/pipeline) como diseño bajo diagnóstico y el [RTL vigente](../../core/pipeline) como referencia para repetir las comprobaciones.

## Dictamen

**FAIL funcional en la entrega.** La segmentación de cinco etapas está elaborada, pero el original toma decisiones con datos de otros ciclos, enruta mal algunos destinos y permite efectos de instrucciones descartadas. La reproducción inicial de cinco instrucciones mostraba dos síntomas. Esta auditoría posterior a la corrección reconstruye el diagnóstico sobre las fuentes de la entrega y comprueba cada mecanismo con un caso independiente.

El RTL vigente pasa las 68 comprobaciones de este banco. La [corrección aplicada y su regresión](../../tests/pipeline/REPORTE.md) tienen evidencia propia y preceden a esta auditoría retrospectiva.

## Método y resultados

Se contrastaron el [informe de entrega](../entregas/pipeline/Pipeline.pdf), el [anexo de módulos](../entregas/pipeline/modulos_pipeline.pdf), el [informe de placement](../entregas/pipeline/Placement.pdf), los 27 archivos Verilog archivados y las dos representaciones del programa. Los 27 Verilog, las cuatro imágenes de bytes, `programa.hex` y el informe principal coinciden byte a byte con `EntregaPipeline.zip`, disponible en la carpeta local de originales. El ZIP no trae un banco de pruebas ni un proyecto Vivado.

Se elaboró cada RTL por separado con XSim 2024.2, en simulación de comportamiento y con reloj de 10 ns. El banco usa las mismas expectativas en ambas elaboraciones. Precarga instrucciones, operandos y datos conocidos por jerarquía cuando necesita aislar una ruta. Los escenarios de carga, Reset y periférico también ejercen los puertos del top. Antes de cada caso se drenan las etapas con instrucciones sin efectos. Se muestrea en el flanco de bajada, una vez asentadas las actualizaciones del flanco de subida. El ciclo 1 corresponde al primer avance tras la preparación.

El contrato incluye operandos de la instrucción en curso, prioridad del productor más joven, un ciclo de pausa para una dependencia inmediata de una carga, descarte de F/D ante un salto tomado en E, y bloqueo de efectos pendientes al activar Reset o carga. La pausa y el descarte son el contrato de este pipeline. La semántica de las instrucciones se toma de la especificación. [RISC-V International, RV32I 2.1](https://docs.riscv.org/reference/isa/v20260120/unpriv/rv32.html)

| Banco y diseño | Ejecución | Veredicto |
| --- | --- | --- |
| Reproductor inicial, RTL entregado | Cinco instrucciones, observado a 240 ns. | Dos resultados incorrectos. |
| Auditoría, RTL entregado | 24 escenarios, 68 comprobaciones. | **FAIL**. 33 discrepancias en 22 escenarios. |
| Auditoría, RTL vigente | Los mismos 24 escenarios y 68 comprobaciones. | **PASS**. 68 de 68 comprobaciones. |

En el original pasaron completos la prioridad M sobre W para dos productores aritméticos y el escenario de carga por puertos con lectura y escritura en el periférico. También pasaron comprobaciones individuales como la protección de x0 y la pausa de una dependencia real. Las 33 discrepancias incluyen las consecuencias de un mismo mecanismo en ciclos distintos.

## Hallazgos prioritarios

### 1. Crítico. Decode entrega el operando de otra instrucción

El banco histórico registra ambas lecturas en el flanco. El mismo flanco actualiza la instrucción en D y captura el operando de D en E. Así, la salida de lectura corresponde a la dirección previa. Los bypass ayudan cuando hay productores recientes, pero no resuelven el cambio entre dos fuentes con valores ya almacenados. [regfile.v](../historico/pipeline/regfile.v#L21) · [IDecoder.v](../historico/pipeline/IDecoder.v#L29) · [RV32I_Pipe.v](../historico/pipeline/RV32I_Pipe.v#L181)

**Evidencia.** `lectura_regfile` prepara `x10=23` y pone un NOP antes de `addi x11,x10,1`. En D, ciclo 2, la salida vale 0. El mismo 0 llega a E en el ciclo 3. `x11` termina en 1 y se esperaba 24. La corrección propuesta es lectura combinacional, escritura síncrona y bypass explícito de W a D.

### 2. Crítico. Un LW toma el dato anterior y lo reenvía al consumidor

DMEM registra la lectura en el mismo flanco que captura `ReadDataM` en M/W. Con asignaciones no bloqueantes, W contiene el valor previo de DMEM. El top usa `PeriphSystem` para llegar a DMEM. El archivo `ReadMemory.v` acompaña la entrega, pero no es la instancia usada por este top. [Data_memory.v](../historico/pipeline/Data_memory.v#L23) · [PeriphSystem.v](../historico/pipeline/PeriphSystem.v#L51) · [registro M/W](../historico/pipeline/RV32I_Pipe.v#L267)

**Evidencia.** `lw_aislado` precarga `0x11223344` en la dirección 0 y `0x55667788` en la dirección `0x10`. En el ciclo 3 la dirección M ya es `0x10`, pero el dato M es `0x11223344`. En el ciclo 4, M muestra el dato correcto y W conserva el anterior. En el ciclo 5 se escribe `x5=0x11223344`. En `load_use_real` se comprobó que la pausa retuvo PCF y D y se liberó un ciclo después. Aun así, `x6` queda en `0x11223345` en lugar de `0x55667789`. La pausa funciona en ese escenario y el valor ya está corrompido antes del bypass.

La corrección propuesta es hacer que el dato llegue a M/W con la dirección que lo generó. Una lectura combinacional satisface el contrato de esta versión. Una memoria física síncrona requeriría alinear su latencia con el avance de las etapas.

### 3. Alto. El reenvío desde M ignora la fuente de escritura

Cuando M gana la selección, el bypass entrega siempre `ALUResultM`. W selecciona entre resultado de ALU, dato de memoria, enlace e inmediato. La selección por edad funciona para dos resultados ALU consecutivos. El problema está en el dato que alimenta esa entrada de bypass. [RV32I_Pipe.v](../historico/pipeline/RV32I_Pipe.v#L243) · [Hazard_Unit.v](../historico/pipeline/Hazard_Unit.v#L34) · [WriteBack.v](../historico/pipeline/WriteBack.v#L15)

**Evidencia.** Tras `lui x1,1`, `addi x2,x1,1` selecciona correctamente M en el ciclo 3, pero recibe 0. W escribe `x1=0x1000` y `x2` termina en 1 en lugar de `0x1001`. La corrección propuesta es reenviar el resultado disponible seleccionado en M y tomar el dato de una carga cuando esté disponible en W.

### 4. Crítico. El branch combina una polaridad invertida y una base incorrecta

La ALU entrega 1 cuando el predicado es verdadero y `Zero` indica que esa salida vale cero. El top toma el branch con `BranchE & Zero`. Decode elige la base con `ImmSrcD[0]`, que vale cero para B-type y selecciona `rs1`. [alu_top.v](../historico/pipeline/alu_top.v) · [decisión en E](../historico/pipeline/RV32I_Pipe.v#L241) · [IDecoder.v](../historico/pipeline/IDecoder.v#L53)

**Evidencia.** `BEQ x0,x0,+8` no redirige y `BNE x0,x0,+8` sí. En un caso separado, un BEQ situado en PC `0x0c` con desplazamiento `0x10` calcula `0x10` en lugar de `0x1c`. Se mide `PCTargetE` y se evita que el defecto en la decisión oculte el defecto en la dirección. La corrección propuesta es usar el predicado verdadero y sumar el inmediato al PC de esa instrucción.

### 5. Crítico. Una redirección deja avanzar una instrucción descartada

`Flush_D` sigue la redirección desde E. `Flush_E` sólo se activa por `load-use`. En el flanco de una redirección se limpia el nuevo D, mientras el D anterior se copia a E con sus habilitaciones de escritura. [Hazard_Unit.v](../historico/pipeline/Hazard_Unit.v#L17) · [Flush_D](../historico/pipeline/Hazard_Unit.v#L70) · [captura D/E](../historico/pipeline/RV32I_Pipe.v#L143)

**Evidencia.** `flush_jal_store` usa un JAL incondicional para aislar este problema de los predicados. En el ciclo 2, ambos diseños redirigen hacia `0x0c`. En el ciclo 3, Fetch está en `0x0c` en ambos, pero sólo el original conserva un `SW` en E. En el ciclo 4 ese `SW` habilita M, y la palabra de RAM en `0x10` termina en cero en lugar de `0x55667788`. Un caso hermano detecta `x7=9` por una escritura descartada de D. El enlace `x5=4`, la escritura en el destino y el descarte de la instrucción que estaba en F se comprueban por separado. La corrección propuesta es invalidar ambas instrucciones jóvenes y dejar avanzar las anteriores.

![Señales de redirección y escritura medidas en el caso JAL](pipeline/Evidencias/flush_jal.png)

### 6. Alto. JALR omite el operando reenviado y deja el bit 0 intacto

Decode forma una base de destino con el valor bruto de `rs1`. Execute recibe el rs1 reenviado para la ALU, pero calcula el destino desde la base que llegó de D. La suma tampoco limpia el bit 0. [IDecoder.v](../historico/pipeline/IDecoder.v#L47) · [Execute.v](../historico/pipeline/Execute.v#L49)

**Evidencia.** Con `addi x1,x0,16` seguido de `jalr x5,4(x1)`, la fuente E vale 16 y la ALU entrega 20, pero el destino vale 4. Con `jalr x5,17(x0)` y sin dependencia, el destino vale 17 en lugar de 16. La corrección propuesta es tomar la suma de la ALU sobre el operando reenviado y limpiar ese bit al formar el destino.

### 7. Alto. Reset y la carga de IMEM permiten efectos pendientes

Reset actúa sobre el PC. La entrada `WE_mem` habilita IMEM. La escritura en GPR y la habilitación de DMEM/periférico siguen conectadas a los controles de etapa, sin condición de actividad. [Fetch](../historico/pipeline/Fecth.v#L25) · [RegFile](../historico/pipeline/IDecoder.v#L36) · [periférico y DMEM](../historico/pipeline/RV32I_Pipe.v#L267)

**Evidencia.** En `reset_ocupado` y `carga_ocupada`, antes de cambiar la entrada se comprueba que W va a escribir `x12=9` y M contiene un `SW` a `0x10`. En el siguiente flanco, el original sustituye el valor inicial de RAM por cero y escribe `x12`. En el vigente se preservan RAM y `x12`. La corrección propuesta es bloquear las habilitaciones e invalidar las etapas al entrar en cualquiera de los dos modos.

### 8. Medio. Una coincidencia en el inmediato provoca una pausa falsa

La unidad de riesgos compara los campos de bits de rs1 y rs2 de D con el destino de la carga de E, sin identificar qué operandos usa D. [IDecoder.v](../historico/pipeline/IDecoder.v#L29) · [Hazard_Unit.v](../historico/pipeline/Hazard_Unit.v#L20)

**Evidencia.** Tras `lw x5,16(x0)`, `addi x6,x0,5` usa x0 y un inmediato. El 5 ocupa los bits que otra instrucción usaría como rs2. El original da `stall=1` y PCF permanece en 8 donde debería avanzar a 12. `x6=5` resulta correcto en ambos. La corrección propuesta es comparar sólo operandos utilizados por el opcode y excluir x0.

### 9. Alto. Comparaciones e instrucciones incompletas

El comparador original deriva la comparación signed del signo de A−B y carece de casos unsigned. SLT cae en la suma y AUIPC en el caso por defecto del decodificador principal. [zero_extend_comp.v](../historico/pipeline/zero_extend_comp.v#L10) · [ALU_decoder.v](../historico/pipeline/ALU_decoder.v#L22) · [Main_decoder.v](../historico/pipeline/Main_decoder.v#L96)

**Evidencia.** Para `BLT(0x7fffffff, 0xffffffff)` el predicado original resulta 1. La polaridad invertida deja por coincidencia el PC correcto en ese caso. Con los mismos operandos `BGEU` toma el salto cuando debe seguir de largo. `SLT(2,5)` devuelve 7 y `AUIPC x5,1` en PC 4 deja x5 en cero en lugar de `0x1004`. La corrección propuesta es comparar operandos completos según el signo y decodificar de forma explícita las operaciones requeridas.

## Limitaciones y consistencia de la entrega

### Espacio de direcciones y subconjunto del ISA

- **IMEM.** El original usa PC y destino de 10 bits. `ancho_pc` ejecuta `jal x0,+1024` y constata que el destino y Fetch quedan en cero. El vigente conserva `0x400` y ejecuta la instrucción colocada allí.
- **DMEM.** El original trata los bits bajos de una dirección de byte como un índice de palabras y carece de selección de anchura. La prueba `carga_byte` usa una lectura previa a la misma dirección para separar el problema de signo del problema temporal. LB devuelve `0x55667788` en lugar de `0xffffff88`. SB reemplaza toda la palabra por `0x000000a5` en lugar de dejar `0x556677a5`. [Data_memory.v](../historico/pipeline/Data_memory.v#L3) · [PeriphSystem.v](../historico/pipeline/PeriphSystem.v#L20)
- **I/O.** El top histórico recorta la dirección a 11 bits y el periférico se elige por el bit 10. `alias_periferico` deja los pines en `0x55` con un store a `0x400`. El store siguiente a `0xc00` cambia los pines a cero en el original. El vigente mantiene los pines y conserva la ventana `0x400..0x7ff`. [Top original](../historico/pipeline/RV32I_Pipe.v#L267) · [Top vigente](../../core/pipeline/RV32I_Pipe.v#L85)
- **Alcance vigente.** Las memorias son separadas y el pipeline presupone una latencia fija. Quedan fuera las excepciones precisas, los CSRs, las interrupciones, `fence.i`, la memoria con esperas y la validación de síntesis, timing y FPGA. El banco de auditoría usa direcciones válidas y registra los accesos concretos que verifica. Para depurar fallos de excepción o de espera de memoria habrá que definir primero esos contratos.

### Bancos y programa

Las cuatro imágenes `.mem` reconstruyen 54 palabras y empiezan por `0x02800613`. `programa.hex` tiene 11 palabras y empieza por `0x00500093`. El cargador archivado abre las `.mem`; usar `programa.hex` introduce otro estímulo. El banco nuevo controla explícitamente las instrucciones de cada escenario y registra el resultado antes de pasar al siguiente. El reproductor corto original de la auditoría queda disponible como prueba de humo.

### Informe original y repositorio

El informe del pipeline, páginas 4, 5 y 7, reconoce que la simulación funcional de extremo a extremo quedó incompleta. En página 4 atribuye a la unidad de riesgos los mecanismos de protección, pero `flush_jal_store` muestra una escritura que escapa a esa protección. El informe de placement registra bloques ausentes durante síntesis y el uso de `DONT_TOUCH`. Esas capturas documentan la implementación física de la entrega y no verifican el resultado de las instrucciones.

El repositorio separa RTL activo, fuente archivada, documentación de entrega y pruebas. Los talleres, ejercicios de assembly y ZIP locales están excluidos. Se corrigieron los signos de reemplazo de la documentación de pruebas. La auditoría y el reporte enlazan módulos, bancos y evidencias reproducibles. Las versiones de dependencias se siguen comprobando en la configuración y en los manifiestos. Se reprodujo la regresión de 59 programas desde una copia del contenido versionado, sin depender de los talleres ni de los ELF de directorios `build/` anteriores. El repositorio actual ejecuta las pruebas mediante scripts locales y carece de una integración continua versionada.

### Uso de riscv-tests para depurar

`riscv-tests/isa/rv32ui` sirve como regresión de comportamiento. Los programas comprueban resultados de instrucciones y algunos ejercitan dependencias. Sus ramas de autocomprobación también dependen del correcto funcionamiento del core. El `PASS` de un ELF dice que su condición final se cumplió. Para localizar un fallo de etapa se necesitan comprobaciones de transiciones y señales como las de este banco. Spike permite localizar la primera discrepancia de **estado arquitectónico** en programas que completan la simulación, independientemente de los ciclos de cada implementación. [Documentación de riscv-tests](https://github.com/riscv-software-src/riscv-tests#test-virtual-machines)

La carpeta `debug/` comprueba una interfaz de depuración accesible con GDB y OpenOCD. Este top tiene puertos de carga, Reset y periférico y carece de un módulo de debug RISC-V para ese flujo. [Pruebas de interfaz de debug de riscv-tests](https://github.com/riscv-software-src/riscv-tests/tree/master/debug)

## Orden de corrección propuesto

1. Alinear los operandos en D/E, el dato de DMEM en M/W y las fuentes reales del bypass.
2. Separar el predicado, las bases de destino B/JAL/JALR y el arbitraje de pausa y redirección.
3. Controlar la validez por etapa y bloquear efectos de instrucciones jóvenes durante redirección, Reset y carga.
4. Definir el mapa de bytes, los tamaños de acceso y el subconjunto de instrucciones. Repetir cada contraejemplo, después la regresión de instrucciones contra Spike y las comprobaciones con semillas.
5. Evaluar la inferencia de memoria y las restricciones reales antes de medir tiempo de ciclo o rendimiento físico.

El [parche de las etapas y la unidad de riesgos](../correcciones/PIPELINE.patch) y el [reporte de corrección](../../tests/pipeline/REPORTE.md) documentan la solución existente. Este pase de auditoría se hizo sobre ambas versiones y no introduce cambios en el RTL.

La [auditoría de excepciones](AUDITORIA_EXCEPCIONES.md) mide el comportamiento del pipeline vigente ante traps síncronos con el entorno de modo M.

## Reproducción y evidencias

Desde la raíz, con Python y Vivado/XSim 2024.2 en `PATH`:

```powershell
python tests/pipeline/run.py --audit
```

El modo de auditoría usa `xvlog`, `xelab` y `xsim` y guarda cada corrida en un directorio nuevo bajo `tests/pipeline/build/`. El watchdog es de 10 µs. Exige registros completos, comprueba que ambos diseños repitieron los mismos controles y comprueba la presencia de las ondas. El comando termina con éxito cuando se reproducen discrepancias en el histórico y pasa el vigente. El resultado funcional se indica por diseño.

| Evidencia | Entrega original | RTL vigente |
| --- | --- | --- |
| Comprobaciones con valor esperado y obtenido | [CSV](pipeline/Evidencias/original/comprobaciones.csv) | [CSV](pipeline/Evidencias/actual/comprobaciones.csv) |
| Señales por ciclo | [CSV](pipeline/Evidencias/original/ciclos.csv) | [CSV](pipeline/Evidencias/actual/ciclos.csv) |
| Transcripción de XSim | [Simulación](pipeline/Evidencias/original/simulacion.log) | [Simulación](pipeline/Evidencias/actual/simulacion.log) |
| Forma de onda Vivado | [WDB](pipeline/Evidencias/original/ondas.wdb) | [WDB](pipeline/Evidencias/actual/ondas.wdb) |
| Compilación y elaboración | [RTL](pipeline/Evidencias/original/compilacion.log), [banco](pipeline/Evidencias/original/compilacion_banco.log), [elaboración](pipeline/Evidencias/original/elaboracion.log) | [RTL](pipeline/Evidencias/actual/compilacion.log), [banco](pipeline/Evidencias/actual/compilacion_banco.log), [elaboración](pipeline/Evidencias/actual/elaboracion.log) |

El [banco SystemVerilog](pipeline/tb_auditoria.sv) registra las observaciones normalizadas. En los CSV, `baseE` es la base ya seleccionada por D en el diseño histórico y el PC de E en el vigente. La columna `veredicto` conserva los fallos aunque el simulador haya completado el caso. La figura de JAL se obtuvo del CSV de ciclos. El [log de la prueba de humo](../../tests/pipeline/Resultados/baseline.log) conserva la primera reproducción de dos síntomas.

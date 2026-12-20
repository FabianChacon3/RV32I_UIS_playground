# Auditoría del procesador monociclo

Fecha: 10 de diciembre de 2026. Diseño: `docs/historico/monociclo/Modulos`, tops `RV32I` y `RV32_loader`.

## Dictamen

**FAIL funcional. El diseño no satisface el contrato monociclo descrito en su informe.** Compilar y elaborar sin errores no demuestra ejecución correcta. Hay defectos independientes en operandos, cargas y control de flujo; corregir únicamente el RegFile no basta.

El RTL y los tres bancos originales permanecen intactos y coinciden byte por byte con `Entrega_Monociclo.zip`, archivado en `_Local/99_Originales/` en la copia local de `LABS`. Se añadieron únicamente archivos de auditoría y documentación.

## Método y resultados

Se inspeccionaron los 20 módulos, los tres bancos, las cuatro memorias y el texto del informe PDF. Se ejecutó simulación de comportamiento con **AMD Vivado Simulator / XSim 2024.2.0**, mediante `xvlog`, `xelab` y `xsim`, disponibles en `PATH`. No había proyecto `.xpr` ni servidor MCP de Vivado; se usó el flujo sin proyecto de la CLI.

Contrato: una instrucción por ciclo, operandos disponibles durante el ciclo, dato de LW disponible al escribir el destino, decisiones y direcciones de salto correctas, y ausencia de escrituras arquitectónicas durante Reset. Este último es un contrato de control adoptado para la prueba, no una exigencia de que todos los registros deban reiniciarse a cero.

| Banco | Ejecución | Veredicto |
| --- | --- | --- |
| `tb_regfile` original | Finaliza a 454 ns. | No tiene aserciones; imprime lecturas incorrectas. |
| `tb_RV32_run` original | Finaliza a 2045 ns; observa 200 ciclos. | No tiene aserciones; aparecen operandos desfasados y valores X. |
| `tb_RV32_loader` original | Se detiene externamente a 3 µs. | No tiene `$finish`, aserciones ni condición PASS. Inconcluso. |
| `tb_auditoria` añadido | Finaliza con fallo a 588 ns. | **418 comprobaciones, 392 correctas, 26 fallidas.** |

Las 384 pruebas de desplazamiento pasaron: SLL, SRL y SRA, cuatro operandos y las 32 cantidades válidas. También pasaron ADD, SUB, escritura interna del RegFile, protección y lectura de x0, y lectura de DMEM tras un flanco. El total no es una medida de cobertura del ISA; varias comprobaciones fallidas corresponden a un mismo defecto.

La prueba de integración precarga instrucciones y datos mediante referencias jerárquicas para aislar escenarios en ambos tops. No usa `force` ni cambia el RTL. El watchdog está a 10 µs y el límite externo a 3 µs: si faltara el resumen, el ejecutor rechazaría la corrida como incompleta.

## Hallazgos prioritarios

### 1. Crítico: el RegFile entrega operandos del ciclo anterior

Ubicación: `regfile.v:23`, `regfile.v:30`; conexión a ambos tops en `RV32I.v:59` y `RV32_loader.v:60`.

La escritura interna es síncrona y sí ocurre en el flanco. El problema comprobado está en las lecturas: `rd1_reg` y `rd2_reg` también se actualizan únicamente en el flanco. Después de cambiar la instrucción y sus direcciones de registro, las salidas conservan operandos previos. Esto afecta incluso cambios de fuente entre instrucciones que no sean dependientes.

Evidencia: escribir `r5=0x12345678` deja inmediatamente `RD1=0`; cambiar después A1 a r6 mantiene `RD1=0x12345678`. En ambos tops, `addi x1,x0,5; addi x2,x1,1` produce **x2=1**, cuando debe producir **6**.

Corrección propuesta: lecturas combinacionales del banco, manteniendo escritura síncrona y x0 protegido. Si se necesitan lecturas registradas, debe cambiar la arquitectura y su secuenciación.

### 2. Crítico: LW escribe el dato anterior de la memoria

Ubicación: `Data_memory.v:25`, `Data_memory.v:28`; ruta de retorno en `RV32I.v:138` y `RV32_loader.v:137`.

DMEM registra su lectura en el mismo flanco en que el RegFile captura el resultado del LW. Por las asignaciones no bloqueantes, el registro destino captura el valor anterior de `ReadData`. No existe una espera o fase adicional de escritura.

Evidencia: cambiar A de 0 a 4 mantiene `RD=0x11111111` en lugar de `0x22222222` durante el ciclo. Un `lw x5,4(x0)` aislado con memoria conocida escribe **X**, en lugar de `0x12345678`, en ambos tops.

Corrección propuesta: lectura combinacional para una arquitectura estrictamente monociclo, o un protocolo multiciclo si se conserva la RAM síncrona. La elección afecta la implementación de memoria y el tiempo de ciclo.

### 3. Crítico: las condiciones de branch están invertidas

Ubicación: `ALU_decoder.v:13`, `zero_extend_comp.v:28`, `alu_top.v:14`, `Control_Unit.v:49`.

Los branches seleccionan un resultado comparador de 0 o 1. Un predicado verdadero produce 1, pero `Zero = ~(|Result)` lo convierte en 0 y el control salta cuando `Branch & Zero` es 1. Se invierte así el sentido de BEQ, BNE, BLT y BGE.

Evidencia: BEQ(5,5) no salta; BEQ(5,6) sí salta. BNE presenta el inverso del comportamiento esperado. BLT(1,2) y BGE(2,1) tampoco saltan.

Corrección propuesta: conectar un predicado explícito de branch al control o armonizar comparador y señal utilizada para decidir. Cambiar solamente la polaridad no resuelve los problemas de comparación del hallazgo 5.

### 4. Crítico: los branches usan rs1 como base del destino

Ubicación: `RV32I.v:127`, `RV32_loader.v:129`; selección B en `Main_decoder.v:72`.

El selector usa `ImmSrc[0]`. En B-type, `ImmSrc=2'b10`, así que elige `RD1_reg` como base. El destino calculado es rs1+inmediato.

Evidencia: con un BEQ en PC=16, rs1=x0 y desplazamiento +8, ambos tops calculan **8**, cuando el destino relativo es **24**. Se comprueba la señal de destino independientemente del defecto de decisión anterior.

Corrección propuesta: seleccionar PC para branches y JAL, y rs1 para JALR, con señales que expresen el tipo de salto.

### 5. Alto: comparaciones incompletas y overflow signed

Ubicación: `ALU_decoder.v:22`, `zero_extend_comp.v:10`, `zero_extend_comp.v:32`.

SLT, SLTU, SLTI y SLTIU caen en el caso por defecto de ADD. Para A=1 y B=2 producen **3**, en lugar de **1**. BLTU/BGEU no tienen casos de comparación: reciben 0 y actualmente terminan tomando siempre el salto.

Además, el signo de A−B no basta para comparar enteros signed cuando hay overflow. El comparador indica que `0x7fffffff < 0xffffffff`, aunque sus valores signed son 2147483647 y −1.

Corrección propuesta: comparaciones signed y unsigned explícitas a partir de ambos operandos; decodificar las cuatro instrucciones SLT y los seis branches. Su exigencia académica concreta deberá contrastarse con el subconjunto requerido por el curso.

### 6. Alto: JALR conserva el bit menos significativo

Ubicación: `RV32I.v:131`, `RV32_loader.v:131`.

Ambos calculan rs1+inmediato sin limpiar el bit 0. Evidencia: `jalr x0,1(x0)` entrega destino **1**, cuando debe entregar **0**.

Corrección propuesta: en JALR, limpiar bit 0 del resultado. La alineación restante y su tratamiento deben quedar definidos para el ISA soportado.

### 7. Alto: Reset permite escrituras en registros y memoria

Ubicación: habilitaciones directas `RV32I.v:59`, `RV32I.v:104`, `RV32_loader.v:60`, `RV32_loader.v:105`.

Reset sólo controla PC. Las escrituras siguen habilitadas por la instrucción decodificada. Evidencia: con Reset activo, `addi x7,x0,9` modifica x7 a **9** en ambos tops. El loader vuelve a PC=0 asincrónicamente y puede ejecutar repetidamente los efectos de esa primera instrucción durante Reset.

La misma ausencia de enmascaramiento existe en MemWrite por inspección; no se añadió una comprobación dinámica de SW durante Reset.

Corrección propuesta: definir y aplicar un contrato de reset que bloquee efectos arquitectónicos, preservando el funcionamiento explícito de la carga de IMEM.

## Limitaciones y consistencia de la entrega

### Espacio de direcciones y subconjunto del ISA

Los dos PC son de 10 bits (`RV32I.v:12`, `RV32_loader.v:10`): el flujo vuelve a cero al superar 1023 y IMEM sólo alcanza 256 palabras por el desplazamiento de dos bits en `Instruction_memory.v:11`. El loader también trunca PC+4 a 10 bits antes de escribir el enlace; el otro top lo calcula con 32 bits. Son diferencias observadas por inspección, sin prueba dinámica en el límite.

DMEM recibe `ALUResult[9:0]` como índice directo de palabras (`RV32I.v:105`), a diferencia de IMEM, que convierte byte a palabra. Para accesos alineados se usan los índices 0,4,8…; direcciones separadas por 1024 bytes se solapan. Hace falta documentar el mapa local y validar rango y alineación. El tamaño reducido puede ser una decisión docente, pero no debe confundirse con un espacio general RV32I.

`Main_decoder` no implementa AUIPC ni diferencia las variantes byte/halfword de cargas y almacenes. No hay un tratamiento explícito de FENCE, ECALL o EBREAK. No se encontró el enunciado que defina el subconjunto exigido: estas ausencias se registran como alcance pendiente, sin atribuirles una calificación académica.

### Bancos y programa

Los tres bancos originales carecen de comparación automática esperado/obtenido. `tb_regfile` llega a imprimir un supuesto r0 no nulo: es una salida atrasada de otra dirección, no evidencia de que se haya escrito internamente x0. La prueba añadida confirma que x0 sí está protegido.

`tb_RV32_loader` cambia estímulos coincidiendo con flancos y no termina por sí mismo, lo que dificulta una validación determinista. `tb_RV32_run` imprime señales en el flanco antes de que terminen las actualizaciones no bloqueantes; para una comparación tras la instrucción debe muestrear después del flanco y verificar estado arquitectónico.

Las memorias `.mem` empaquetadas contienen como última instrucción **0x0000006f** (`jal x0,0`). El banco de carga manual utiliza **0xffdff06f** (`jal x0,-4`). No representan exactamente el mismo programa. `Evidencias/programa_empaquetado.csv` reconstruye las once palabras de los cuatro bancos de bytes.

### Informe original

El PDF, páginas 4–5, reconoce que la comparación completa contra Venus quedó pendiente por el RegFile, pero después describe ese bloque como el único punto crítico. Esta auditoría reproduce otros defectos independientes. Las capturas de síntesis/placement del documento no acreditan corrección funcional del RTL entregado. Se extrajo el texto; no se verificaron visualmente las capturas ni se reprodujeron sus cifras.

## Orden de corrección propuesto

1. Restablecer el contrato temporal del RegFile y DMEM.
2. Corregir predicados, comparaciones, bases de branch y máscara de JALR en ambos tops.
3. Bloquear efectos durante Reset y definir un mapa de direcciones y un subconjunto ISA explícitos.
4. Unificar el programa de los `.mem` y el cargador manual, y agregar una comparación por instrucción contra una referencia.
5. Tras pasar las pruebas funcionales, volver a sintetizar e implementar con la FPGA y restricciones reales.

No se aplicaron estas correcciones: el encargo fue organizar y auditar, y la entrega original se conserva como evidencia.

## Reproducción y evidencias

Desde `LABS`:

```powershell
& .\docs\auditoria\ejecutar.ps1
```

El ejecutor compila los originales y el banco adicional, elabora cuatro snapshots y limita cada corrida a 3 µs. La corrida auditada debe seguir fallando mientras el RTL mantenga estos defectos. Una salida cero del simulador por sí sola no cuenta como PASS; el banco genera `$fatal` y el ejecutor inspecciona el resumen.

| Archivo | Evidencia |
| --- | --- |
| [tb_auditoria.sv](tb_auditoria.sv) | Estímulos deterministas y comprobaciones esperado/obtenido. |
| [ejecutar.ps1](ejecutar.ps1) | Flujo reproducible y evaluación del resultado. |
| [Resultados/compile.log](Resultados/compile.log) | Compilación. |
| `Resultados/*_elaborate.log` | Elaboración de cada top. |
| [Resultados/tb_auditoria_simulate.log](Resultados/tb_auditoria_simulate.log) | Las 26 discrepancias y resumen de 418 comprobaciones. |
| [Evidencias/comprobaciones_fallidas.csv](Evidencias/comprobaciones_fallidas.csv) | Fallos con tiempo, resultado y esperado; tiempos convertidos de ps a ns. |
| `Resultados/*.wdb` | Ondas de señales del nivel superior de cada banco; se conservan también snapshots y diarios. |
| [Resultados/rv32_run.vcd](Resultados/rv32_run.vcd) | Volcado generado por el banco original de ejecución. |
| [Evidencias/informe_original.txt](Evidencias/informe_original.txt) | Texto extraído del PDF, separado por página. |

No se ejecutaron síntesis, implementación, STA, CDC, comprobación formal ni validación en FPGA. No había proyecto, dispositivo ni restricciones XDC en la entrega. Tampoco se ejecutó Venus ni se obtuvo cobertura de código/funcional del ISA. No se auditó el pipeline.

Referencia para semántica de instrucciones: [RISC-V International, RV32I v2.1](https://docs.riscv.org/reference/isa/v20260120/unpriv/rv32.html). Se contrastaron condiciones signed/unsigned, destinos de branch relativos al PC y limpieza de bit 0 en JALR con esa especificación. La selección de lecturas combinacionales corresponde al contrato monociclo local, no a una imposición microarquitectónica del ISA.

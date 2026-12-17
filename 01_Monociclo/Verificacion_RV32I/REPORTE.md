# Corrección del monociclo y pruebas de riscv-tests

Fecha: 17 de diciembre de 2026.

## Resultado

La versión corregida está en `../Corregido/Modulos`. La entrega y las evidencias de la auditoría inicial se conservan sin alteraciones. Los 43 archivos originales mantienen sus hashes SHA-256.

| Verificación | Resultado |
| --- | --- |
| Regresión de la auditoría | 418/418 comprobaciones correctas; antes fallaban 26. |
| Carga por puertos, Reset y mapa de IMEM | 27/27 comprobaciones correctas. |
| Programas upstream RV32I en `RV32I` | 42/42 PASS. |
| Mismos programas en `RV32_loader` | 42/42 PASS. |
| Ejecuciones upstream totales | 84/84 PASS. |

Estas son simulaciones RTL de comportamiento, con GCC para los programas de prueba y XSim para el hardware. No son pruebas UVM, una certificación del ISA ni una medición de cobertura completa.

## Qué se corrigió

| Módulo | Cambio |
| --- | --- |
| `regfile.v` | Lecturas combinacionales; conserva escritura síncrona y protección de x0. |
| `Data_memory.v` | Lectura combinacional, mapa por bytes y extensión signed/unsigned de LB/LBU/LH/LHU/LW; SB/SH/SW conservan bytes vecinos. Incluye accesos desalineados. |
| `ALU_decoder.v` | Decodifica SLT, SLTU, SLTI y SLTIU. |
| `zero_extend_comp.v` | Compara operandos completos con/sin signo; evita inferir comparación signed sólo desde el signo de la resta y cubre los seis branches. |
| `alu_top.v` | Entrega los dos operandos al comparador. |
| `Control_Unit.v` | Usa el predicado verdadero del comparador para tomar branches. |
| `Main_decoder.v` | Añade AUIPC. FENCE no produce efectos en este diseño secuencial sin caché ni operaciones pendientes. |
| `Instruction_memory.v` | Memoria parametrizable y direccionamiento por bytes; evita reflejar direcciones altas fuera del mapa. |
| `RV32I.v` y `RV32_loader.v` | PC y enlaces de 32 bits; branches/JAL relativos al PC; JALR limpia bit 0; AUIPC suma PC; conecta tipos de acceso a DMEM y bloquea escrituras durante Reset/carga. |

La capacidad predeterminada es 64 KiB para IMEM y 64 KiB para DMEM, separadas. Las lecturas combinacionales son parte del contrato monociclo; su inferencia de memoria y su frecuencia máxima deben evaluarse al sintetizar para una FPGA concreta.

## Fuente upstream y compilación

Repositorio: [riscv-software-src/riscv-tests](https://github.com/riscv-software-src/riscv-tests).

Commit fijado: `61d7d4863db26c864aeeb84c8381b614b762085e`. La copia está en `vendor/riscv-tests`. Se usan las fuentes `isa/rv32ui/*.S`, sus inclusiones de `isa/rv64ui`, y `isa/macros/scalar/test_macros.h` sin modificar. El ejecutor comprueba el commit y rechaza cambios locales en `isa`.

Compilador utilizado: `riscv32-xilinx-elf-gcc.exe (GCC) 13.3.0`, distribuido con Vitis 2024.2. Su ejecutable de entrada en esta instalación se llama `riscv64-unknown-elf-gcc.exe`; las opciones seleccionan código RV32I e ILP32 y cada ELF se comprueba como ELF32 little-endian RISC-V con entrada cero.

Opciones principales:

```text
-march=rv32i -mabi=ilp32 -mcmodel=medany -mno-relax
-nostdlib -nostartfiles -static
-I env -I vendor/riscv-tests/isa/macros/scalar
-T env/link.ld -Wl,--no-relax -Wl,--build-id=none
```

`build/` contiene los 42 ELF, binarios, imágenes `.mem`, mapas de enlace, desensamblados y transcripciones de compilación. Los comandos exactos se conservan en `*_compile.log`, y los hashes de los ELF, del entorno y del RTL ejecutado están en `Resultados/resumen.json`.

## Adaptación del entorno de pruebas

Se implementó un entorno bare-metal en `env/riscv_test.h` y `env/link.ld`, siguiendo el mecanismo TVM descrito por el repositorio. **No se utilizó el arranque privilegiado `env/p` ni el entorno virtual `v`.** Esos entornos requieren funcionalidades de sistema que este procesador docente no implementa.

El encabezado local define el punto de entrada, TESTNUM=x3 y las macros de fin. Conserva los cuerpos y las comparaciones esperado/obtenido de upstream. `RVTEST_PASS` escribe 1 en `tohost`; `RVTEST_FAIL` escribe `(TESTNUM << 1) + 2`, que siempre difiere de 1, incluso si TESTNUM=0. No se interpreta como éxito una salida del simulador sin marcador terminal ni un bucle que no haya llegado a PASS.

| Región | Dirección |
| --- | --- |
| Entrada y código | `0x00000000`, con código por debajo de `0x8000`. |
| Datos | Desde `0x00008000`, por debajo de `0xf000`. |
| Señal de resultado `tohost` | `0x0000f000`. |
| Límite físico de cada memoria | `0x00010000` exclusivo. |

El banco precarga las imágenes compiladas en las memorias de ambos tops y ejecuta cada programa desde PC=0. La precarga jerárquica sirve sólo para inicializar código y datos; los cálculos, cargas, almacenes y comparaciones se ejecutan en el RTL. Los registros se inicializan a cero para una corrida reproducible; no se verificó la independencia frente a otros estados iniciales permitidos por la TVM.

Se detectan valores X en writeback, PCs inválidos, divergencias entre tops y timeouts. El límite es de 20 000 ciclos por programa. La comparación entre tops comprueba consistencia entre implementaciones; la comprobación funcional principal corresponde a los valores esperados codificados en las fuentes upstream. No se ejecutó Spike ni se hizo comparación diferencial contra un modelo ISA externo.

Además, `tb_carga.sv` carga un programa por `WE_mem`/`WD_mem`, comprueba que cargar no ejecuta instrucciones, verifica ADDI/SW/LW después del reinicio y confirma que Reset bloquea las escrituras en DMEM. También comprueba el rechazo de direcciones de IMEM desalineadas o fuera del mapa.

## Selección y exclusiones

`isa/rv32ui/Makefrag` enumera 43 programas. Se compilaron y ejecutaron estos 42:

```text
simple add addi and andi auipc beq bge bgeu blt bltu bne fence
jal jalr lb lbu lh lhu lw ld_st lui ma_data or ori sb sh sw st_ld
sll slli slt slti sltiu sltu sra srai srl srli sub xor xori
```

Se excluyó únicamente `fence_i`: prueba la extensión Zifencei y código automodificable, fuera de `-march=rv32i`. El diseño mantiene memorias de instrucciones y datos separadas y no implementa la coherencia requerida por ese programa. No se afirma que ese test pase ni que Zifencei esté soportado. Referencia: [manual de RISC-V, extensión Zifencei](https://riscv.github.io/riscv-isa-manual/snapshot/spec/index.html).

Sí se ejecutó `ma_data`, incluyendo accesos desalineados; no se omitió por la ampliación requerida en DMEM.

No se probaron RV64, extensiones M/A/F/D/C, CSRs, interrupciones, excepciones, ECALL/EBREAK, entornos privilegiados ni memoria virtual. El RTL no incorpora una implementación de traps de sistema o instrucciones ilegales. Tampoco se probaron código automodificable, todos los estados iniciales de registros o todas las reubicaciones posibles de código/datos. Pasar esta selección no equivale a implementar todo el entorno de una máquina RISC-V.

## Repetir las pruebas

Requisitos: Python 3, Git, GCC/binutils RISC-V y Vivado/XSim 2024.2 en PATH. La copia upstream ya está incluida en el workspace, por lo que repetir la ejecución no necesita red ni descargar herramientas.

Desde `D:\25-II\1.Arquitectura\LABS`:

```powershell
python .\01_Monociclo\Verificacion_RV32I\run.py
```

Para otra ubicación del compilador:

```powershell
python .\01_Monociclo\Verificacion_RV32I\run.py --toolchain 'C:\ruta\al\bin'
```

El script compila desde las fuentes, analiza de nuevo todos los módulos Verilog y los bancos SystemVerilog, elabora snapshots nuevos y comprueba las marcas de fin. Reutiliza la carpeta de resultados, sobrescribiendo sus transcripciones principales.

Las 418 comprobaciones originales se conservaron en `tb_regresion.sv`; sólo se adaptaron el puerto de tipo de acceso, la anchura del PC y las precargas a la nueva indexación de palabras por dirección de byte. No se cambiaron los resultados esperados para obtener PASS.

## Evidencias

| Archivo | Contenido |
| --- | --- |
| [Resultados/resultados.csv](Resultados/resultados.csv) | PASS y ciclos de cada programa en ambos tops. |
| [Resultados/resumen.json](Resultados/resumen.json) | Commit, herramientas, selección, exclusiones y hashes de artefactos. |
| [Resultados/tb_riscv_tests_simulate.log](Resultados/tb_riscv_tests_simulate.log) | Los 42 PASS y `SUITE_PASS tests=42 executions=84`. |
| [Resultados/tb_regresion_simulate.log](Resultados/tb_regresion_simulate.log) | `AUDIT_SUMMARY checks=418 passed=418 failed=0`. |
| [Resultados/tb_carga_simulate.log](Resultados/tb_carga_simulate.log) | `LOAD_PASS checks=27`. |
| `Resultados/*compile*.log` y `*_elaborate*.log` | Análisis y elaboración. |
| `Resultados/*.wdb` | Ondas de regresión/carga y señales seleccionadas del núcleo durante la suite. |
| [../Corregido/CORRECCIONES.patch](../Corregido/CORRECCIONES.patch) | Diferencias respecto al RTL original. |

No se ejecutaron síntesis, implementación ni validación en FPGA. No se dispone de un dispositivo y restricciones XDC definidos para esta versión; las pruebas no acreditan cierre de timing ni uso de recursos.

## Evidencias publicadas y clonacion

Las capturas son renderizaciones de extractos reales de los logs de XSim; no representan una ventana del simulador. Se contrastaron sus 42 lineas PASS con las transcripciones completas.

![Regresion y carga](Capturas/regresion_y_carga.png)

![Suite RV32I 1](Capturas/riscv_tests_1.png)

![Suite RV32I 2](Capturas/riscv_tests_2.png)

[artefactos_rv32i.zip](artefactos_rv32i.zip) contiene los 42 ELF, binarios, imagenes, mapas, desensamblados y comandos de compilacion de la corrida documentada. `build/` es una salida regenerable y no se versiona archivo por archivo. Las WDB finales se conservan en `Resultados/`; se excluyen caches y backups.

En una clonacion nueva, inicializar la dependencia fijada antes de ejecutar:

```powershell
git submodule update --init -- 01_Monociclo/Verificacion_RV32I/vendor/riscv-tests
```

El submodulo no necesita inicializar su propio `env`: las pruebas usan el entorno bare-metal local descrito arriba.

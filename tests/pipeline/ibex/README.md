# Comparación del pipeline con Ibex

## Resultado

**Coincidieron 22.057 instrucciones retiradas por cada configuración en 66 programas** con Spike. Se ejecutaron 42 programas de `riscv-tests`, `hazards.S`, 16 programas generados por semilla y siete microbenchmarks. Se compararon el pipeline UIS de cinco etapas e Ibex de dos y tres etapas. [Resultado por ELF](Resultados/resultados_ibex.csv) · [Trazas y ELF de los microbenchmarks](Resultados/evidencias_ibex.zip)

## Qué se evalúa

Ibex distingue la cobertura de instrucciones de la cobertura de estados del RTL. Su plan microarquitectónico cruza el tipo de instrucción con la causa de espera y comprueba, entre otros, dependencias RAW pendientes en WB, reenvío de resultados distintos de una carga, solapamiento de bytes de memoria y cancelación del flujo. Su entorno de verificación integra RISCV-DV, UVM y un simulador de ISA. [Plan de cobertura](https://ibex-core.readthedocs.io/en/stable/03_reference/coverage_plan.html) · [Entorno de verificación](https://ibex-core.readthedocs.io/en/stable/03_reference/verification.html)

Aquí se usan programas RV32I propios para aislar parte de esos fenómenos. Se compara el pipeline de cinco etapas de la UIS con dos configuraciones de Ibex v2.1.0. En ambas se habilita la ALU de destino de branch y se desactivan caché, predictor y extensión M. La variante de dos etapas une decodificación y ejecución. En la de tres, `WritebackStage=1` habilita una etapa de escritura separada. [Etapas del pipeline de Ibex](https://ibex-core.readthedocs.io/en/stable/03_reference/pipeline_details.html)

El banco [tb_ibex.sv](tb_ibex.sv) carga en Verilator la misma imagen de cada ELF que se usa en XSim, con memorias separadas para instrucciones y datos. El modelo de memoria concede las peticiones de Ibex de inmediato y responde un ciclo después. La implementación UIS usa las lecturas combinacionales de sus memorias locales. Ibex arranca con un único `JAL` de `0xe080` a 0, que se verifica y se retira de la comparación. Todas las configuraciones comparten el código a partir de PC 0. Spike ejecuta el ELF como referencia de comportamiento.

Las trazas RVFI de Ibex y las trazas de la UIS se contrastan por número de retiro, PC, palabra de instrucción, siguiente PC, escritura de registros y accesos a memoria. Cada simulador debe llegar a la misma escritura PASS en `tohost`. El banco de Ibex rechaza excepciones y descarta el arranque antes de comparar. [Interfaz RVFI de Ibex](https://ibex-core.readthedocs.io/en/stable/03_reference/rvfi.html)

En Ibex v2.1.0 la máscara RVFI de lectura indica el ancho decodificado incluso en instrucciones que no son de memoria. El banco la usa sólo para cargas y toma la máscara de escritura para stores. En JALR, RVFI conserva la dirección calculada en EX y Fetch limpia el bit 0. El banco guarda el destino bruto, aplica la máscara de JALR al compararlo y comprueba que la siguiente instrucción se retire en ese PC. [RVFI en el core](https://github.com/lowRISC/ibex/blob/v2.1.0/rtl/ibex_core.sv#L1594) · [Selección de PC en Fetch](https://github.com/lowRISC/ibex/blob/v2.1.0/rtl/ibex_if_stage.sv#L254)

## Microbenchmarks

[benchmark.S](benchmark.S) repite cada patrón 64 veces. La ventana se mide entre los retiros etiquetados `measure_begin` y `measure_end`. Se divide la diferencia de ciclos por la diferencia de retiros entre las mismas marcas. Esto excluye el arranque y el epílogo de verificación. Los contadores de espera de Ibex se observan en ID/EX. En la UIS se observan las pausas load-use y las redirecciones. Los eventos de cada arquitectura describen sus propios mecanismos.

| Secuencia | Patrón medido |
| --- | --- |
| ALU independiente | `ADDI` con fuente x0. |
| ALU RAW | Cadena `ADDI` que consume el resultado anterior. |
| Carga independiente | `LW` seguido de `ADDI` con fuente x0. |
| Carga con dependencia | `LW` seguido de `ADDI` que usa el dato cargado. |
| Branch no tomado | `BNE x0,x0` sin redirección. |
| Branch tomado | `BEQ x0,x0` sobre un `SW` y un `ADDI` que se deben descartar. Se comprueba que sus residuos no alteran el registro ni RAM. |
| JALR dependiente | `AUIPC` y `ADDI` generan una dirección impar que consume inmediatamente un `JALR`. |

### Ciclos medidos

| Secuencia | Retiros en la ventana | UIS, 5 etapas | Ibex, 2 etapas | Ibex, 3 etapas |
| --- | ---: | ---: | ---: | ---: |
| ALU independiente | 64 | 64 | 64 | 64 |
| ALU RAW | 64 | 64 | 64 | 64 |
| Carga independiente | 128 | 128 | 191 | 128 |
| Carga con dependencia | 128 | 192 | 191 | 192 |
| Branch no tomado | 64 | 64 | 64 | 64 |
| Branch tomado | 64 | 192 | 128 | 128 |
| JALR dependiente | 192 | 320 | 256 | 256 |

La cadena ALU conserva un retiro por ciclo en los tres diseños. En UIS e Ibex de tres etapas, hacer dependiente al consumidor de `LW` añade 64 ciclos frente a su caso independiente. Ibex de dos etapas contabiliza 63 ciclos de espera de memoria dentro de la ventana en ambos casos. La espera que precede al retiro de la primera carga queda fuera al medir desde ese retiro. Para el branch tomado, UIS añade dos ciclos por branch y las configuraciones probadas de Ibex añaden uno. [CPI y contadores de etapa](Resultados/microarquitectura.csv)

![CPI medido en cada microbenchmark](Resultados/cpi.png)

Las cifras miden ciclos de estas configuraciones y sus interfaces de memoria. El resultado de `LW` incluye la diferencia de latencia entre el bus de Ibex y la memoria local de la UIS. El CPI en simulación no estima Fmax, tiempo de ejecución físico ni utilización en FPGA. Los casos excluyen interrupciones, excepciones y esperas variables de memoria. El entorno UVM oficial no se ejecuta en esta comparación.

## Reproducción

Desde la raíz, con Python, XSim, GCC RISC-V y la imagen de Spike de la [regresión base](../REPORTE.md):

```powershell
python tests/pipeline/run.py --ibex-setup
python tests/pipeline/run.py --ibex
```

El primer comando descarga Ibex, las variantes de FuseSoC y Edalize de lowRISC y la imagen de Verilator, en las versiones fijadas por el [ejecutor](campaign.py). El código de referencia se guarda en `build/`. Usa `--ibex-source` para una copia existente de Ibex v2.1.0 y `--toolchain` para indicar los binarios de GCC, objcopy y nm. La simulación corre con el contenedor sin red, a partir de una copia exportada de las fuentes oficiales. Los resultados se escriben en un directorio nuevo bajo `tests/pipeline/build/`.

El [manifiesto](Resultados/resumen_ibex.json) registra las versiones de herramientas y los SHA-256 de los ELF y del archivo de evidencias.

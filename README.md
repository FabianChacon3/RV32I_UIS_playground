# RV32I UIS Playground

Proyecto de Arquitectura de Computadores UIS con dos implementaciones RV32I. El repositorio contiene los cores, la documentación de entrega, las auditorías y las pruebas.

En la copia local de `LABS`, `_Local/` reúne los talleres, las guías de assembly, los ZIP originales y los registros locales. Git excluye esa carpeta desde la raíz.

```text
core/
  monociclo/       RTL corregido de RV32I y RV32_loader
  pipeline/        Pipeline RV32I corregido y validado contra Spike
docs/
  entregas/        Informes Word/PDF entregados
  auditoria/       Diagnóstico y evidencias de cada diseño
  correcciones/    Parches del monociclo y del pipeline
  historico/       Fuentes originales del monociclo y del pipeline
  referencias/    Tabla de instrucciones, notas y XDC heredado
tests/
  riscv/           Pruebas RV32I, resultados y capturas
  spike/           Comparación diferencial del monociclo
  pipeline/        Regresión del pipeline, pruebas de riesgos y CPI
  caracterizacion/ Comparación de CPI, recursos y temporización de ambos cores
  optimizacion/    Optimización de memoria, ALU, CSR y comparación con Ibex
  saltos/          Evaluación de resolución anticipada de saltos
  temporizacion/   Auditoría de rutas críticas y prioridades de optimización
```

| Diseño | Auditoría de la entrega | Corrección y pruebas | RTL vigente |
| --- | --- | --- | --- |
| Monociclo | [Diagnóstico](docs/auditoria/AUDITORIA_MONOCICLO.md) | [Reporte](tests/riscv/REPORTE.md) | [Core](core/monociclo/README.md) |
| Pipeline | [Diagnóstico](docs/auditoria/AUDITORIA_PIPELINE.md) | [Reporte](tests/pipeline/REPORTE.md) | [Core](core/pipeline/README.md) |

[Documentación entregada](docs/entregas) · [Referencias y restricciones](docs/referencias/README.md)

## Verificación del monociclo

La verificación usó GCC 13.3 (`-march=rv32i -mabi=ilp32`) y XSim 2024.2.

- **42 de 42 programas RV32I en cada top, para 84 ejecuciones PASS.**
- **418 de 418 comprobaciones de regresión.**
- **27 de 27 comprobaciones de carga, Reset y direccionamiento.**

`fence_i` queda excluido porque pertenece a Zifencei y requiere coherencia entre instrucciones y datos.

![Regresión y carga](tests/riscv/Capturas/regresion_y_carga.png)

[Captura RV32I 1](tests/riscv/Capturas/riscv_tests_1.png) · [Captura RV32I 2](tests/riscv/Capturas/riscv_tests_2.png) · [Resultados CSV](tests/riscv/Resultados/resultados.csv) · [Artefactos compilados](tests/riscv/artefactos_rv32i.zip)

Las capturas son extractos renderizados de transcripciones reales. El reporte enlaza los logs completos y las ondas WDB.

## Comparación del monociclo con Spike

Cada ELF se ejecutó en Spike y en los dos tops del monociclo. Coincidieron **84 ejecuciones y 24.468 instrucciones** en PC, instrucción, siguiente PC, escritura de registros y operaciones de memoria. Diez controles negativos confirmaron que el comparador detecta trazas alteradas.

[Flujo Spike y evidencias](tests/spike/README.md)

```powershell
python tests/spike/run.py --build-spike
```

La primera ejecución requiere Docker Desktop e Internet para construir la imagen de Spike. Las siguientes usan la imagen local.

## Verificación del pipeline

La auditoría repite los mismos 24 escenarios en ambos diseños. El original falló **33 de 68 comprobaciones**, y el corregido pasó **68 de 68**. El diagnóstico explica las discrepancias por etapa y se reproduce con las trazas y ondas de XSim. [Auditoría del pipeline](docs/auditoria/AUDITORIA_PIPELINE.md)

```powershell
python tests/pipeline/run.py --audit
```

En la regresión del core corregido coincidieron **59 programas y 21.254 instrucciones** con Spike. Incluye 42 ELF RV32I, un programa dirigido y 16 programas generados por semilla. El banco observó las 16 categorías de riesgo previstas y detectó los tres defectos inyectados. El CPI agregado de los 42 programas comunes es **1,117**. [Reporte de corrección y pruebas](tests/pipeline/REPORTE.md)

```powershell
python tests/pipeline/run.py --negative-checks
```

Los microbenchmarks de ALU, cargas y saltos también se ejecutan en Ibex de dos y tres etapas con los mismos ELF RV32I. [Comparación con Ibex](tests/pipeline/ibex/README.md)

El pipeline pasa 18 casos de excepciones síncronas, CSR de modo M y retorno del manejador contra Spike. [Corrección y pruebas](tests/pipeline/excepciones/REPORTE.md) · [Auditoría inicial](docs/auditoria/AUDITORIA_EXCEPCIONES.md)

La campaña de memoria e interrupciones verifica 12 escenarios de acceso y arbitraje y 9 de IRQ de modo M. Incluye fallos precisos, escrituras en los bordes de RAM y MMIO, prioridad entre fuentes, máscaras y reentrada después de `MRET`. [Diagnóstico](docs/auditoria/AUDITORIA_MEMORIA_INTERRUPCIONES.md) · [Corrección, síntesis y evidencias](tests/pipeline/memoria_irq/REPORTE.md)

El [plan de verificación formal](docs/PLAN_VERIFICACION_FORMAL.md) propone comprobar el retiro preciso, los riesgos del pipeline y la respuesta a interrupciones con propiedades y contraejemplos reproducibles.

La verificación formal comprobó el seguimiento de una instrucción hasta que termina o se descarta, el control de las escrituras y la respuesta a interrupciones. Pasaron 41 comprobaciones de instrucciones y consistencia del retiro en el ciclo 16 con palabras de instrucción fijas por dirección. Se demostró la integridad de las memorias reales y la prioridad entre excepciones e interrupciones para el mapa y el modo M actuales. La fase de cierre repitió las pruebas, reprodujo los errores deliberados en XSim y consolidó los resultados. [Estado por fase y resultados](tests/pipeline/formal/REPORTE.md) · [Matriz de cierre](tests/pipeline/formal/Resultados/fase5/matriz_cierre.csv)

## Caracterización de ambos cores

La comparación directa ejecutó 66 programas comunes con las memorias reales de 64 KiB por espacio. Los tres tops coincidieron con las trazas de Spike, con 22.057 instrucciones retiradas por top. El CPI agregado es 1,000 en el monociclo y 1,221 en el pipeline. La síntesis aislada cuantifica el costo de la lógica, y las implementaciones con memoria reducida permiten estudiar las rutas críticas del RTL integrado. [Reporte y evidencias](tests/caracterizacion/REPORTE.md)

## Optimización de recursos

La memoria de datos se reorganizó en cuatro bancos independientes y se añadió un modo de lectura síncrona para BRAM. El pipeline de 1 KiB redujo su utilización de 46.283 a 1.620 LUT con memoria asíncrona. Con 64 KiB de IMEM y 64 KiB de DMEM en BRAM, completó el ruteo con 1.514 LUT y 32 bloques RAMB36. El monociclo permite seleccionar una variante BRAM con un ciclo adicional por carga. Se redujo también la lógica de ALU y CSR.

La regresión de los 66 programas, las pruebas dirigidas, las 57 tareas formales y las 78 comprobaciones ISA acotadas se repitieron sobre las configuraciones optimizadas. Ibex de dos y tres etapas se sintetizó con el banco de registros FPGA y se ejecutó con los mismos ELF. [Diagnóstico, correcciones y comparación](tests/optimizacion/REPORTE.md)

## Resolución anticipada de saltos

La variante opcional del pipeline reduce de 3 a 2 el CPI del microbenchmark de branches tomados. Pasó las comparaciones de retiro con Spike y las pruebas dirigidas y formales de control. [Diagnóstico, resultados y comparación de recursos](tests/saltos/REPORTE.md).

## Auditoría de temporización

El pipeline incorpora un comparador de saltos en E, la detección de colisión de IMEM específica del cargador y la ruta directa de suma para direcciones de lectura de DMEM. Con BRAM, esta configuración completa el ruteo a 15 ns con 1.506 LUT, WNS de +0,832 ns y WHS de +0,056 ns. La frecuencia interna estimada es 70,58 MHz. Las pruebas diferenciales de 66 programas con ambas memorias, los 39 escenarios dirigidos y las 78 comprobaciones ISA acotadas aprobaron. [Auditoría, optimización y evidencias](tests/temporizacion/REPORTE.md).

## Reproducir

La regresión del monociclo usa Python 3, Git, GCC/binutils RISC-V y Vivado/XSim en `PATH`. La ubicación del compilador puede configurarse con `--toolchain`.

```powershell
git clone https://github.com/FabianChacon3/RV32I_UIS_playground.git
cd RV32I_UIS_playground
git submodule update --init -- tests/riscv/vendor/riscv-tests
python .\tests\riscv\run.py
```

El submódulo conserva la versión de riscv-tests usada para los ELF. `build/` se regenera en cada ejecución y queda excluido de Git.

Las pruebas funcionales se ejecutan en simulación RTL. La medición de área aislada usa síntesis fuera de contexto. La comparación física usa emplazamiento y ruteo con memorias reducidas y conserva los resultados de análisis temporal y los diagnósticos de utilización. La validación en una FPGA física permanece pendiente.

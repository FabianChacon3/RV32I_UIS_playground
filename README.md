# RV32I UIS Playground

Core RISC-V RV32I desarrollado para Arquitectura de Computadores UIS. La raiz contiene solo el hardware, su documentacion y las pruebas.

```text
core/
  monociclo/       RTL corregido: RV32I y RV32_loader
  pipeline/        Pipeline RV32I corregido y validado contra Spike
docs/
  entregas/        Informes Word/PDF entregados
  correcciones/    Diferencias y hashes respecto al monociclo original
  auditoria/       Diagnostico y evidencias anteriores a las correcciones
  historico/       Fuentes originales del monociclo y del pipeline
  referencias/    Tabla de instrucciones, notas y XDC heredado
tests/
  riscv/           Pruebas RV32I, resultados y capturas
  pipeline/        Regresión del pipeline, pruebas de riesgos y CPI
```

| Empezar por | Contenido |
| --- | --- |
| [Core monociclo](core/monociclo/README.md) | Funcionamiento, carga y limites del hardware corregido. |
| [Core pipeline](core/pipeline/README.md) | Etapas, reenvío, stalls, vaciado y mapa de memoria. |
| [Reporte del pipeline](tests/pipeline/REPORTE.md) | Regresión contra Spike, casos dirigidos, semillas y CPI. |
| [Documentacion entregada](docs/entregas) | Informes del monociclo y pipeline. |
| [Reporte de pruebas](tests/riscv/REPORTE.md) | Compilacion, resultados, entorno y exclusiones. |
| [Auditoría del monociclo](docs/auditoria/AUDITORIA_MONOCICLO.md) | Fallos anteriores a la corrección del monociclo. |
| [Auditoría del pipeline](docs/auditoria/AUDITORIA_PIPELINE.md) | Fallos originales y cómo reproducirlos. |
| [Referencias](docs/referencias/README.md) | Material auxiliar y restricciones originales. |

## Verificacion del monociclo

GCC 13.3 (`-march=rv32i -mabi=ilp32`) y XSim 2024.2:

- **42/42 programas RV32I en cada top: 84 ejecuciones PASS.**
- **418/418 comprobaciones de regresion.**
- **27/27 comprobaciones de carga, Reset y direccionamiento.**

`fence_i` queda excluido porque pertenece a Zifencei y requiere coherencia entre instrucciones y datos.

![Regresion y carga](tests/riscv/Capturas/regresion_y_carga.png)

[Captura RV32I 1](tests/riscv/Capturas/riscv_tests_1.png) ? [Captura RV32I 2](tests/riscv/Capturas/riscv_tests_2.png) ? [Resultados CSV](tests/riscv/Resultados/resultados.csv) ? [Artefactos compilados](tests/riscv/artefactos_rv32i.zip)

Las capturas son extractos renderizados de transcripciones reales. El reporte enlaza los logs completos y las ondas WDB.

## Referencia ISA independiente: Spike

El mismo ELF se ejecuto en Spike y se comparo por instruccion contra cada top: **84 comparaciones PASS y 24 468 instrucciones contrastadas**. Se comprobaron PC, instruccion, siguiente PC, escritura de registros y operaciones de memoria. Diez controles negativos confirmaron que el comparador detecta trazas alteradas.

[Flujo Spike y evidencias](tests/spike/README.md). No se modifico el RTL para esta etapa.

```powershell
python tests/spike/run.py --build-spike
```

La primera ejecucion requiere Docker Desktop iniciado e Internet para construir Spike. Las siguientes usan la imagen local. El reporte explica las condiciones del entorno y sus limites.

## Verificación del pipeline

Los **59 programas y 21.254 instrucciones** coincidieron con Spike. La campaña incluye 42 ELF RV32I, un programa dirigido y 16 programas generados por semilla. El banco observó las 16 categorías de riesgo previstas y detectó los tres defectos inyectados. El CPI agregado de los 42 programas comunes es **1,117**.

```powershell
python tests/pipeline/run.py --negative-checks
```

El [reporte del pipeline](tests/pipeline/REPORTE.md) incluye los resultados por programa, las trazas y las pruebas negativas.

## Reproducir

Requisitos: Python 3, Git, GCC/binutils RISC-V y Vivado/XSim en PATH. La ubicacion del compilador puede configurarse con `--toolchain`.

```powershell
git clone https://github.com/FabianChacon3/RV32I_UIS_playground.git
cd RV32I_UIS_playground
git submodule update --init -- tests/riscv/vendor/riscv-tests
python .\tests\riscv\run.py
```

El submodulo fija upstream al commit `61d7d4863db26c864aeeb84c8381b614b762085e`. `build/` se regenera y queda excluido de Git.

Los talleres, guias de assembly, archivos ajenos y caches permanecen fuera del repositorio. Las pruebas son simulaciones RTL; quedan pendientes sintesis, timing y validacion en FPGA del core corregido.

# RV32I UIS Playground

Core RISC-V RV32I desarrollado para Arquitectura de Computadores UIS, con la entrega original, una version monociclo corregida, documentacion y pruebas reproducibles.

## Core y documentacion

| Ruta | Contenido |
| --- | --- |
| [01_Monociclo/Corregido](01_Monociclo/Corregido/README.md) | Version corregida: tops `RV32I` y `RV32_loader`. Usar estos modulos juntos. |
| [Entrega original](01_Monociclo/Entrega_Monociclo) | RTL, bancos, memorias y PDF entregados inicialmente. |
| [Documento entregado](01_Monociclo/Documentacion) | Informe Word original. |
| [Auditoria inicial](01_Monociclo/Auditoria/AUDITORIA_MONOCICLO.md) | Defectos reproducidos antes de las correcciones. |
| [Pipeline](02_Pipeline) | Core pipeline y documentacion entregada; no forma parte de la validacion monociclo. |
| [Hardware description](Hardware%20description/Single%20Cycle%20Risc-V) | Contenido previo del repositorio, incluidos XDC y bancos anteriores. |

## Pruebas del monociclo corregido

Se compilaron los programas upstream con GCC 13.3 (`-march=rv32i -mabi=ilp32`) y se ejecutaron en XSim 2024.2:

- **42/42 programas RV32I en cada top: 84 ejecuciones PASS.**
- **418/418 comprobaciones de regresion.**
- **27/27 comprobaciones de carga, Reset y mapa de memoria.**

`fence_i` queda excluido por corresponder a Zifencei y requerir coherencia entre instrucciones y datos. La adaptacion bare-metal, las limitaciones y los resultados estan en el [reporte completo](01_Monociclo/Verificacion_RV32I/REPORTE.md).

Las siguientes imagenes son capturas renderizadas de las transcripciones reales de XSim, no capturas de una ventana del simulador. Los logs completos, CSV, manifiesto, ondas WDB y [artefactos compilados](01_Monociclo/Verificacion_RV32I/artefactos_rv32i.zip) tambien se conservan.

![Regresion y carga](01_Monociclo/Verificacion_RV32I/Capturas/regresion_y_carga.png)

![riscv-tests, primera parte](01_Monociclo/Verificacion_RV32I/Capturas/riscv_tests_1.png)

![riscv-tests, segunda parte](01_Monociclo/Verificacion_RV32I/Capturas/riscv_tests_2.png)

## Reproducir

Requisitos: Python 3, Git, GCC/binutils RISC-V y Vivado/XSim en PATH. Las ubicaciones de Vitis/XSim usadas y el commit upstream estan documentados en el reporte.

```powershell
git clone https://github.com/FabianChacon3/RV32I_UIS_playground.git
cd RV32I_UIS_playground
git submodule update --init -- 01_Monociclo/Verificacion_RV32I/vendor/riscv-tests
python .\01_Monociclo\Verificacion_RV32I\run.py
```

Las fuentes upstream se fijan al commit `61d7d4863db26c864aeeb84c8381b614b762085e` como submodulo. Los binarios e imagenes se regeneran en `build/`, excluido de Git; el ZIP conserva los de la corrida documentada.

Los talleres, guias de assembly, archivos personales de organizacion y caches de Vivado quedan fuera del seguimiento mediante `.gitignore`. El contenido que ya existia en el repositorio se conserva.

Las pruebas son simulaciones RTL dirigidas y programas upstream; no son UVM ni certificacion de conformidad completa. Quedan pendientes sintesis, timing y validacion en FPGA de la version corregida.

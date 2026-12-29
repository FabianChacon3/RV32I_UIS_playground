# Pipeline RV32I

![Ruta de datos de cinco etapas](../../docs/diagramas/pipeline.png)

| Top | Uso |
| --- | --- |
| [`RV32I_Pipe`](RV32I_Pipe.v) | Interfaz original con periférico y carga del programa. |
| [`RV32I_Pipe_IRQ`](RV32I_Pipe.v) | Interfaz anterior con entradas IRQ de software, temporizador y externa. |

El pipeline ejecuta en orden en cinco etapas. La unidad de riesgos implementa reenvío, pausas load-use y descartes por saltos. El control de modo M implementa traps precisos, CSR y retorno mediante `MRET`.

## Fuentes

| Módulo | Función |
| --- | --- |
| `RV32I_Pipe.v` | Ruta de datos, registros entre etapas, control de flujo, MMIO y tops. |
| `Hazard_Unit.v` | Riesgos de datos y reenvío. |
| `Pipeline_Decoder.v` | Legalidad de instrucciones y operandos utilizados. |
| `Machine_CSRS.v` | Estado privilegiado de modo máquina. |
| `Machine_Interrupts.v` | Selección de interrupciones. |

La lista de módulos compartidos está en [`tests/pipeline/run.py`](../../tests/pipeline/run.py), función `active_sources()`.

## Configuración

| Parámetro | Predeterminado | Función |
| --- | ---: | --- |
| `MEM_ADDR_BITS` | 16 | 64 KiB por memoria. |
| `SYNC_MEM` | 0 | Con 1 utiliza memorias síncronas BRAM. |
| `EARLY_BRANCH` | 0 | Con 1 permite ciertos saltos anticipados en D. |
| `BRANCH_FAST` | 2 | Comparador directo de saltos. |
| `FAST_IMEM` / `FAST_DMEM` | 1 / 1 | Optimización de las rutas de memoria. |

MMIO ocupa `0x400–0x7FF`. Con `SYNC_MEM=1`, la implementación integrada ocupa 1.506 LUT y 32 BRAM de 36 Kib. Cumple un período de 15 ns (66,67 MHz). La frecuencia interna estimada es 70,58 MHz.

La campaña registrada comparó 66 programas con Spike y aprobó 39 casos dirigidos de excepciones, memoria e IRQ. Consulta [arquitectura](../../docs/ARQUITECTURA.md), [verificación](../../docs/VERIFICACION.md), [optimización](../../docs/OPTIMIZACION.md) y [pruebas](../../tests/README.md).

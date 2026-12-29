# Fuentes RTL

El directorio contiene las fuentes Verilog seleccionadas para los dos procesadores RV32I. Los módulos de ALU, decodificación, registros y memorias de `monociclo/` también se reutilizan en el pipeline.

| Diseño | Tops | Fuentes |
| --- | --- | --- |
| Monociclo | `RV32I`, `RV32_loader` | [monociclo](monociclo) |
| Pipeline de cinco etapas | `RV32I_Pipe`, `RV32I_Pipe_IRQ` | [pipeline](pipeline) y módulos compartidos de `monociclo` |

Los ejecutores de [pruebas](../tests/README.md) seleccionan y preparan las fuentes. Para una integración propia, consulta los README de cada diseño y la [guía de arquitectura](../docs/ARQUITECTURA.md).

# Monociclo RV32I

![Ruta de datos](../../docs/diagramas/monociclo.png)

| Top | Uso |
| --- | --- |
| [`RV32I`](RV32I.v) | Ejecución y carga a través de `WE_mem` y `WD_mem`. |
| [`RV32_loader`](RV32_loader.v) | Cargador con señal adicional `Write` para inhibir la ejecución. |

## Fuentes

- Control e inmediatos — `Control_Unit`, `Main_decoder`, `ALU_decoder`, `ImmExt`.
- Ejecución y selección — `alu_top`, `shifter_top`, `mux2_1`, `mux8_1_32`, `regfile`.
- Memoria — `Instruction_memory`, `My_memory`, `Data_memory`.

## Configuración

`MEM_ADDR_BITS=16` proporciona IMEM y DMEM independientes de 64 KiB. Con `SYNC_IMEM=0` y `SYNC_DMEM=0` la lectura es asíncrona. Los valores 1 habilitan las configuraciones síncronas para FPGA y la lectura síncrona de datos requiere un ciclo adicional por carga. Las imágenes iniciales `program_ram0.mem` a `program_ram3.mem` se buscan en el directorio de ejecución.

Para cargar un programa, inicializa el PC mediante `Reset`, presenta cada palabra en `WD_mem` y activa `WE_mem`. En `RV32_loader` mantén `Write=1` durante la carga. Desactiva las señales de carga y aplica `Reset` antes de ejecutar.

La campaña registrada aprobó 418 comprobaciones dirigidas, 42 programas por top y 12.234 retiros frente a Spike por top. Consulta [arquitectura](../../docs/ARQUITECTURA.md), [verificación](../../docs/VERIFICACION.md) y [cómo repetir las pruebas](../../tests/README.md).

# Monociclo corregido

Versión de trabajo corregida el 17 de diciembre de 2026. Usar todos los módulos de esta carpeta juntos, sin mezclarlos con los del pipeline o de la entrega original.

Se conserva `../../docs/historico/monociclo` como referencia exacta de la auditoría inicial. [CORRECCIONES.patch](../../docs/correcciones/CORRECCIONES.patch) muestra el cambio entre ambas versiones y [cambios.json](../../docs/correcciones/cambios.json) registra los hashes de los diez módulos modificados.

Se corrigieron las lecturas del RegFile y de DMEM, las condiciones y bases de branch, las comparaciones signed/unsigned, SLT/SLTU y sus variantes inmediatas, JALR y el bloqueo de escrituras durante Reset/carga. Se añadió AUIPC, soporte de byte/media palabra y direccionamiento de memoria por bytes.

Los dos tops mantienen sus puertos originales. Ahora PC, PC+4, los enlaces y destinos tienen 32 bits. `MEM_ADDR_BITS=16` selecciona 64 KiB por memoria; no representa un espacio físico completo de 4 GiB. IMEM y DMEM están separadas, con lectura combinacional y escritura al flanco positivo. DMEM es little-endian y admite accesos desalineados, incluidos cruces entre palabras. No se implementan traps de accesos inválidos: no acceder fuera del mapa; IMEM devuelve X en simulación para direcciones fuera de rango o desalineadas, y DMEM no escribe fuera del rango.

En `RV32_loader`, mantener `Write=1` durante la carga; activar `WE_mem` para cada palabra y presentar `WD_mem` antes del flanco. PC comienza en cero con Reset y avanza cuatro bytes por ciclo de carga. Al terminar, desactivar carga/escritura y aplicar Reset antes de ejecutar. `RV32I` utiliza `WE_mem` como modo de carga. Reset bloquea las escrituras de registros y datos, pero permite cargar IMEM.

Los cuatro `program_ram*.mem` inicializan IMEM y se resuelven respecto de la carpeta de ejecución. El ejecutor de verificación los copia automáticamente desde la entrega original; las imágenes compiladas sustituyen luego esas precargas en el banco de pruebas.

Repetir la verificación desde `LABS`:

```powershell
python .\tests\riscv\run.py
```

Consultar [el reporte de corrección y pruebas](../../tests/riscv/REPORTE.md) para resultados, requisitos, comandos, adaptación del entorno y exclusiones.

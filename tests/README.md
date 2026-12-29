# Pruebas y caracterización

Los resultados de referencia se conservan en `Resultados/` dentro de cada campaña. Ejecuta los comandos desde la raíz del repositorio. Utiliza un directorio de salida local para las nuevas ejecuciones.

## Verificación funcional

| Campaña | Ejecutor | Alcance |
| --- | --- | --- |
| [riscv](riscv) | `run.py` | Regresión, cargador y 42 programas RV32I por top del monociclo. |
| [spike](spike) | `run.py`, `compare.py` | Modelo de referencia y comparación de instrucciones retiradas. |
| [pipeline](pipeline) | `run.py` | Auditoría, dependencias, programas dirigidos y comparación diferencial. |
| [excepciones](pipeline/excepciones) | `campaign.py` | Traps precisos y efectos arquitectónicos. |
| [memoria e IRQ](pipeline/memoria_irq) | `campaign.py` | Accesos a RAM/MMIO e interrupciones. |
| [formal](pipeline/formal) | `run.py`, `isa.py`, `wrapper.py` | Propiedades de control, memorias, RVFI, ISA acotada y elaboración. |
| [Ibex](pipeline/ibex) | `campaign.py` | Modelo de comparación arquitectónica. |

## Caracterización y optimización

| Campaña | Ejecutor | Alcance |
| --- | --- | --- |
| [caracterizacion](caracterizacion) | `sintesis.py`, `rendimiento.py` | Síntesis y ciclos por instrucción. |
| [optimizacion](optimizacion) | `dirigidas.py`, `resumir.py` | Regresiones, ahorro de recursos y comparación con Ibex. |
| [saltos](saltos) | `run.py` | Comparación de saltos en E y D con ambas configuraciones de memoria. |
| [temporizacion](temporizacion) | `verificar.py`, `analizar.py`, `comparar.py` | Comprobación de evidencias, rutas críticas y resultados de implementación. |

## Revisión rápida de evidencias

```powershell
python tests/temporizacion/verificar.py
python tests/optimizacion/resumir.py --historical
python -m unittest discover -s tests/spike -p test_compare.py
```

Estas comprobaciones validan archivos, resultados archivados y lógica de comparación. Para volver a ejecutar XSim, Spike, herramientas formales o Vivado, sigue la [guía de reproducción](../docs/REPRODUCCION.md). La [guía de verificación](../docs/VERIFICACION.md) explica la cobertura, los resultados y sus límites.

# Pruebas del pipeline RV32I

La [auditoría del pipeline](../../docs/auditoria/AUDITORIA_PIPELINE.md) explica cómo se reproducen y localizan los defectos del diseño entregado. El [reporte de corrección y pruebas](REPORTE.md) documenta los cambios y la campaña posterior contra Spike.

La [comparación con Ibex](ibex/README.md) incluye trazas de retiro y microbenchmarks de dependencias, cargas y saltos para el pipeline UIS e Ibex de dos y tres etapas.

La [auditoría de excepciones](../../docs/auditoria/AUDITORIA_EXCEPCIONES.md) conserva las siete discrepancias del diagnóstico inicial. La [campaña tras la corrección](excepciones/REPORTE.md) comprueba 18 casos de traps precisos, CSR y retorno del manejador contra Spike.

La [campaña de memoria e interrupciones](memoria_irq/REPORTE.md) comprueba los límites del mapa, la ausencia de efectos parciales, el arbitraje por orden de ejecución y las IRQ de modo M. Incluye la síntesis comparativa de la lógica de traps.

El [plan de verificación formal](../../docs/PLAN_VERIFICACION_FORMAL.md) define las propiedades por etapa, el monitor RVFI, los supuestos de memoria y los criterios de cierre.

Las fases 1 y 2 verificaron las unidades de control y siguieron una instrucción desde su entrada hasta que termina o se descarta. El informe incluye las pruebas de memoria e interrupciones y explica los fallos detectados en el registro RVFI. [Estado por fase y resultados](formal/REPORTE.md)

```powershell
python tests/pipeline/run.py --audit
python tests/pipeline/run.py --negative-checks
python tests/pipeline/run.py --audit-exceptions
python tests/pipeline/run.py --audit-memory-irq
```

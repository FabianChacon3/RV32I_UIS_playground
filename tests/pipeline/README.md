# Pruebas del pipeline RV32I

La [auditoría del pipeline](../../docs/auditoria/AUDITORIA_PIPELINE.md) explica cómo se reproducen y localizan los defectos del diseño entregado. El [reporte de corrección y pruebas](REPORTE.md) documenta los cambios y la campaña posterior contra Spike.

La [comparación con Ibex](ibex/README.md) incluye trazas de retiro y microbenchmarks de dependencias, cargas y saltos para el pipeline UIS e Ibex de dos y tres etapas.

La [auditoría de excepciones](../../docs/auditoria/AUDITORIA_EXCEPCIONES.md) conserva las siete discrepancias del diagnóstico inicial. La [campaña tras la corrección](excepciones/REPORTE.md) comprueba 18 casos de traps precisos, CSR y retorno del manejador contra Spike.

```powershell
python tests/pipeline/run.py --audit
python tests/pipeline/run.py --negative-checks
python tests/pipeline/run.py --audit-exceptions
```

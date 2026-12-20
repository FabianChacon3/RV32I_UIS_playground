# Pruebas del pipeline RV32I

La [auditoría del pipeline](../../docs/auditoria/AUDITORIA_PIPELINE.md) explica cómo se reproducen y localizan los defectos del diseño entregado. El [reporte de corrección y pruebas](REPORTE.md) documenta los cambios y la campaña posterior contra Spike.

La [comparación con Ibex](ibex/README.md) incluye trazas de retiro y microbenchmarks de dependencias, cargas y saltos para el pipeline UIS e Ibex de dos y tres etapas.

La [auditoría de excepciones](../../docs/auditoria/AUDITORIA_EXCEPCIONES.md) comprueba los traps precisos y los efectos en registros y RAM. En el RTL vigente reproduce siete discrepancias y completa tres controles positivos.

```powershell
python tests/pipeline/run.py --audit
python tests/pipeline/run.py --negative-checks
python tests/pipeline/run.py --audit-exceptions
```

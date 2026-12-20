# Pruebas del pipeline RV32I

La [auditoría del pipeline](../../docs/auditoria/AUDITORIA_PIPELINE.md) explica cómo se reproducen y localizan los defectos del diseño entregado. El [reporte de corrección y pruebas](REPORTE.md) documenta los cambios y la campaña posterior contra Spike.

```powershell
python tests/pipeline/run.py --audit
python tests/pipeline/run.py --negative-checks
```

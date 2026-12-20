# Auditoría del pipeline RV32I original

## Resultado

La simulación del RTL original reprodujo dos fallos. El [registro de XSim](../../tests/pipeline/Resultados/baseline.log) muestra ambos resultados a 240 ns. Las [fuentes de la entrega](../historico/pipeline) se conservan para repetirlos.

| Caso | Esperado | Obtenido |
| --- | --- | --- |
| `lui x1,1` seguido de `addi x2,x1,1` | `x2=0x1001` | `x2=0x0001` |
| `beq x0,x0,+8` sobre un `addi x3,x0,9` | `x3=0` | `x3=9` |

## Hallazgos

| Prioridad y ruta | Mecanismo | Evidencia |
| --- | --- | --- |
| Alta, reenvío M→E | Se reenviaba siempre `ALUResultM`, aunque una instrucción como LUI escribe el inmediato. | Reproducción con LUI y ADDI. |
| Alta, control de saltos | El comparador devolvía un predicado y el top usaba `Zero` como condición positiva. El selector de destino también podía usar un operando como base en un branch. | El BEQ tomado dejó que su sucesor escribiera x3. |
| Alta, vaciado | El redirect invalidaba D y dejaba pasar a E la instrucción que ya estaba en D. | Inspección de la unidad de riesgos original. La regresión nueva inyecta este fallo y la comprobación de transiciones lo detecta. |
| Alta, JALR | Se elegía la base en D, antes del reenvío de E. El destino también conservaba el bit 0. | Inspección del RTL original, con un caso dirigido de JALR dependiente en la regresión. |
| Alta, acceso a datos | La RAM original tenía salida registrada justo antes del registro M/W y usaba la dirección de byte como índice de palabras. | Inspección de las etapas de memoria. La versión corregida comprueba los accesos por byte y los que cruzan palabras. |
| Media, load-use | Se comparaban ambos campos de registro aunque la instrucción siguiente utilizara un inmediato. | Inspección de la unidad de riesgos, con un caso dirigido de falsa dependencia en la regresión. |
| Alta, Reset | Las etapas M/W carecían de bits de validez y sus habilitaciones de escritura no quedaban bloqueadas durante Reset. | Inspección del RTL y prueba posterior con un store en M y una escritura en W al activar Reset. |

## Reproducir

```powershell
python tests/pipeline/run.py --baseline
```

El [banco dirigido](../../tests/pipeline/tb_baseline.v) comprueba los dos síntomas del diseño original. El [reporte de corrección](../../tests/pipeline/REPORTE.md) recoge la campaña posterior contra Spike y las comprobaciones de cada etapa.

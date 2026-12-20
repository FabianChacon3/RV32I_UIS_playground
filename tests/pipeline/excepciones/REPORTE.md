# Corrección de excepciones del pipeline

## Resultado

El pipeline pasa los **18 casos de XSim contra Spike**. Los diez casos de la auditoría inicial coinciden con la referencia, incluidos los siete que antes fallaban. Los ocho casos nuevos comprueban codificaciones inválidas, los CSR, su reenvío y el retorno del manejador. [Línea base de la auditoría](../../../docs/auditoria/AUDITORIA_EXCEPCIONES.md) · [Resultados corregidos](Resultados_corregido/resultados.csv)

| Verificación | Resultado |
| --- | --- |
| Excepciones, CSR y retorno en modo M | 18 de 18 PASS, con 14 traps y 4 casos de ejecución normal. |
| Auditoría previa del pipeline | 68 de 68 controles del RTL corregido. |
| Regresión en XSim, Spike e Ibex de 2 y 3 etapas | 66 programas y 22.057 instrucciones retiradas por core, con coincidencia de las trazas. |
| Inyección de fallos en la regresión | Tres defectos detectados, uno de vaciado, uno de load-use y uno de prioridad de reenvío. |

En los 42 ELF de `riscv-tests` se midieron 12.234 retiros en 13.664 ciclos y un CPI de 1,117, las mismas cifras observadas en la campaña anterior. [Regresión por programa](Resultados_corregido/regresion.csv) · [Contadores y controles negativos](Resultados_corregido/regresion.json)

## Qué se corrigió

- `Pipeline_Decoder` valida opcode, `funct3` y `funct7` antes de permitir su ejecución. Clasifica `ECALL`, `EBREAK` y las instrucciones ilegales, incluidos los accesos a CSR que el core carece de soporte para ejecutar.
- E comprueba la alineación de un branch tomado o un salto antes de usar el destino. JALR limpia primero el bit 0. Un trap redirige a `mtvec`, descarta F y D y evita que la instrucción que falla tenga efectos en M o W. Las instrucciones anteriores siguen avanzando. [Semántica de saltos RV32I](https://docs.riscv.org/reference/isa/v20260120/unpriv/rv32.html)
- W registra la causa y el PC de la instrucción en `mcause` y `mepc`. `mtval` recibe el destino desalineado, la palabra ilegal o el PC de `EBREAK`, según el caso. `ECALL` deja `mtval` en cero. [Registros de excepción del modo M](https://docs.riscv.org/reference/isa/v20240411/priv/machine.html)
- El banco de CSR permite configurar `mtvec`, guardar la causa y reanudar con `MRET` desde `mepc`. Las escrituras se aplican en W y el reenvío a E da prioridad a M cuando hay dos escrituras pendientes al mismo CSR. Al tomar un trap, `mstatus` guarda `MIE` en `MPIE` y limpia `MIE`. Al regresar, `MRET` restaura `MIE` desde `MPIE`. [Pila de estado y retorno de excepciones](https://docs.riscv.org/reference/isa/v20240411/priv/machine.html) · [Operaciones de CSR](https://docs.riscv.org/reference/isa/v20240411/unpriv/zicsr.html)

El [parche de RTL](../../../docs/correcciones/EXCEPCIONES.patch) incluye la integración y los dos módulos nuevos. Esta campaña cubre modo M con `mtvec` directo, `IALIGN=32` y acceso a `mstatus`, `mtvec`, `mepc`, `mcause` y `mtval`. La siguiente campaña documenta por separado los fallos de acceso a memoria y las IRQ de modo M. [Memoria e interrupciones](../memoria_irq/REPORTE.md)

## Evidencia de precisión

En el caso `ECALL`, a 135 ns la instrucción de PC `0x24` solicita el trap en E y el `SW` anterior escribe `45` en `0x8000`. A 155 ns el marcador llega a W y registra `mcause=11` y `mepc=0x24`. El primer `SW` joven habría escrito a `0x8004`, que conserva su valor inicial. El manejador entra a E a 165 ns en `0x60`. [Traza por ciclo](Resultados_corregido/ciclos.csv) · [Forma de onda](Resultados_corregido/ondas.wdb)

![Traza del ECALL y las escrituras a RAM en XSim](Resultados_corregido/ecall_preciso.png)

En la prueba de retorno, el manejador registra `MIE=0` y `MPIE=1`. Después de escribir `mepc` y ejecutar `MRET` de inmediato, la ejecución reanuda en la instrucción siguiente a `ECALL` con `MIE=1`. Otras pruebas hacen competir dos escrituras a `mtvec`, alimentan esa escritura con una carga y comprueban que el trap se registre después de las escrituras anteriores de `mcause` y `mtval`. [Ensamblador de los casos](casos.S)

## Reproducción y evidencias

El diagnóstico usa Python, XSim, GCC RISC-V y la imagen local de Spike. La regresión completa usa también el [entorno de Ibex](../ibex/README.md).

```powershell
python tests/pipeline/run.py --audit-exceptions
python tests/pipeline/run.py --audit
python tests/pipeline/run.py --ibex --negative-checks
```

La [referencia de la corrida](Resultados_corregido/referencia.zip) contiene los 18 ELF, las trazas de Spike y los registros de compilación, elaboración y simulación de XSim. La [auditoría original](../../../docs/auditoria/AUDITORIA_EXCEPCIONES.md) conserva sus resultados FAIL para comparar los síntomas previos.

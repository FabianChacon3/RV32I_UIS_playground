# Auditoría de excepciones del pipeline

## Dictamen

**FAIL en los siete escenarios que requieren un trap preciso.** Pasaron los tres controles que deben completar la ejecución normal. Esta es la línea base de la depuración del RTL vigente en `core/pipeline`, tomada antes de implementar manejo de excepciones. La [auditoría de riesgos del pipeline](AUDITORIA_PIPELINE.md) cubre el control de flujo y los efectos que ya se habían verificado.

## Método y resultados

Se compiló un ELF por escenario con GCC `-march=rv32i_zicsr -mabi=ilp32`, texto desde `0x0` y datos desde `0x8000`. Spike ejecutó esos ELF en modo M, con `IALIGN=32`. XSim 2024.2 ejecutó los mismos contenidos de código y datos en el top `RV32I_Pipe`. Cada caso programa el vector con `csrw mtvec`. El manejador lee `mcause`, `mepc` y `mtval` y escribe el resultado en RAM. La escritura de `1` en `0xf000` indica ejecución normal y la de `2` indica que se llegó al manejador.

Cada caso comprueba que el store anterior escriba `45` en `0x8000`. Ante un trap, la instrucción que falla debe quedar sin efectos, y el `ADDI` y el `SW` jóvenes deben conservar `x11=0` y `RAM[0x8004]=0`. JAL y JALR con excepción también deben conservar `x10=77`. El banco registra el paso por E y W, el destino, el primer fetch desconocido y los efectos reales. XSim observa un máximo de 72 ciclos activos por caso. La referencia avanza con 72 pasos acotados para seguir ejecutando tras el trap. El resultado estricto compara el estado observable y conserva `mtval` como dato diagnóstico. [RV32I y alineación](https://docs.riscv.org/reference/isa/unpriv/rv32.html) · [Excepciones y registros de modo M](https://docs.riscv.org/reference/isa/priv/machine.html)

| Caso | Spike | Pipeline actual |
| --- | --- | --- |
| `ECALL` en modo M | Trap, causa 11, `mepc=0x24`. | Llega a W y sigue por el camino normal. El `SW` joven escribe 99. |
| `EBREAK` | Trap, causa 3, `mepc=0x24`. | Llega a W y el `SW` joven escribe 99. |
| Palabra `0x00000000` | Trap, causa 2, `mepc=0x24`. | Llega a W y el `SW` joven escribe 99. |
| `MUL` sin extensión M | Trap, causa 2, `mepc=0x24`. | Escribe `x10=0` y el `SW` joven escribe 99. |
| `BEQ` tomado con destino `PC+2` | Trap, causa 0, `mepc=0x24`. | Fetch intenta leer `0x26` y devuelve `X`. |
| `JAL` con destino `PC+2` | Trap, causa 0, `mepc=0x24`. | Fetch intenta leer `0x26` y se escribe el enlace `x10=0x28`. |
| `JALR` con bit 1 del destino activo | Trap, causa 0, `mepc=0x30`. | Fetch intenta leer `0x32` y se escribe el enlace `x10=0x34`. |
| `BNE` no tomado con destino `PC+2` | Continúa por `PC+4`. | **PASS**. Ejecuta las instrucciones siguientes. |
| `JALR` con dirección impar que se alinea al limpiar bit 0 | Salta a `0x40`, escribe el enlace `0x34`. | **PASS**. Coinciden destino, enlace y cancelación. |
| `ECALL` joven detrás de un JAL | Se descarta junto con el `SW` joven. | **PASS**. Se ejecuta el destino y RAM conserva su valor. |

En los diez escenarios, al llegar la instrucción bajo prueba a E, W escribía el registro anterior `x9=45` y M escribía ese valor a `0x8000`. En el caso `ECALL`, esos efectos ocurrieron a 135 ns y el `SW` joven escribió `99` a `0x8004` a 165 ns. Las tres redirecciones desalineadas alcanzaron el límite del banco sin señal de terminación. La primera divergencia en esos casos fue el destino inválido, antes de que se agotara la ventana de observación. [CSV de resultados](../../tests/pipeline/excepciones/Resultados/resultados.csv) · [Traza por ciclo](../../tests/pipeline/excepciones/Resultados/ciclos.csv)

## Hallazgos prioritarios

### 1. Falta una ruta de excepción precisa para SYSTEM e instrucciones ilegales

El decodificador sólo emite controles de ejecución. Una instrucción que cae en el valor por defecto deshabilita las escrituras de esa instrucción, pero la validez de etapa sigue avanzando. `ECALL`, `EBREAK` y la palabra cero llegan a W, y sus sucesoras cambian `x11` y RAM. Esta misma ausencia de una comprobación de legalidad permite que `MUL` use la ruta R con `funct3=000` y se ejecute como una suma. La prueba conserva el registro destino con valor inicial 77 para detectar ese efecto. [Decodificador principal](../../core/monociclo/Main_decoder.v) · [Decodificador ALU](../../core/monociclo/ALU_decoder.v) · [Validez en el pipeline](../../core/pipeline/RV32I_Pipe.v#L123)

### 2. La alineación del destino se comprueba tarde

E limpia el bit 0 de JALR, pero la redirección se activa aunque el destino tenga el bit 1 a uno. IMEM rechaza esa dirección mediante una salida desconocida. El vaciado protege a las instrucciones jóvenes en esos casos, mientras la instrucción de salto sigue a W y puede escribir el enlace. La excepción debe asociarse con el PC del branch tomado o del salto en E. El control `bne_no_tomado` comprueba que la excepción sólo se active si se usa el destino. [Resolución de salto](../../core/pipeline/RV32I_Pipe.v#L76) · [Alineación en IMEM](../../core/monociclo/Instruction_memory.v#L11)

## Límites y orden de corrección

La campaña cubre estas excepciones síncronas en modo M, con `mtvec` directo y sin interrupciones. Los fallos de acceso a memoria, los accesos de datos desalineados, el retorno del manejador y el conjunto completo de CSRs quedan para campañas propias. Este pase registra el comportamiento del hardware actual.

1. Identificar en D las instrucciones ilegales y SYSTEM que requieren trap. Mantener esa condición asociada al PC y a la validez al avanzar a E.
2. Detectar en E los destinos desalineados de branches tomados y saltos. Dar prioridad al trap de la instrucción válida, bloquear sus efectos y anular los efectos jóvenes mientras M y W concluyen las instrucciones anteriores.
3. Llevar causa y PC a `mcause` y `mepc`, y dirigir Fetch al `mtvec` configurado. Definir la política de `mtval` y comprobar los accesos CSR mínimos que usa el manejador.
4. Repetir los diez casos y la regresión previa con Spike e Ibex. Añadir el retorno del manejador y pruebas de arbitraje entre eventos cuando exista ese soporte.

## Reproducción y evidencias

El comando se ejecuta desde `LABS` con Python, XSim, GCC RISC-V y la imagen local de Spike.

```powershell
python tests/pipeline/run.py --audit-exceptions
```

El ejecutor anuncia `EXCEPTION_AUDIT_COMPLETE` tras comparar los diez casos y devuelve código 1 si hay fallos funcionales. Cada ejecución guarda los resultados bajo `tests/pipeline/build/`. La corrida original del modo `--audit` sigue pasando las 68 comprobaciones del RTL vigente.

| Archivo | Contenido |
| --- | --- |
| [casos.S](../../tests/pipeline/excepciones/casos.S) | Programas y manejador compartidos por Spike y XSim. |
| [tb_excepciones.sv](../../tests/pipeline/excepciones/tb_excepciones.sv) | Banco con observación de retiro, redirecciones y escrituras. |
| [resultados.csv](../../tests/pipeline/excepciones/Resultados/resultados.csv) | Comparación de firmas, registros y memoria para los diez casos. |
| [ciclos.csv](../../tests/pipeline/excepciones/Resultados/ciclos.csv) | PC y señales de D, E, M y W antes de cada flanco. |
| [ondas.wdb](../../tests/pipeline/excepciones/Resultados/ondas.wdb) | Forma de onda de XSim. |
| [referencia.zip](../../tests/pipeline/excepciones/Resultados/referencia.zip) | Trazas de Spike, ELF y transcripción de XSim. |

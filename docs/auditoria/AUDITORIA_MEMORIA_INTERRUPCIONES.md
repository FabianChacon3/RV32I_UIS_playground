# Auditoría de memoria e interrupciones del pipeline

## Dictamen inicial

La reproducción en XSim registró discrepancias en nueve de los diez escenarios de memoria. El control `ultimo_halfword_valido` completó la ejecución normal. En la prueba de interrupción de software, el primer acceso a `mie` generó una excepción por instrucción ilegal. Los mismos ELF de memoria se volvieron a ejecutar con la corrección. [Resultados del RTL anterior](../../tests/pipeline/memoria_irq/Resultados/diagnostico_original.csv) · [Resultados corregidos](../../tests/pipeline/memoria_irq/Resultados/resultados.csv)

## Diagnóstico por etapa

| Escenario | Comportamiento observado | Resultado esperado |
| --- | --- | --- |
| `LW` fuera de RAM en M seguido de `ECALL` en E | `x10` recibió un valor desconocido y el manejador registró únicamente el `ECALL`. | El `LW` toma el trap con causa 5. `x10` conserva 77. |
| `SW` fuera de RAM en M con `JAL` en E | El salto escribió su enlace en `x10` y el camino joven escribió `99` en `0x8004`. | El `SW` toma el trap con causa 7. El salto y el `SW` joven quedan anulados. |
| `JALR` alineado a `0x10000` | El enlace se escribió. La palabra desconocida en `0x10000` se clasificó como instrucción ilegal. | Se conserva el enlace. El fetch registra causa 1, `mepc=0x10000` y `mtval=0x10000`. |
| `LW x0` fuera de RAM | El camino joven continuó y escribió `99` en `0x8004`. | Se toma el fallo de carga aunque el destino sea `x0`. |
| `LW` o `SW` desde `0xfffe` | La carga escribió una parte desconocida y la escritura se descartó sin registrar un trap. Los dos casos ejecutaron la escritura joven. | Causas 5 y 7, con `mtval=0x10000` y sin efectos de la instrucción ni de sus sucesoras. |
| `SW` desde `0x3ff` o `0x7ff` | El primero cambió la palabra en RAM de `0x11223344` a `0x2d223344`. El segundo cambió la salida MMIO de `0x55` a `0x2d`. | Las dos escrituras quedan anuladas. `mtval` recibe el primer límite cruzado, `0x400` u `0x800`. |
| `LHU` desde `0xfffe` | Leyó `0x1122` y completó la ejecución normal. | La lectura termina dentro de RAM y conserva ese resultado. |
| `LW` desde `0xffffffff` | El resultado mezcló bytes desconocidos con bytes al inicio de RAM. | Causa 5 con `mtval=0xffffffff`. |
| IRQ de software activa | `csrw mie` causó un trap ilegal con `mcause=2` y `mtval=0x30429073`. | Se puede habilitar la fuente y registrar `mcause=0x80000003` en el límite de instrucción. |

IMEM ya protegía su arreglo de índices inválidos. Sin un indicador de fallo junto al PC, la palabra desconocida llegaba al decodificador como si fuera una instrucción. En M, DMEM verificaba sus propios límites antes de escribir, pero el pipeline avanzaba sin una señal de fallo. Además, el selector MMIO examinaba sólo la dirección inicial. La corrección requiere comprobar la huella completa y resolver los fallos en la etapa que tiene los datos para detectarlos.

El banco inicial conservó el mismo programa y las mismas direcciones de los casos corregidos. La observación del RTL anterior se detuvo tras la primera excepción en el caso de software porque su manejador iba a retornar a un CSR sin implementar. En los casos de memoria observó hasta la escritura de fin. [Fuentes del banco y trazas](../../tests/pipeline/memoria_irq/Resultados/referencia.zip)

## Orden de corrección

1. Asociar el fallo de fetch al PC y validar el rango completo en M antes de escribir o entregar un resultado de carga.
2. Dar prioridad al fallo de M y dejar terminar a W. Bloquear la instrucción que falla y descartar instrucciones más jóvenes, incluso si ya habían calculado un salto.
3. Integrar las tres fuentes de IRQ con máscaras y un límite preciso de toma. Comprobar `MRET` con una fuente persistente y varias simultáneas.
4. Reducir el estado de eventos que avanza por M y W. Comparar por síntesis dos diseños con el mismo comportamiento y repetir la regresión. [Corrección y evidencias](../../tests/pipeline/memoria_irq/REPORTE.md)

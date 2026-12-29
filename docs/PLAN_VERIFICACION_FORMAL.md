# Plan de verificación formal del pipeline RV32I

**Estado actual.** Las cinco fases están completas para el alcance comprobado del diseño actual. Las fases 1 y 2 verificaron las unidades y el control del pipeline. La fase 3 comprobó los campos enumerados de RVFI y amplió a 16 ciclos la campaña de instrucciones. La fase 4 demostró la integridad de las memorias reales y la prioridad de excepciones e interrupciones. La fase 5 repitió las campañas, reprodujo en XSim los errores deliberados y validó las evidencias en la matriz de cierre. [Estado y resultados por fase](../tests/pipeline/formal/REPORTE.md) · [Matriz de cierre](../tests/pipeline/formal/Resultados/fase5/matriz_cierre.csv)

## Alcance y línea base

El diseño bajo prueba será [RV32I_Pipe_IRQ](../core/pipeline/RV32I_Pipe.v), con cinco etapas, retiro en orden, una instrucción por ciclo como máximo, modo M, `mtvec` directo e IMEM y DMEM de 64 KiB. Se verificará también que el top de seis puertos `RV32I_Pipe` tenga el mismo comportamiento con las tres IRQ en cero. La campaña cubre el mapa y la latencia actuales. Un futuro protocolo de memoria con esperas requerirá propiedades adicionales de aceptación, estabilidad y progreso.

| Evidencia disponible en simulación | Uso en la campaña formal |
| --- | --- |
| [68 controles de riesgos](auditoria/AUDITORIA_PIPELINE.md) | Convertir los invariantes de avance, reenvío y vaciado en propiedades. |
| [18 escenarios de excepciones](../tests/pipeline/excepciones/REPORTE.md) | Contrastar PC, causa, valor de fallo, estado y retorno. |
| [21 escenarios de memoria e IRQ](../tests/pipeline/memoria_irq/REPORTE.md) | Exigir que el modelo alcance los conflictos y los límites observados. |
| [66 programas y 22.057 retiros por core](../tests/pipeline/memoria_irq/Resultados/regresion.json) | Validar la instrumentación de retiro frente a las trazas existentes y repetir los tres controles negativos. |

## Secuencia de trabajo

| Hito | Trabajo | Criterio de salida |
| --- | --- | --- |
| 1. Entorno y unidades | Fijar versiones de Yosys, SymbiYosys, solver y `riscv-formal`. Empezar por `Hazard_Unit` y `Machine_Interrupts`. | Una ejecución limpia reproduce las pruebas combinacionales, alcanza los escenarios de cobertura y detecta las mutaciones de prioridad y bloqueo de carga. |
| 2. Precisión del pipeline | Instrumentar las etapas, seguir una instrucción simbólica y verificar los puertos donde ocurren los efectos. | Probar los invariantes de control y cancelación. Obtener una traza de cada conflicto crítico y detectar la mutación de vaciado. |
| 3. Retiro RVFI | Implementar un monitor pasivo, contrastar sus campos con XSim y las referencias y ejecutar los controles de RV32I. | Cada instrucción del perfil tiene una prueba identificada y un ejemplo alcanzable. La traza normal conserva el orden y los efectos observados en la regresión. |
| 4. Memoria, CSR e IRQ | Extender las pruebas al mapa completo, al acceso por bytes, a los traps y al retorno. | Probar la integridad de las escrituras y la prioridad de eventos. Documentar la cota de respuesta de IRQ con sus hipótesis. |
| 5. Cierre y regresión | Repetir en un entorno limpio, reproducir contraejemplos y contrastar los cambios con XSim, Spike e Ibex. | Publicar la matriz por propiedad, coberturas, controles negativos, límites de las pruebas y pendientes. |

## Primer entregable reproducible

El primer banco formal tendrá dos tareas independientes y mantendrá libres todas las entradas de cada unidad combinacional.

- **Árbitro de IRQ.** En las 128 combinaciones de habilitación global, tres máscaras y tres niveles pendientes, comparar `request` con una tabla de prioridad independiente. Cuando exista petición, reconstruir la causa desde `causeHigh` y verificar 11, 3 o 7 según la fuente ganadora. Exigir testigos de las tres causas y de bloqueo global e individual. [Machine_Interrupts](../core/pipeline/Machine_Interrupts.v)
- **Unidad de riesgos.** Elegir registros fuente y destino simbólicos. Para cada operando identificar el productor válido más reciente y comprobar el selector de reenvío. Verificar que sólo una coincidencia con una fuente usada y destino de carga distinto de cero provoca un stall. La comprobación del valor que recibe la ALU se hará después, con el pipeline integrado. [Hazard_Unit](../core/pipeline/Hazard_Unit.v)

La entrega incluirá los dos bancos, sus tareas `.sby`, las versiones del entorno, un comando de reproducción y un informe con testigos y contraejemplos de las mutaciones. El primer hito se puede ejecutar antes de implementar RVFI.

## Primera prueba integrada

En la traza `fallo_m_frente_a_irq_y_ecall`, el ciclo 25 escribe en `0x8000`. En el ciclo 26 coinciden la carga inválida de PC `0x58` en M, un `ECALL` en E y una IRQ externa habilitada. En el 27 llega a W la causa 5 con `mtval=0x10000`. La primera prueba usará esa secuencia como objetivo de cobertura y dejará simbólicos los PC, las direcciones, los datos y las instrucciones vecinas. [Ciclos de XSim](../tests/pipeline/memoria_irq/Resultados/ciclos.csv) · [Traps registrados](../tests/pipeline/memoria_irq/Resultados/traps.csv)

Para cualquier acceso inválido detectado en M durante ejecución activa y continua se exigirá lo siguiente.

1. En el mismo ciclo, bloquear las escrituras de M en RAM y MMIO y las redirecciones de E. Permitir los efectos válidos de la instrucción anterior en W.
2. Tras el flanco, observar en W un único trap con el PC de M, causa 5 o 7 y la primera dirección fuera de la región. Comprobar que F toma el vector correcto y que D, E y M quedan inválidas.
3. Tras el flanco que confirma el trap en W, comprobar los CSR. Seguir la instrucción cancelada hasta demostrar que jamás produce una escritura posterior. Usar una marca de seguimiento que distinga dos ejecuciones del mismo PC.

El monitor determinará la legalidad de cada acceso enumerando los bytes que toca. Así podrá detectar errores en el cálculo de `lastByteM` o en el selector de MMIO. Un control negativo permitirá deliberadamente una escritura que cruza `0x7ff`. La propiedad deberá fallar en el puerto del periférico.

## Matriz mínima de propiedades

| Bloque | Propiedad que se debe demostrar | Escenario que debe alcanzar `cover` |
| --- | --- | --- |
| Reset y carga | `Reset` o `WE_mem` vacían las etapas e inhiben efectos de instrucciones en vuelo. Verificar por separado la carga de IMEM y el reinicio de los CSR. | Interrumpir una escritura en M y otra en W en el mismo flanco. |
| Registros y bypass | Toda lectura de `x0` vale cero. Cada operando consumido en E coincide con el productor válido más reciente, incluido el bypass de W a D. | M y W escriben valores distintos al mismo registro que lee E. Repetir con ambos operandos. |
| Carga y dependencia | Una carga seguida de un consumidor real retiene F y D e inserta una burbuja en E, salvo una cancelación de mayor prioridad. | Dependencias hacia ALU, base y dato de store, branch, JALR y CSR. Contrastar con `rd=x0` y campos inmediatos. |
| Control de flujo | Un salto tomado descarta las dos instrucciones jóvenes y preserva las anteriores. Validar enlace, destino y alineación. | Store en el camino descartado, salto hacia atrás y JALR con bit 0 activo. |
| Memoria | La lectura refleja el último byte escrito. Un acceso inválido inhibe todos sus efectos, incluso con destino `x0`. Un fetch inválido conserva su PC hasta el trap. | Cruces de palabra válidos, cruces de `0x400`, `0x800` y `0x10000`, dirección `0xffffffff` y fetch inválido descartado por salto. |
| Excepciones | Prioridad local de fallo en M, excepción síncrona válida en E e IRQ elegible, en ese orden. Conservar la causa y el PC hasta W. | Fallo en M con salto en E, conflicto triple y `ECALL` con IRQ. |
| CSR y retorno | Verificar lectura previa, máscara de escritura y reenvío M sobre W. Comprobar `mepc`, `mcause`, `mtval`, `MIE` y `MPIE` al entrar y salir. | Dos escrituras a `mtvec` seguidas de un trap y escritura a `mepc` justo antes de `MRET`. |
| Interrupciones | Entre fuentes habilitadas prevalece externa, luego software y luego temporizador. Reevaluar al cambiar `mie`, `mstatus` o ejecutar `MRET`. | Tres fuentes simultáneas, fuente de mayor prioridad enmascarada y reentrada con nivel persistente. |
| Progreso | Con ejecución continua, cada instrucción aceptada avanza, se cancela por un evento identificado o termina en retiro o trap dentro de una cota justificada. | Retiro después de stall, vaciado, trap y retorno. |

Las reglas arquitectónicas se contrastarán con las especificaciones. Las prioridades entre etapas, la ventana MMIO y la anulación de escrituras parciales corresponden al diseño UIS. [RV32I](https://docs.riscv.org/reference/isa/v20260120/unpriv/rv32.html) · [Zicsr](https://docs.riscv.org/reference/isa/v20240411/unpriv/zicsr.html) · [Modo M](https://docs.riscv.org/reference/isa/v20240411/priv/machine.html)

## Modelo formal y supuestos

- **Arranque.** Aplicar un flanco de reset inicial. En las pruebas de ejecución ordinaria liberar reset y fijar `WE_mem=0`. En la campaña de cancelación, permitir que ambas entradas cambien con instrucciones en vuelo. El reinicio del pipeline conserva el contenido previo de los registros generales. [Banco de registros](../core/monociclo/regfile.v)
- **Memoria.** Mantener la dirección de 32 bits y el mapa de 64 KiB. Usar una IMEM simbólica coherente por dirección durante la ejecución. Para DMEM, seguir un byte de dirección arbitraria y actualizar el modelo independiente según las escrituras aceptadas. Verificar el módulo de memoria real contra ese modelo y registrar qué pruebas del pipeline usan la abstracción. Tratar los pines MMIO como entradas externas.
- **Estímulos.** Permitir instrucciones legales e ilegales, datos arbitrarios y combinaciones de IRQ. Limitar cualquier restricción de opcode a la tarea concreta que la requiera. Revisar cada `assume` con un testigo que active la condición de la propiedad.
- **Tiempo de respuesta.** Medir desde la primera muestra de una IRQ elegible hasta su confirmación en W y, por separado, hasta el primer retiro del manejador. Para la segunda cota exigir vector ejecutable y primera instrucción válida. Mantener la fuente elegible, sin reset, carga, excepciones competidoras ni fuentes de mayor prioridad. Buscar el peor caso, demostrar la cota candidata y obtener un testigo del extremo. Los 18 ciclos entre servicios del programa de prueba incluyen el manejador.

## Interfaz de retiro RVFI

El monitor se habilitará sólo en verificación, con `NRET=1`, `XLEN=32`, `ILEN=32` y modo M. La comparación de Ibex ya utiliza RVFI en la referencia. En el pipeline UIS, el [banco actual](../tests/pipeline/tb_pipeline.sv) reconstruye una traza parcial desde señales internas. La instrumentación deberá reproducir los campos comunes de esa traza sin alterar las salidas ni el número de ciclos.

| Campo | Cómo verificarlo en el pipeline UIS |
| --- | --- |
| Validez y orden | Numerar consecutivamente los eventos RVFI. Vincular cada evento con una instrucción real y comprobar también el sentido inverso para detectar omisiones. |
| Operandos y destino | Capturar `srcA` y `srcBreg` después del reenvío en E y transportarlos a W. Validar el destino contra la escritura efectiva en el banco de registros. |
| PC e instrucción | Asociar `pcW`, `instrW` y el siguiente PC con la misma instrucción. Verificar por separado las entradas al manejador y `MRET`. |
| Cargas y stores | Registrar en M dirección efectiva, datos y máscaras por byte, y asociarlos a W. Conservar el direccionamiento desalineado admitido por RAM. Contrastar cada store con su efecto real en M. |
| Traps e IRQ | Reportar la instrucción con excepción síncrona mediante `rvfi_trap`, aunque `validW` esté desactivado. Excluir del retiro la instrucción interrumpida antes de ejecutarse. Marcar la primera instrucción del manejador mediante `rvfi_intr`. |

Generar con `genchecks.py` los controles `insn`, `reg` y `pc_fwd` del perfil RV32I. Añadir unicidad, causalidad y progreso acotado según la versión fijada. Inventariar los controles generados y cubrir con propiedades propias las instrucciones, los CSR y los fallos del mapa que queden fuera. [Especificación RVFI](https://yosyshq.readthedocs.io/projects/riscv-formal/en/latest/rvfi.html) · [Generación de controles](https://yosyshq.readthedocs.io/projects/riscv-formal/en/latest/procedure.html)

## Ejecución y criterio de cierre

Se propone alojar los bancos, propiedades, configuración de SymbiYosys y `checks.cfg` en `tests/pipeline/formal/`. El material temporal se generará bajo `tests/pipeline/build/`. El primer ensayo comprobará que el entorno disponible puede elaborar el RTL y resolver una propiedad verdadera y otra deliberadamente falsa.

1. Resolver exhaustivamente las unidades combinacionales. Para el pipeline, empezar la búsqueda acotada de contraejemplos con 12 ciclos y ampliar a 24 o más cuando la cobertura lo requiera. Registrar por tarea los ciclos de reset, la profundidad y el tiempo de ejecución.
2. Intentar inducción o PDR para los invariantes de seguridad. Clasificar por separado **demostrada**, **verificada hasta N ciclos**, **refutada** e **inconclusa**. Registrar `cover` como evidencia de alcanzabilidad. Un tiempo agotado o un antecedente inalcanzable deja la tarea abierta. [Modos de SymbiYosys](https://yosyshq.readthedocs.io/projects/sby/en/latest/reference.html)
3. Ejecutar en copias temporales las mutaciones de [la regresión existente](../tests/pipeline/run.py) que eliminan el vaciado, suprimen el stall y dan prioridad al dato antiguo. Añadir la escritura parcial y la inversión de prioridad de IRQ. Cada mutación debe producir un contraejemplo en la propiedad prevista.
4. Ante un fallo, conservar la traza VCD, los supuestos, la configuración y el primer ciclo divergente. Diagnosticar si el origen está en el RTL, el modelo o el monitor. Reproducir en XSim, añadir la regresión mínima y repetir la prueba después de corregir la causa.
5. Cerrar cada hito con una tabla de propiedad, alcance, supuestos, método, profundidad, resultado y enlace a evidencia. Para cerrar seguridad se exigirán pruebas sin límite de ciclos de los invariantes críticos de cancelación, integridad y prioridad. La cobertura acotada de la ISA se publicará con su profundidad efectiva por control.

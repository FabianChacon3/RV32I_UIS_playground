# Estado de la verificación formal del pipeline RV32I

**Terminó la fase 5 de verificación para el mapa de memoria, el modo M y el perfil RV32I actuales.** La repetición completa de control e ISA pasó, se reprodujeron en XSim los errores introducidos deliberadamente en las pruebas de memoria e interrupciones y se verificó la correspondencia entre las fuentes y las evidencias. [Plan de verificación](../../../docs/PLAN_VERIFICACION_FORMAL.md) · [Matriz de cierre](Resultados/fase5/matriz_cierre.csv)

| Fase | Estado | Qué se comprobó y qué falta |
| --- | --- | --- |
| 1. Herramientas y unidades | Completa | Pasaron las pruebas de dependencias y prioridad de datos, y las 128 combinaciones de entradas del árbitro de interrupciones. |
| 2. Control del pipeline | Completa para el diseño actual | Se siguió una instrucción elegida libremente por la herramienta, desde su entrada hasta que termina, se descarta o causa una excepción. Se observaron las señales que habilitan las escrituras en sus destinos. |
| 3. Registro de instrucciones ejecutadas (RVFI) | Completa para los campos y el perfil comprobados | Pasaron 41 comprobaciones con ventana de 16 ciclos y 37 pruebas de que las instrucciones evaluadas se pueden ejecutar. Se demostraron por inducción las comprobaciones de operandos, dirección, máscaras y datos de memoria. Durante una excepción se verificaron el PC de origen, el destino del salto al manejador y la ausencia de escrituras normales. Durante una interrupción se verificaron el orden y la marca de la primera instrucción del manejador. |
| 4. Memoria, registros de control e interrupciones | Completa para el mapa y modo M actuales | Se demostraron la integridad de las memorias reales de 64 KiB, la extensión de las cargas, la prioridad de los eventos y la dirección que se registra cuando falla un acceso. Se comprobó la reevaluación de las interrupciones con cambios en CSR y retorno mediante `MRET`. Con el pipeline activo y sin eventos competidores, una interrupción habilitada y pendiente se registra en hasta cuatro ciclos. Si el manejador empieza con una instrucción válida que termina sin fallo, pasan hasta tres ciclos más hasta que esa instrucción termina. |
| 5. Repetición y cierre | Completa para el alcance comprobado | Pasaron las 31 tareas de control y los 41 controles ISA, y se alcanzaron los 37 objetivos de ejecución ISA. Se detectaron los 15 errores introducidos en copias del RTL y se reprodujeron en XSim los tres de la fase 4. Se verificaron las 68 comprobaciones de auditoría, los 66 programas comparados con Spike e Ibex, los 39 escenarios dirigidos y las dos configuraciones del top de seis puertos. La matriz de cierre vincula los resultados con sus evidencias. |

Las pruebas de seguimiento, memoria y control se demostraron por inducción, sin límite de ciclos para las reglas probadas. La primera campaña de instrucciones se comprobó a 12 ciclos y la nueva a 16 ciclos. [Pruebas de seguimiento](Resultados/seguimiento/resultados.csv) · [Primera campaña RV32I](Resultados/seguimiento/isa.json) · [Campaña ampliada RV32I](Resultados/fase3/isa_coherente/isa.json) · [FENCE e instrucciones de sistema](Resultados/seguimiento/instrucciones_sistema/resultados.csv)

El banco de simulación comparó el orden, la marca de excepción, el destino del salto y la dirección de la primera instrucción del manejador en los casos dirigidos con RVFI. [Regresión de 66 programas](Resultados/seguimiento/monitor_simulacion.json) · [18 casos de excepciones con Spike](Resultados/seguimiento/excepciones_spike.csv) · [21 casos dirigidos con RVFI](Resultados/seguimiento/monitor_memoria_irq.csv)

## Qué se corrigió en esta fase

La prueba de una excepción mostró que RVFI registraba el PC secuencial como destino del salto. El monitor ahora registra el vector del manejador. También publica una palabra cero si no se pudo leer la instrucción. Al volver a usar el PC secuencial en una copia de prueba, la herramienta encontró el fallo. Se detectaron además escrituras indebidas de RAM y de registros de control, y un `MRET` que dejaba deshabilitadas las interrupciones. Estas pruebas modificaron copias temporales. [Monitor actualizado](rvfi_monitor.svh) · [Resultados de los controles negativos](Resultados/seguimiento/diagnostico/resultados.csv)

Una instrucción que ya escribió en RAM o en el periférico en la etapa M puede perder su registro de retiro si el equipo se reinicia en el siguiente ciclo. El banco alcanzó ese caso y comprobó por separado que un reinicio aplicado antes de la escritura sí la bloquea. La toma de una excepción o de una interrupción puede actualizar sus registros de control aunque la instrucción que la causó quede sin efectos normales. [Prueba por instrucción](instruction_properties.svh)

## Fase 3. Comprobación de los campos de RVFI

La prueba nueva compara los operandos que publica RVFI con los valores del banco de registros antes de terminar la instrucción. En una carga o escritura compara la dirección, la máscara que indica qué bytes se usan y los valores observados en la etapa de memoria. Pasó por inducción y encontró ejemplos de accesos que cruzan palabras y de escrituras al periférico. [Prueba de los campos de RVFI](rvfi_retire_properties.svh) · [Resultados y trazas](Resultados/fase3/evidencias.zip)

En la primera corrida, el core detectó como ilegal la palabra `0xca88e167` y registró la causa 2. Era una codificación inválida de `JALR`. Aunque la instrucción quedó sin efectos normales, RVFI indicó que había leído `x17`. El monitor ahora deja vacíos los campos de operandos cuando la instrucción es ilegal o cuando falla su lectura. [Contraejemplo inicial](Resultados/fase3/diagnostico_inicial.zip) · [Monitor corregido](rvfi_monitor.svh)

Los tres controles negativos confirmaron que la prueba detecta la pérdida del reenvío en un operando reportado, un byte desplazado en la escritura de memoria reportada y los operandos espurios de una instrucción ilegal. Los 18 casos dirigidos de excepciones y los 21 de memoria e interrupciones pasaron con el monitor corregido. [Controles negativos](Resultados/fase3/resultados.csv) · [Excepciones con RVFI](Resultados/fase3/monitor_excepciones.csv) · [Memoria e interrupciones con RVFI](Resultados/fase3/monitor_memoria_irq.csv)

La campaña ampliada exige que cada lectura de la misma dirección de instrucciones devuelva la misma palabra dentro de la ventana comprobada. Eso permite interpretar los ejemplos con saltos y repeticiones como ejecuciones de un programa fijo. Las respuestas de datos siguen siendo abstractas en esta campaña. La prueba de RAM real queda documentada por separado. [Modelo de memoria de instrucciones](memorias.sv) · [Interfaz RVFI](https://yosyshq.readthedocs.io/projects/riscv-formal/en/latest/rvfi.html)

Pasaron las 41 comprobaciones a 16 ciclos y las 37 búsquedas de ejemplos de ejecución. Se verificaron además las relecturas de direcciones en las trazas generadas. La regresión del monitor corregido volvió a coincidir con Spike e Ibex en 66 programas y 22.057 instrucciones. [Resultados de ISA a 16 ciclos](Resultados/fase3/isa_coherente/isa.json) · [Relecturas de instrucciones](Resultados/fase3/isa_coherente/relecturas.csv) · [Regresión del monitor](Resultados/fase3/monitor_simulacion.json)

## Fase 4. Auditoría de memoria y eventos de máquina

### Diagnóstico y método

El mapa de datos contiene RAM y una ventana de periféricos entre `0x400` y `0x7ff`. Un acceso de varios bytes puede salir de la región donde comienza, incluso cuando su dirección inicial es válida. El cálculo de referencia enumera los bytes en una dirección de 33 bits, identifica el primero que cruza de región o sale de memoria y contrasta ese valor con `mtval`. Comprueba también las señales que habilitan una escritura de RAM o de periférico. La prueba de prioridad reconstruye los destinos de saltos y las causas de excepción a partir de la instrucción y sus operandos. Compara las fuentes de IRQ habilitadas con el estado de los CSR, incluidas las escrituras pendientes de las instrucciones anteriores en el pipeline. [Propiedades de eventos de máquina](machine_events_properties.svh) · [Modo M y retorno de excepciones](https://docs.riscv.org/reference/isa/v20240411/priv/machine.html)

La RAM de datos se comprueba siguiendo un byte arbitrario de los 64 KiB y el último valor escrito. Se verifica el dato que llega a la etapa W y la extensión de signo o de ceros de las cargas de byte y media palabra. Para IMEM se observa una palabra arbitraria de los cuatro bancos reales de memoria. Cada escritura válida debe actualizar sus cuatro bytes, y una escritura fuera del mapa o desalineada debe preservar la palabra observada. La prueba integrada comprueba además el avance del PC durante la carga del programa, el reinicio del PC y la transferencia de la palabra y de su marca de fallo a D y E. [Propiedades de DMEM](memory_properties.svh) · [Propiedades de IMEM](imem_properties.svh) · [IMEM integrada](pipeline_imem_properties.svh)

### Resultados

| Comprobación | Método | Resultado |
| --- | --- | --- |
| RAM de datos real integrada y extensión de cargas | Inducción con profundidad 10 | Demostrada |
| Prioridad de eventos, dirección de fallo, CSR de entrada a trap y efectos en MMIO | Inducción con profundidad 12 | Demostrada |
| Memoria de instrucciones real, conservación y lectura de la palabra escrita | Inducción con profundidad 4 | Demostrada |
| Memoria de instrucciones real integrada, PC, carga del programa y transferencia D/E | Inducción con profundidad 10 | Demostrada |
| Alcanzabilidad de los escenarios comprobados en las cuatro configuraciones | Búsqueda de ejemplos hasta 16, 24, 5 y 16 ciclos respectivamente | 45 objetivos alcanzados, incluidos los objetivos comunes de control del pipeline |

Las cuatro demostraciones pasaron tanto la comprobación desde el estado inicial como el paso inductivo. Por ello, la profundidad empleada por la herramienta no limita la validez temporal de estas propiedades. Los ejemplos de cobertura sí tienen la ventana indicada. [Resultados de DMEM](Resultados/fase4/dmem/resultados.csv) · [Resultados de eventos](Resultados/fase4/eventos/resultados.csv) · [Resultados de IMEM](Resultados/fase4/imem/resultados.csv)

Se alcanzaron, entre otros, los cruces de `0x400`, `0x800` y `0x10000`, el acceso a `0xffffffff`, el fallo de lectura de instrucciones, su descarte por un salto, la coincidencia de un fallo en M con `ECALL` e IRQ, las tres fuentes de interrupción simultáneas y la actualización de las máscaras de interrupción. Las trazas también muestran la carga del programa, el reinicio y el intento de escritura fuera del mapa de IMEM. La matriz de cobertura identifica el paso y el archivo VCD de cada ejemplo. [Matriz de cobertura](Resultados/fase4/cobertura.csv) · [Trazas de DMEM](Resultados/fase4/dmem/evidencias.zip) · [Trazas de eventos](Resultados/fase4/eventos/evidencias.zip) · [Trazas de IMEM](Resultados/fase4/imem/evidencias.zip)

En `trace9.vcd` de `machine_events_cover`, la carga comienza en `0xfffe` y se identifica `0x10000` como primer byte inválido. En `trace21.vcd`, la IRQ externa permanece activa desde la ejecución de `MRET` en E, con MIE deshabilitado en el estado 6, hasta la nueva aceptación de IRQ en E en el estado 9, con MIE restaurado. [Trazas de eventos](Resultados/fase4/eventos/evidencias.zip)

### Resultados iniciales que requirieron revisión

- La primera demostración de eventos comprobó los 12 ciclos desde el arranque, pero la inducción permitió un PC desalineado en un estado hipotético de la etapa E. Se añadieron propiedades de alineación a lo largo del pipeline y de propagación de la marca de fallo de lectura hasta E. La herramienta demostró estas reglas junto con las de prioridad de eventos. Se aplicó el mismo criterio a la prueba integrada de IMEM.
- La primera demostración de IMEM agotó los 90 segundos durante la comprobación del estado inicial a profundidad 5. La inducción ya había pasado. Se ejecutó a profundidad 4 y se completaron ambas partes de la demostración.
- La cobertura integrada pedía una escritura de IMEM con el PC desalineado. La alineación demostrada del PC impide alcanzar ese escenario a través del cargador del pipeline. El ejemplo se conserva en la prueba independiente de IMEM, donde el puerto de dirección admite cualquier valor de 32 bits.

Las ejecuciones iniciales no aportaron un contraejemplo alcanzable desde el arranque del core. Las tres dificultades se resolvieron en el banco formal. [Registros y trazas del diagnóstico inicial](Resultados/fase4/diagnostico_inicial.zip)

### Comprobación de la capacidad de detectar errores

Se introdujeron tres errores en copias temporales del RTL. Los tres produjeron contraejemplos. En la tabla se indican los valores concretos de las trazas.

| Error introducido | Caso que detectó la herramienta | Resultado |
| --- | --- | --- |
| Registrar en `mtval` la dirección inicial del acceso | En el estado 4, una escritura de palabra comienza en `0x7fd` y cruza a `0x800`. En el estado 5, el valor esperado es `0x800` y la copia alterada registra `0x7fd`. | Fallo detectado |
| Evaluar la habilitación global de IRQ usando sólo el CSR almacenado | En el estado 5, una escritura a `mstatus` en M habilita las IRQ y la máscara de software está activa. La referencia solicita la IRQ y la copia alterada la omite. | Fallo detectado |
| Quitar el límite superior de la dirección de escritura de IMEM | Una escritura de `0x80` a `0x80000000` modifica indebidamente la palabra situada en `0x0`. | Fallo detectado |

Los archivos `mut_fault_address`, `mut_irq_csr_bypass` y `mut_imem_alias` de las evidencias contienen la modificación, el resultado del solver y la traza VCD. Las comprobaciones del RTL original pasaron sin cambios adicionales en el core. Los 18 casos de excepciones y los 21 de memoria e interrupciones volvieron a pasar con RVFI en XSim. [Controles negativos de eventos](Resultados/fase4/eventos/evidencias.zip) · [Control negativo de IMEM](Resultados/fase4/imem/evidencias.zip) · [Excepciones con RVFI](Resultados/fase4/monitor_excepciones.csv) · [Memoria e IRQ con RVFI](Resultados/fase4/monitor_memoria_irq.csv)

Se repitió también la campaña de simulación de 66 programas con Spike e Ibex. Coincidieron las 22.057 instrucciones retiradas por el core. Los tres errores introducidos en las pruebas de simulación, referentes al vaciado, al bloqueo por dependencia de carga y a la prioridad de reenvío, fueron detectados. [Regresión de simulación](Resultados/fase4/monitor_simulacion.json) · [Registro XSim](Resultados/fase4/monitor_xsim.txt)

## Fase 5. Cierre y reproducibilidad

La ejecución general terminó con 30 tareas aprobadas del diseño actual y un tiempo agotado en la comprobación acotada del control a 24 ciclos. Los 15 controles negativos encontraron sus errores. Se repitió la tarea de 24 ciclos con un límite de 240 segundos y pasó en 118 segundos. Además, se repitió el bloque de eventos con los objetivos de cobertura reforzados del final de RAM y de IRQ persistente durante `MRET`. Con estas repeticiones, las 46 tareas obtuvieron el resultado esperado. La matriz conserva tanto el resultado inicial como el definitivo y el archivo de evidencias correspondiente. [Matriz de regresión formal](Resultados/fase4/regresion_formal.csv) · [Ejecución general](Resultados/fase4/regresion_formal.zip) · [Repetición de control a 24 ciclos](Resultados/fase4/control_24/evidencias.zip)

### Repetición de ISA, auditoría y elaboración

En una ejecución nueva se generaron los mismos 41 controles de riscv-formal y los 37 objetivos de ejecución de instrucciones. Pasaron todos. La comprobación se realiza en el ciclo 16, con una profundidad de 17 estados que incluye el estado inicial. Se revisaron las 37 trazas VCD de cobertura y se comprobaron 49 relecturas de una dirección de IMEM con una palabra estable. [Resultado ISA](Resultados/fase5/isa/isa.json) · [Trazas ISA](Resultados/fase5/isa/isa.zip)

La primera repetición de ISA se interrumpió por falta de espacio en la unidad D. Quince tareas habían pasado y 63 quedaron inconclusas. Se liberaron 615 MiB de modelos intermedios regenerables de ejecuciones anteriores, se conservaron sus registros y trazas, y se ejecutaron nuevamente los 78 controles. La repetición completa pasó. [Diagnóstico de la ejecución interrumpida](Resultados/fase5/diagnostico_isa_espacio.zip)

Se repitió la auditoría histórica de 24 escenarios con las mismas 68 comprobaciones en las dos versiones. La entrega original reprodujo 33 fallos en 22 escenarios y el diseño actual obtuvo 68 resultados aprobados. La elaboración con Yosys confirmó que el top de seis puertos conecta un único núcleo, propaga los puertos y fija las tres entradas IRQ en cero para los parámetros de dirección de 16 y 12 bits. [Auditoría](Resultados/fase5/auditoria.csv) · [Ondas de la auditoría](Resultados/fase5/auditoria.zip) · [Elaboración del top](Resultados/fase5/wrapper/resultados_wrapper.json)

### Reproducción de los errores de memoria e IRQ en XSim

Se ejecutaron los mismos tres cambios deliberados de la fase 4 en copias del RTL con las memorias reales. Los dos casos de pipeline reutilizan programas compilados del banco dirigido de memoria e IRQ. El tercer caso escribe una palabra conocida en IMEM y comprueba su conservación después de intentar una escritura a una dirección fuera del mapa.

| Escenario | Valor esperado y observado en el core | Valor en la copia alterada |
| --- | --- | --- |
| Una escritura desde `0x7ff` cruza de MMIO a RAM | `mtval = 0x800` | `mtval = 0x7ff` |
| IRQ externa pendiente durante la habilitación global de `mstatus` | `mepc = 0x40`, trap registrado en el ciclo 21 | `mepc = 0x48`, trap registrado en el ciclo 23 |
| Escritura fuera del mapa de IMEM en `0x80000000` | La palabra de `0x0` conserva `0x11223344` | La palabra de `0x0` queda en `0x00000080` |

Los tres controles negativos fueron detectados también por simulación, y los tres casos del RTL actual pasaron. La evidencia conserva los ELF de los programas, las señales registradas por ciclo, los valores de los CSR, las ondas WDB y las modificaciones deliberadas de las copias de prueba. [Ejecutor de reproducción](reproducir.py) · [Resultados](Resultados/fase5/reproduccion/reproduccion.csv) · [Ondas y transcripciones](Resultados/fase5/reproduccion/reproduccion.zip)

### Comparación arquitectónica

Se incorporó al cierre la evidencia completa de la ejecución diferencial de la fase 4. Para los mismos 66 programas se conserva la comparación por retiro de las 22.057 instrucciones con Spike e Ibex en las configuraciones de dos y tres etapas. También se conservan las trazas de los 18 casos de excepciones y los 21 de memoria e interrupciones con RVFI. [Comparación por programa](Resultados/fase5/simulacion/resultados_ibex.csv) · [Trazas XSim y Spike](Resultados/fase5/simulacion/trazas.zip) · [Trazas Ibex](Resultados/fase5/simulacion/evidencias_ibex.zip) · [Excepciones](Resultados/fase4/monitor_excepciones.csv) · [Memoria e IRQ](Resultados/fase4/monitor_memoria_irq.csv)

### Resultado de cierre

La campaña de control se ejecutó nuevamente desde la configuración final en un solo directorio de pruebas. Las 46 tareas obtuvieron el resultado esperado y la comprobación a 24 ciclos terminó en 184 segundos. [Resultados de control](Resultados/fase5/control/resultados.csv) · [Fuentes, configuraciones, contraejemplos y trazas](Resultados/fase5/control/evidencias.zip)

| Bloque | Resultado final |
| --- | --- |
| Demostraciones de control por inducción | 15 de 15 |
| Comprobación acotada de control a 24 ciclos | 1 de 1 |
| Tareas de cobertura de control | 15 de 15 |
| Controles negativos formales | 15 de 15 errores detectados |
| ISA y consistencia de RVFI en el ciclo 16 | 41 de 41 |
| Cobertura ISA | 37 de 37, con 49 relecturas coherentes verificadas |
| Auditoría del core actual | 68 de 68 comprobaciones |
| Simulación diferencial XSim, Spike e Ibex | 66 de 66 programas, 22.057 retiros comparados |
| Excepciones, memoria e interrupciones con RVFI | 39 de 39 escenarios |
| Reproducción en XSim de los errores de fase 4 | 3 casos aprobados en el core y 3 errores detectados en copias |
| Elaboración de conexiones del top | 2 de 2 configuraciones |

El ejecutor de cierre verificó los hashes de los módulos originales, las fuentes instrumentadas, las propiedades formales y los archivos de trazas diferenciales. La matriz contiene 308 filas de resultados, con el método, el alcance, los supuestos, la profundidad o ciclo observado y el archivo donde se puede consultar la evidencia. Las correcciones de esta revisión fueron al entorno de verificación y a la conservación de evidencia. El RTL del core superó las pruebas. [Matriz de cierre](Resultados/fase5/matriz_cierre.csv) · [Relecturas de IMEM](Resultados/fase5/isa/relecturas.csv) · [Ejecutor de cierre](cerrar.py)

## Qué falló en las primeras ejecuciones de las fases anteriores

1. **El registro RVFI marcó una lectura que la instrucción nunca hizo.** En el ciclo 12 del ejemplo que encontró la herramienta, `FENCE` en la dirección `0x1c` aparecía como si hubiera leído `x2`. El monitor interpretaba parte de la instrucción como un número de registro aunque `FENCE` carece de operandos en registros. Se corrigió el monitor para reportar únicamente los registros que la instrucción lee. Se repitió la prueba de registros y pasó. La corrección se hizo en el monitor de pruebas. [Traza del fallo inicial, en `diagnostico_monitor`](Resultados/isa.zip) · [Monitor corregido](rvfi_monitor.svh)
2. **La primera prueba de RAM agotó el tiempo.** Se añadió una regla que relaciona el valor esperado del último byte escrito con la celda real de memoria. Con esa regla la herramienta completó la demostración. [Prueba de RAM](memory_properties.svh) · [Registro de la prueba que pasó](Resultados/evidencias.zip)
3. **Dos pruebas pedían ejemplos que su propia configuración impedía.** Una buscaba que la misma etapa registrara una excepción y una escritura normal de control en el mismo ciclo. La otra pedía observar fallos de memoria y reinicios en la prueba de latencia, que exigía ejecución continua sin esos fallos. Se ajustaron los ejemplos a los escenarios permitidos por cada prueba y se repitieron las comprobaciones con éxito. [Propiedades del pipeline](pipeline_properties.svh) · [Propiedades del banco de registros de control](csr_properties.svh)
4. **La ventana de dos ciclos era demasiado corta para detectar la escritura inválida introducida deliberadamente.** La instrucción todavía no llegaba a la etapa de memoria. Con una ventana de 12 ciclos, la herramienta encontró el caso y la prueba falló como se esperaba. [Resultados de control](Resultados/resultados.csv)

En el CSV, las cinco filas que empiezan por `mut_` corresponden a versiones de prueba con un error introducido a propósito. `FAIL` en las columnas «resultado» y «esperado» confirma que la prueba detectó el error. Las otras 13 tareas de control dieron `PASS`, incluida la comprobación del pipeline hasta 24 ciclos. La tabla reúne la ejecución general y las repeticiones de las tareas que se ajustaron. [Resultados de control](Resultados/resultados.csv) · [Registros y trazas VCD](Resultados/evidencias.zip)

## Límites de las pruebas actuales

- Las pruebas generales de control y eventos dejan libres las respuestas de memoria. Las comprobaciones integradas con IMEM real y con DMEM real se ejecutan por separado. La prueba de IMEM parte de contenido inicial simbólico y comprueba las escrituras por el cargador. Los archivos de inicialización de los programas se ejercitan en simulación. Las demostraciones de latencia usan el pipeline de latencia fija y los supuestos indicados de ausencia de eventos competidores. [Prueba con RAM real](pipeline_memory_properties.svh) · [Prueba con IMEM real](imem_properties.svh) · [Prueba del primer retiro en el manejador](rvfi_trap_properties.svh)
- La campaña actual de riscv-formal tiene el límite de 16 ciclos indicado. Las comprobaciones de excepciones e interrupciones se aplican a los campos de RVFI enumerados en el informe. [Banco RVFI para excepciones e interrupciones](rvfi_trap_properties.svh) · [Especificación RVFI](https://yosyshq.readthedocs.io/projects/riscv-formal/en/latest/rvfi.html) · [Especificación de CSR](https://docs.riscv.org/reference/isa/v20240411/unpriv/zicsr.html) · [Modo M y retorno de excepciones](https://docs.riscv.org/reference/isa/v20240411/priv/machine.html)
- El cierre se aplica al mapa actual de 64 KiB, el modo M, los CSR implementados y la latencia fija del pipeline. La comprobación de las dos configuraciones del top es estructural. Las pruebas corresponden a simulación y verificación lógica; quedan pendientes las medidas de área, frecuencia y funcionamiento físico cuando se disponga de la plataforma objetivo. Las extensiones futuras de la ISA o de la interfaz de memoria requerirán propiedades adicionales.

[Cómo repetir las pruebas](README.md) · [Versiones de las herramientas](Resultados/versions.txt)

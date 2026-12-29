# Verificación

La verificación se realizó sobre el RTL en XSim, comparando el comportamiento de las instrucciones con el simulador de referencia Spike y comprobando reglas del diseño mediante herramientas formales. Cada resultado tiene archivos de evidencia que permiten examinar lo observado.

## 1. Auditoría y correcciones

Los procesadores de la entrega inicial compilaban, pero los bancos revelaron errores de ejecución. Se conservaron las fuentes originales y se repitieron las comprobaciones sobre el RTL corregido.

### Monociclo

La auditoría inicial obtuvo 392 de 418 comprobaciones correctas y detectó 26 fallos. La regresión corregida aprobó las 418.

| Problema detectado | Corrección |
| --- | --- |
| El banco entregaba los operandos del ciclo anterior. | Lectura combinacional y escritura al flanco. |
| LW escribía el dato anterior de memoria. | Lectura combinacional para el modo monociclo y espera explícita para BRAM. |
| Los branches podían tomar el camino contrario o calcular el destino con una base equivocada. | Se corrigieron el predicado y la selección de PC o registro fuente. |
| Comparaciones incompletas y JALR sin alineación. | Se completaron las comparaciones con signo y sin signo, y se limpió el bit 0 de JALR. |
| Reset permitía efectos de instrucciones. | Se bloquearon las escrituras arquitectónicas durante reset y carga. |
| PC y direccionamiento reducían o solapaban regiones de memoria. | PC de 32 bits y mapa por bytes con límites de memoria. |

[Auditoría original completa](historico/informes_documentacion.zip) · [Simulaciones originales](auditoria/Resultados) · [Parche de correcciones](correcciones/CORRECCIONES.patch)

### Pipeline

La auditoría histórica reunió 24 escenarios con 68 comprobaciones. La entrega original falló 33 comprobaciones; el diseño corregido aprobó las 68.

| Problema detectado | Corrección |
| --- | --- |
| Los operandos e instrucciones de diferentes ciclos podían mezclarse. | Se corrigieron las conexiones y los registros intermedios. |
| El resultado de una carga podía reenviarse antes de estar disponible. | Reenvío desde la etapa apropiada y burbuja load-use. |
| Una coincidencia con el inmediato podía provocar una pausa falsa. | Se identifican los operandos que la instrucción realmente usa. |
| El reenvío y JALR podían seleccionar datos incorrectos. | Se priorizó el resultado más nuevo y se corrigió el cálculo del destino. |
| Un salto permitía que una instrucción del camino descartado escribiera. | Se invalidan las instrucciones más jóvenes al redirigir el PC. |
| Reset y carga permitían efectos pendientes. | Se bloquearon las escrituras e invalidaron las etapas. |

[Resultados originales](auditoria/pipeline/Evidencias/original/comprobaciones.csv) · [Resultados corregidos](auditoria/pipeline/Evidencias/actual/comprobaciones.csv) · [Ondas de simulación](auditoria/pipeline/Evidencias) · [Parche](correcciones/PIPELINE.patch)

### Excepciones, memoria e interrupciones

La primera auditoría de excepciones descubrió siete escenarios que requerían un trap preciso y tres controles de ejecución normal. Los siete escenarios fallaron en el diseño previo a la corrección. Más adelante, la auditoría de memoria encontró nueve fallos entre diez casos de memoria y un fallo al habilitar la interrupción de software.

Se incorporó una ruta de excepción precisa, se comprobó la legalidad y alineación de las instrucciones y se añadió la validación completa de cada acceso de datos. La instrucción que falla y sus sucesoras quedan sin efectos arquitectónicos. Se incorporaron los CSR y las tres fuentes de IRQ de modo máquina.

- [Diagnóstico de memoria e IRQ](../tests/pipeline/memoria_irq/Resultados/diagnostico_original.csv)
- [Parche de memoria e interrupciones](correcciones/MEMORIA_INTERRUPCIONES.patch)
- [Resultados actuales de excepciones](../tests/temporizacion/Resultados/dirigidas_optima/excepciones.csv)
- [Resultados actuales de memoria e IRQ](../tests/temporizacion/Resultados/dirigidas_optima/memoria_irq.csv)

## 2. Qué se prueba

**Simulación.** Los bancos observan señales y estados del RTL durante la ejecución. Incluyen instrucciones aritméticas, cargas, escrituras, saltos, dependencias, reset y carga del programa.

**Modelo independiente.** Spike ejecuta los mismos programas compilados que los cores UIS. Se compara cada instrucción retirada por su PC, palabra de instrucción, siguiente PC, escritura de registros y operaciones de memoria. Esta comparación detecta discrepancias intermedias incluso cuando el programa llega al resultado final esperado. Ibex de dos y tres etapas también ejecutó los 66 programas de la fase de cierre con trazas coincidentes.

**Verificación formal.** Se expresan reglas que debe respetar el pipeline y se utiliza un motor lógico para demostrarlas o encontrar un ejemplo que las contradiga. Las pruebas abarcan el reenvío, los descartes, el orden de retiro, las memorias y las interrupciones. Las comprobaciones ISA utilizan la interfaz de observación RVFI y riscv-formal. Ciertos experimentos introducen errores deliberados en copias del diseño para confirmar que el banco puede detectarlos.

## 3. Resultados vigentes

| Campaña | Resultado |
| --- | --- |
| Monociclo y cargador, regresión dirigida | 418 comprobaciones aprobadas |
| Monociclo y cargador, riscv-tests | 42 programas en cada top, 84 ejecuciones aprobadas |
| Monociclo y cargador frente a Spike | 12.234 retiros por top coincidentes |
| Pipeline frente a Spike, memoria asíncrona y BRAM | 66 programas por configuración, 22.057 retiros coincidentes |
| Pipeline, salto en E y anticipación opcional en D | Ambos modos aprobaron con las dos configuraciones de memoria |
| Pipeline, excepciones, memoria e IRQ | 39 escenarios aprobados (18 de excepciones y 21 de memoria e IRQ) |
| Pipeline, equivalencia de ALU y propiedades integradas | 8 demostraciones por inducción aprobadas |
| Alternativa de comparación compartida | 1 demostración aprobada |
| Pipeline, ISA acotada | 41 comprobaciones y 37 objetivos de cobertura aprobados |
| Interfaz del top sin IRQ | 4 elaboraciones aprobadas |

Los 66 programas incluyen 42 programas del ISA, un caso dirigido de dependencias, 16 programas generados por semilla y siete microbenchmarks. La configuración normal del pipeline ejecuta esos programas en 26.932 ciclos.

### Evidencias de la configuración actual

| Evidencia | Archivos |
| --- | --- |
| Monociclo | [Resumen](../tests/temporizacion/Resultados/monociclo/resumen.json) · [Trazas, logs y ondas](../tests/temporizacion/Resultados/monociclo/evidencias.zip) |
| Pipeline con BRAM | [Programas](../tests/temporizacion/Resultados/simulacion_optima/programas.csv) · [Trazas](../tests/temporizacion/Resultados/simulacion_optima/evidencias.zip) |
| Pipeline asíncrono | [Programas](../tests/temporizacion/Resultados/simulacion_asincrona/programas.csv) · [Trazas](../tests/temporizacion/Resultados/simulacion_asincrona/evidencias.zip) |
| Excepciones e IRQ | [Resumen](../tests/temporizacion/Resultados/dirigidas_optima/resumen.json) · [Ondas y ejecutables](../tests/temporizacion/Resultados/dirigidas_optima/evidencias.zip) |
| Pruebas formales de control y memoria | [Resultados](../tests/temporizacion/Resultados/formal_optima/resultados.csv) · [Evidencias](../tests/temporizacion/Resultados/formal_optima/evidencias.zip) |
| Alternativa de comparación ALU | [Resultados](../tests/temporizacion/Resultados/formal_comparacion_alu/resultados.csv) · [Evidencia](../tests/temporizacion/Resultados/formal_comparacion_alu/evidencias.zip) |
| ISA acotada | [78 resultados](../tests/temporizacion/Resultados/isa_optima/isa.json) · [Trazas y configuraciones](../tests/temporizacion/Resultados/isa_optima/isa.zip) |
| Interfaz del top | [Elaboraciones](../tests/temporizacion/Resultados/wrapper/resultados_wrapper.json) |

## 4. Evolución de la verificación formal

El trabajo formal avanzó desde propiedades de control hacia la observación del retiro, la memoria y los eventos de máquina. En algunos intentos iniciales se encontraron problemas en el monitor de pruebas, límites de tiempo insuficientes y objetivos de cobertura incompatibles con los supuestos. Se corrigieron esos problemas, se repitieron los controles y se conservaron sus resultados.

La fase de cierre agrupó 46 tareas (15 demostraciones, una comprobación acotada, 15 objetivos de cobertura y 15 controles negativos) con sus resultados esperados. La campaña posterior de optimización de recursos amplió el conjunto a 57 tareas, incluidos 17 controles negativos. Las pruebas vigentes de la sección anterior se concentraron en las rutas afectadas por las optimizaciones de temporización y repitieron la campaña ISA completa.

- [Matriz histórica de cierre](../tests/pipeline/formal/Resultados/fase5/matriz_cierre.csv)
- [57 tareas consolidadas](../tests/optimizacion/Resultados/formal_consolidado.csv)
- [Reproducción en XSim de fallos deliberados](../tests/pipeline/formal/Resultados/fase5/reproduccion/reproduccion.zip)
- [Comparación de los 66 programas con Ibex y Spike](../tests/pipeline/formal/Resultados/fase5/simulacion/resultados_ibex.csv)

## 5. Alcance

Las 41 comprobaciones de ISA y consistencia se ejecutan en el ciclo 16 con profundidad 17, y los 37 objetivos de cobertura muestran ejecuciones alcanzables bajo ese entorno. Las memorias abstractas permiten estudiar las propiedades de control. Existen demostraciones separadas con IMEM y DMEM reales, además de la simulación con programas cargados en las memorias.

La campaña cubre las operaciones RV32I probadas, el mapa de memoria y los eventos de modo máquina implementados. El proyecto tiene verificación por simulación y análisis lógico, así como síntesis, emplazamiento y ruteo. La prueba física en una placa permanece pendiente.

Las auditorías originales, el plan detallado y los informes de cada fase se preservan en el [archivo histórico de documentación](historico/informes_documentacion.zip). Dentro del ZIP se conserva la ruta original de cada informe y su huella SHA-256.

[Inicio](../README.md) · [Arquitectura](ARQUITECTURA.md) · [Optimización](OPTIMIZACION.md) · [Reproducción](REPRODUCCION.md)

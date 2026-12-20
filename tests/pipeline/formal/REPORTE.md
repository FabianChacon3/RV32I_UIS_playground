# Resultados de verificación formal del pipeline

Se ejecutó la campaña del [plan](../../../docs/PLAN_VERIFICACION_FORMAL.md) sobre el pipeline vigente. SymbiYosys y Yices demostraron por inducción las propiedades de riesgos, arbitraje de IRQ, actualización de CSR, coherencia por byte de RAM y seguridad del control. Los modelos de riscv-formal verificaron 37 instrucciones RV32I en una ventana acotada. La matriz identifica qué resultado corresponde a cada método. [Resultados de control](Resultados/resultados.csv) · [Controles ISA](Resultados/isa.json)

| Grupo | Resultado y alcance |
| --- | --- |
| Unidad de riesgos | Demostración combinacional exhaustiva de stall y prioridad de los dos operandos, con entradas simbólicas libres. |
| Árbitro de IRQ | Demostración exhaustiva de las 128 combinaciones de habilitación global, máscaras y niveles pendientes. |
| Banco de CSR | Demostración inductiva del reset, máscaras de escritura, alineación, prioridad de trap y estado guardado. |
| RAM real de 64 KiB | Demostración inductiva de que un byte de dirección arbitraria conserva el último valor escrito. Incluye lecturas que cruzan palabras y escrituras por byte. |
| Control del pipeline | Demostración inductiva del bloqueo por reset y carga, prioridad del fallo en M, vaciado por trap o salto, retención por stall y avance válido a W. La legalidad del acceso se contrasta enumerando sus bytes. |
| Respuesta de IRQ | Demostración inductiva de la cota de cuatro ciclos de elegibilidad continua hasta confirmar el trap en W. Existe un testigo que alcanza cuatro ciclos. |
| Semántica ISA | 37 controles de instrucciones y cuatro de registros, PC, unicidad y causalidad pasaron en el ciclo de comprobación 12. La profundidad generada es de 13 estados. |
| Cobertura ISA | Cada una de las 37 instrucciones tiene un testigo alcanzable. |
| Mutaciones | Se detectaron cinco defectos de prioridad de IRQ, dependencia de carga, reenvío, vaciado y protección de escrituras. |
| Validación RVFI en simulación | Los campos de retiro coincidieron con los efectos de XSim en 66 programas. Las 22.057 instrucciones conservaron la coincidencia con Spike e Ibex de dos y tres etapas. |

La demostración de control usa respuestas de IMEM y DMEM arbitrarias, incluyendo secuencias incoherentes por dirección. Esta sobreaproximación permite comprobar el control ante cualquier dato de entrada. La coherencia de DMEM se demuestra por separado sobre el módulo real. El alcance de cada abstracción queda explícito en las fuentes y las configuraciones archivadas. [Propiedades y supuestos](../../../docs/PLAN_VERIFICACION_FORMAL.md) · [Fuentes de las propiedades](pipeline_properties.svh)

La cota de IRQ requiere ejecución continua, ausencia de fallos de memoria y excepciones síncronas, y mantenimiento de la elegibilidad. Se mide desde la petición elegible hasta `trapW`. El tiempo hasta el primer retiro del manejador depende además del vector y sus instrucciones. El contador de progreso verifica un límite de seis ciclos consecutivos observados sin retiro ni marcador de trap, con memoria de latencia fija. [Propiedades temporales](pipeline_properties.svh)

## Diagnóstico y controles negativos

La primera ejecución del control de registros de riscv-formal produjo un contraejemplo. El adaptador RVFI exponía campos `rs1` o `rs2` de instrucciones que carecen de ese operando, como campos inmediatos y FENCE. Se corrigió el monitor para transportar desde D la información de uso real y publicar dirección y dato cero cuando corresponde. Después pasaron el control de registros y la regresión con XSim. [Monitor RVFI](rvfi_monitor.svh)

La prueba de RAM necesitó un invariante que relaciona el byte seguido con la celda del arreglo. El primer intento agotó el tiempo de prueba. Al añadir esa relación, la inducción quedó cerrada. El modelo auxiliar registra la dirección simbólica y el último dato aceptado. [Propiedades de RAM](memory_properties.svh)

| Defecto inyectado en una copia temporal | Propiedad que lo detecta |
| --- | --- |
| Software gana frente a externa habilitada | Causa del árbitro. |
| Deshabilitar el stall de carga | Dependencia real en la unidad de riesgos. |
| W gana frente a M para el mismo registro | Valor más reciente en el selector de reenvío. |
| Conservar D tras un salto tomado | Invalidación de instrucciones jóvenes. |
| Quitar la inhibición de store ante fallo | Ausencia de escrituras para un acceso cuya huella cruza de región. |

Los controles negativos de pipeline se ejecutan con 12 ciclos. Una ventana inicial de dos ciclos todavía no alcanzaba la etapa M y dejaba pasar la mutación de escritura parcial. Se amplió la ventana y la propiedad produjo el contraejemplo esperado. La cobertura de latencia usa sus propios testigos, ya que sus supuestos excluyen los escenarios de fallos de memoria y reset. [Configuraciones, logs y VCD](Resultados/evidencias.zip)

## RVFI y base de confianza

El monitor pasivo captura los operandos después del reenvío en E, los datos de memoria en M y el retiro en W. Añade un contador de orden y las marcas de trap y entrada al manejador. Se inserta en copias temporales del core. La validación en XSim comprueba los campos de PC, instrucción, orden, operandos, destino y datos escritos de memoria contra el banco existente. [Ejecutor de validación](validar_monitor.py) · [Regresión con monitor](Resultados/monitor_simulacion.json) · [Transcripción XSim](Resultados/monitor_xsim.txt)

La campaña ISA utiliza una referencia fijada de riscv-formal y conserva los contenidos de los modelos. Se añade una sentencia de cobertura al comprobador para exigir que cada instrucción sea alcanzable. Las tareas se generan mediante `genchecks.py`. La imagen EDA está fijada por digest. Se registran las versiones de Yosys, SymbiYosys y Yices y las fuentes exactas de cada ejecución. [Configuraciones ISA y testigos](Resultados/isa.zip) · [Versiones](Resultados/versions.txt)

## Alcance que sigue abierto

La campaña ISA cubre los 37 modelos de instrucciones generados por esta versión del perfil RV32I. FENCE, las instrucciones de CSR, `ECALL`, `EBREAK` y `MRET` se ejercitan en la regresión de simulación. Sus efectos tienen comprobaciones parciales de control y actualización de CSR en esta campaña. El cierre formal de su semántica completa, la validación de todos los campos RVFI durante traps e IRQ y la cota hasta el primer retiro del manejador requieren pruebas adicionales.

El retiro de la ISA está verificado hasta el ciclo indicado. La demostración inductiva se aplica a los invariantes de seguridad enumerados. Quedan abiertas la composición de la memoria simbólica coherente con el pipeline, la correspondencia completa de cada instrucción aceptada con su retiro o cancelación y la equivalencia formal del wrapper de seis puertos. La evidencia actual permite continuar esas pruebas a partir de los bancos y contraejemplos conservados.

## Reproducción

Los [comandos y requisitos](README.md) ejecutan la campaña desde la raíz. Cada tarea guarda su configuración, modo, profundidad y estado. Los contenedores de prueba usan la imagen fijada y la red deshabilitada. La publicación de resultados de control puede combinar una corrida completa y repeticiones de tareas concretas, identificadas por su directorio en el resumen. Un resultado `TIMEOUT` o `UNKNOWN` mantiene la propiedad abierta.

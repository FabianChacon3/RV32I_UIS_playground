# Arquitectura

El proyecto implementa dos organizaciones de un procesador RV32I de 32 bits. Ambas utilizan un contador de programa (PC), memoria de instrucciones (IMEM), memoria de datos (DMEM), 32 registros y una ALU que realiza operaciones aritméticas y lógicas.

## 1. Interfaces del procesador

![Figura 1. Interfaces de los cores](diagramas/interfaces.png)

[Editable en draw.io](diagramas/interfaces.drawio)

| Top | Entradas | Salida |
| --- | --- | --- |
| [RV32I](../core/monociclo/RV32I.v) | clk, Reset, WE_mem, WD_mem[31:0] | RESULT[31:0] |
| [RV32_loader](../core/monociclo/RV32_loader.v) | Las anteriores y Write | RESULT[31:0] |
| [RV32I_Pipe](../core/pipeline/RV32I_Pipe.v) | clk, Reset, WE_mem, WD_mem[31:0], INPUTSP1[3:0] | READINGP1[6:0] |
| [RV32I_Pipe_IRQ](../core/pipeline/RV32I_Pipe.v) | Las del pipeline más irqSoftware, irqTimer e irqExternal | READINGP1[6:0] |

Para cargar un programa se presenta una palabra de 32 bits en WD_mem y se activa WE_mem durante el flanco de reloj. El PC comienza en cero con Reset y la dirección de carga aumenta cuatro bytes por palabra. El cargador del monociclo utiliza además Write para inhibir la ejecución durante la carga. Al finalizar, se desactivan las señales de carga y se aplica Reset antes de ejecutar.

## 2. Monociclo

![Figura 2. Ruta de datos del monociclo](diagramas/monociclo.png)

[Editable en draw.io](diagramas/monociclo.drawio) · [Fuentes RTL](../core/monociclo)

El recorrido de una instrucción puede entenderse en cinco pasos dentro del mismo ciclo con memorias asíncronas.

1. **Lectura.** El PC dirige IMEM y obtiene la instrucción de 32 bits.
2. **Decodificación.** La unidad de control identifica la operación. El banco entrega los operandos e ImmExt construye el inmediato cuando corresponde.
3. **Ejecución.** La ALU procesa los operandos. Una instrucción de salto selecciona un destino relativo al PC o al registro fuente.
4. **Memoria.** Una carga o escritura utiliza como dirección el resultado de la ALU.
5. **Resultado.** El selector elige el valor de la ALU, la memoria, PC+4 o un resultado directo. El valor se presenta en RESULT y se escribe en el registro destino cuando la instrucción lo requiere.

Por ejemplo, ADDI lee un registro, suma un inmediato y guarda el resultado. La instrucción siguiente puede usar ese resultado porque la lectura del banco es combinacional y la escritura se realiza en el flanco de reloj.

La unidad de control habilita las escrituras y selecciona el siguiente PC. En JAL y los saltos condicionales se usa el PC como base. JALR utiliza el registro fuente y limpia el bit menos significativo del destino.

## 3. Pipeline de cinco etapas

![Figura 3. Ruta de datos del pipeline](diagramas/pipeline.png)

[Editable en draw.io](diagramas/pipeline.drawio) · [Fuentes RTL](../core/pipeline)

El pipeline divide el trabajo anterior entre cinco etapas. Los registros intermedios conservan los datos y señales de cada instrucción al avanzar entre etapas.

| Etapa | Función |
| --- | --- |
| F — Lectura | Obtiene la instrucción y lleva el PC asociado. |
| D — Decodificación | Identifica la operación, lee registros y genera el inmediato. |
| E — Ejecución | Selecciona operandos disponibles, calcula la ALU, decide el salto y detecta excepciones de esta etapa. |
| M — Memoria | Comprueba los límites del acceso, realiza cargas o escrituras y detecta sus fallos. |
| W — Escritura y retiro | Escribe el resultado o registra la excepción correspondiente. |

Cuando dos instrucciones consecutivas comparten un registro, el reenvío permite utilizar un resultado de M o W antes de que llegue al banco. Si una carga todavía no ha obtenido su dato, se retienen F y D durante un ciclo y se inserta una etapa E vacía, denominada burbuja.

La configuración habitual decide los saltos en E. Cuando el salto es tomado se descartan las instrucciones más jóvenes que avanzaron por el camino secuencial. Cada etapa contiene un indicador de validez que permite impedir efectos de una instrucción descartada.

## 4. Control de flujo y excepciones

![Figura 4. Control y excepciones del pipeline](diagramas/pipeline_control.png)

[Editable en draw.io](diagramas/pipeline_control.drawio)

La unidad de control prioriza las instrucciones más antiguas. Un fallo de memoria detectado en M cancela una excepción o salto de la instrucción más joven que se encuentra en E. Una excepción detectada en E conserva su PC y su causa hasta W, donde los registros de control (CSR) guardan el evento.

La selección del siguiente PC sigue la prioridad de reset y carga, fallos de M o excepciones de E, salto tomado, resolución anticipada opcional en D y, finalmente, retención o PC+4.

La variante IRQ recibe tres fuentes síncronas de interrupción activas en alto. La prioridad es externa, software y temporizador. mie y mstatus.MIE permiten habilitar el servicio, mtvec almacena el destino del manejador y mepc permite regresar con MRET. El top sin IRQ conecta internamente las entradas a cero.

El monociclo utiliza control RV32I para ejecución normal. El pipeline añade la ruta de excepciones, los CSR implementados de modo M y el retorno del manejador.

## 5. Memorias y configuración

IMEM y DMEM son independientes, con 64 KiB cada una por defecto. Se organizan en bancos de bytes y usan orden little-endian. Se permiten accesos desalineados dentro de una región válida.

El pipeline dedica el rango 0x400–0x7FF del espacio de datos al periférico MMIO. Un acceso debe caber completamente en RAM o dentro de esa región. Los cruces de límites se detectan antes de modificar la memoria o el periférico.

| Parámetro | Valor normal | Función |
| --- | --- | --- |
| MEM_ADDR_BITS | 16 | Capacidad de 64 KiB por memoria. |
| SYNC_IMEM / SYNC_DMEM | 0 / 0 | Monociclo. Con valor 1 se infiere memoria de lectura síncrona BRAM. DMEM síncrona añade un ciclo a cada carga. |
| SYNC_MEM | 0 | Pipeline. Con valor 1 activa BRAM y anticipa la solicitud de lectura para conservar el CPI. |
| EARLY_BRANCH | 0 | Pipeline. Valor 1 resuelve ciertos saltos en D si sus operandos están disponibles. |
| BRANCH_FAST | 2 | Comparador directo de saltos en E. Valor 1 reutiliza el comparador ALU y valor 0 usa la ruta original. |
| FAST_IMEM | 1 | Detecta la colisión de memoria de instrucciones según el protocolo de carga. |
| FAST_DMEM | 1 | Usa la suma aritmética directa para la dirección de lectura síncrona. |

## 6. Alcance

Los dos diseños se estudiaron con RV32I y el mapa de memoria descrito. La instrucción FENCE.I pertenece a una extensión diferente y queda fuera del alcance. El pipeline implementa los CSR y eventos de modo máquina ejercitados en las pruebas.

El monociclo requiere accesos dentro de su mapa válido e instrucciones alineadas a palabra. Los fallos arquitectónicos precisos se implementaron en el pipeline.

La [verificación](VERIFICACION.md) recoge el comportamiento probado. La [optimización](OPTIMIZACION.md) explica cómo se redujo el coste físico de estos bloques.

[Inicio](../README.md) · [Verificación](VERIFICACION.md) · [Optimización](OPTIMIZACION.md) · [Reproducción](REPRODUCCION.md)

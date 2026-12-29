# Core pipeline RV32I

`RV32I_Pipe` ejecuta en orden en cinco etapas. Conserva sus puertos de reloj, reset, carga de instrucciones y periférico. El RTL original y sus módulos están en [el histórico](../../docs/historico/pipeline).

```mermaid
flowchart LR
    F["F · Lectura de instrucción"] --> D["D · Decodificación y operandos"]
    D --> E["E · ALU y saltos"]
    E --> M["M · Acceso a memoria"]
    M --> W["W · Escritura y retiro"]
    M -. "Reenvío de resultados disponibles" .-> E
    W -. "Reenvío y bypass" .-> D
    W -. "Reenvío" .-> E
    E -. "Salto tomado: redirigir F e invalidar D y E" .-> F
```

Cada etapa tiene un bit de validez. Si una carga tiene un consumidor inmediato, se detienen F y D durante un ciclo y se inserta una burbuja en E. Un salto tomado se resuelve en E y anula las dos instrucciones más jóvenes. Las etapas M y W avanzan en ambos casos.

E resuelve `ECALL`, `EBREAK`, instrucción ilegal, destino desalineado y fallo de fetch. M valida las cargas y escrituras antes de que tengan efectos. Un fallo en M tiene prioridad sobre un trap o salto en E. W guarda la causa y el PC en el orden de retiro. El manejador de modo M se configura en `mtvec` directo y puede reanudar la ejecución con `MRET`. [Excepciones síncronas](../../tests/pipeline/excepciones/REPORTE.md) · [Memoria e interrupciones](../../tests/pipeline/memoria_irq/REPORTE.md)

El pipeline reutiliza los módulos de ALU, decodificación, banco de registros y memorias de [core/monociclo](../monociclo). La lista exacta de fuentes está en [el ejecutor de pruebas](../../tests/pipeline/run.py). `RV32I_Pipe` conserva sus seis puertos. `RV32I_Pipe_IRQ` agrega `irqSoftware`, `irqTimer` e `irqExternal`, que reciben señales síncronas activas en alto. La fuente mantiene el nivel hasta atenderlo. `mie` habilita las fuentes, `mip` muestra sus niveles y `mstatus.MIE` habilita la toma global. La prioridad entre fuentes habilitadas es externa, software y temporizador, en ese orden.

IMEM y DMEM tienen 64 KiB cada una con `MEM_ADDR_BITS=16`. El PC y las direcciones son de 32 bits. La ventana de `0x400` a `0x7ff` selecciona el periférico en el espacio de datos. Un acceso de datos debe caber entero en RAM o entero en la ventana MMIO. En RAM se permiten accesos desalineados dentro de una región. La carga por puertos comienza en PC cero. Con `WE_mem=1` se escribe una palabra de `WD_mem` por flanco y avanza el PC de carga. Aplica Reset al terminar para ejecutar desde cero.

La configuración predeterminada `SYNC_MEM=0` utiliza las memorias asíncronas por bancos. Con `SYNC_MEM=1` se infieren IMEM y DMEM en BRAM. El fetch anticipa el siguiente PC y la lectura de datos se solicita en E para recibir la respuesta en M. El reenvío por banco resuelve una lectura simultánea de bytes escritos. Se conserva el número de ciclos de los programas verificados y la interfaz pública de los dos tops. [Optimización y evidencias](../../tests/optimizacion/REPORTE.md)

El parámetro opcional `EARLY_BRANCH=1` anticipa JAL y los saltos tomados cuyos operandos están disponibles en D. El valor predeterminado es 0. [Evaluación de saltos](../../tests/saltos/REPORTE.md).

La [auditoría](../../docs/auditoria/AUDITORIA_PIPELINE.md) reproduce y localiza los fallos de la entrega. El [parche de correcciones](../../docs/correcciones/PIPELINE.patch) muestra los cambios del top y la unidad de riesgos.

Desde la raíz, el modo `--audit` requiere Python y XSim. La campaña `--negative-checks` usa además GCC RISC-V y la imagen de Spike.

```powershell
python tests/pipeline/run.py --audit
python tests/pipeline/run.py --negative-checks
python tests/pipeline/run.py --audit-exceptions
python tests/pipeline/run.py --audit-memory-irq
```

Consulta el [reporte de corrección y pruebas](../../tests/pipeline/REPORTE.md) para resultados, requisitos, entorno y exclusiones.

Los parámetros predeterminados de temporización son `BRANCH_FAST=2`, `FAST_IMEM=1` y `FAST_DMEM=1`. La decisión de branch utiliza un comparador directo en E, IMEM detecta la colisión mediante el protocolo de carga y la dirección de lectura síncrona de DMEM se obtiene de la suma aritmética antes del multiplexor de resultado de la ALU. Los valores 0 permiten recuperar cada ruta original para comparar implementaciones; `BRANCH_FAST=1` reutiliza la señal de comparación de la ALU. `EARLY_BRANCH` conserva el valor predeterminado 0. La configuración con BRAM completó setup y hold a 15 ns con 1.506 LUT y 32 BRAM de 36 Kib. [Auditoría y optimización de rutas críticas](../../tests/temporizacion/REPORTE.md).

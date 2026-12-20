# Corrección de memoria e interrupciones del pipeline

## Resultado

| Verificación | Resultado |
| --- | --- |
| Memoria y prioridad de traps | 12 de 12 escenarios en XSim. Nueve comparan las firmas de ejecución con Spike. |
| IRQ de modo M | 9 de 9 escenarios con estímulos en los pines. Se observaron 13 entradas al manejador. |
| Excepciones, CSR y retorno | 18 de 18 contra Spike. |
| Auditoría de riesgos | 68 de 68 comprobaciones del RTL corregido. |
| Regresión arquitectónica | 66 programas y 22.057 instrucciones con trazas coincidentes en XSim, Spike e Ibex de dos y tres etapas. Los tres controles negativos se detectaron. |

La [auditoría inicial](../../../docs/auditoria/AUDITORIA_MEMORIA_INTERRUPCIONES.md) registra los valores observados antes de corregir los fallos. El [parche de RTL](../../../docs/correcciones/MEMORIA_INTERRUPCIONES.patch) incluye la corrección de memoria, los CSR de interrupciones y la codificación compacta.

## Corrección de memoria

- El fetch fuera de IMEM conserva su PC al avanzar hasta E y genera causa 1. Un salto válido que lo precede completa el retiro de su enlace.
- La ruta de datos valida el último byte con 33 bits para detectar cruces de límite y desbordamiento. Un acceso fuera del mapa genera causa 5 para carga o 7 para escritura. `mtval` identifica el primer byte que el acceso no puede alcanzar dentro de su región.
- M detecta el fallo antes de habilitar la escritura en RAM o MMIO. M entrega a W sólo el trap y cancela los efectos de E y de sus sucesoras. El `SW` anterior escribe `45` en `0x8000` y el `SW` joven deja `0x8004` intacto en todos los casos de fallo.

Los casos de escritura que cruzan el final de RAM o las fronteras MMIO verifican la política local de acceso completo, con una palabra centinela a cada lado y una lectura del puerto de salida. Para los nueve casos portables, los mismos ELF se ejecutan en Spike con RAM de 64 KiB, modo M y `RV32I_zicsr_zicclsm`. [Política de accesos desalineados](https://docs.riscv.org/reference/isa/unpriv/rv32.html) · [Causas y valor de trap](https://docs.riscv.org/reference/isa/v20240411/priv/machine.html)

## Interrupciones de modo M

`RV32I_Pipe_IRQ` recibe `irqSoftware`, `irqTimer` e `irqExternal` como niveles síncronos activos en alto. `mip` refleja sus valores. `mie` permite enmascarar cada fuente y `mstatus.MIE` controla la habilitación global. La toma de una IRQ guarda el PC de la instrucción que se reanudará, registra la causa con el bit 31 activo y pone `mtval` a cero. La prioridad es externa, software y temporizador. La fuente mantiene su nivel hasta que se atiende y lo retira al reconocer el evento. El entorno suministra los tres niveles, incluido el del temporizador. [Interrupciones de modo M](https://docs.riscv.org/reference/isa/v20240411/priv/machine.html)

Las pruebas ejercitan una fuente a la vez, las tres simultáneas, la máscara individual, la máscara global, el efecto inmediato de habilitar `mie` y cinco servicios con el temporizador activo. Con las tres fuentes pendientes se observaron las causas `0x8000000b`, `0x80000003` y `0x80000007`, en ese orden. La prueba persistente observó 18 ciclos entre entradas consecutivas con el manejador de prueba. En ambos casos, la instrucción interrumpida se ejecutó una sola vez al reanudar. Otro caso fuerza un fallo en M mientras E presenta `ECALL` y una IRQ externa habilitada. Sólo se registra el fallo en M. [Registro de traps](Resultados/traps.csv) · [Firmas del manejador](Resultados/firmas_irq.csv)

![Carreras de traps y reentrada por temporizador medidas en XSim](Resultados/captura_xsim.png)

## Área de la lógica de interrupciones

La primera versión funcional transportaba validez, clase de evento y causa en seis bits por etapa. La versión compacta usa cuatro bits por etapa. Reserva un código para burbuja y tres códigos para IRQ. La causa arquitectónica se reconstruye en W. `mie` almacena únicamente los tres bits implementados y el árbitro es combinacional.

| Recurso mapeado | Referencia funcional | Compacto | Reducción |
| --- | ---: | ---: | ---: |
| Flip-flops del código de evento en M y W | 12 | 8 | 33,3 % |
| Flip-flops del pipeline sintetizado | 785 | 781 | 4 |
| LUT del pipeline sintetizado | 1.418 | 1.390 | 28 |

Vivado 2024.2 sintetizó ambos diseños para el mismo Artix-7 `xc7a35tcpg236-1` en modo fuera de contexto. Se conservaron las interfaces de IMEM y DMEM como cajas negras. Los totales corresponden a la lógica sintetizada, con el banco de registros incluido. La medición se hizo antes del emplazamiento y el ruteo. [Informes de utilización y celdas](Resultados/sintesis.zip) · [Parche que recupera la referencia funcional](area_referencia.patch)

## Reproducción y evidencias

XSim, Python, GCC RISC-V y la imagen local de Spike ejecutan la auditoría funcional.

```powershell
python tests/pipeline/run.py --audit-memory-irq
python tests/pipeline/run.py --audit-exceptions
python tests/pipeline/run.py --audit
python tests/pipeline/run.py --ibex --negative-checks
```

La comparación de área usa una copia de trabajo bajo `build/` para recuperar la referencia funcional en los mismos módulos.

```powershell
$area = 'tests/pipeline/build/area_irq'
New-Item -ItemType Directory -Force "$area/referencia", "$area/compacto" | Out-Null
Copy-Item core/pipeline/*.v "$area/referencia"
git apply --directory="$area/referencia" tests/pipeline/memoria_irq/area_referencia.patch
vivado -mode batch -nojournal -nolog -source tests/pipeline/memoria_irq/area.tcl -tclargs "$area/referencia" "$area/referencia"
vivado -mode batch -nojournal -nolog -source tests/pipeline/memoria_irq/area.tcl -tclargs core/pipeline "$area/compacto"
```

| Archivo | Evidencia |
| --- | --- |
| [Resultados](Resultados/resultados.csv) y [traza](Resultados/ciclos.csv) | Veredictos, estado final y señales de etapa en cada ciclo. |
| [Ondas](Resultados/ondas.wdb) | Señales de XSim para los 21 escenarios. |
| [Instrumentación y referencia](Resultados/referencia.zip) | ELF, registros de XSim y Spike, y repetición del diagnóstico de memoria anterior. |
| [Regresión](Resultados/regresion.json) | Contadores y fallos inyectados tras la corrección. |

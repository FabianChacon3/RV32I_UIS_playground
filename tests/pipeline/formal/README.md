# Verificación formal del pipeline RV32I

La campaña ejecuta el [plan del proyecto](../../../docs/PLAN_VERIFICACION_FORMAL.md). Los [resultados y límites](REPORTE.md) describen el alcance efectivo de las demostraciones.

Desde la raíz del repositorio, con Python y Docker Desktop activos, los siguientes comandos crean una ejecución independiente bajo `tests/pipeline/build/`.

```powershell
$salida = 'tests/pipeline/build/repeticion_formal'
python tests/pipeline/formal/run.py --output $salida
python tests/pipeline/formal/isa.py --output $salida
python tests/pipeline/formal/validar_monitor.py --output $salida
python tests/pipeline/formal/validar_monitor.py --memory-irq --output $salida
python tests/pipeline/formal/validar_monitor.py --exceptions --output $salida
python tests/pipeline/formal/wrapper.py --output $salida
```

El primer comando demuestra reglas del pipeline, busca ejemplos y comprueba que las pruebas detecten errores introducidos a propósito. El segundo ejecuta los controles de instrucciones con riscv-formal y comprueba que cada instrucción evaluada pueda ejecutarse. La primera ejecución descarga el repositorio de referencia. Se exige la revisión fijada en `isa.py`, que también se registra en los resultados.

El modo normal de `validar_monitor.py` compara los 66 programas con Spike e Ibex. Los modos dirigidos comprueban RVFI en los 21 casos de memoria e interrupciones y los 18 de excepciones. `wrapper.py` comprueba dónde se conecta cada puerto y que las tres entradas de interrupción están fijadas a cero. [Requisitos de XSim y Spike](../REPORTE.md) · [Entorno de Ibex](../ibex/README.md)

Para repetir la campaña de la fase 3 con palabras de instrucción fijas por dirección, se puede usar una carpeta de resultados aparte.

```powershell
python tests/pipeline/formal/isa.py --coherent-imem --depth 16 --jobs 6 --output "$salida/isa_coherente"
```

La ampliación de la fase 4 se puede reproducir por bloque. Cada carpeta conserva resultados y trazas de la prueba del diseño actual y de los errores introducidos deliberadamente en copias de prueba.

```powershell
python tests/pipeline/formal/run.py --only pipeline_dmem pipeline_dmem_cover --output "$salida/fase4/dmem"
python tests/pipeline/formal/run.py --only machine_events machine_events_cover mut_fault_address mut_irq_csr_bypass --output "$salida/fase4/eventos"
python tests/pipeline/formal/run.py --only imem imem_cover pipeline_imem pipeline_imem_cover mut_imem_alias --output "$salida/fase4/imem"
```

La imagen EDA se fija por digest en los ejecutores. Contiene Yosys, SymbiYosys y Yices. Los contenedores de las demostraciones se ejecutan con la red deshabilitada. Las configuraciones `.sby` se generan junto a la copia exacta de las fuentes instrumentadas y se conservan en las evidencias.

Las pruebas generales de control y eventos admiten cualquier palabra que la memoria devuelva, incluso si dos lecturas de la misma dirección devuelven valores distintos. La prueba integrada de cargas y escrituras usa el módulo real de RAM de 64 KiB. Las tareas de IMEM usan los cuatro bancos de memoria reales, con contenido inicial libre y escrituras por el puerto de carga. La campaña comprueba accesos por byte, extensión de signo o ceros, cruces de regiones y las prioridades de los eventos de máquina.

Cada ejecución conserva las copias de RTL a las que se añadieron las señales de RVFI y las comprobaciones. La carpeta de resultados incluye las versiones de las herramientas, los supuestos y las trazas de los ejemplos encontrados.

## Cierre de la fase 5

La reproducción en XSim ejecuta tres escenarios con el core actual y con los mismos errores deliberados del ejecutor formal de eventos. Se conservan los valores observados, las compilaciones y las ondas de simulación.

```powershell
python tests/pipeline/formal/reproducir.py --output "$salida/reproduccion"
```

El [ejecutor de cierre](cerrar.py) verifica los resultados archivados de la fase 5, coteja los hashes del RTL y las propiedades, revisa las relecturas de IMEM en las trazas ISA y genera la matriz consolidada. La fase 5 corresponde al RTL anterior a la optimización de memoria, ALU y CSR. El siguiente comando coteja las evidencias con las fuentes de esa versión:

```powershell
python tests/pipeline/formal/cerrar.py --reference-rtl tests/optimizacion/Resultados/referencia.zip
```

La [campaña de optimización](../../optimizacion/REPORTE.md) incorpora la equivalencia de ALU y las comprobaciones de IMEM y DMEM síncronas e integradas. Sus resultados se conservan en una carpeta independiente.

Para generar un cierre separado de la fase 5 desde una copia del RTL y los ejecutores de referencia, ejecutar los bloques de control e ISA en `"$salida/control"` e `"$salida/isa"`, el top en `"$salida/wrapper"` y la reproducción en `"$salida/reproduccion"`. La auditoría histórica se ejecuta con `python tests/pipeline/run.py --audit`. Los tres modos de `validar_monitor.py` conservan sus resultados en `"$salida/monitor"`. Los ejecutores imprimen el directorio temporal de cada ejecución. Usar el directorio de la auditoría y el de la regresión de 66 programas para reunir las evidencias en la matriz nueva.

```powershell
python tests/pipeline/formal/cerrar.py --results $salida --audit-build $auditoria --simulation-build $regresion --directed-results "$salida/monitor"
```

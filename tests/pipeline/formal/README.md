# Verificación formal del pipeline RV32I

La campaña ejecuta el [plan del proyecto](../../../docs/PLAN_VERIFICACION_FORMAL.md). Los [resultados y límites](REPORTE.md) describen el alcance efectivo de las demostraciones.

Desde la raíz del repositorio, con Python y Docker Desktop activos, los siguientes comandos crean una ejecución independiente bajo `tests/pipeline/build/`.

```powershell
python tests/pipeline/formal/run.py --publish
python tests/pipeline/formal/isa.py --publish
python tests/pipeline/formal/validar_monitor.py
```

El primer comando ejecuta las propiedades, las coberturas y las mutaciones de control. Devuelve un error si alguna demostración o cobertura falla o si un defecto inyectado pasa inadvertido. El segundo genera los controles de riscv-formal y sus testigos de instrucciones. La primera ejecución descarga el repositorio de referencia. Se exige la revisión fijada en `isa.py`, que también se registra en los resultados.

El tercer comando contrasta el monitor pasivo RVFI con los efectos observados en XSim y ejecuta la regresión diferencial de Spike e Ibex. Usa las mismas herramientas y dependencias descritas en el [reporte del pipeline](../REPORTE.md) y el [entorno de Ibex](../ibex/README.md).

La imagen EDA se fija por digest en los ejecutores. Contiene Yosys, SymbiYosys y Yices. Los contenedores de las demostraciones se ejecutan con la red deshabilitada. Las configuraciones `.sby` se generan junto a la copia exacta de las fuentes instrumentadas y se conservan en las evidencias.

Las propiedades de control usan respuestas de memoria arbitrarias. Esta sobreaproximación incluye contenidos incoherentes y sirve para demostrar seguridad del control. La coherencia por bytes se comprueba sobre `Data_memory` real, con su tamaño de 64 KiB. En los controles ISA se conserva la extensión de signo y de ceros de las cargas. El modelo PMA refleja las fronteras de RAM y MMIO.

Las fuentes RTL instrumentadas se crean dentro de cada ejecución temporal. El monitor RVFI y las propiedades se añaden a esas copias, que quedan incluidas en la evidencia. Los modelos ISA se toman de la referencia fijada. El adaptador RVFI y las hipótesis de memoria forman parte de la base de confianza que debe revisar quien evalúe los resultados.

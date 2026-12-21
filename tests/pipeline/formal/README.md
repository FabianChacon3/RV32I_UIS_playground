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

La imagen EDA se fija por digest en los ejecutores. Contiene Yosys, SymbiYosys y Yices. Los contenedores de las demostraciones se ejecutan con la red deshabilitada. Las configuraciones `.sby` se generan junto a la copia exacta de las fuentes instrumentadas y se conservan en las evidencias.

Las pruebas de control admiten cualquier palabra que la memoria devuelva, incluso si dos lecturas de la misma dirección devuelven valores distintos. La prueba integrada de cargas y escrituras usa el módulo real de RAM de 64 KiB. Los controles ISA comprueban las instrucciones con carga de signo o ceros y usan los límites actuales de RAM y memoria de periféricos.

Cada ejecución conserva las copias de RTL a las que se añadieron las señales de RVFI y las comprobaciones. La carpeta de resultados incluye las versiones de las herramientas, los supuestos y las trazas de los ejemplos encontrados.
